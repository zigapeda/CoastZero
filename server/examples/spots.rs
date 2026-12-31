//! Prüft Schränke und Einstiegspunkte einer Map und schlägt Plätze für Schränke vor.
//! Aufruf: cargo run --release --example spots -- lockers|find|spawns|ways DATEI.txt [ZIEL]
//!         cargo run --release --example spots -- shelter MAP     (eingebaute Map, nach jeder Änderung neu bauen)
//!
//! `lockers` nennt je Schrank die Mängel, `find` freie Plätze mit einer Wand im Rücken, `spawns` misst Kapazität
//! und Einsehbarkeit der Einstiegspunkte, `ways` die Laufwege beider Seiten zu jedem Ziel, `shelter` den Schutz beider Basen, wenn 64 Leute auf einmal einsteigen. Die Datei wird beim Aufruf gelesen, nicht die eingebaute Map.

use coastzero_server::audit::{shelter, at, backing, exposure, locker_faults, ways, Back};
use coastzero_server::level::{MAPS, Level, Locker, Mode, Spot, LOCKER_REACH};
use coastzero_server::math::{v3, V3};
use coastzero_server::nav::Nav;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let (Some(what), Some(file)) = (args.first(), args.get(1)) else {
        eprintln!("Aufruf: spots lockers|find|spawns|ways DATEI.txt [ZIEL]");
        std::process::exit(2);
    };
    if what == "shelter" {
        return shelters(file);
    }
    let text = std::fs::read_to_string(file).expect("Datei fehlt");
    let bare: String = text.lines().filter(|t| !t.starts_with("locker ")).map(|t| format!("{t}\n")).collect();
    let parse = |t: &str, back: bool| Level::parse(t, back).unwrap_or_else(|e| {
        eprintln!("{file}: {e}");
        std::process::exit(1);
    });
    let l = parse(&bare, false);
    let nav = Nav::build(&l);
    match what.as_str() {
        "lockers" => std::process::exit(lockers(&l, &nav, &parse(&text, false)) as i32),
        "find" => find(&l, &nav, args.get(2).and_then(|k| k.parse().ok())),
        "ways" => {
            let [a, b] = ways(&l, &nav);
            for (k, o) in l.objectives.iter().enumerate() {
                println!("{:<18} Team 1 {:>4.0} m  Team 2 {:>4.0} m  Unterschied {:>4.0} m", o.name, a[k], b[k], a[k] - b[k]);
            }
            for (n, mut v) in [a, b].into_iter().enumerate() {
                v.sort_by(f32::total_cmp);
                println!("Team {} der Reihe nach: {v:.0?}", n + 1);
            }
        }
        _ => {
            spawns(&l, &nav, "vorwärts");
            let back = parse(&bare, true);
            spawns(&back, &nav, "rückwärts");
        }
    }
}

/// Alle Stellen, an denen jemand stehen kann, höchstens so viele.
fn stands(nav: &Nav, l: &Level, most: usize) -> Vec<V3> {
    let all: Vec<V3> = (0..nav.nodes()).filter(|n| (0..l.objectives.len()).any(|f| nav.reachable(f, nav.place(*n)))).map(|n| nav.place(n)).collect();
    let step = all.len().div_ceil(most).max(1);
    all.into_iter().step_by(step).collect()
}

fn describe(l: &Level, k: &Locker, stands: &[V3]) -> String {
    let (x, z) = k.front();
    let o = &l.objectives[k.goal];
    let roof = l.raycast(v3(x, k.pos.y + 0.5, z), v3(0.0, 1.0, 0.0), 40.0) < 40.0;
    format!("{:.0} m zur Fahne{}, {}, Rücken {}, von {:.0} % der Plätze in 8 bis 60 m einsehbar", (x - o.x).hypot(z - o.z), if (x - o.x).hypot(z - o.z) > o.radius { " (neben dem Kreis)" } else { "" }, if roof { "überdacht" } else { "offen" },
        match backing(l, k) { Back::Open => "frei", Back::Low => "an niedriger Deckung", Back::Frail => "an zerstörbarer Wand", Back::Firm => "an fester Wand" },
        100.0 * exposure(l, &[v3(x, k.pos.y, z)], stands, 8.0, 60.0).0)
}

fn lockers(l: &Level, nav: &Nav, full: &Level) -> bool {
    let stands = stands(nav, l, 12000);
    let mut bad = false;
    let homes = full.lockers.iter().any(|k| k.hq.is_some());
    for k in full.lockers.iter().filter(|k| k.hq.is_some()) {
        let faults = locker_faults(l, nav, k);
        bad |= !faults.is_empty();
        println!("{} Hauptquartier {} {} ({:.2}, {:.2}, {:.2}). {}", if faults.is_empty() { "ok   " } else { "FALSCH" }, k.hq.unwrap(), if k.medical { "Sanitätsschrank" } else { "Munitionsschrank" }, k.pos.x, k.pos.y, k.pos.z, faults.join(", "));
    }
    for (g, o) in l.objectives.iter().enumerate() {
        for medical in [false, true] {
            let name = if medical { "Sanitätsschrank" } else { "Munitionsschrank" };
            let mine: Vec<&Locker> = full.lockers.iter().filter(|k| k.hq.is_none() && k.goal == g && k.medical == medical).collect();
            if mine.is_empty() && !homes {
                println!("FEHLT {} {name}", o.name);
                bad = true;
            }
            for k in mine {
                let faults = locker_faults(l, nav, k);
                bad |= !faults.is_empty();
                println!("{} {} {name} ({:.2}, {:.2}, {:.2}): {}. {}", if faults.is_empty() { "ok   " } else { "FALSCH" }, o.name, k.pos.x, k.pos.y, k.pos.z, describe(l, k, &stands), faults.join(", "));
            }
        }
    }
    for (n, a) in full.lockers.iter().enumerate() {
        for b in &full.lockers[..n] {
            // Wer vor dem einen steht, soll nicht versehentlich den anderen benutzen.
            if a.pos.sub(b.pos).len() < LOCKER_REACH / 2.0 + 0.2 {
                println!("FALSCH zwei Schränke zu dicht beieinander bei ({:.1}, {:.1})", a.pos.x, a.pos.z);
                bad = true;
            }
        }
    }
    bad
}

fn find(l: &Level, nav: &Nav, only: Option<usize>) {
    let stands = stands(nav, l, 4000);
    for (g, o) in l.objectives.iter().enumerate().filter(|(g, _)| only.is_none_or(|k| k == *g)) {
        println!("Ziel {g} {} bei ({}, {}), Radius {}", o.name, o.x, o.z, o.radius);
        let mut found: Vec<(f32, String)> = vec![];
        let reach = ((o.radius + 5.0) / 0.25) as i32;
        let mut taken: Vec<(f32, f32, i32)> = vec![];
        let mut refused: std::collections::BTreeMap<&str, usize> = Default::default();
        for j in -reach..=reach {
            for i in -reach..=reach {
                // Raster auf Viertelmeter gerundet, damit die Zahlen in der Map kurz bleiben
                let (x, z) = ((o.x * 4.0).round() / 4.0 + i as f32 * 0.25, (o.z * 4.0).round() / 4.0 + j as f32 * 0.25);
                for turn in [0, 90, 180, 270] {
                    // Dicht an der Wand steht niemand, darum zählt der Boden vor den Türen.
                    let (s, t) = (turn as f32).to_radians().sin_cos();
                    let floors = if l.solids.boxes.is_empty() { vec![l.height(x, z)] } else { l.floors_at(x - s * 1.1, z - t * 1.1) };
                    for y in floors {
                        let k = Locker { medical: false, goal: g, hq: None, pos: v3(x, y, z), yaw: (turn as f32).to_radians() };
                        let back = backing(l, &k);
                        let apart = if back == Back::Open { 5.0 } else { 1.5 };
                        if taken.iter().any(|t| t.2 == turn && (t.0 - x).hypot(t.1 - z) < apart) {
                            continue;
                        }
                        let faults = locker_faults(l, nav, &k);
                        if !faults.is_empty() {
                            faults.iter().for_each(|f| *refused.entry(f).or_default() += 1);
                            continue;
                        }
                        taken.push((x, z, turn));
                        let seen = exposure(l, &[v3(k.front().0, y, k.front().1)], &stands, 8.0, 60.0).0;
                        found.push((seen + match back { Back::Firm => 0.0, Back::Frail => 0.1, Back::Low => 0.2, Back::Open => 1.0 }, format!("locker ammo {g} {x} {z} {turn}{}   # {}", if l.solids.boxes.is_empty() { String::new() } else { format!(" {y:.2}") }, describe(l, &k, &stands))));
                    }
                }
            }
        }
        found.sort_by(|a, b| a.0.total_cmp(&b.0));
        println!("  {} Plätze, die geschütztesten zuerst; verworfen: {refused:?}", found.len());
        for (_, line) in found.iter().take(40) {
            println!("  {line}");
        }
    }
}

fn spawns(l: &Level, nav: &Nav, way: &str) {
    println!("== {way}, Modus {}", l.mode.title());
    let stands = stands(nav, l, 6000);
    let bases = [("Team 1", l.base(0)), ("Team 2", l.base(1))];
    let mut groups: Vec<(String, Vec<Spot>)> = vec![];
    for (team, spots) in bases {
        for second in [false, true] {
            let some: Vec<Spot> = spots.iter().copied().filter(|s| s.second_base == second).collect();
            if !some.is_empty() {
                groups.push((format!("Basis {team}{}", if second { " (zweiter Einstieg)" } else { "" }), some));
            }
        }
    }
    for (k, o) in l.objectives.iter().enumerate() {
        let posts: Vec<Spot> = l.guards.iter().copied().filter(|g| g.stage == k).collect();
        let inner: Vec<Spot> = posts.iter().copied().filter(|g| (g.x - o.x).hypot(g.z - o.z) <= o.radius).collect();
        groups.push((format!("Ziel {}", o.name), if inner.is_empty() { posts } else { inner }));
    }
    if l.mode != Mode::Battle {
        for (team, list) in [("Team 2", &l.bot_spawns), ("Team 1", &l.ally_spawns)] {
            for (k, o) in l.objectives.iter().enumerate() {
                let some: Vec<Spot> = list.iter().copied().filter(|s| s.stage == k).collect();
                if !some.is_empty() {
                    groups.push((format!("Bot-Nachschub {team} bei {}", o.name), some));
                }
            }
        }
    }
    for (name, spots) in groups {
        let places: Vec<V3> = spots.iter().map(at).collect();
        let mut gap = f32::INFINITY;
        for (n, a) in places.iter().enumerate() {
            for b in &places[..n] {
                gap = gap.min(a.sub(*b).len());
            }
        }
        let stuck = places.iter().filter(|p| l.overlaps_at(p.x, p.z, p.y, 0.4) || l.cramped(**p)).count();
        // An Deck eines Schiffs gibt es keine Wege; von dort geht es mit Booten weiter.
        let afloat = places.iter().filter(|p| l.decks.iter().any(|d| d.hull && d.contains(p.x, p.z, 0.0))).count();
        let cut = places.iter().filter(|p| nav.node(**p).is_none_or(|n| !(0..l.objectives.len()).any(|f| nav.reachable(f, nav.place(n))))).count();
        let (close, first) = exposure(l, &places, &stands, 10.0, 40.0);
        let (far, _) = exposure(l, &places, &stands, 40.0, 100.0);
        // Von welchem Ziel aus sieht man auf diese Plätze?
        let watchers: Vec<String> = l.objectives.iter().enumerate().filter(|(_, o)| !name.ends_with(&o.name)).filter_map(|(k, o)| {
            let hits = l.guards.iter().filter(|g| g.stage == k).filter(|g| places.iter().any(|p| l.line_of_sight(at(g).add(v3(0.0, 1.6, 0.0)), p.add(v3(0.0, 1.2, 0.0))))).count();
            let near = places.iter().map(|p| (p.x - o.x).hypot(p.z - o.z)).fold(f32::INFINITY, f32::min);
            (hits > 0).then(|| format!("{} ({near:.0} m)", o.name))
        }).collect();
        // Die ersten 40 m auf dem üblichen Weg zum nächsten anderen Ziel: Wie viele Stellen in 15 bis 100 m sehen den Laufenden?
        let start = places[0];
        let next = (0..l.objectives.len()).filter(|k| !name.ends_with(&l.objectives[*k].name))
            .filter_map(|k| l.guards.iter().position(|g| g.stage == k).and_then(|f| nav.distance(f, start).map(|d| (d, f)))).min_by(|a, b| a.0.total_cmp(&b.0));
        let leaving = next.and_then(|(_, f)| nav.node(start).map(|n| {
            let mut path = vec![start];
            for q in nav.usual_way(f, n).into_iter().map(|n| nav.place(n)) {
                if q.sub(start).len_xz() > 40.0 {
                    break;
                }
                if q.sub(path[path.len() - 1]).len_xz() >= 6.0 {
                    path.push(q);
                }
            }
            path.iter().map(|p| exposure(l, &[*p], &stands, 15.0, 100.0).0).sum::<f32>() / path.len() as f32
        }));
        println!("{name}: {} Plätze, kleinster Abstand {gap:.1} m, {stuck} in Geometrie, {cut} ohne Fußweg{}; einsehbar von {:.0} % der Stellen in 10 bis 40 m (nächste {first:.0} m) und {:.0} % in 40 bis 100 m; Sicht von Zielen: {}; Weg hinaus: {}",
            places.len(), if afloat > 0 { format!(" ({afloat} an Deck)") } else { String::new() }, 100.0 * close, 100.0 * far,
            if watchers.is_empty() { "keinem".into() } else { watchers.join(", ") }, leaving.map_or("kein Fußweg".into(), |v| format!("im Mittel von {:.0} % der Stellen in 15 bis 100 m einsehbar", 100.0 * v)));
    }
}

fn shelters(id: &str) {
    let map = MAPS.iter().position(|m| m.id == id).expect("Map unbekannt");
    let mut bad = false;
    for team in [0, 1] {
        let s = shelter(map, false, team);
        let (n, faults) = (s.places.len() as f32, s.faults());
        let edge = |of: fn(&V3) -> f32| s.places.iter().map(|p| of(&p.0)).fold((f32::MAX, f32::MIN), |a, v| (a.0.min(v), a.1.max(v)));
        let (x, z) = (edge(|p| p.x), edge(|p| p.z));
        println!("{} {id} Team {}{}: {n} Plätze in x {:.0} bis {:.0}, z {:.0} bis {:.0}; im Mittel {:.1} %, höchstens {:.1} % einsehbar. {}", if faults.is_empty() { "ok   " } else { "FALSCH" }, team + 1, if s.afloat { " (an Deck)" } else { "" },
            x.0, x.1, z.0, z.1, 100.0 * s.places.iter().map(|p| p.1).sum::<f32>() / n, 100.0 * s.worst(), faults.join("; "));
        bad |= !faults.is_empty();
    }
    std::process::exit(bad as i32);
}
