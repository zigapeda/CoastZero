//! Synthetische Last: N Protokoll-Clients, die herumlaufen, schießen und Fahrzeuge benutzen,
//! abwechselnd in Team 1 und Team 2.
//! Aufruf: coastzero-loadclient [IP:PORT] [ANZAHL] [SEKUNDEN]

use std::net::ToSocketAddrs;
use std::time::{Duration, Instant};

use coastzero_server::client::Client;
use coastzero_server::level::{BTN_FIRE, BTN_FWD, BTN_SPRINT};
use coastzero_server::math::Rng;
use coastzero_server::sim::Class;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let target = args.first().map(String::as_str).unwrap_or("127.0.0.1:47800");
    let count: usize = args.get(1).and_then(|v| v.parse().ok()).unwrap_or(8);
    let secs: u64 = args.get(2).and_then(|v| v.parse().ok()).unwrap_or(30);
    let addr = target.to_socket_addrs().expect("Adresse").next().expect("Adresse");

    let mut clients: Vec<Client> = (0..count)
        .map(|i| {
            let mut c = Client::connect_to(addr, &format!("Last {}", i + 1), Class::from_u8(i as u8 % 4), None).expect("Verbindung");
            (c.cmd.team, c.cmd.spawn) = ((i % 2) as u8 + 1, 1);
            c
        })
        .collect();
    let mut rng = Rng::new(3);
    let step = Duration::from_secs_f32(1.0 / 30.0);
    let started = Instant::now();
    let mut next = started;
    let mut t = 0u64;
    while started.elapsed() < Duration::from_secs(secs) {
        for (i, c) in clients.iter_mut().enumerate() {
            if t % 30 == i as u64 % 30 {
                // Grob landeinwärts, damit Bots und Schüsse ins Spiel kommen.
                c.cmd.yaw = rng.range(-0.8, 0.8);
                c.cmd.pitch = rng.range(-0.1, 0.15);
                c.cmd.buttons = BTN_FWD | BTN_FIRE | if rng.unit() < 0.5 { BTN_SPRINT } else { 0 };
                c.cmd.shot = c.cmd.shot.wrapping_add(1);
                c.cmd.slot = (t / 90 % 4) as u8;
                c.cmd.ability = c.cmd.ability.wrapping_add(1);
                if rng.unit() < 0.05 {
                    c.cmd.use_ = c.cmd.use_.wrapping_add(1);
                }
                c.cmd.confirm = c.cmd.confirm.wrapping_add(1);
                c.cmd.spawn = 1;
                c.cmd.restart = c.cmd.restart.wrapping_add(1);
            }
            c.send();
            c.poll();
        }
        t += 1;
        next += step;
        std::thread::sleep(next.saturating_duration_since(Instant::now()));
    }
    let expected = (secs * 30) as f64;
    let received: u64 = clients.iter().map(|c| c.snapshots as u64).sum();
    println!(
        "LOAD clients={count} seconds={secs} snapshots_received_pct={:.1} largest_packet={}",
        received as f64 / (expected * count as f64) * 100.0,
        clients.iter().map(|c| c.largest).max().unwrap_or(0)
    );
    for c in &clients {
        c.bye();
    }
}
