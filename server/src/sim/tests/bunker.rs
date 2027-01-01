//! Map Bunker: Transportflugzeug als beweglicher Einstieg, später Fallschirm, Sperrzone im untersten Geschoss.

use super::super::transport::{ALTITUDE, CABIN};
use super::super::vehicles::KIND_TRANSPORT;
use super::*;

fn plane(w: &World) -> usize {
    let k = w.transport().expect("Transportflugzeug");
    assert_eq!(w.vehicles[k].kind, KIND_TRANSPORT);
    k
}

/// Steigt über die Karte an diesem Einstiegspunkt ein.
fn deploy(w: &mut World, spawn: u8) -> Pilot {
    let id = w.enlist("A", Class::Rifle, TEAM_PLAYERS).unwrap();
    let mut p = Pilot { id, cmd: Cmd { class: Class::Rifle as u8, team: 1, ..Cmd::default() } };
    p.run(w, 2);
    p.cmd.spawn = spawn;
    p.run(w, 1);
    assert!(p.me(w).alive);
    p
}

fn press_use(w: &mut World, p: &mut Pilot) {
    p.cmd.use_ = p.cmd.use_.wrapping_add(1);
    p.run(w, 1);
}

#[test]
fn the_transport_circles_over_the_base_and_cannot_be_destroyed() {
    for back in [false, true] {
        let mut w = world(Config { rotation: on("bunker", back), ..quiet() });
        let _p = Pilot::join(&mut w, "A", Class::Rifle);
        let k = plane(&w);
        assert_eq!(w.home_of(TEAM_BOTS, k), back, "es gehört immer den Angreifern");
        let (start, mut far, mut turned, mut last) = (w.vehicles[k].pos, 0.0f32, 0.0, w.vehicles[k].yaw);
        for t in 0..30 * 36 {
            w.step();
            let v = &w.vehicles[k];
            assert!(v.alive && v.pos.y == ALTITUDE && v.in_battle_area(&w.level));
            // Die Türen links zeigen zur Mitte der Bahn.
            let left = dir_from(v.yaw + std::f32::consts::FRAC_PI_2, 0.0);
            assert!(left.x * -v.pos.x + left.z * (-50.0 - v.pos.z) > 0.0, "Takt {t}");
            // Es fliegt mit der Nase voran.
            assert!(v.vel.norm().sub(dir_from(v.yaw, 0.0)).len() < 0.1 || t < 2);
            far = far.max(v.pos.sub(start).len());
            turned += wrap_angle(v.yaw - last);
            last = v.yaw;
        }
        assert!(far > 230.0 && turned > std::f32::consts::TAU, "eine Runde dauert gut eine halbe Minute: {turned}");
        w.damage_vehicle(k, 99999.0);
        w.hit_vehicle(k, 99999.0, combat::Damage::Shell, 1, start);
        assert!(w.vehicles[k].alive && w.vehicles[k].hp == vehicles::spec(KIND_TRANSPORT).hp);
    }
}

#[test]
fn paratroopers_ride_along_and_open_their_chute_late() {
    let mut w = world(Config { rotation: on("bunker", false), ..quiet() });
    let mut p = deploy(&mut w, SPAWN_SECOND_BASE);
    let k = plane(&w);
    assert_eq!(p.me(&w).vehicle, Some((k, CABIN)));
    p.run(&mut w, 45);
    let (at, me) = (w.vehicles[k].pos, p.me(&w).pos);
    assert!(me.sub(at).len() < 4.0, "fliegt mit");
    press_use(&mut w, &mut p);
    assert!(p.me(&w).vehicle.is_none() && p.me(&w).chute);
    let (top, mut fastest, mut under, mut ticks) = (p.me(&w).pos.y, 0.0f32, 0, 0);
    while p.me(&w).chute {
        p.run(&mut w, 1);
        let me = p.me(&w);
        let above = me.pos.y - w.level.floor_at(me.pos.x, me.pos.z, me.pos.y);
        fastest = fastest.max(-me.vy);
        if me.chute && -me.vy <= CHUTE_SINK + 0.01 && ticks > 30 {
            assert!(above < CHUTE_OPEN);
            under += 1;
        }
        ticks += 1;
        assert!(ticks < 30 * 12);
    }
    assert!(top > 80.0 && fastest > 30.0, "{fastest}");
    assert!((15..30 * 4).contains(&under) && ticks < 30 * 8, "am Schirm {under}, insgesamt {ticks} Takte");
    let me = p.me(&w);
    assert!(me.alive && me.hp == 100.0 && me.vy == 0.0);
}

/// Im freien Fall öffnet die Taste zum Aussteigen den Schirm sofort; der Druck, mit dem man abspringt, zählt noch nicht.
#[test]
fn pressing_use_in_free_fall_opens_the_chute_early() {
    let mut w = world(Config { rotation: on("bunker", false), ..quiet() });
    let mut p = deploy(&mut w, SPAWN_SECOND_BASE);
    p.run(&mut w, 45);
    press_use(&mut w, &mut p);
    p.run(&mut w, 20);
    assert!(p.me(&w).chute && !p.me(&w).canopy && -p.me(&w).vy > CHUTE_SINK + 3.0, "erst im freien Fall");
    press_use(&mut w, &mut p);
    p.run(&mut w, 20);
    let high = p.me(&w).pos.y - w.level.height(p.me(&w).pos.x, p.me(&w).pos.z);
    assert!(p.me(&w).canopy && -p.me(&w).vy <= CHUTE_SINK + 0.01 && high > CHUTE_OPEN + 20.0, "{high} m");
    // Noch ein Druck schließt ihn nicht wieder.
    press_use(&mut w, &mut p);
    let mut ticks = 0;
    while p.me(&w).chute {
        assert!(-p.me(&w).vy <= CHUTE_SINK + 0.01);
        p.run(&mut w, 1);
        ticks += 1;
        assert!(ticks < 30 * 30);
    }
    assert!(ticks > 30 * 5 && p.me(&w).alive && p.me(&w).hp == 100.0);
}

#[test]
fn a_full_transport_drops_everybody_else_at_once() {
    let mut w = world(Config { rotation: on("bunker", false), ..quiet() });
    let crew: Vec<Pilot> = (0..8).map(|_| deploy(&mut w, SPAWN_SECOND_BASE)).collect();
    let aboard = crew.iter().filter(|p| p.me(&w).vehicle.is_some()).count();
    let falling = crew.iter().filter(|p| p.me(&w).chute && p.me(&w).pos.y > 60.0).count();
    assert_eq!((aboard, falling), (6, 2));
}

#[test]
fn the_door_gun_hits_the_ground_but_not_the_own_plane() {
    let mut w = world(Config { rotation: on("bunker", false), ..quiet() });
    let mut p = deploy(&mut w, SPAWN_SECOND_BASE);
    let k = plane(&w);
    p.cmd.stance = 1 << 4; // Platz 1
    p.run(&mut w, 2);
    p.cmd.stance = 0;
    assert_eq!(p.me(&w).vehicle, Some((k, 0)));
    let foe = w.enlist("B", Class::Rifle, TEAM_BOTS).unwrap();
    let j = w.index_of(foe).unwrap();
    let ground = v3(-70.0, w.level.height(-70.0, 28.0), 28.0);
    let mut hit = false;
    for _ in 0..30 * 34 {
        let s = &mut w.soldiers[j];
        (s.alive, s.pos, s.vy, s.hp) = (true, ground, 0.0, 100.0);
        let (yaw, pitch) = yaw_pitch_to(w.vehicles[k].door_pivot(0), ground.add(v3(0.0, 1.0, 0.0)));
        (p.cmd.yaw, p.cmd.pitch, p.cmd.buttons) = (yaw, pitch, BTN_FIRE);
        p.run(&mut w, 1);
        hit |= w.soldiers[j].hp < 100.0;
    }
    assert!(hit, "eine Runde lang kein Treffer");
    assert!(p.me(&w).hp == 100.0);
}

#[test]
fn a_door_gunner_can_be_shot_through_the_open_door() {
    let mut w = world(Config { rotation: on("bunker", false), ..quiet() });
    let mut p = deploy(&mut w, SPAWN_SECOND_BASE);
    let k = plane(&w);
    let hurt = |w: &mut World, i: usize, at: V3| {
        let left = dir_from(w.vehicles[k].yaw + std::f32::consts::FRAC_PI_2, 0.0);
        let origin = at.add(left.scale(30.0)).add(v3(0.0, -6.0, 0.0));
        let dir = at.sub(origin).norm();
        w.fire(combat::Shot { shooter: 0, team: TEAM_BOTS, origin, dir, range: 60.0, damage: 10.0, rewind: 0.0, vehicle_damage: 10.0, kind: combat::Damage::Bullet });
        100.0 - w.soldiers[i].hp
    };
    let i = p.i(&w);
    let chest = w.soldiers[i].pos.add(v3(0.0, 0.7, 0.0));
    assert_eq!(hurt(&mut w, i, chest), 0.0, "Springer sitzen hinter der Wand");
    p.cmd.stance = 1 << 4;
    p.run(&mut w, 1);
    let chest = w.soldiers[i].pos.add(v3(0.0, 1.35, 0.0));
    assert!(hurt(&mut w, i, chest) > 0.0);
}

#[test]
fn only_the_lowest_floor_is_forbidden_to_attackers() {
    let mut w = world(Config { rotation: on("bunker", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let i = p.i(&w);
    for (y, deadly) in [(8.5, false), (14.0, false), (20.0, false), (3.0, true)] {
        w.soldiers[i].pos = v3(2.0, w.level.floor_at(2.0, -30.5 - if y == 3.0 { 6.0 } else { 0.0 }, y), -30.5 - if y == 3.0 { 6.0 } else { 0.0 });
        w.soldiers[i].vy = 0.0;
        assert_eq!(p.me(&w).pos.y, y);
        p.run(&mut w, 30 * 9);
        assert_eq!(p.me(&w).alive, !deadly, "Höhe {y}");
    }
    // Wer dort beginnt, darf dort sein.
    let mut w = world(Config { rotation: on("bunker", true), ..quiet() });
    let mut p = deploy(&mut w, SPAWN_BASE);
    assert_eq!(p.me(&w).pos.y, 3.0);
    p.run(&mut w, 30 * 10);
    assert!(p.me(&w).alive);
}

/// 1 gegen 63 muss gehen: Beide Basen haben 63 eigene Plätze.
#[test]
fn both_bases_hold_sixty_three() {
    for back in [false, true] {
        let mut w = world(Config { players: 64, team_one: 63, bots: false, rotation: on("bunker", back), ..Config::default() });
        let crowd: Vec<Pilot> = (0..63).map(|_| deploy(&mut w, SPAWN_BASE)).collect();
        for (n, a) in crowd.iter().enumerate() {
            for b in &crowd[n + 1..] {
                assert!(a.me(&w).pos.sub(b.me(&w).pos).len() > 1.0, "zwei am selben Platz");
            }
        }
    }
}

#[test]
fn the_restricted_zone_leads_to_both_floors_and_the_yard() {
    let w = world(Config { rotation: on("bunker", false), ..quiet() });
    let l = &w.level;
    let hall = l.guards.iter().position(|g| g.stage == 3 && g.y == 8.5).unwrap();
    let gallery = l.guards.iter().position(|g| g.stage == 3 && g.y == 14.0).unwrap();
    let gate = l.guards.iter().position(|g| g.stage == 0).unwrap();
    for s in l.bot_base.iter().filter(|s| !s.second_base) {
        let way = |g: usize| w.nav.distance(g, v3(s.x, s.y, s.z)).unwrap_or(f32::MAX);
        assert!(way(hall) < 90.0 && way(gallery) < 125.0 && way(gate) < 260.0, "{} {}: {} {} {}", s.x, s.z, way(hall), way(gallery), way(gate));
    }
}

#[test]
fn some_attacking_bots_come_by_air_and_get_out_again() {
    let mut w = world(Config { players: 40, team_one: 1, capture_secs: 600.0, difficulty: NORMAL, rotation: on("bunker", true), ..Config::default() });
    let _p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = plane(&w);
    let (mut flew, mut landed) = (std::collections::HashSet::new(), std::collections::HashSet::new());
    for t in 0..30 * 100 {
        // Ausfälle, damit Nachschub kommt.
        if t % 40 == 0 && t < 30 * 40 {
            if let Some(i) = (0..w.soldiers.len()).find(|i| w.soldiers[*i].alive && w.soldiers[*i].bot.is_some() && w.soldiers[*i].vehicle.is_none() && !flew.contains(&w.soldiers[*i].id)) {
                w.kill(i, 0);
                (w.soldiers[i].down_t, w.soldiers[i].respawn_t) = (0.0, 0.5); // sonst helfen ihm die Sanitäter auf
            }
        }
        w.step();
        for s in &w.soldiers {
            if s.vehicle.is_some_and(|v| v.0 == k) {
                assert!(s.team == TEAM_BOTS && s.bot.is_some());
                flew.insert(s.id);
            } else if flew.contains(&s.id) && s.alive && !s.chute && s.pos.y < 40.0 {
                landed.insert(s.id);
            }
        }
    }
    assert!(flew.len() >= 3 && landed.len() * 2 >= flew.len(), "{} geflogen, {} gelandet", flew.len(), landed.len());
}

#[test]
fn the_bunker_is_lit_at_night_and_the_field_is_not() {
    let w = world(Config { rotation: on("bunker", false), ..quiet() });
    assert!(w.lit(v3(0.0, 8.5, -50.0)) && w.lit(v3(20.0, 3.0, -50.0)));
    assert!(w.lit(v3(-124.0, 20.0, -40.0)) && !w.lit(v3(0.0, w.level.height(0.0, 150.0), 150.0)));
}
