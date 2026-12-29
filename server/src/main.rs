mod client_update;

use std::io::{stdin, stdout, IsTerminal, Read, Write};
use std::net::UdpSocket;
use std::process::exit;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::Duration;

use coastzero_server::level::{Level, MAPS};
use coastzero_server::rotation::{self, Stop, Weather};
use coastzero_server::proto::{MAX_PASSWORD, MAX_PRIVACY};
use coastzero_server::server::{Access, NetSim, Server};
use coastzero_server::sim::{Config, BOTS_PER_PLAYER, MAX_BOTS, MAX_DIFFICULTY, MAX_HUMANS};

const HELP: &str = "Coast Zero – LAN-Server

  --map LISTE        Mapreihenfolge, durch Komma getrennt: coast, flusstal, flugplatz,
                     silo, stadt, insel, hafen, oelfeld, polar, staudamm, dschungel
                     (ohne Angabe fragt der Server im Terminal nach, sonst coast).
                     Zusätze je Map, mit Doppelpunkt angehängt:
                       front | back  Startseite der Menschen (Standard front)
                       both | once   danach auch die andere Seite (Standard) oder nicht
                     Küste, Insel, Hafen, Staudamm und Silo: front greift an, back verteidigt.
                     Alle anderen sind Gefechte, dort beginnen beide Seiten ohne Ziele.
                     Beispiel: --map coast:back,flusstal:once,flugplatz:back:once
  --port N           UDP-Port (Standard 47800)
  --bind IP          Lausch-Adresse (Standard 0.0.0.0)
  --bots-per-player N  Bots je Mensch, 1..48 (Standard 3). Die Zahl wächst
                     und sinkt mit den Spielern, höchstens 48 insgesamt
  --bots N           stattdessen eine feste Zahl 0..48, egal wie viele mitspielen
  --max-players N    1..16 (Standard 8)
  --password TEXT    Passwort zum Beitreten (Standard: keins)
  --admin-password TEXT  Passwort für die Verwaltung im Spiel (Esc → Serververwaltung):
                     Spieler hinauswerfen, Map wechseln, Bots einstellen.
                     Ohne Adminpasswort gibt es im Client keine Verwaltung.
                     Beide gehen auch über die Umgebungsvariablen COASTZERO_PASSWORD
                     und COASTZERO_ADMIN_PASSWORD, dann stehen sie nicht in der Prozessliste.
                     Übertragen wird nur ein Nachweis (HMAC-SHA256); kurze lassen sich trotzdem erraten.
  --difficulty N     0 = Dummys (stehen, kein Schaden), 1 = Übung (volle KI, kein Schaden),
                     2 = einfach, 3 = normal, 4 = schwer, 5 = extrem
                     (Standard 3)
  --tickets N        gemeinsamer Nachschub beim Angreifen; +10 je weiterer Person,
                     mehr mit jedem eroberten Abschnitt (Standard 30)
  --bot-tickets N    Nachschub angreifender Bots, je Bot (Standard 5)
  --time-attack M    Minuten zum Angreifen, 1..240; +40 % je Abschnitt (Standard 10)
  --time-defend M    Minuten, die ihr standhalten müsst, 1..240; +40 % je Abschnitt (Standard 8)
  --time-battle M    Minuten je Gefecht, 1..240 (Standard 15)
  --capture-secs S   Einnahmedauer für eine Person (Standard 12)
  --bug-reports ORDNER  hierhin kommen Fehlerberichte der Spieler (F12 im Spiel) als ZIP,
                     höchstens 100, je 30 Tage lang (Standard bugreports, leerer Wert = keine)
  --privacy DATEI    Datenschutzerklärung des Betreibers als Textdatei (UTF-8, höchstens 32 KiB).
                     Der Client zeigt sie vor dem ersten Beitritt und nach jeder Änderung,
                     bevor er den Spielernamen sendet (Standard: keine)
  --stats S          alle S Sekunden Messwerte ausgeben (Standard 10, 0 = aus)
  --sim-loss P       Testhilfe: P % Paketverlust je Richtung
  --sim-jitter MS    Testhilfe: eingehende Pakete bis zu MS verzögern
  --movement-vectors Bewegungs-Testvektoren ausgeben und beenden
";

/// Fragt den Host im Terminal; Enter nimmt den ersten Eintrag.
fn ask(question: &str, options: &[(&'static str, &'static str)]) -> &'static str {
    println!("{question}");
    for (i, o) in options.iter().enumerate() {
        println!("  {}  {}", i + 1, o.1);
    }
    loop {
        print!("Nummer [1]: ");
        let _ = stdout().flush();
        let mut line = String::new();
        if stdin().read_line(&mut line).unwrap_or(0) == 0 || line.trim().is_empty() {
            return options[0].0;
        }
        let answer = line.trim();
        let by_number = answer.parse::<usize>().ok().and_then(|n| options.get(n.wrapping_sub(1)));
        if let Some(o) = by_number.or_else(|| options.iter().find(|o| o.0 == answer)) {
            return o.0;
        }
        println!("Bitte 1 bis {} eingeben.", options.len());
    }
}

/// Stellt die Mapreihenfolge im Terminal zusammen.
fn ask_rotation() -> Vec<Stop> {
    let mut maps: Vec<(&str, &str)> = MAPS.iter().map(|m| (m.id, m.title)).collect();
    let mut stops = vec![];
    loop {
        let id = ask(if stops.is_empty() { "Welche Map?" } else { "Noch eine Map danach?" }, &maps);
        let Some(map) = MAPS.iter().position(|m| m.id == id) else { return stops };
        let sides = MAPS[map].sides;
        let back = ask("Wo starten die Menschen?", &[("front", sides[0]), ("back", sides[1])]) == "back";
        let both = ask("Danach auch die andere Seite spielen?", &[("both", "Ja"), ("once", "Nein")]) == "both";
        if stops.is_empty() {
            maps.insert(0, ("fertig", "Nein, fertig"));
        }
        let night = rotation::has_night(map) && ask("Bei Tag oder Nacht?", &[("day", "Tag"), ("night", "Nacht")]) == "night";
        let weather = ask("Welches Wetter?", &[("clear", "Klar"), ("fog", "Nebel"), ("rain", "Regen"), ("random", "Zufällig, bei jedem Start neu")]);
        let weather = Weather::ALL.into_iter().find(|w| w.id() == weather).unwrap_or(Weather::Clear);
        stops.push(Stop { map, back, both, night, weather });
    }
}

fn lan_ip() -> Option<String> {
    // Es wird nichts gesendet; connect() wählt nur die passende Schnittstelle.
    let s = UdpSocket::bind("0.0.0.0:0").ok()?;
    s.connect("192.168.255.254:9").ok()?;
    let ip = s.local_addr().ok()?.ip();
    (!ip.is_unspecified() && !ip.is_loopback()).then(|| ip.to_string())
}

fn read_privacy(path: &str) -> Result<String, String> {
    let text = std::fs::read_to_string(path).map_err(|e| format!("lässt sich nicht als UTF-8-Text lesen: {e}"))?;
    let text = text.trim_start_matches('\u{feff}').replace('\r', "").trim().to_string();
    match text.len() {
        0 => Err("ist leer".into()),
        n if n > MAX_PRIVACY => Err(format!("ist mit {n} Bytes zu lang, erlaubt sind {MAX_PRIVACY}")),
        _ => Ok(text),
    }
}

fn main() {
    let invocation: Vec<_> = std::env::args_os().skip(1).collect();
    if invocation.first().is_some_and(|argument| argument == "--client-update") {
        if let Err(error) = client_update::run(&invocation[1..]) {
            if let Some(path) = invocation.get(3) {
                if !std::fs::read_to_string(path).is_ok_and(|s| s.starts_with("reverted:")) {
                    let _ = std::fs::write(path, format!("error: {error}"));
                }
            }
            exit(1);
        }
        return;
    }
    let mut cfg = Config { bots_per_player: Some(BOTS_PER_PLAYER), bots: MAX_BOTS, ..Config::default() };
    let mut netsim = NetSim::default();
    let secret = |name: &str| std::env::var(name).unwrap_or_default();
    let (mut password, mut admin_password) = (secret("COASTZERO_PASSWORD"), secret("COASTZERO_ADMIN_PASSWORD"));
    let (mut bind, mut port, mut stats) = ("0.0.0.0".to_string(), 47800u16, 10u64);
    let (mut map, mut vectors) = (None, false);
    let mut hosted_ready = None;
    let mut reports = "bugreports".to_string();
    let mut privacy = String::new();
    let mut args = std::env::args().skip(1);
    while let Some(a) = args.next() {
        if a == "--help" || a == "-h" {
            print!("{HELP}");
            return;
        }
        if a == "--movement-vectors" {
            vectors = true;
            continue;
        }
        let value = args.next().unwrap_or_default();
        fn num<T: std::str::FromStr>(flag: &str, v: &str) -> T {
            v.parse().unwrap_or_else(|_| {
                eprintln!("{flag}: ungültiger Wert '{v}'");
                exit(2)
            })
        }
        match a.as_str() {
            "--map" => {
                map = Some(rotation::parse(&value).unwrap_or_else(|e| {
                    eprintln!("--map: {e}");
                    exit(2)
                }));
            }
            "--hosted-ready" => hosted_ready = Some(value),
            "--port" => port = num(&a, &value),
            "--bind" => bind = value,
            "--bots" if value == "auto" => (cfg.bots_per_player, cfg.bots) = (Some(BOTS_PER_PLAYER), MAX_BOTS),
            "--bots" => (cfg.bots_per_player, cfg.bots) = (None, num::<usize>(&a, &value).min(MAX_BOTS)),
            "--bots-per-player" => (cfg.bots_per_player, cfg.bots) = (Some(num::<usize>(&a, &value).clamp(1, MAX_BOTS)), MAX_BOTS),
            "--max-players" => cfg.max_players = num::<usize>(&a, &value).clamp(1, MAX_HUMANS),
            // Eine leere Shellvariable soll den Server nicht unbemerkt öffnen.
            "--password" | "--admin-password" if value.is_empty() => {
                eprintln!("{a}: Passwort fehlt");
                exit(2);
            }
            "--password" => password = value,
            "--admin-password" => admin_password = value,
            "--difficulty" => cfg.difficulty = num::<u8>(&a, &value).min(MAX_DIFFICULTY),
            "--tickets" => cfg.tickets = num::<u32>(&a, &value).min(10_000),
            "--bot-tickets" => cfg.bot_tickets = num::<u32>(&a, &value).min(1000),
            "--time-attack" | "--time-defend" | "--time-battle" => {
                let mode = ["--time-attack", "--time-defend", "--time-battle"].iter().position(|f| *f == a).unwrap();
                cfg.time_s[mode] = num::<u32>(&a, &value).clamp(1, 240) * 60;
            }
            "--capture-secs" => cfg.capture_secs = num::<f32>(&a, &value).max(0.5),
            "--bug-reports" => reports = value,
            // Lieber nicht starten als ohne die gewünschte Erklärung.
            "--privacy" => {
                privacy = read_privacy(&value).unwrap_or_else(|e| {
                    eprintln!("--privacy: '{value}' {e}");
                    exit(2)
                })
            }
            "--stats" => stats = num(&a, &value),
            "--sim-loss" => netsim.loss = num(&a, &value),
            "--sim-jitter" => netsim.jitter_ms = num(&a, &value),
            _ => {
                eprintln!("Unbekannte Option {a}\n\n{HELP}");
                exit(2);
            }
        }
    }
    if vectors {
        print!("{}", Level::load(map.map_or(0, |stops| stops[0].map), false).movement_vectors());
        return;
    }
    for (what, text) in [("Passwort", &password), ("Adminpasswort", &admin_password)] {
        if text.len() > MAX_PASSWORD {
            eprintln!("{what}: höchstens {MAX_PASSWORD} Bytes");
            exit(2);
        }
    }
    let terminal = hosted_ready.is_none() && stdin().is_terminal() && stdout().is_terminal();
    match map {
        Some(stops) => cfg.rotation = stops,
        None if terminal => cfg.rotation = ask_rotation(),
        None => {}
    }
    let addr = if bind.parse::<std::net::Ipv6Addr>().is_ok() {
        format!("[{bind}]:{port}")
    } else {
        format!("{bind}:{port}")
    };
    let bots = cfg.bots_per_player.map_or(cfg.bots.to_string(), |n| format!("{n} je Spieler"));
    let rounds: Vec<String> = rotation::legs(&cfg.rotation).iter().map(|l| format!("{} ab {}{}{}", l.id(), l.side(), if l.night { " bei Nacht" } else { "" }, l.weather.note())).collect();
    let yes = |text: &str| if text.is_empty() { "nein" } else { "ja" };
    let summary = format!("Maps {} · Bots {bots} · max. Spieler {} · Schwierigkeit {} · Nachschub {} und {} je Bot · Zeit {} min · Passwort {} · Verwaltung im Client {} · Datenschutzerklärung {}", rounds.join(" → "), cfg.max_players, cfg.difficulty, cfg.tickets, cfg.bot_tickets, cfg.time_s.map(|s| (s / 60).to_string()).join("/"), yes(&password), yes(&admin_password), yes(&privacy));
    cfg.weather_seed = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(1, |d| d.as_nanos() as u64);
    let mut server = match Server::bind(&addr, cfg, netsim) {
        Ok(s) => s,
        Err(e) => {
            eprintln!("Kann {addr} nicht öffnen: {e}");
            exit(1);
        }
    };
    server.access = Access { host_only: hosted_ready.is_some(), ..Access::new(&password, &admin_password) };
    server.reports = (!reports.is_empty()).then(|| reports.into());
    server.privacy = privacy;
    if let Some(path) = hosted_ready {
        let stopped = Arc::new(AtomicBool::new(false));
        let pipe_closed = Arc::clone(&stopped);
        std::thread::spawn(move || {
            // Der Client hält die Eingabe-Pipe offen, solange er hostet.
            let _ = stdin().read(&mut [0]);
            pipe_closed.store(true, Ordering::Relaxed);
        });
        if let Err(e) = std::fs::write(path, "ready") {
            eprintln!("Kann Serverstart nicht bestätigen: {e}");
            exit(1);
        }
        server.verbose = false;
        server.run(|| stopped.load(Ordering::Relaxed));
        return;
    }
    println!("Coast Zero Server auf UDP {addr} · {summary}");
    match lan_ip() {
        Some(ip) => println!("Gäste verbinden sich mit: {ip}:{port}"),
        None => println!("LAN-IP nicht ermittelt – siehe Systemeinstellungen → Netzwerk"),
    }
    println!("Host selbst: 127.0.0.1:{port} · Beenden mit Ctrl+C");
    server.stats_every = (stats > 0).then(|| Duration::from_secs(stats));
    server.run(|| false);
}
