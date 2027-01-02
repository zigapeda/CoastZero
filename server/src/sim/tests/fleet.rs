//! Landung mit Unterstützung von See: Bots am Steuer des Kreuzers, Strand als Brückenkopf, Scharfschützen an Deck, Taktikwechsel.

use super::*;
use crate::sim::assault::Tactic;
use crate::sim::goals::Goal;

const LANDINGS: [&str; 3] = ["coast", "insel", "insel_konzept"];

/// `size` Bots gegen `size` Bots; der Mensch steht beim Team `side` und stört nirgends.
fn landing(map: &str, size: usize, side: u8) -> (World, Pilot) {
    let mut w = world(Config { players: size * 2 + 1, team_one: size + (side == TEAM_PLAYERS) as usize, bots: true, difficulty: NORMAL, rotation: on(map, false), ..base() });
    let id = w.add_human_to("A", Class::Rifle, side).unwrap();
    let mut p = Pilot { id, cmd: Cmd::default() };
    p.run(&mut w, 1);
    (w, p)
}

fn captain(w: &World, k: usize) -> Option<usize> {
    w.vehicles[k].seats[0].and_then(|id| w.index_of(id)).filter(|i| w.soldiers[*i].bot.is_some())
}

fn cruiser(w: &World) -> usize {
    w.vehicles.iter().position(|v| v.kind == vehicles::KIND_CRUISER).unwrap()
}

/// Lässt die Runde laufen, bis ein Bot an einem Kreuzer sitzt.
fn await_captain(w: &mut World) -> usize {
    for _ in 0..30 * 40 {
        w.step();
        if let Some(k) = (0..w.vehicles.len()).find(|k| w.vehicles[*k].kind == vehicles::KIND_CRUISER && captain(w, *k).is_some()) {
            return k;
        }
    }
    panic!("kein Bot am Steuer eines Kreuzers");
}

#[test]
fn bots_shell_the_shore_from_a_cruiser_without_a_human_captain() {
    for map in LANDINGS {
        let (mut w, _p) = landing(map, 8, TEAM_BOTS);
        let k = await_captain(&mut w);
        let berth = w.vehicles[k].pos;
        let (mut salvos, mut last) = (0, 0);
        for _ in 0..30 * 60 {
            w.step();
            for e in w.events.iter().filter(|e| e.tick == w.tick && e.kind == EV_SHOT && e.b == vehicles::SHOT_NAVAL && e.tick != last) {
                salvos += 1;
                assert!((0..w.round.stages).any(|g| {
                    let o = &w.level.objectives[g];
                    (o.x - e.to.x).hypot(o.z - e.to.z) < 100.0
                }), "{map}: Salve ins Leere bei {:?}", e.to);
            }
            last = w.tick;
        }
        assert!(salvos >= 3, "{map}: nur {salvos} Salven");
        assert!(w.vehicles[k].pos.sub(berth).len() < 1.0, "{map}: der Kreuzer bleibt am Liegeplatz");
    }
}

#[test]
fn a_human_takes_the_helm_from_a_bot_but_only_on_a_cruiser() {
    let (mut w, mut p) = landing("coast", 8, TEAM_PLAYERS);
    let k = await_captain(&mut w);
    let bot = w.soldiers[captain(&w, k).unwrap()].id;
    let at = w.vehicles[k].flat_world(vehicles::CRUISER_HELM);
    p.place(&mut w, at.x, at.z);
    let i = p.i(&w);
    w.toggle_vehicle(i);
    assert_eq!(w.soldiers[i].vehicle, Some((k, 0)), "sitzt nicht am Steuer");
    let b = w.index_of(bot).unwrap();
    assert!(w.soldiers[b].alive && w.soldiers[b].vehicle.is_none(), "der Bot sitzt noch");
    // Solange ein Mensch steuert, bleibt er es.
    p.run(&mut w, 30 * 30);
    assert_eq!(p.me(&w).vehicle, Some((k, 0)));
    // Von der Flak ans Steuer: Auch dann macht ein Bot Platz.
    w.change_seat(i, 1);
    let helm = w.vehicles[k].flat_world(vehicles::CRUISER_HELM);
    let b = (0..w.soldiers.len()).find(|n| w.soldiers[*n].bot.is_some() && w.soldiers[*n].team == TEAM_PLAYERS && w.soldiers[*n].alive && w.soldiers[*n].vehicle.is_none()).unwrap();
    w.soldiers[b].pos = v3(helm.x, w.vehicles[k].pos.y, helm.z);
    assert!(w.board_vehicle(b, k));
    assert_eq!(w.soldiers[b].vehicle, Some((k, 0)));
    w.change_seat(i, 0);
    assert_eq!((w.soldiers[i].vehicle, w.soldiers[b].vehicle), (Some((k, 0)), None));

    // Im Panzer behält der Bot seinen Platz.
    let t = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_TANK && v.alive && !v.occupied()).unwrap();
    w.soldiers[b].pos = w.vehicles[t].pos;
    assert!(w.board_vehicle(b, t));
    w.vacate_seat(i);
    w.soldiers[i].pos = w.vehicles[t].pos;
    w.board_vehicle(i, t);
    assert_eq!(w.soldiers[b].vehicle, Some((t, 0)), "nur am Kreuzer fliegt ein Bot raus");
}

#[test]
fn after_the_beach_falls_bots_come_back_ashore_and_only_a_few_at_sea() {
    for map in LANDINGS {
        let (mut w, _p) = landing(map, 16, TEAM_BOTS);
        let beach = w.level.outposts[0];
        past_the_beach(&mut w);
        let crew: Vec<u8> = w.soldiers.iter().filter(|s| s.bot.is_some() && s.team == TEAM_PLAYERS).map(|s| s.id).collect();
        for id in &crew {
            let i = w.index_of(*id).unwrap();
            w.kill(i, 0);
            w.soldiers[i].respawn_t = 0.0;
        }
        let (mut ashore, mut afloat) = (0, 0);
        let mut back = std::collections::HashSet::new();
        for _ in 0..30 * 30 {
            w.step();
            for id in &crew {
                let i = w.index_of(*id).unwrap();
                if w.soldiers[i].alive && back.insert(*id) {
                    let o = &w.level.objectives[beach];
                    let (x, z) = (w.soldiers[i].pos.x, w.soldiers[i].pos.z);
                    if (x - o.x).hypot(z - o.z) < o.radius + 12.0 { ashore += 1 } else { assert!(w.at_sea(i), "{map}: bei {x} {z}"); afloat += 1 }
                }
            }
        }
        assert!(ashore >= 10 && (1..=4).contains(&afloat), "{map}: {ashore} am Strand, {afloat} auf See");
    }
}

#[test]
fn defenders_leave_the_exposed_beach_to_a_few() {
    for map in LANDINGS {
        let (mut w, p) = landing(map, 16, TEAM_BOTS);
        let beach = w.level.outposts[0];
        let there = |w: &World| (0..w.soldiers.len()).filter(|i| w.soldiers[*i].team == TEAM_BOTS && w.soldiers[*i].bot.as_ref().is_some_and(|b| b.stage == beach)).collect::<Vec<_>>();
        let garrison = there(&w);
        assert!((1..=5).contains(&garrison.len()), "{map}: {} am Strand", garrison.len());
        let o = w.level.objectives[beach].clone();
        let gap = |at: V3| (at.x - o.x).hypot(at.z - o.z);
        assert!(gap(p.me(&w).pos) > 40.0, "{map}: Ein Mensch beginnt nicht ungefragt am Strand");
        for i in garrison {
            let id = w.soldiers[i].id;
            w.kill(i, 0);
            (w.soldiers[i].respawn_t, w.soldiers[i].down_t) = (0.0, 0.0);
            w.reinforce_cd = Default::default();
            w.step();
            let i = w.index_of(id).unwrap();
            assert_ne!(w.soldiers[i].bot.as_ref().unwrap().stage, beach, "{map}: steigt wieder am Strand ein");
        }
    }
}

/// Hinter Mauer und Felsen ist man vom Land aus kaum zu treffen, von den Schiffen aus schon.
#[test]
fn the_beach_shelters_from_the_land_but_not_from_the_sea() {
    for map in LANDINGS {
        let w = world(Config { rotation: on(map, false), ..quiet() });
        let beach = w.level.outposts[0];
        let posts: Vec<V3> = w.level.guards.iter().filter(|g| g.stage == beach).map(|g| v3(g.x, g.y + 1.1, g.z)).collect();
        let land: Vec<V3> = w.level.guards.iter().filter(|g| g.stage != beach).map(|g| v3(g.x, g.y + EYE, g.z)).collect();
        let sea: Vec<V3> = w.vehicles.iter().filter(|v| v.kind == vehicles::KIND_CRUISER).map(|v| v.pos.add(v3(0.0, vehicles::CRUISER_EYE, 0.0))).collect();
        let seen = |p: &V3, from: &[V3]| from.iter().filter(|f| f.sub(*p).len() < 250.0 && w.level.line_of_sight(**f, *p)).count();
        let exposed: usize = posts.iter().map(|p| seen(p, &land)).sum();
        assert!(exposed * 12 < posts.len() * land.len(), "{map}: {exposed} freie Sichtlinien vom Land");
        let open = posts.iter().filter(|p| seen(p, &sea) > 0).count();
        assert!(open * 3 >= posts.len() * 2, "{map}: nur {open} Plätze vom Kreuzer aus zu sehen");
    }
}

#[test]
fn a_sniper_on_deck_hits_the_shore() {
    let (mut w, _p) = landing("coast", 8, TEAM_BOTS);
    let deck = w.level.base(TEAM_PLAYERS).iter().copied().find(|p| p.second_base).unwrap();
    let i = w.soldiers.iter().position(|s| s.bot.is_some() && s.team == TEAM_PLAYERS && s.class == Class::Sniper).unwrap();
    let id = w.soldiers[i].id;
    let foe = w.soldiers.iter().find(|s| s.bot.is_some() && s.team == TEAM_BOTS).unwrap().id;
    w.soldiers.retain(|s| s.id == id || s.id == foe || s.human.is_some());
    (w.cfg.players, w.cfg.team_one) = (w.soldiers.len(), 1);
    let (i, f) = (w.index_of(id).unwrap(), w.index_of(foe).unwrap());
    // Außen an der landseitigen Reling, mit freiem Blick zum Strand
    w.soldiers[i].pos = v3(deck.x + 12.0, deck.y, deck.z - 12.0);
    assert!(w.at_sea(i));
    let o = w.level.objectives[w.level.outposts[0]].clone();
    let at = v3(o.x + 12.0, w.level.height(o.x + 12.0, o.z + 8.0), o.z + 8.0);
    assert!(w.deck_marksman(i) && w.stays_on_deck(i), "bleibt an Deck");
    let mut hit = false;
    for _ in 0..30 * 40 {
        if let Some(f) = w.index_of(foe) {
            w.soldiers[f].pos = at;
        }
        w.step();
        hit |= w.index_of(foe).is_none_or(|f| !w.soldiers[f].alive || w.soldiers[f].hp < 100.0);
    }
    assert!(w.soldiers[i].pos.sub(w.soldiers[f].pos).len() > 100.0);
    assert!(hit, "kein Treffer vom Schiff aus");
}

#[test]
fn distance_and_the_bulwark_save_the_landing_party() {
    let gun = weapon(Class::Sniper);
    assert_eq!(gun.power_at(130.0), 1.0);
    assert!(gun.damage * gun.power_at(200.0) < 80.0 && gun.damage * gun.power_at(300.0) < 40.0);
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let boat = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_BOAT).unwrap();
    let at = w.vehicles[boat].pos;
    for seated in [false, true] {
        let i = p.i(&w);
        w.soldiers[i].hp = 100.0;
        if seated {
            w.vehicles[boat].seats[0] = Some(p.id);
            w.settle(i, boat, 0);
            w.carry_crew(boat);
        } else {
            p.place(&mut w, 0.0, 60.0);
        }
        let head = w.soldiers[i].head();
        let from = head.add(if seated { v3(0.0, 6.0, 3.0) } else { v3(0.0, 0.5, 4.0) });
        w.fire(combat::Shot { shooter: 0, team: TEAM_BOTS, origin: from, dir: head.sub(from).norm(), range: 30.0, damage: 20.0, rewind: 0.0, vehicle_damage: 0.0, kind: combat::Damage::Bullet });
        let lost = 100.0 - w.soldiers[i].hp;
        assert!(if seated { (15.0..25.0).contains(&lost) } else { lost > 30.0 }, "im Boot {seated} bei {at:?}: {lost}");
    }
}

#[test]
fn a_stalled_landing_changes_its_tactic_and_all_go_for_one_goal() {
    let (mut w, _p) = landing("insel", 16, TEAM_BOTS);
    past_the_beach(&mut w);
    let mut tried = std::collections::HashSet::new();
    for _ in 0..30 * 320 {
        w.step();
        // Nichts gelingt: Jede Leiste bleibt beim Verteidiger.
        for k in 0..w.round.stages {
            if w.round.is_open(k) {
                w.round.progress[k] = 0.0;
            }
        }
        tried.insert(format!("{:?}", w.assault.tactic));
    }
    assert!(tried.len() >= 3, "nur {tried:?}");
    w.assault.tactic = Tactic::Focus;
    let k = (0..w.round.stages).find(|k| w.round.is_open(*k)).unwrap();
    w.assault.focus = Some(k);
    for s in w.soldiers.iter_mut().filter(|s| s.team == TEAM_PLAYERS) {
        if let Some(b) = s.bot.as_mut() {
            b.goal = Goal::Position;
        }
    }
    w.raid_cd = [0.0; 2];
    for _ in 0..30 * 12 {
        (w.assault.tactic, w.assault.focus) = (Tactic::Focus, Some(k)); // sonst wechselt sie mitten im Versuch
        w.step();
    }
    let others = w.soldiers.iter().filter(|s| s.alive && s.team == TEAM_PLAYERS).filter_map(|s| s.bot.as_ref()).filter(|b| matches!(b.goal, Goal::Capture(g) if g != k)).count();
    assert!(others <= 1, "{others} gehen woandershin");
    let squads = w.soldiers.iter().filter(|s| s.bot.as_ref().is_some_and(|b| b.goal == Goal::Capture(k))).count();
    assert!(squads >= 3, "nur {squads} gehen auf den Schwerpunkt");
}

/// Was auf einer Map gelernt wurde, gilt für die nächste Runde dort, aber nicht für die nächste Map.
#[test]
fn lessons_stay_with_the_map() {
    let rotation = [on("coast", false), on("insel", false)].concat();
    let mut w = World::new(Config { players: 8, team_one: 4, rotation, ..Config::default() });
    w.assault.tries = [3, 1, 2, 1];
    w.restart_round();
    assert_eq!(w.assault.tries, [3, 1, 2, 1]);
    w.next_round();
    assert_eq!(w.assault.tries, [0; 4]);
}

/// Hängt den Menschen `p` in einem Hubschrauber 45 m neben und 30 m über `at` in die Luft.
fn hover(w: &mut World, p: &Pilot, at: V3) -> usize {
    let t = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_HELI).unwrap();
    let i = p.i(w);
    let v = &mut w.vehicles[t];
    (v.alive, v.hp, v.vel) = (true, v.hp.max(200.0), v3(0.0, 0.0, 0.0));
    v.pos = at.add(v3(20.0, 30.0, -40.0));
    v.seats[0] = Some(p.id);
    w.soldiers[i].vehicle = Some((t, 0));
    w.soldiers[i].alive = true;
    t
}

fn flak_crew(w: &World) -> usize {
    w.vehicles.iter().filter(|v| v.kind == vehicles::KIND_CRUISER).map(|v| v.seats[1..].iter().flatten().count()).sum::<usize>()
        + w.vehicles.iter().filter(|v| v.kind == vehicles::KIND_AA && v.occupied()).count()
}

#[test]
fn bots_man_the_ships_flak_only_while_an_enemy_flies() {
    for map in LANDINGS {
        let (mut w, mut p) = landing(map, 16, TEAM_BOTS);
        // Niemand fliegt: Die Flak bleibt leer. Die Maschinen stehen dafür am Boden fest.
        let grounded = |w: &mut World| for v in w.vehicles.iter_mut().filter(|v| matches!(v.kind, vehicles::KIND_HELI | vehicles::KIND_PLANE)) {
            v.alive = false;
        };
        for _ in 0..30 * 20 {
            grounded(&mut w);
            p.run(&mut w, 1);
            assert_eq!(flak_crew(&w), 0, "{map}: Flak ohne Flugzeug besetzt");
        }
        let ship = w.vehicles[cruiser(&w)].pos;
        let (mut most, mut lost) = (0, 0.0);
        for _ in 0..30 * 30 {
            grounded(&mut w);
            let t = hover(&mut w, &p, ship);
            let before = w.vehicles[t].hp;
            p.run(&mut w, 1);
            lost += (before - w.vehicles[t].hp).max(0.0);
            most = most.max(flak_crew(&w));
        }
        assert!(most >= 1, "{map}: niemand an der Flak");
        assert!(lost > 100.0, "{map}: nur {lost} Schaden");
        let i = p.i(&w);
        w.vacate_seat(i);
        for _ in 0..30 * 15 {
            grounded(&mut w);
            p.run(&mut w, 1);
        }
        assert_eq!(flak_crew(&w), 0, "{map}: bleibt ohne Flugzeug an der Flak");
    }
}

#[test]
fn a_human_gets_a_flak_seat_from_a_bot() {
    let (mut w, mut p) = landing("coast", 8, TEAM_PLAYERS);
    let k = cruiser(&w);
    let at = w.vehicles[k].flat_world(vehicles::CRUISER_HELM);
    p.place(&mut w, at.x, at.z);
    let i = p.i(&w);
    assert!(w.board_vehicle(i, k));
    let b = (0..w.soldiers.len()).find(|n| w.soldiers[*n].bot.is_some() && w.soldiers[*n].team == TEAM_PLAYERS && w.soldiers[*n].vehicle.is_none()).unwrap();
    w.vehicles[k].seats[2] = Some(w.soldiers[b].id);
    w.settle(b, k, 2);
    w.change_seat(i, 2);
    assert_eq!((w.soldiers[i].vehicle, w.soldiers[b].vehicle), (Some((k, 2)), None));
}

/// Ist der Strand genommen, bleibt niemand auf den Schiffen: Wer dort etwas zu tun hatte, rückt danach nach.
#[test]
fn nobody_stays_aboard_once_the_beach_is_taken() {
    for map in LANDINGS {
        let (mut w, _p) = landing(map, 16, TEAM_BOTS);
        past_the_beach(&mut w);
        let mut aboard: std::collections::HashMap<u8, u32> = Default::default();
        let mut longest = 0;
        for _ in 0..30 * 240 {
            w.step();
            if !w.round.playing() {
                break;
            }
            for i in 0..w.soldiers.len() {
                let s = &w.soldiers[i];
                let ship = s.vehicle.is_some_and(|(k, _)| w.vehicles[k].kind == vehicles::KIND_CRUISER) || w.at_sea(i);
                let t = aboard.entry(s.id).or_default();
                *t = if s.bot.is_some() && s.team == TEAM_PLAYERS && s.alive && ship { *t + 1 } else { 0 };
                longest = longest.max(*t / 30);
            }
        }
        println!("{map}: längstens {longest} s an Bord");
        assert!(longest < 150, "{map}: einer bleibt {longest} s an Bord");
    }
}

#[test]
fn attackers_try_different_tactics_on_every_assault_map() {
    std::thread::scope(|s| for map in ["bunker", "hafen", "staudamm", "silo"] {
        s.spawn(move || {
            let (mut w, _p) = landing(map, 12, TEAM_BOTS);
            let mut tried = std::collections::HashSet::new();
            for _ in 0..30 * 320 {
                w.step();
                for k in (0..w.round.stages).filter(|k| w.round.is_open(*k)).collect::<Vec<_>>() {
                    w.round.progress[k] = 0.0;
                }
                tried.insert(format!("{:?}", w.assault.tactic));
            }
            assert!(tried.len() == 3 && !tried.contains("Barrage"), "{map}: {tried:?}");
        });
    });
}
