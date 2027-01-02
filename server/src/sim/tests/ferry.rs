//! Landung der Bots auf Küste und Insel: Start an Deck, Sammeln im Boot, Überfahrt und Ausstieg am Strand.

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
    let (x, z) = [(3.5, 0.0), (-3.5, 0.0), (0.0, 3.5), (0.0, -3.5)].into_iter().find(|(x, z)| on_deck(w, v3(at.x + x, 2.8, at.z + z))).expect("kein Deck neben dem Boot");
    p.place(w, at.x + x, at.z + z);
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
                                let waited = t - full_since[k].take().unwrap();
                                assert!((170..=210).contains(&waited), "{name}: legt nach {waited} Takten ab");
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
                    // Kapitäne, Piloten und ein Scharfschütze bleiben auf See.
                    assert!(sailed > 0 && times.len() * 10 >= size * 6, "{name}: nur {} an Land", times.len());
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
        (0..w.vehicles.len()).find(|k| w.vehicles[*k].board_t > 0.0 && w.vehicles[*k].board_t < 4.0)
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

/// Jedes Beiboot mit seinem Kreuzer.
fn ship_boats(w: &World) -> Vec<(usize, usize)> {
    (0..w.vehicles.len()).filter_map(|k| w.davit(k).map(|(c, _)| (k, c))).collect()
}

/// Lage des Boots im Schiff.
fn in_ship(w: &World, k: usize, c: usize) -> (f32, f32) {
    let (b, ship) = (&w.vehicles[k], &w.vehicles[c]);
    let (s, co) = ship.yaw.sin_cos();
    let (dx, dz) = (b.pos.x - ship.pos.x, b.pos.z - ship.pos.z);
    (co * dx - s * dz, s * dx + co * dz)
}

/// Setzt den Spieler ans Steuer des Kreuzers.
fn take_helm(w: &mut World, p: &mut Pilot, c: usize) {
    let helm = w.vehicles[c].flat_world(vehicles::CRUISER_HELM);
    p.place(w, helm.x, helm.z);
    let i = p.i(w);
    assert!(w.board_vehicle(i, c));
}

#[test]
fn a_ship_boat_sails_along_and_drops_into_the_water_when_it_starts() {
    for (map, count, turning) in [("coast", 1, false), ("coast", 1, true), ("insel", 2, false), ("insel", 2, true), ("insel_konzept", 2, false)] {
        for n in 0..count {
            // Je Kreuzer eine eigene Runde: Der erste bliebe sonst nach seiner Fahrt dem zweiten im Weg liegen.
            let mut w = world(Config { rotation: on(map, false), ..quiet() });
            let mut captain = Pilot::join(&mut w, "K", Class::Rifle);
            let mut sailor = Pilot::join(&mut w, "M", Class::Rifle);
            captain.run(&mut w, 2);
            let pairs = ship_boats(&w);
            assert_eq!(pairs.len(), count, "{map}: nur die Boote am Kreuzer");
            let (k, c) = pairs[n];
            assert!(w.hangs(k) && w.vehicles[k].pos.y == vehicles::DAVIT_HEIGHT, "{map}");
            let (berth, start) = (in_ship(&w, k, c), w.vehicles[c].pos);
            take_helm(&mut w, &mut captain, c);
            captain.cmd.buttons = BTN_FWD | BTN_LEFT;
            captain.run(&mut w, 30 * 12);
            assert!(w.vehicles[c].pos.sub(start).len_xz() > 5.0, "{map}: der Kreuzer kommt nicht los");
            let now = in_ship(&w, k, c);
            assert!((now.0 - berth.0).hypot(now.1 - berth.1) < 0.01, "{map}: {now:?} statt {berth:?}");
            // Vom fahrenden Schiff einsteigen; wieder aussteigen führt an Deck.
            let i = sailor.i(&w);
            w.soldiers[i].pos = w.vehicles[k].pos;
            assert!(w.board_vehicle(i, k) && w.exit_vehicle(i));
            assert_eq!(sailor.me(&w).pos.y, 2.8, "{map}: zurück an Deck");
            assert!(w.board_vehicle(i, k), "{map}: vom Deck aus erreichbar");
            sailor.cmd.buttons = 0;
            sailor.run(&mut w, 30);
            assert!(w.hangs(k), "{map}: ohne Gas bleibt es hängen");
            // Das Boot zeigt zum Heck: Steuerbord am Schiff ist sein Backbord.
            let away = if turning { if berth.0 > 0.0 { BTN_LEFT } else { BTN_RIGHT } } else { captain.cmd.buttons = BTN_FWD; 0 };
            captain.run(&mut w, 1);
            sailor.cmd.buttons = BTN_FWD;
            sailor.run(&mut w, 5);
            let y = w.vehicles[k].pos.y;
            assert!(!w.hangs(k) && y > 0.0 && y < vehicles::DAVIT_HEIGHT, "{map}: fällt gerade, {y}");
            let at = w.vehicles[k].pos;
            // Dreht das Schiff auf das Boot zu, lenkt man davon weg.
            sailor.cmd.buttons = BTN_FWD | away;
            sailor.run(&mut w, 30);
            sailor.cmd.buttons = BTN_FWD;
            sailor.run(&mut w, 30 * 4);
            assert!(w.vehicles[k].pos.y == 0.0 && w.vehicles[k].pos.sub(at).len_xz() > 15.0, "{map}: fährt nicht weg");
            // Verlassen: kommt an den Kreuzer zurück, wo der gerade ist.
            captain.cmd.buttons = 0;
            sailor.cmd.buttons = 0;
            w.vacate_seat(i);
            sailor.run(&mut w, 30 * 95);
            let now = in_ship(&w, k, c);
            assert!(w.hangs(k) && (now.0 - berth.0).hypot(now.1 - berth.1) < 0.01, "{map}: nicht zurück am Kreuzer");
        }
    }
}

#[test]
fn there_is_no_ship_boat_without_its_cruiser_or_without_room() {
    for map in ["coast", "insel"] {
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        p.run(&mut w, 2);
        let (k, c) = ship_boats(&w)[0];
        // Kein Platz: Ein anderes Boot liegt genau dort.
        let other = (0..w.vehicles.len()).find(|n| w.vehicles[*n].kind == vehicles::KIND_BOAT && w.davit(*n).is_none()).unwrap();
        let (at, was) = (w.vehicles[k].pos, w.vehicles[other].pos);
        w.vehicles[other].pos = v3(at.x, 0.0, at.z);
        w.destroy_vehicle(k);
        p.run(&mut w, 30 * 30);
        assert!(!w.vehicles[k].alive, "{map}: kein Platz, kein Boot");
        w.vehicles[other].pos = was;
        p.run(&mut w, 30 * 3);
        assert!(w.hangs(k), "{map}: Platz ist wieder frei");
        // Versenkt: Das leere Boot geht mit unter und kommt mit dem Schiff wieder.
        w.destroy_vehicle(c);
        p.run(&mut w, 30 * 15);
        assert!(!w.vehicles[c].alive && !w.vehicles[k].alive, "{map}: kein Boot ohne Kreuzer");
        p.run(&mut w, 30 * (vehicles::respawn_secs(vehicles::KIND_CRUISER) as usize - 12));
        assert!(w.vehicles[c].alive && w.hangs(k), "{map}: beide wieder da");
        // Ein besetztes Boot kommt frei.
        let i = p.i(&w);
        w.soldiers[i].pos = w.vehicles[k].pos;
        assert!(w.board_vehicle(i, k));
        w.destroy_vehicle(c);
        p.run(&mut w, 30 * 2);
        assert!(w.vehicles[k].alive && w.vehicles[k].pos.y == 0.0 && p.me(&w).vehicle == Some((k, 0)), "{map}: schwimmt weiter");
    }
}

#[test]
fn a_bot_at_the_wheel_waits_for_others_unless_the_vehicle_is_full() {
    for (kind, secs) in [(vehicles::KIND_TANK, 1.0f32), (vehicles::KIND_HELI, 3.0), (vehicles::KIND_BOAT, 6.0)] {
        for full in [false, true] {
            let (mut w, mut p, team) = assault("coast", false, 12, PRACTICE);
            let k = (0..w.vehicles.len()).find(|k| w.vehicles[*k].kind == kind && w.home_of(team, *k) && w.davit(*k).is_none()).unwrap();
            let seats = if full { w.vehicles[k].seats.len() } else { 1 };
            let crew: Vec<usize> = bots(&w, team).into_iter().filter(|i| w.soldiers[*i].vehicle.is_none()).take(seats).collect();
            for i in crew {
                w.soldiers[i].pos = w.vehicles[k].pos;
                assert!(w.board_vehicle(i, k));
            }
            let start = w.vehicles[k].pos;
            let left = (0..30 * 20).find(|_| {
                p.run(&mut w, 1);
                w.vehicles[k].pos.sub(start).len() > 0.05
            }).expect("fährt nie los") as f32 / 30.0;
            println!("Art {kind}, voll {full}: los nach {left:.1} s");
            let earliest = if full { 0.0 } else { secs };
            assert!(left >= earliest - 0.05 && left < earliest + 1.5, "Art {kind}, voll {full}: los nach {left} s");
        }
    }
}

#[test]
fn nobody_gets_stuck_on_the_bow_of_a_berthed_cruiser() {
    std::thread::scope(|sc| {
        for (map, back) in LANDINGS {
            for size in [13, 20] {
                sc.spawn(move || {
                    let (mut w, mut p, team) = assault(map, back, size, PRACTICE);
                    let mut since: std::collections::HashMap<u8, (V3, usize)> = Default::default();
                    for t in 0..30 * 240 {
                        p.run(&mut w, 1);
                        for i in bots(&w, team) {
                            let s = &w.soldiers[i];
                            // Ist das Beiboot unterwegs, wartet er zu Recht.
                            let boat = ship_boats(&w).into_iter().any(|(k, c)| w.boardable(team, k) && w.vehicles[k].pos.sub(s.pos).len_xz() < 40.0 && w.level.decks[w.vehicles[c].deck.unwrap()].contains(s.pos.x, s.pos.z, 0.0));
                            if !s.alive || s.vehicle.is_some() || !boat {
                                since.remove(&s.id);
                                continue;
                            }
                            let e = since.entry(s.id).or_insert((s.pos, t));
                            if e.0.sub(s.pos).len_xz() > 1.0 {
                                *e = (s.pos, t);
                            }
                            assert!(t - e.1 < 30 * 60, "{map} {back} {size}: Bot {} steht seit einer Minute neben einem Boot bei {:?}", s.id, s.pos);
                        }
                    }
                });
            }
        }
    });
}

#[test]
fn a_ship_boat_gets_clear_of_the_bow_of_its_cruiser() {
    let (mut w, mut p, _) = assault("coast", false, 13, PRACTICE);
    let (k, c) = ship_boats(&w)[0];
    let ship = w.vehicles[c].pos;
    let landed = (0..30 * 60).find(|_| {
        p.run(&mut w, 1);
        w.vehicles[k].ferry.landed
    }).expect("kommt nirgends an");
    let at = w.vehicles[k].pos;
    assert!(at.sub(ship).len_xz() > 50.0, "nach {} s am eigenen Schiff hängen geblieben, {at:?}", landed / 30);
}

#[test]
fn bots_find_the_boat_from_the_edge_of_the_bow() {
    let w = world(Config { rotation: on("coast", false), ..quiet() });
    let (k, _) = ship_boats(&w)[0];
    // Die Mitte dieser Gitterzelle liegt schon über dem Wasser.
    let edge = v3(19.1, 2.8, 230.0);
    assert!(on_deck(&w, edge));
    let next = w.nav.to_berth(k, edge).expect("kein Weg zum Boot");
    assert!(on_deck(&w, v3(next.x, 2.8, next.z)), "der Weg führt ins Wasser: {next:?}");
}
