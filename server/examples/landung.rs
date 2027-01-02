//! Kommen die Angreifer an Land, und haben sie bei gleicher Teamstärke eine Chance? Rechnet ganze Runden Bots gegen Bots
//! ohne Netz und schreibt je Runde eine Zeile, danach je Map und Stärke die Siegquote.
//! Aufruf: cargo run --example landung -- [MAP[:back] …] [n=16,8] [seeds=6] [stufe=3]
//!
//! Der eine nötige Mensch steht bei den Verteidigern auf der Einstiegskarte und greift nicht ein.

use std::collections::HashMap;

use coastzero_server::level::MAPS;
use coastzero_server::rotation::{Stop, Weather};
use coastzero_server::sim::round::Phase;
use coastzero_server::sim::vehicles::{KIND_BOAT, KIND_CRUISER};
use coastzero_server::sim::{enemy_of, Class, Config, World, EV_DEATH, EV_SHOT, NORMAL, TICK_RATE};

struct Outcome {
    won: bool,
    sections: usize,
    line: String,
}

fn play(map: usize, back: bool, size: usize, seed: u64, difficulty: u8) -> Outcome {
    let attacker = back as u8;
    let mut w = World::new(Config {
        // Der Mensch zählt bei den Verteidigern mit, kämpft aber nicht: ein Platz mehr für sie.
        players: size * 2 + 1,
        team_one: if back { size + 1 } else { size },
        seed: 1944 + seed * 77,
        difficulty,
        rotation: vec![Stop { map, back, both: false, night: false, weather: Weather::Clear }],
        ..Config::default()
    });
    w.enlist("Zuschauer", Class::Rifle, enemy_of(attacker)).unwrap();
    let mut took: Vec<(usize, u32)> = vec![];
    let (mut afloat, mut beach, mut inland, mut defenders, mut boats, mut landed, mut naval) = (0, 0, 0, 0, 0, 0, 0);
    let mut killers: HashMap<String, usize> = HashMap::new();
    let (mut ships_lost, mut owner) = (0, w.round.owner);
    let mut last_event = 0u16;
    while w.round.playing() && w.tick < 30 * 60 * 20 {
        let before: Vec<(u8, bool, bool, Option<usize>)> = w.soldiers.iter().enumerate()
            .map(|(i, s)| (s.id, s.vehicle.is_some_and(|v| w.vehicles[v.0].kind == KIND_BOAT) || w.at_sea(i), s.alive, s.vehicle.map(|v| v.0))).collect();
        let sailing: Vec<(bool, bool)> = w.vehicles.iter().map(|v| (v.alive, v.ferry.landed)).collect();
        let section = w.round.section;
        w.step();
        for (k, (alive, was)) in sailing.iter().enumerate() {
            let v = &w.vehicles[k];
            boats += (v.kind == KIND_BOAT && *alive && !v.alive) as u32;
            ships_lost += (v.kind == KIND_CRUISER && *alive && !v.alive) as u32;
            landed += (!was && v.ferry.landed) as u32;
        }
        let secs = w.tick / TICK_RATE;
        for k in 0..w.round.stages {
            if w.round.owner[k] == attacker && owner[k] != attacker {
                took.push((k, secs));
            }
        }
        owner = w.round.owner;
        for e in w.events.iter().filter(|e| e.tick == w.tick && e.id > last_event || e.tick == w.tick && last_event > 60000) {
            if e.kind == EV_SHOT && e.b == 3 {
                naval += 1;
            }
            if e.kind != EV_DEATH {
                continue;
            }
            let Some(i) = w.index_of(e.a) else { continue };
            if w.soldiers[i].team != attacker {
                defenders += 1;
                continue;
            }
            let was = before.iter().find(|b| b.0 == e.a);
            let sea = was.is_some_and(|b| b.1);
            if sea { afloat += 1 } else if section == 0 { beach += 1 } else { inland += 1 }
            if sea {
                let by = w.index_of(e.b).map_or("?".to_string(), |a| {
                    let far = (w.soldiers[a].pos.sub(e.from).len() / 50.0) as u32 * 50;
                    let with = before.iter().find(|b| b.0 == e.b).and_then(|b| b.3).map_or(format!("{:?}", w.soldiers[a].class), |k| format!("F{}", w.vehicles[k].kind));
                    format!("{with}@{far}")
                });
                *killers.entry(by).or_default() += 1;
            }
        }
        last_event = w.events.back().map_or(last_event, |e| e.id);
    }
    let won = w.round.phase == if back { Phase::Lost } else { Phase::Won };
    let mut killers: Vec<_> = killers.into_iter().collect();
    killers.sort_by_key(|k| std::cmp::Reverse(k.1));
    killers.truncate(6);
    Outcome { won, sections: w.round.section, line: format!(
        "{} {:>4}s Abschnitte {} Rest {:>3} | gefallen: See {afloat:>3} Strand {beach:>3} Land {inland:>3} Verteidiger {defenders:>3} | Boote gelandet {landed:>3} versenkt {boats:>2} Kreuzer verloren {ships_lost} Salven {naval} | {took:?} {:?} | See durch {killers:?}",
        if won { "SIEG" } else { "halt" }, w.tick / TICK_RATE, w.round.section, w.round.tickets_left(attacker), w.assault.tries) }
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let value = |key: &str| args.iter().find_map(|a| a.strip_prefix(key)).map(|v| v.to_string());
    let sizes: Vec<usize> = value("n=").unwrap_or("16,8".into()).split(',').map(|n| n.parse().unwrap()).collect();
    let seeds: u64 = value("seeds=").map_or(6, |v| v.parse().unwrap());
    let difficulty: u8 = value("stufe=").map_or(NORMAL, |v| v.parse().unwrap());
    let mut maps: Vec<String> = args.iter().filter(|a| !a.contains('=')).cloned().collect();
    if maps.is_empty() {
        maps = ["coast", "insel", "insel_konzept"].map(String::from).to_vec();
    }
    for name in maps {
        let (id, back) = name.split_once(':').map_or((name.as_str(), false), |(id, _)| (id, true));
        let map = MAPS.iter().position(|m| m.id == id).expect("unbekannte Map");
        for size in &sizes {
            let rounds: Vec<Outcome> = std::thread::scope(|s| {
                let runs: Vec<_> = (0..seeds).map(|seed| s.spawn(move || play(map, back, *size, seed, difficulty))).collect();
                runs.into_iter().map(|r| r.join().unwrap()).collect()
            });
            for r in &rounds {
                println!("{name} {size}:{size} {}", r.line);
            }
            println!("== {name} {size}:{size}: {} von {seeds} gewonnen, {:.1} Abschnitte im Mittel\n", rounds.iter().filter(|r| r.won).count(), rounds.iter().map(|r| r.sections).sum::<usize>() as f32 / seeds as f32);
        }
    }
}
