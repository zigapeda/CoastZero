//! Aufträge der Bots: Reihenfolge, Unterbrechung und Trupps.

use super::super::bots::{Bot, Mode};
use super::super::goals::Goal;
use super::*;
use crate::level::Mode as Play;

fn brain(w: &World, i: usize) -> &Bot {
    w.soldiers[i].bot.as_ref().unwrap()
}

fn squad(w: &World, goal: Goal) -> Vec<usize> {
    (0..w.soldiers.len()).filter(|i| w.soldiers[*i].alive && w.soldiers[*i].bot.as_ref().is_some_and(|b| b.goal == goal)).collect()
}

/// Blau hat ein Ziel erobert, das die Bots zurückwollen, und die Schonfrist läuft: beim Angriff das erste
/// eines Abschnitts mit mehreren, im Gefecht eines in der Mitte. Liefert None, wo es so eines nicht gibt.
fn lose_objective(w: &mut World) -> Option<usize> {
    let n = w.round.stages;
    let k = if w.round.mode == Play::Battle { n / 2 } else {
        (0..n).find(|k| (0..n).filter(|o| w.level.section_of(*o) == w.level.section_of(*k)).count() > 1)?
    };
    if w.round.mode == Play::Attack {
        for o in (0..n).filter(|o| w.level.section_of(*o) < w.level.section_of(k)).collect::<Vec<_>>() {
            take(w, o);
        }
    }
    past_the_beach(w);
    take(w, k);
    Some(k)
}

#[test]
fn bots_keep_moving_between_posts_but_dummies_stand_still() {
    for (difficulty, moving) in [(DUMMY, false), (PRACTICE, true), (NORMAL, true)] {
        let mut w = world(Config { players: 13, team_one: 0, bots: true, difficulty, rotation: on("coast", false), ..base() });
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
fn dummies_stay_put_after_respawn_revival_and_alarm() {
    // Küste: Verteidiger mit Posten. Stadt: Gefecht, die Bots halten noch nichts.
    for map in ["coast", "stadt"] {
        for case in ["respawn", "revive", "alarm"] {
            if (map, case) == ("stadt", "respawn") {
                continue; // ohne Posten geht es an der Basis weiter
            }
            let mut w = world(Config { players: 13, team_one: 0, bots: true, difficulty: DUMMY, rotation: on(map, false), ..base() });
            let mut p = Pilot::join(&mut w, "A", Class::Rifle);
            past_the_beach(&mut w);
            p.run(&mut w, 1);
            let i = w.soldiers.iter().position(|s| s.bot.is_some()).unwrap();
            let post = w.soldiers[i].pos;
            match case {
                "alarm" => w.alert_bot(i, post.add(v3(12.0, 1.0, 0.0))),
                _ => w.kill(i, 0),
            }
            if case == "revive" {
                w.revive(0, i);
            } else if case == "respawn" {
                w.soldiers[i].down_t = 0.0; // kein Sanitäter kommt zuvor
            }
            let mut stood = 0;
            for _ in 0..30 * 40 {
                p.run(&mut w, 1);
                if w.soldiers[i].alive {
                    stood += 1;
                    let off = w.soldiers[i].pos.sub(post).len_xz();
                    assert!(off < 1.0, "{map} {case}: {off} m neben dem Posten");
                }
            }
            assert!(stood > 30 * 10, "{map} {case}: kam nicht zurück");
        }
    }
}

#[test]
fn an_attack_calls_a_bot_back_from_its_way_to_the_helicopter() {
    let mut w = world(Config { players: 9, team_one: 0, bots: true, difficulty: NORMAL, rotation: on("coast", false), ..base() });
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
    w.round.section = w.level.section_of(stage);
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
    let mut w = world(Config { players: 19, team_one: 0, bots: true, difficulty: NORMAL, rotation: on("staudamm", false), ..base() });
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
    let mut w = world(Config { rotation: on("hafen", false), players: 9, team_one: 0, bots: true, difficulty: NORMAL, ..base() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = lose_objective(&mut w).unwrap();
    // Ohne Fahrzeuge: Eine Besatzung nähme das Ziel ein, bevor der Trupp da ist.
    let o = w.level.objectives[k].clone();
    let mut team: Vec<usize> = vec![];
    let mut arrived = [None; 64];
    let mut waited = false;
    for t in 0..30 * 90 {
        w.vehicles.iter_mut().for_each(|v| v.alive = false); // auch kein Nachschub
        p.run(&mut w, 1);
        let now = squad(&w, Goal::Capture(k));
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
        if w.round.owns(TEAM_BOTS, k) {
            break;
        }
    }
    assert!(w.round.owns(TEAM_BOTS, k), "nicht zurückerobert");
    assert_eq!(team.len(), 3);
    assert!(waited, "niemand hat gewartet");
    let times: Vec<i32> = team.iter().map(|i| arrived[*i].expect("nicht angekommen")).collect();
    let spread = times.iter().max().unwrap() - times.iter().min().unwrap();
    assert!(spread < 30 * 8, "kommen einzeln an: {times:?}");
    p.run(&mut w, 30);
    assert!(squad(&w, Goal::Capture(k)).is_empty(), "nach der Einnahme folgt der nächste Auftrag");
}

/// Ein Panzer drängt Bots an die Kante einer Brücke: Der nächste Wegpunkt kann dann im Fluss liegen.
#[test]
fn a_stuck_bot_is_never_put_into_deep_water() {
    let mut w = world(quiet());
    let i = add_bot_at(&mut w, -40.0, -187.0);
    let at = w.soldiers[i].pos;
    let sea = (100..280).map(|z| v3(0.0, w.level.height(0.0, z as f32), z as f32)).find(|p| w.level.too_deep_at(p.x, p.z, p.y)).expect("kein Meer");
    for _ in 0..TICK_RATE * 5 {
        w.unstick(i, sea);
    }
    assert_eq!(w.soldiers[i].pos, at);
    let land = v3(at.x + 3.0, w.level.height(at.x + 3.0, at.z), at.z);
    for _ in 0..TICK_RATE * 5 {
        w.unstick(i, land);
    }
    assert_eq!(w.soldiers[i].pos.x, land.x);
}

/// Wer an den Rand einer Brücke gedrängt wird, geht auf ihr weiter, statt zur Mitte seiner Zelle über dem Fluss zu wollen.
#[test]
fn the_way_from_the_edge_of_a_bridge_leads_back_onto_it() {
    let w = world(Config { rotation: on("staudamm", false), ..quiet() });
    let edge = v3(5.32, 4.4, 60.55);
    assert!(w.level.too_deep(5.0, 61.0) && !w.level.too_deep(edge.x, edge.z));
    for field in 0..w.level.guards.len() {
        let to = w.nav.next_step(field, edge);
        assert!(!w.level.too_deep(to.x, to.z), "Posten {field}: {to:?}");
    }
}

/// Alle Maps, beide Richtungen, mit Rückeroberung: niemand hängt fest, schwimmt oder schwebt.
#[test]
fn orders_never_strand_a_bot_on_any_map() {
    let runs: Vec<(usize, bool)> = (0..MAPS.len()).flat_map(|m| [(m, false), (m, true)]).collect();
    std::thread::scope(|s| {
        for (map, back) in runs {
            s.spawn(move || {
                let id = MAPS[map].id;
                let mut w = world(Config { players: 19, team_one: 0, bots: true, difficulty: NORMAL, rotation: on(id, back), ..base() });
                let mut p = Pilot::join(&mut w, "A", Class::Rifle);
                let lost = lose_objective(&mut w);
                let mut since: Vec<(V3, u32)> = vec![(V3::default(), 0); w.soldiers.len()];
                let mut ditched = vec![false; w.soldiers.len()];
                let (mut walked, mut raided, mut jumps, mut ticks) = (0.0, false, 0, 0);
                for t in 0..30 * 120 {
                    if !w.round.playing() {
                        break; // Ohne Gegenwehr haben Angreifer irgendwann alles.
                    }
                    ticks += 1;
                    let before: Vec<V3> = w.soldiers.iter().map(|s| s.pos).collect();
                    p.run(&mut w, 1);
                    raided |= lost.is_some_and(|k| w.round.owns(TEAM_BOTS, k));
                    for i in 0..w.soldiers.len() {
                        let s = &w.soldiers[i];
                        // Wer mit dem Schirm im Wasser landet, darf an Land schwimmen.
                        ditched[i] = s.alive && (s.chute || ditched[i] && w.level.too_deep_at(s.pos.x, s.pos.z, s.pos.y));
                        let Some(b) = s.bot.as_ref().filter(|_| s.alive && s.vehicle.is_none() && !ditched[i]) else {
                            since[i] = (s.pos, t);
                            continue;
                        };
                        let step = s.pos.sub(before[i]).len_xz();
                        walked += step.min(1.0);
                        // Rennend und von anderen geschoben sind es bis zu 0,45 m.
                        // Auch vor einem fahrenden Panzer her geht es ruckweise.
                        let shoved = w.vehicles.iter().any(|v| v.solid() && v.pos.sub(s.pos).len_xz() < 6.0);
                        jumps += (step > 0.5 && step < 3.0 && !shoved) as u32;
                        assert!(!w.level.too_deep_at(s.pos.x, s.pos.z, s.pos.y), "{id} {back}: {} (Team {}) nach {t} Takten im Wasser bei {:?}, vorher {:?}", s.name, s.team, s.pos, before[i]);
                        if b.mode != Mode::Move || b.job.is_some() || w.holds_back(i) || s.pos.sub(since[i].0).len_xz() > 0.5 {
                            since[i] = (s.pos, t);
                        }
                        assert!(t - since[i].1 < 30 * 5, "{id} {back}: {} hängt bei {:?}, {:?} nach {:?}", s.name, s.pos, b.goal, b.spot);
                    }
                }
                let pace = walked / 18.0 / (ticks as f32 / 1800.0);
                assert!(pace > 30.0, "{id} {back}: nur {pace:.0} m je Bot und Minute");
                assert!(jumps < 20, "{id} {back}: {jumps} mal von Hindernissen freigesetzt");
                assert!(lost.is_none() || raided, "{id} {back}: Ziel nicht zurückerobert");
            });
        }
    });
}

#[test]
fn practice_bots_fight_for_objectives_but_never_hurt_anyone() {
    let mut w = world(Config { players: 19, team_one: 0, bots: true, difficulty: PRACTICE, rotation: on("staudamm", false), ..base() });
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
            let mut w = world(Config { players: 13, team_one: 0, bots: true, difficulty, rotation: on("insel", back), ..base() });
            let mut p = Pilot::join(&mut w, "A", Class::Rifle);
            let k = lose_objective(&mut w).unwrap();
            // Der Mensch bleibt im eroberten Kreis.
            stand_on_objective(&mut w, &mut p, k);
            let (mut sent, mut inside, mut lost) = (None, None, None);
            // Je nach Zufall dauert es auf der Insel 65 bis 170 s.
            for t in 0..30 * 180 {
                p.run(&mut w, 1);
                let o = &w.level.objectives[k];
                if !squad(&w, Goal::Capture(k)).is_empty() {
                    sent.get_or_insert(t / 30);
                }
                if w.soldiers.iter().any(|s| s.bot.is_some() && s.alive && (s.pos.x - o.x).hypot(s.pos.z - o.z) < o.radius) {
                    inside.get_or_insert(t / 30);
                }
                if !w.round.owns(TEAM_PLAYERS, k) {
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

fn squads(w: &World, k: usize) -> std::collections::BTreeMap<u32, Vec<usize>> {
    let mut all: std::collections::BTreeMap<u32, Vec<usize>> = Default::default();
    for i in squad(w, Goal::Capture(k)) {
        all.entry(brain(w, i).squad).or_default().push(i);
    }
    all
}

#[test]
fn another_floor_counts_as_distance_when_squads_form() {
    let mut w = world(Config { players: 4, team_one: 0, bots: true, difficulty: NORMAL, rotation: on("stadt", false), ..base() });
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
    for back in [false] {
        let mut w = world(Config { players: 13, team_one: 0, bots: true, difficulty: PRACTICE, rotation: on("hafen", back), ..base() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let k = lose_objective(&mut w).unwrap();
        let (mut seen, mut most) = (std::collections::BTreeSet::new(), 0);
        for _ in 0..30 * 180 {
            p.run(&mut w, 1);
            (w.round.owner[k], w.round.progress[k]) = (TEAM_PLAYERS, 1.0); // der Mensch hält das Ziel
            let now = squads(&w, k);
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

/// Auch ein bis drei Bots patrouillieren, verteidigen und erobern, auf jeder Map und in jeder Rolle.
#[test]
fn even_a_single_bot_does_every_job() {
    let runs: Vec<(usize, bool, usize)> = (0..MAPS.len()).flat_map(|m| [false, true].into_iter().flat_map(move |b| [1, 2, 3].map(|n| (m, b, n)))).collect();
    std::thread::scope(|s| {
        for (map, back, bots) in runs {
            s.spawn(move || {
                let id = MAPS[map].id;
                let start = || {
                    let mut w = world(Config { players: bots + 1, team_one: 0, bots: true, difficulty: PRACTICE, rotation: on(id, back), ..base() });
                    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
                    past_the_beach(&mut w);
                    // Der Mensch stört nirgends.
                    let base = w.level.spawns[0];
                    p.place(&mut w, base.x, base.z);
                    (w, p)
                };
                if w_attacks(map, back) {
                    // Angriff: Die Bots nehmen von sich aus ein Ziel ein.
                    let (mut w, mut p) = start();
                    let taken = (0..300).find(|_| {
                        p.run(&mut w, 30);
                        w.round.count(TEAM_BOTS) > 0
                    });
                    println!("{id} {back} {bots}: erstes Ziel nach {taken:?} s");
                    assert!(taken.is_some(), "{id} {back} {bots}: kein Ziel erobert");
                    return;
                }
                // Ruhe: jeder wechselt zu Fuß die Posten.
                let (mut w, mut p) = start();
                let mut posts: Vec<std::collections::HashSet<usize>> = vec![Default::default(); w.soldiers.len()];
                for _ in 0..30 * 180 {
                    p.run(&mut w, 1);
                    for i in 0..w.soldiers.len() {
                        if let (Some(b), None) = (&w.soldiers[i].bot, w.soldiers[i].vehicle) {
                            if b.mode == Mode::Guard {
                                posts[i].insert(b.spot.0);
                            }
                        }
                    }
                }
                let most = posts.iter().map(|p| p.len()).max().unwrap();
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
                let (mut w, mut p) = start();
                let Some(k) = lose_objective(&mut w) else { return };
                // Alle sind bei der Einnahme gefallen und kommen von hinten.
                for i in 0..w.soldiers.len() {
                    if w.soldiers[i].bot.is_some() {
                        w.kill(i, 0);
                    }
                }
                let taken = (0..240).find(|_| {
                    p.run(&mut w, 30);
                    w.round.owns(TEAM_BOTS, k)
                });
                println!("{id} {back} {bots}: zurückerobert nach {taken:?} s");
                assert!(taken.is_some(), "{id} {back} {bots}: nicht zurückerobert");
            });
        }
    });
}

fn w_attacks(map: usize, back: bool) -> bool {
    Level::load(map, back).mode != Play::Attack
}
