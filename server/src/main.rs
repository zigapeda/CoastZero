use std::net::UdpSocket;
use std::process::exit;
use std::time::Duration;

use coastzero_server::level::Level;
use coastzero_server::server::{NetSim, Server};
use coastzero_server::sim::{Config, DT, MAX_BOTS, MAX_HUMANS};

const HELP: &str = "Coast Zero – LAN-Server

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
fn movement_vectors() {
    let l = Level::builtin();
    let starts = [(30.0, 45.0), (-70.0, 45.0), (0.0, 94.0), (-22.0, -12.0), (10.0, 16.0), (-119.0, -30.0), (50.0, 62.0), (2.0, 34.0)];
    let mut seed = 7u64;
    for (k, (sx, sz)) in starts.iter().enumerate() {
        let (mut x, mut z) = (*sx as f32, *sz as f32);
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

fn lan_ip() -> Option<String> {
    // Es wird nichts gesendet; connect() wählt nur die passende Schnittstelle.
    let s = UdpSocket::bind("0.0.0.0:0").ok()?;
    s.connect("192.168.255.254:9").ok()?;
    let ip = s.local_addr().ok()?.ip();
    (!ip.is_unspecified() && !ip.is_loopback()).then(|| ip.to_string())
}

fn main() {
    let mut cfg = Config { auto_bots: true, bots: MAX_BOTS, ..Config::default() };
    let mut netsim = NetSim::default();
    let (mut bind, mut port, mut stats) = ("0.0.0.0".to_string(), 47800u16, 10u64);
    let mut args = std::env::args().skip(1);
    while let Some(a) = args.next() {
        if a == "--help" || a == "-h" {
            print!("{HELP}");
            return;
        }
        if a == "--movement-vectors" {
            movement_vectors();
            return;
        }
        let value = args.next().unwrap_or_default();
        fn num<T: std::str::FromStr>(flag: &str, v: &str) -> T {
            v.parse().unwrap_or_else(|_| {
                eprintln!("{flag}: ungültiger Wert '{v}'");
                exit(2)
            })
        }
        match a.as_str() {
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
    let addr = format!("{bind}:{port}");
    let bots = if cfg.auto_bots { "auto".to_string() } else { cfg.bots.to_string() };
    let summary = format!("Bots {bots} · max. Spieler {} · Schwierigkeit {} · Tickets {}", cfg.max_players, cfg.difficulty, cfg.tickets);
    let mut server = match Server::bind(&addr, cfg, netsim) {
        Ok(s) => s,
        Err(e) => {
            eprintln!("Kann {addr} nicht öffnen: {e}");
            exit(1);
        }
    };
    println!("Coast Zero Server auf UDP {addr} · {summary}");
    match lan_ip() {
        Some(ip) => println!("Gäste verbinden sich mit: {ip}:{port}"),
        None => println!("LAN-IP nicht ermittelt – siehe Systemeinstellungen → Netzwerk"),
    }
    println!("Host selbst: 127.0.0.1:{port} · Beenden mit Ctrl+C");
    server.stats_every = (stats > 0).then(|| Duration::from_secs(stats));
    server.run(|| false);
}
