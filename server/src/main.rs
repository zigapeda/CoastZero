mod client_update;

use std::io::{stdin, stdout, IsTerminal, Read, Write};
use std::net::UdpSocket;
use std::process::exit;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::Duration;

use coastzero_server::level::{Level, MAPS, MODES};
use coastzero_server::rotation::{self, Stop};
use coastzero_server::server::{NetSim, Server};
use coastzero_server::sim::{Config, DT, MAX_BOTS, MAX_HUMANS};

const HELP: &str = "Coast Zero – LAN-Server

  --map LISTE        Mapreihenfolge, durch Komma getrennt: coast, flusstal, flugplatz,
                     silo (ohne Angabe fragt der Server im Terminal nach, sonst coast).
                     Zusätze je Map, mit Doppelpunkt angehängt:
                       front | back  Startseite der Menschen (Standard front)
                       both | once   danach auch die andere Richtung (Standard) oder nicht
                     Beispiel: --map coast:back,flusstal:once,flugplatz:back:once
  --mode NAME        ordered = Ziele nacheinander (Standard), free = Reihenfolge
                     frei, alle Ziele gleichzeitig offen (fragt ebenfalls nach)
  --port N           UDP-Port (Standard 47800)
  --bind IP          Lausch-Adresse (Standard 0.0.0.0)
  --bots N|auto      Verteidiger-Bots: feste Zahl 0..48 oder auto (Standard):
                     8 für eine Person, +3 je weiterer
  --max-players N    1..16 (Standard 8)
  --difficulty N     0 = Bots ohne Schaden, 1 = normal, 2 = hart (Standard 1)
  --tickets N        gemeinsamer Nachschub; +10 je weiterer Person (Standard 30)
  --time-limit S     Rundenzeit in Sekunden (Standard 1200)
  --capture-secs S   Einnahmedauer für eine Person (Standard 12)
  --stats S          alle S Sekunden Messwerte ausgeben (Standard 10, 0 = aus)
  --sim-loss P       Testhilfe: P % Paketverlust je Richtung
  --sim-jitter MS    Testhilfe: eingehende Pakete bis zu MS verzögern
  --movement-vectors Bewegungs-Testvektoren ausgeben und beenden
";

/// Referenzbahnen, gegen die der Godot-Client seine Vorhersage prüft.
fn movement_vectors(map: &str) {
    let l = Level::named(map).unwrap();
    let mut starts = vec![(30.0, 45.0), (-70.0, 45.0), (0.0, 94.0), (-22.0, -12.0), (10.0, 16.0), (-119.0, -30.0), (50.0, 62.0), (2.0, 34.0)];
    if l.grid.is_some() {
        // Sammelpunkte, Posten und Uferstellen, an denen das tiefe Wasser sperrt.
        starts = l.spawns.iter().chain(&l.guards).step_by(4).map(|s| (s.x, s.z)).collect();
        for k in 1..12 {
            let z = l.zmin + (l.zmax - l.zmin) * k as f32 / 12.0;
            let shore = (0..(l.xmax - l.xmin) as i32).map(|i| l.xmin + i as f32).find(|x| (-1.1..-0.2).contains(&l.height(*x, z)));
            starts.extend(shore.map(|x| (x, z)));
        }
    }
    let mut seed = 7u64;
    for (k, (sx, sz)) in starts.iter().enumerate() {
        let (mut x, mut z): (f32, f32) = (*sx, *sz);
        println!("start {x} {z}");
        let mut buttons = 1u8;
        let mut yaw = k as f32 * 0.7;
        for i in 0..150 {
            if i % 15 == 0 {
                seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
                buttons = ((seed >> 33) & 0x5F) as u8;
                yaw = ((seed >> 41) % 628) as f32 / 100.0;
            }
            (x, z) = l.move_infantry(x, z, yaw, buttons, DT);
            println!("step {yaw} {buttons} {x} {z}");
        }
    }
}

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
        let both = ask("Danach auch die andere Richtung spielen?", &[("both", "Ja"), ("once", "Nein")]) == "both";
        if stops.is_empty() {
            maps.insert(0, ("fertig", "Nein, fertig"));
        }
        stops.push(Stop { map, back, both });
    }
}

fn lan_ip() -> Option<String> {
    // Es wird nichts gesendet; connect() wählt nur die passende Schnittstelle.
    let s = UdpSocket::bind("0.0.0.0:0").ok()?;
    s.connect("192.168.255.254:9").ok()?;
    let ip = s.local_addr().ok()?.ip();
    (!ip.is_unspecified() && !ip.is_loopback()).then(|| ip.to_string())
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
    let mut cfg = Config { auto_bots: true, bots: MAX_BOTS, ..Config::default() };
    let mut netsim = NetSim::default();
    let (mut bind, mut port, mut stats) = ("0.0.0.0".to_string(), 47800u16, 10u64);
    let (mut map, mut mode, mut vectors) = (None, None, false);
    let mut hosted_ready = None;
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
            "--mode" => {
                mode = MODES.iter().find(|m| m.0 == value).map(|m| m.0);
                if mode.is_none() {
                    eprintln!("--mode: unbekannter Modus '{value}', möglich: ordered, free");
                    exit(2);
                }
            }
            "--hosted-ready" => hosted_ready = Some(value),
            "--port" => port = num(&a, &value),
            "--bind" => bind = value,
            "--bots" if value == "auto" => (cfg.auto_bots, cfg.bots) = (true, MAX_BOTS),
            "--bots" => (cfg.auto_bots, cfg.bots) = (false, num::<usize>(&a, &value).min(MAX_BOTS)),
            "--max-players" => cfg.max_players = num::<usize>(&a, &value).clamp(1, MAX_HUMANS),
            "--difficulty" => cfg.difficulty = num::<u8>(&a, &value).min(2),
            "--tickets" => cfg.tickets = num(&a, &value),
            "--time-limit" => cfg.time_limit_s = num(&a, &value),
            "--capture-secs" => cfg.capture_secs = num::<f32>(&a, &value).max(0.5),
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
        movement_vectors(map.map_or(MAPS[0].id, |stops| MAPS[stops[0].map].id));
        return;
    }
    let terminal = hosted_ready.is_none() && stdin().is_terminal() && stdout().is_terminal();
    match map {
        Some(stops) => cfg.rotation = stops,
        None if terminal => cfg.rotation = ask_rotation(),
        None => {}
    }
    // Der Modus gilt für die ganze Reihenfolge, also muss ihn jede Map erlauben.
    let levels: Vec<(&str, Level)> = cfg.rotation.iter().map(|s| (MAPS[s.map].id, Level::load(s.map, s.back))).collect();
    if let Some((id, level)) = mode.and_then(|m| levels.iter().find(|(_, l)| !l.modes.contains(&m))) {
        eprintln!("--mode: Map '{id}' unterstützt '{}' nicht. Möglich: {}", mode.unwrap_or_default(), level.modes.join(", "));
        exit(2);
    }
    let modes: Vec<_> = MODES.into_iter().filter(|(m, _)| levels.iter().all(|(_, l)| l.modes.contains(m))).collect();
    cfg.free_order = match (mode, modes.as_slice()) {
        (Some(m), _) => m == "free",
        (None, []) => {
            eprintln!("--map: Diese Maps haben keinen gemeinsamen Modus.");
            exit(2)
        }
        (None, [only]) => only.0 == "free",
        (None, _) => terminal && ask("Welcher Modus?", &modes) == "free",
    };
    let addr = if bind.parse::<std::net::Ipv6Addr>().is_ok() {
        format!("[{bind}]:{port}")
    } else {
        format!("{bind}:{port}")
    };
    let bots = if cfg.auto_bots { "auto".to_string() } else { cfg.bots.to_string() };
    let rounds: Vec<String> = rotation::legs(&cfg.rotation).iter().map(|l| format!("{} ab {}", l.id(), l.side())).collect();
    let summary = format!("Maps {} · Modus {} · Bots {bots} · max. Spieler {} · Schwierigkeit {} · Tickets {}", rounds.join(" → "), if cfg.free_order { "frei" } else { "Reihenfolge" }, cfg.max_players, cfg.difficulty, cfg.tickets);
    let mut server = match Server::bind(&addr, cfg, netsim) {
        Ok(s) => s,
        Err(e) => {
            eprintln!("Kann {addr} nicht öffnen: {e}");
            exit(1);
        }
    };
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
