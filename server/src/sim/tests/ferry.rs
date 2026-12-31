//! Landung der Bots auf Küste und Insel: Start an Deck, Sammeln im Boot, Überfahrt und Ausstieg am Strand.

use super::super::ferry::CAST_OFF;
use super::*;

const LANDINGS: [(&str, bool); 6] = [("coast", false), ("coast", true), ("insel", false), ("insel", true), ("insel_konzept", false), ("insel_konzept", true)];

/// Bots greifen an, gemeinsam mit oder gegen einen Menschen, der abseits steht.
fn assault(map: &str, back: bool, bots: usize, difficulty: u8) -> (World, Pilot, u8) {
    let team = if back { TEAM_BOTS } else { TEAM_PLAYERS };
    let share = if back { 0 } else { bots + 1 };
    let mut w = world(Config { players: bots + 1, team_one: share, bots: true, difficulty, rotation: on(map, back), time_s: 3600, supply: 500, ..base() });
    let p = Pilot::join(&mut w, "A", Class::Rifle);
    (w, p, team)
}

fn on_deck(w: &World, at: V3) -> bool {
    w.level.decks.iter().any(|d| d.hull && d.contains(at.x, at.z, 0.0)) && at.y > 2.0
}

/// Stellt den Spieler an die Deckkante neben dem Boot.
fn beside(w: &mut World, p: &mut Pilot, k: usize) {
    let at = w.vehicles[k].pos;
    let side = if on_deck(w, v3(at.x + 3.5, 2.8, at.z)) { 3.5 } else { -3.5 };
    p.place(w, at.x + side, at.z);
}

fn bots(w: &World, team: u8) -> Vec<usize> {
    (0..w.soldiers.len()).filter(|i| w.soldiers[*i].bot.is_some() && w.soldiers[*i].team == team).collect()
}

#[test]
fn attacking_bots_start_on_the_ships_and_land_in_boats() {
    std::thread::scope(|s| {
        for (map, back) in LANDINGS {
            for size in [5, 12, 31] {
                s.spawn(move || {
                    let (mut w, mut p, team) = assault(map, back, size, PRACTICE);
                    let name = format!("{map} {back} {size}");
                    let crew = bots(&w, team);
                    assert_eq!(crew.len(), size, "{name}");
                    assert!(crew.iter().all(|i| on_deck(&w, w.soldiers[*i].pos)), "{name}: nicht an Deck");
                    let mut ashore = std::collections::HashMap::new();
                    let (mut sailed, mut most, mut first) = (0, 0, None);
                    let mut before: Vec<bool> = vec![false; w.vehicles.len()];
                    let mut full_since: Vec<Option<usize>> = vec![None; w.vehicles.len()];
                    for t in 0..30 * 150 {
                        let alive: Vec<bool> = w.soldiers.iter().map(|s| s.alive).collect();
                        p.run(&mut w, 1);
                        for k in 0..w.vehicles.len() {
                            let sails = w.vehicles[k].ferry.trip.is_some();
                            let aboard = w.vehicles[k].seats.iter().flatten().count();
                            if w.vehicles[k].kind == vehicles::KIND_BOAT && aboard > 0 && !sails {
                                full_since[k].get_or_insert(t);
                            }
                            if sails && !before[k] {
                                sailed += 1;
                                first.get_or_insert(t);
                                most = most.max(aboard);
                                assert!(aboard <= 7, "{name}: kein Platz für Spieler");
                                assert!(t - full_since[k].take().unwrap() >= (CAST_OFF * 30.0) as usize - 15, "{name}: legt sofort ab");
                            }
                            before[k] = sails;
                        }
                        for i in bots(&w, team) {
                            let s = &w.soldiers[i];
                            if s.alive && !alive.get(i).copied().unwrap_or(true) {
                                assert!(on_deck(&w, s.pos), "{name}: steigt an Land ein, {:?}", s.pos);
                            }
                            if s.alive && s.vehicle.is_none() && !w.at_sea(i) && !s.chute {
                                ashore.entry(s.id).or_insert(t);
                            }
                        }
                    }
                    let mut times: Vec<usize> = ashore.values().map(|t| t / 30).collect();
                    times.sort();
                    let left = bots(&w, team).into_iter().filter(|i| w.at_sea(*i)).count();
                    println!("{name}: {sailed} Fahrten, höchstens {most} an Bord, erste nach {} s, an Land {times:?}, noch auf See {left}", first.unwrap_or(0) / 30);
                    assert!(sailed > 0 && times.len() * 10 >= size * 7, "{name}: nur {} an Land", times.len());
                    assert!(most >= size.min(7) - 2, "{name}: nicht gesammelt, höchstens {most}");
                });
            }
        }
    });
}

#[test]
fn a_player_can_join_a_waiting_boat_and_lands_with_the_bots() {
    let (mut w, mut p, _) = assault("coast", false, 12, PRACTICE);
    let k = (0..30 * 40).find_map(|_| {
        p.run(&mut w, 1);
        (0..w.vehicles.len()).find(|k| w.vehicles[*k].ferry.ready_t > 1.0)
    }).expect("kein Boot macht sich bereit");
    let at = w.vehicles[k].pos;
    beside(&mut w, &mut p, k);
    let i = p.i(&w);
    assert!(w.board_vehicle(i, k), "kein Platz frei");
    assert_ne!(p.me(&w).vehicle, Some((k, 0)), "am Steuer sitzt ein Bot");
    for _ in 0..30 * 60 {
        p.run(&mut w, 1);
        if w.vehicles[k].ferry.landed && w.vehicles[k].seats.iter().flatten().count() == 1 {
            break;
        }
    }
    assert_eq!(p.me(&w).vehicle.map(|v| v.0), Some(k), "der Spieler steigt selbst aus");
    assert!(w.vehicles[k].pos.sub(at).len_xz() > 50.0);
    assert!(w.exit_vehicle(i) && !w.level.swims(p.me(&w).pos), "am Strand");
}

#[test]
fn bots_ride_along_when_a_player_takes_the_helm() {
    // Zu welchem Boot sie gehen, zeigt ein erster Durchgang; im zweiten sitzt dort schon ein Spieler.
    let (mut trial, mut q, _) = assault("coast", false, 6, PRACTICE);
    let k = (0..30 * 20).find_map(|_| {
        q.run(&mut trial, 1);
        trial.vehicles.iter().position(|v| v.kind == vehicles::KIND_BOAT && v.occupied())
    }).unwrap();
    let (mut w, mut p, _) = assault("coast", false, 6, PRACTICE);
    beside(&mut w, &mut p, k);
    let i = p.i(&w);
    assert!(w.board_vehicle(i, k));
    assert_eq!(p.me(&w).vehicle, Some((k, 0)));
    let crew = |w: &World| w.vehicles[k].seats.iter().flatten().count();
    for _ in 0..30 * 30 {
        p.run(&mut w, 1);
        if crew(&w) >= 4 {
            break;
        }
    }
    assert!(crew(&w) >= 4, "niemand steigt zu: {}", crew(&w));
    p.cmd.buttons = BTN_FWD;
    p.run(&mut w, 30 * 14);
    p.cmd.buttons = 0;
    p.run(&mut w, 30 * 6);
    assert_eq!(crew(&w), 1, "die Bots gehen am Strand von Bord");
}

#[test]
fn bots_swim_ashore_when_their_boat_sinks() {
    for (map, back) in LANDINGS {
        let (mut w, mut p, team) = assault(map, back, 7, PRACTICE);
        let k = (0..30 * 60).find_map(|_| {
            p.run(&mut w, 1);
            (0..w.vehicles.len()).find(|k| {
                let v = &w.vehicles[*k];
                v.ferry.trip.is_some() && (v.pos.x - v.home.x).hypot(v.pos.z - v.home.z) > 30.0
                    && w.level.decks.iter().all(|d| !d.contains(v.pos.x, v.pos.z, 20.0))
            })
        }).expect("kein Boot unterwegs");
        let crew: Vec<usize> = bots(&w, team).into_iter().filter(|i| w.soldiers[*i].vehicle.is_some_and(|v| v.0 == k)).collect();
        assert!(!crew.is_empty());
        w.destroy_vehicle(k);
        assert!(crew.iter().any(|i| w.level.swims(w.soldiers[*i].pos)), "{map}: {:?} {:?}", w.vehicles[k].pos, crew.iter().map(|i| (w.soldiers[*i].pos, w.soldiers[*i].alive)).collect::<Vec<_>>());
        p.run(&mut w, 30 * 110);
        for i in crew {
            let s = &w.soldiers[i];
            assert!(!s.alive || !w.level.swims(s.pos), "{map} {back}: schwimmt noch bei {:?}", s.pos);
        }
    }
}

#[test]
fn a_landed_boat_returns_to_its_berth() {
    let (mut w, mut p, _) = assault("coast", true, 7, PRACTICE);
    let k = (0..30 * 90).find_map(|_| {
        p.run(&mut w, 1);
        (0..w.vehicles.len()).find(|k| w.vehicles[*k].ferry.landed && !w.vehicles[*k].occupied())
    }).expect("kein Boot am Strand");
    let home = w.vehicles[k].home;
    p.run(&mut w, 30 * 40);
    let berth = w.vehicles.iter().any(|v| v.kind == vehicles::KIND_BOAT && v.alive && (v.pos.x - home.x).hypot(v.pos.z - home.z) < 3.0);
    assert!(berth, "der Liegeplatz bleibt leer");
}

#[test]
fn dummies_stay_on_deck_and_other_maps_have_no_landing() {
    let (mut w, mut p, team) = assault("coast", true, 9, DUMMY);
    p.run(&mut w, 30 * 30);
    assert!(bots(&w, team).iter().all(|i| on_deck(&w, w.soldiers[*i].pos)));
    for m in MAPS {
        for back in [false, true] {
            let w = world(Config { rotation: on(m.id, back), ..quiet() });
            let team = if back { TEAM_BOTS } else { TEAM_PLAYERS };
            assert_eq!(w.seaborne(team), ["coast", "insel", "insel_konzept"].contains(&m.id), "{} {back}", m.id);
            assert!(!w.seaborne(enemy_of(team)) || w.round.mode == Mode::Battle);
        }
    }
}
