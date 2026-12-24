//! Aufträge der Bots: Reihenfolge, Unterbrechung und Trupps.

use super::super::bots::{Bot, Mode};
use super::super::goals::Goal;
use super::*;

fn brain(w: &World, i: usize) -> &Bot {
    w.soldiers[i].bot.as_ref().unwrap()
}

fn squad(w: &World, goal: Goal) -> Vec<usize> {
    (0..w.soldiers.len()).filter(|i| w.soldiers[*i].alive && w.soldiers[*i].bot.as_ref().is_some_and(|b| b.goal == goal)).collect()
}

/// Bis hier hat Blau Ziel 0 erobert, und die Schonfrist läuft.
fn first_objective_lost(w: &mut World) {
    w.round.done[0] = true;
    w.round.stage = 1;
    w.round.progress[0] = 1.0;
    w.round.counter_target = Some(0);
    w.round.counter_delay = 8.0;
    w.reassign_bots();
}

#[test]
fn bots_keep_moving_between_posts_but_dummies_stand_still() {
    for (difficulty, moving) in [(DUMMY, false), (PRACTICE, true), (NORMAL, true)] {
        let mut w = world(Config { bots: 12, difficulty, rotation: on("coast", false), ..Config::default() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let mut seen: Vec<std::collections::HashSet<usize>> = vec![Default::default(); w.soldiers.len()];
        for _ in 0..30 * 90 {
            p.run(&mut w, 1);
            for i in 0..w.soldiers.len() {
                if w.soldiers[i].bot.as_ref().is_some_and(|b| b.mode == Mode::Guard) && w.soldiers[i].vehicle.is_none() {
                    seen[i].insert(brain(&w, i).spot.0);
                }
            }
        }
        let roaming = seen.iter().filter(|s| s.len() >= 3).count();
        assert!(if moving { roaming >= 5 } else { roaming == 0 }, "Stufe {difficulty}: {:?}", seen.iter().map(|s| s.len()).collect::<Vec<_>>());
    }
}

#[test]
fn an_attack_calls_a_bot_back_from_its_way_to_the_helicopter() {
    let mut w = world(Config { bots: 8, difficulty: NORMAL, rotation: on("coast", false), ..Config::default() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let heli = w.vehicles.iter().position(|v| v.home.defender && v.kind == vehicles::KIND_HELI).unwrap();
    let walker = (0..30 * 30).find_map(|_| {
        p.run(&mut w, 1);
        squad(&w, Goal::Vehicle(heli)).first().copied()
    }).expect("niemand holt den Hubschrauber");
    assert!(w.soldiers[walker].vehicle.is_none(), "erst muss er hinlaufen");
    // Nur er ist nah genug, um zu helfen.
    for i in 0..w.soldiers.len() {
        if w.soldiers[i].bot.is_some() && i != walker {
            w.kill(i, 0);
        }
    }
    let stage = brain(&w, walker).stage;
    w.round.stage = stage;
    w.round.progress[stage] = 0.3;
    p.run(&mut w, 20);
    assert_eq!(brain(&w, walker).goal, Goal::Defend(stage));
    // Abgewehrt: Der nächste Auftrag folgt.
    w.round.progress[stage] = 0.0;
    p.run(&mut w, 20);
    assert!(!brain(&w, walker).goal.urgent(), "{:?}", brain(&w, walker).goal);
}

#[test]
fn defenders_enter_the_attacked_circle_but_not_all_at_once() {
    let mut w = world(Config { bots: 18, difficulty: NORMAL, rotation: on("flusstal", false), ..Config::default() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    w.round.progress[0] = 0.4;
    p.run(&mut w, 20);
    assert_eq!(squad(&w, Goal::Defend(0)).len(), 2, "ohne Angreifer genügen zwei");
    stand_on_objective(&mut w, &mut p, 0);
    w.round.progress[0] = 0.4;
    p.run(&mut w, 20);
    let sent = squad(&w, Goal::Defend(0));
    assert_eq!(sent.len(), 4);
    let o = &w.level.objectives[0];
    for i in sent {
        let (x, z) = brain(&w, i).spot.1;
        assert!((x - o.x).hypot(z - o.z) < o.radius + 1.0);
    }
}

#[test]
fn three_bots_gather_before_they_storm_a_lost_objective() {
    let mut w = world(Config { bots: 8, difficulty: NORMAL, ..Config::default() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    first_objective_lost(&mut w);
    let o = w.level.objectives[0].clone();
    let mut team: Vec<usize> = vec![];
    let mut arrived = [None; 64];
    let mut waited = false;
    for t in 0..30 * 90 {
        p.run(&mut w, 1);
        let now = squad(&w, Goal::Capture(0));
        if team.is_empty() {
            team = now.clone();
        }
        waited |= now.iter().any(|i| w.holds_back(*i));
        for i in now {
            let at = w.soldiers[i].pos;
            if (at.x - o.x).hypot(at.z - o.z) < o.radius {
                arrived[i].get_or_insert(t);
            }
        }
        if !w.round.done[0] {
            break;
        }
    }
    assert!(!w.round.done[0], "nicht zurückerobert");
    assert_eq!(team.len(), 3);
    assert!(waited, "niemand hat gewartet");
    let times: Vec<i32> = team.iter().map(|i| arrived[*i].expect("nicht angekommen")).collect();
    let spread = times.iter().max().unwrap() - times.iter().min().unwrap();
    assert!(spread < 30 * 8, "kommen einzeln an: {times:?}");
    p.run(&mut w, 30);
    assert!(squad(&w, Goal::Capture(0)).is_empty(), "nach der Einnahme folgt der nächste Auftrag");
}

/// Alle Maps, beide Richtungen, mit Rückeroberung: niemand hängt fest, schwimmt oder schwebt.
#[test]
fn orders_never_strand_a_bot_on_any_map() {
    let runs: Vec<(usize, bool)> = (0..MAPS.len()).flat_map(|m| [(m, false), (m, true)]).collect();
    std::thread::scope(|s| {
        for (map, back) in runs {
            s.spawn(move || {
                let id = MAPS[map].id;
                let mut w = world(Config { bots: 18, difficulty: NORMAL, rotation: on(id, back), ..Config::default() });
                let mut p = Pilot::join(&mut w, "A", Class::Rifle);
                if w.level.counterattacks {
                    first_objective_lost(&mut w);
                }
                let mut since: Vec<(V3, u32)> = vec![(V3::default(), 0); w.soldiers.len()];
                let (mut walked, mut raided, mut jumps) = (0.0, false, 0);
                for t in 0..30 * 120 {
                    let before: Vec<V3> = w.soldiers.iter().map(|s| s.pos).collect();
                    p.run(&mut w, 1);
                    raided |= !w.round.done[0];
                    for i in 0..w.soldiers.len() {
                        let s = &w.soldiers[i];
                        let Some(b) = s.bot.as_ref().filter(|_| s.alive && s.vehicle.is_none() && !s.chute) else {
                            since[i] = (s.pos, t);
                            continue;
                        };
                        let step = s.pos.sub(before[i]).len_xz();
                        walked += step.min(1.0);
                        jumps += (step > 0.3 && step < 3.0) as u32;
                        assert!(!w.level.too_deep(s.pos.x, s.pos.z), "{id} {back}: {} im Wasser", s.name);
                        if b.mode != Mode::Move || b.job.is_some() || w.holds_back(i) || s.pos.sub(since[i].0).len_xz() > 0.5 {
                            since[i] = (s.pos, t);
                        }
                        assert!(t - since[i].1 < 30 * 5, "{id} {back}: {} hängt bei {:?}, {:?} nach {:?}", s.name, s.pos, b.goal, b.spot);
                    }
                }
                assert!(walked / 36.0 > 30.0, "{id} {back}: nur {:.0} m je Bot und Minute", walked / 36.0);
                assert!(jumps < 40, "{id} {back}: {jumps} mal von Hindernissen freigesetzt");
                assert!(!w.level.counterattacks || raided, "{id} {back}: Ziel 0 nicht zurückerobert");
            });
        }
    });
}

#[test]
fn practice_bots_fight_for_objectives_but_never_hurt_anyone() {
    let mut w = world(Config { bots: 18, difficulty: PRACTICE, rotation: on("flusstal", false), ..Config::default() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    stand_on_objective(&mut w, &mut p, 0);
    let mut defended = false;
    for _ in 0..30 * 60 {
        p.run(&mut w, 1);
        defended |= !squad(&w, Goal::Defend(0)).is_empty();
        assert_eq!(p.me(&w).hp, 100.0);
    }
    assert!(defended, "niemand verteidigt");
    // Auch Überfahren zählt als Schaden durch Bots.
    let (me, bot) = (p.i(&w), w.soldiers.iter().position(|s| s.bot.is_some()).unwrap());
    let (id, at) = (w.soldiers[bot].id, w.soldiers[me].pos);
    w.damage_soldier(me, 500.0, id, at, at);
    assert_eq!(p.me(&w).hp, 100.0);
    w.cfg.difficulty = EASY;
    w.damage_soldier(me, 500.0, id, at, at);
    assert!(!p.me(&w).alive);
}

#[test]
fn practice_bots_strike_back_after_losing_an_objective_but_dummies_do_not() {
    for (difficulty, strikes) in [(DUMMY, false), (PRACTICE, true)] {
        for back in [false, true] {
            let mut w = world(Config { bots: 12, difficulty, rotation: on("coast", back), ..Config::default() });
            let mut p = Pilot::join(&mut w, "A", Class::Rifle);
            first_objective_lost(&mut w);
            // Der Mensch bleibt im eroberten Kreis.
            stand_on_objective(&mut w, &mut p, 0);
            let (mut sent, mut inside, mut lost) = (None, None, None);
            for t in 0..30 * 120 {
                p.run(&mut w, 1);
                let o = &w.level.objectives[0];
                if !squad(&w, Goal::Capture(0)).is_empty() {
                    sent.get_or_insert(t / 30);
                }
                if w.soldiers.iter().any(|s| s.bot.is_some() && s.alive && (s.pos.x - o.x).hypot(s.pos.z - o.z) < o.radius) {
                    inside.get_or_insert(t / 30);
                }
                if !w.round.done[0] {
                    lost.get_or_insert(t / 30);
                }
            }
            println!("Stufe {difficulty} {back}: los {sent:?}, im Kreis {inside:?}, verloren {lost:?}");
            assert_eq!(sent.is_some(), strikes);
            assert_eq!(lost.is_some(), strikes);
            assert_eq!(p.me(&w).hp, 100.0);
        }
    }
}

fn squads(w: &World) -> std::collections::BTreeMap<u32, Vec<usize>> {
    let mut all: std::collections::BTreeMap<u32, Vec<usize>> = Default::default();
    for i in squad(w, Goal::Capture(0)) {
        all.entry(brain(w, i).squad).or_default().push(i);
    }
    all
}

#[test]
fn another_floor_counts_as_distance_when_squads_form() {
    let mut w = world(Config { bots: 3, difficulty: NORMAL, rotation: on("stadt", false), ..Config::default() });
    // Zwei Posten übereinander und ein dritter Bot auf derselben Etage, aber waagerecht weiter weg.
    let g = w.level.guards.clone();
    let (low, high) = (0..g.len()).flat_map(|a| (0..g.len()).map(move |b| (a, b)))
        .find(|(a, b)| (g[*a].x - g[*b].x).hypot(g[*a].z - g[*b].z) < 6.0 && g[*b].y - g[*a].y > 2.5).expect("keine Posten übereinander");
    Pilot::join(&mut w, "A", Class::Rifle);
    let bots: Vec<usize> = (0..w.soldiers.len()).filter(|i| w.soldiers[*i].bot.is_some()).collect();
    for (i, p) in bots.iter().copied().zip([g[low], g[high], g[low]]) {
        w.soldiers[i].pos = v3(p.x, p.y, p.z);
    }
    w.soldiers[bots[2]].pos.x += 1.0;
    let walks = w.walks_between(&bots);
    let flat = w.soldiers[bots[0]].pos.sub(w.soldiers[bots[1]].pos).len_xz();
    assert!(walks[&(bots[0], bots[2])] < 2.0, "{walks:?}");
    assert!(walks[&(bots[0], bots[1])] > flat + 5.0, "Treppe zählt nicht: {flat} {walks:?}");
}

#[test]
fn several_squads_attack_and_a_lone_survivor_does_not_stop_the_next() {
    for back in [false, true] {
        let mut w = world(Config { bots: 12, difficulty: PRACTICE, rotation: on("coast", back), ..Config::default() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        first_objective_lost(&mut w);
        let (mut seen, mut most) = (std::collections::BTreeSet::new(), 0);
        for _ in 0..30 * 180 {
            p.run(&mut w, 1);
            w.round.progress[0] = 1.0; // der Mensch hält das Ziel
            let now = squads(&w);
            most = most.max(now.values().filter(|s| s.len() == 3).count());
            for (id, s) in now {
                seen.insert(id);
                // Wer stürmt, fällt bis auf den Letzten.
                let storming: Vec<usize> = s.into_iter().filter(|i| brain(&w, *i).storm).collect();
                for i in storming.into_iter().skip(1) {
                    w.kill(i, 0);
                }
            }
        }
        assert_eq!(most, 2, "{back}: zwei Trupps zugleich");
        assert!(seen.len() >= 6, "{back}: nur {} Trupps in drei Minuten", seen.len());
    }
}

/// Auch ein bis drei Bots patrouillieren, verteidigen und erobern zurück, auf jeder Map.
#[test]
fn even_a_single_bot_does_every_job() {
    let runs: Vec<(usize, bool, usize)> = (0..MAPS.len()).flat_map(|m| [false, true].into_iter().flat_map(move |b| [1, 2, 3].map(|n| (m, b, n)))).collect();
    std::thread::scope(|s| {
        for (map, back, bots) in runs {
            s.spawn(move || {
                let id = MAPS[map].id;
                let start = || {
                    let mut w = world(Config { bots, difficulty: PRACTICE, rotation: on(id, back), ..Config::default() });
                    let p = Pilot::join(&mut w, "A", Class::Rifle);
                    (w, p)
                };
                // Ruhe: jeder wechselt zu Fuß die Posten.
                let (mut w, mut p) = start();
                let mut posts: Vec<std::collections::HashSet<usize>> = vec![Default::default(); w.soldiers.len()];
                let mut foot = 0;
                for _ in 0..30 * 180 {
                    p.run(&mut w, 1);
                    for i in 0..w.soldiers.len() {
                        if let (Some(b), None) = (&w.soldiers[i].bot, w.soldiers[i].vehicle) {
                            foot += 1;
                            if b.mode == Mode::Guard {
                                posts[i].insert(b.spot.0);
                            }
                        }
                    }
                }
                let most = posts.iter().map(|p| p.len()).max().unwrap();
                println!("{id} {back} {bots}: Posten {:?}, zu Fuß {}%", posts.iter().map(|p| p.len()).collect::<Vec<_>>(), foot / (54 * bots));
                assert!(most >= 3, "{id} {back} {bots}: keine Patrouille");
                // Angriff: jemand wird gerufen.
                w.round.progress[0] = 0.3;
                stand_on_objective(&mut w, &mut p, 0);
                let mut called = false;
                for _ in 0..30 * 20 {
                    p.run(&mut w, 1);
                    let o = &w.level.objectives[0];
                    called |= !squad(&w, Goal::Defend(0)).is_empty()
                        || w.soldiers.iter().any(|s| s.bot.is_some() && s.vehicle.is_some() && (s.pos.x - o.x).hypot(s.pos.z - o.z) < o.radius);
                }
                assert!(called, "{id} {back} {bots}: niemand verteidigt");
                // Verlust: das Ziel wird zurückerobert.
                if w.level.counterattacks {
                    let (mut w, mut p) = start();
                    first_objective_lost(&mut w);
                    // Alle sind bei der Einnahme gefallen und kommen von hinten.
                    for i in 0..w.soldiers.len() {
                        if w.soldiers[i].bot.is_some() {
                            w.kill(i, 0);
                        }
                    }
                    let taken = (0..240).find(|_| {
                        p.run(&mut w, 30);
                        !w.round.done[0]
                    });
                    println!("{id} {back} {bots}: zurückerobert nach {taken:?} s");
                    assert!(taken.is_some(), "{id} {back} {bots}: nicht zurückerobert");
                }
            });
        }
    });
}
