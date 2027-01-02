//! Marken: wer sie sieht und wann sie verschwinden.

use super::*;
use crate::sim::pings::*;

fn mark(p: &mut Pilot, w: &mut World, kind: u8, at: V3) {
    p.cmd.ping = p.cmd.ping.wrapping_add(1);
    (p.cmd.ping_kind, p.cmd.ping_at) = (kind, at);
    p.run(w, 2);
}

/// (Art, Rufer) aller Marken, die jemand sieht.
fn sees(w: &mut World, id: u8) -> Vec<(u8, u8)> {
    seen(w, id).pings.iter().map(|p| (p.1, p.2)).collect()
}

/// Setzt jemanden ans Steuer des ersten Fahrzeugs dieser Art.
fn drive(w: &mut World, id: u8, kind: u8) {
    let (i, v) = (w.index_of(id).unwrap(), w.vehicles.iter().position(|v| v.kind == kind && v.alive).unwrap());
    w.soldiers[i].vehicle = Some((v, 0));
}

/// Fünf Leute zu Fuß auf der Küste, der letzte beim Gegner.
fn squad(w: &mut World) -> Vec<Pilot> {
    let mut all: Vec<Pilot> = ["Rufer", "Pilot", "Panzer", "Kreuzer", "Gegner"].iter().map(|n| Pilot::join(w, n, Class::Rifle)).collect();
    all[4].cmd.team = 2;
    all[4].run(w, 5);
    assert_eq!(all[4].me(w).team, TEAM_BOTS);
    for (n, kind) in [(1, vehicles::KIND_HELI), (2, vehicles::KIND_TANK), (3, vehicles::KIND_CRUISER)] {
        let id = all[n].id;
        // Nicht jede Map hat alles: Das Fahrzeug bekommt hier die passende Art.
        if !w.vehicles.iter().any(|v| v.kind == kind && v.alive) {
            let v = w.vehicles.iter().rposition(|v| v.alive && v.kind == vehicles::KIND_BOAT).unwrap();
            w.vehicles[v].kind = kind;
        }
        drive(w, id, kind);
    }
    all
}

#[test]
fn a_ping_reaches_only_the_fitting_crew() {
    let mut w = world(quiet());
    let mut all = squad(&mut w);
    let at = v3(12.0, 3.0, 40.0);
    for (kind, reader) in [(PING_AIR, 1), (PING_TANK, 2), (PING_CRUISER, 3)] {
        w.pings.clear();
        mark(&mut all[0], &mut w, kind, at);
        let caller = all[0].id;
        for n in 0..5 {
            let want = if n == 0 || n == reader { vec![(kind, caller)] } else { vec![] };
            assert_eq!(sees(&mut w, all[n].id), want, "Art {kind}, Mitspieler {n}");
        }
        let got = seen(&mut w, all[reader].id).pings[0].3;
        assert!(got.sub(at).len() < 0.05, "{got:?}");
    }
    // Wer aussteigt, sieht sie nicht mehr.
    let i = w.index_of(all[3].id).unwrap();
    w.soldiers[i].vehicle = None;
    assert!(sees(&mut w, all[3].id).is_empty());
}

#[test]
fn a_new_ping_replaces_the_old_one_of_its_kind_and_all_expire() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    mark(&mut p, &mut w, PING_AIR, v3(0.0, 0.0, 10.0));
    mark(&mut p, &mut w, PING_TANK, v3(0.0, 0.0, 20.0));
    assert_eq!(w.pings.len(), 1, "zu schnell hintereinander");
    p.run(&mut w, 35);
    mark(&mut p, &mut w, PING_TANK, v3(0.0, 0.0, 20.0));
    p.run(&mut w, 35);
    mark(&mut p, &mut w, PING_AIR, v3(0.0, 0.0, 30.0));
    let mut kinds: Vec<_> = w.pings.iter().map(|p| (p.kind, p.pos.z)).collect();
    kinds.sort_by_key(|k| k.0);
    assert_eq!(kinds, [(PING_AIR, 30.0), (PING_TANK, 20.0)]);
    p.run(&mut w, (PING_SECS * TICK_RATE as f32) as usize);
    assert!(w.pings.is_empty());
}

#[test]
fn bad_pings_are_ignored() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    mark(&mut p, &mut w, 0, V3::default());
    mark(&mut p, &mut w, 9, V3::default());
    let far = w.level.xmax + 5.0;
    mark(&mut p, &mut w, PING_AIR, v3(far, 0.0, 0.0));
    assert!(w.pings.is_empty());
    // Gefallene rufen nicht um Feuer; für sie gibt es den Sanitäter.
    let i = w.index_of(p.id).unwrap();
    w.kill(i, p.id);
    mark(&mut p, &mut w, PING_AIR, V3::default());
    assert!(w.pings.is_empty());
}

#[test]
fn pings_vanish_with_their_caller_and_the_round() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let mut q = Pilot::join(&mut w, "B", Class::Rifle);
    mark(&mut p, &mut w, PING_AIR, V3::default());
    mark(&mut q, &mut w, PING_AIR, V3::default());
    assert_eq!(w.pings.len(), 2);
    p.cmd.team = 2;
    p.run(&mut w, 3);
    assert_eq!(w.pings.len(), 1, "der Gegner bekäme sie sonst zu sehen");
    w.remove_human(q.id);
    assert!(w.pings.is_empty());
    p.run(&mut w, 35);
    let i = w.index_of(p.id).unwrap();
    w.place_ping(i, PING_AIR, V3::default());
    assert_eq!(w.pings.len(), 1);
    w.restart_round();
    assert!(w.pings.is_empty());
}

/// Der Blick eines Gefallenen dreht seine liegende Figur nicht.
#[test]
fn the_fallen_look_around_without_turning_their_body() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    p.cmd.yaw = 1.0;
    p.run(&mut w, 2);
    let i = w.index_of(p.id).unwrap();
    w.kill(i, p.id);
    p.cmd.yaw = -2.0;
    p.run(&mut w, 5);
    assert_eq!(p.me(&w).yaw, 1.0);
}

#[test]
fn a_reserved_place_keeps_its_ping_until_it_is_given_away() {
    let mut w = world(quiet());
    let mut all = squad(&mut w);
    let (caller, pilot) = (all[0].id, all[1].id);
    mark(&mut all[0], &mut w, PING_AIR, v3(12.0, 3.0, 40.0));
    w.park(caller);
    assert_eq!(sees(&mut w, pilot), [(PING_AIR, caller)]);
    w.forget_parked(caller);
    assert!(sees(&mut w, pilot).is_empty(), "die Nummer kann nun jemand anderem gehören");
}

/// Ein Mensch im Team der Bots und zwei Bots dieser Klasse, 14 und 24 m entfernt.
fn calling(class: Class) -> (World, Pilot, [usize; 2]) {
    let mut w = world(quiet());
    let id = w.add_human_to("A", Class::Engineer, TEAM_BOTS).unwrap();
    let mut p = Pilot { id, cmd: Cmd { class: Class::Engineer as u8, team: 2, ..Cmd::default() } };
    p.run(&mut w, 2);
    let near = bot_of(&mut w, class, -40.0, 46.0);
    let far = mate_of(&mut w, near, 0.0);
    for (i, z) in [(near, 46.0), (far, 36.0)] {
        let at = v3(-40.0, w.level.height(-40.0, z), z);
        let s = &mut w.soldiers[i];
        s.class = class;
        s.equip();
        (s.pos, s.ability_cd) = (at, 0.0);
    }
    p.place(&mut w, -40.0, 60.0);
    assert!(p.me(&w).alive && p.me(&w).team == TEAM_BOTS);
    (w, p, [near, far])
}

fn called(w: &World, i: usize) -> bool {
    w.soldiers[i].bot.as_ref().unwrap().called
}

#[test]
fn a_call_for_ammo_brings_only_the_nearest_rifleman() {
    let (mut w, mut p, [near, far]) = calling(Class::Rifle);
    let i = p.i(&w);
    w.soldiers[i].reserve = [60, 12];
    w.soldiers[i].charges[1] = 0;
    mark(&mut p, &mut w, PING_AMMO, V3::default());
    assert_eq!((called(&w, near), called(&w, far)), (true, false));
    assert_eq!(sees(&mut w, p.id), [(PING_AMMO, p.id)], "der Rufer sieht, wer kommt");
    // Noch ein Ruf schickt keinen zweiten.
    p.run(&mut w, 35);
    mark(&mut p, &mut w, PING_AMMO, V3::default());
    assert!(!called(&w, far));
    let mut secs = 0;
    while w.devices.is_empty() && secs < 12 {
        p.run(&mut w, 30);
        secs += 1;
    }
    assert_eq!(w.devices.iter().map(|d| (d.kind, d.owner)).collect::<Vec<_>>(), [(gear::DEV_AMMO, w.soldiers[near].id)]);
    assert!(w.pings.is_empty() && !called(&w, near) && !called(&w, far));
    p.run(&mut w, 30 * 4);
    assert!(p.me(&w).reserve[0] > 60 && p.me(&w).charges[1] == 1, "die Kiste steht in Reichweite");
}

#[test]
fn another_medic_takes_over_when_the_first_one_falls() {
    let (mut w, mut p, [near, far]) = calling(Class::Medic);
    mark(&mut p, &mut w, PING_HEAL, V3::default());
    assert!(w.pings.is_empty(), "gesund ruft niemand");
    let i = p.i(&w);
    w.soldiers[i].hp = 75.0; // von sich aus käme erst ab 70 jemand
    mark(&mut p, &mut w, PING_HEAL, V3::default());
    assert_eq!((called(&w, near), called(&w, far)), (true, false));
    w.kill(near, 0);
    w.soldiers[near].down_t = 0.0; // sonst belebt ihn der andere zuerst wieder
    p.run(&mut w, 35);
    assert!(called(&w, far));
    p.run(&mut w, 30 * 11);
    assert_eq!(p.me(&w).hp, 100.0);
    assert!(w.pings.is_empty() && !called(&w, far));
}

#[test]
fn nobody_comes_from_the_other_team_or_too_far_away() {
    let (mut w, mut p, [near, far]) = calling(Class::Rifle);
    for i in [near, far] {
        w.soldiers[i].pos.z -= CALL_RANGE;
    }
    let i = p.i(&w);
    w.soldiers[i].reserve[0] = 0;
    mark(&mut p, &mut w, PING_AMMO, V3::default());
    assert!(!called(&w, near) && !called(&w, far));
    assert!(sees(&mut w, p.id).is_empty(), "ohne Helfer keine Marke");
    let mut q = Pilot::join(&mut w, "B", Class::Engineer);
    let at = w.soldiers[near].pos;
    q.place(&mut w, at.x, at.z + 12.0);
    w.pings.clear();
    let i = q.i(&w);
    w.soldiers[i].reserve[0] = 0;
    mark(&mut q, &mut w, PING_AMMO, V3::default());
    assert!(!called(&w, near) && !called(&w, far));
}

/// Der Gerufene kehrt um, sobald ihn niemand mehr braucht.
#[test]
fn a_helper_turns_back_when_the_caller_is_supplied_or_drives_off() {
    let (mut w, mut p, [near, _]) = calling(Class::Rifle);
    mark(&mut p, &mut w, PING_AMMO, V3::default());
    assert!(w.pings.is_empty() && !called(&w, near), "mit voller Munition ruft niemand");
    let i = p.i(&w);
    w.soldiers[i].reserve[0] = 0;
    mark(&mut p, &mut w, PING_AMMO, V3::default());
    assert!(called(&w, near));
    w.soldiers[i].resupply(true);
    p.run(&mut w, 2);
    assert!(w.pings.is_empty() && !called(&w, near) && w.devices.is_empty());

    let (mut w, mut p, [near, _]) = calling(Class::Medic);
    let i = p.i(&w);
    w.soldiers[i].hp = 75.0;
    mark(&mut p, &mut w, PING_HEAL, V3::default());
    assert!(called(&w, near));
    let k = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_TANK && v.alive).unwrap();
    w.vehicles[k].pos = w.soldiers[i].pos;
    assert!(w.board_vehicle(i, k));
    p.run(&mut w, 2);
    assert!(w.pings.is_empty() && !called(&w, near));
}

/// Wem die Patronen ausgehen, dem stellt ein Schütze in der Nähe auch ungefragt eine Kiste hin.
#[test]
fn a_rifleman_supplies_a_teammate_who_runs_dry() {
    let (mut w, mut p, _) = calling(Class::Rifle);
    p.run(&mut w, 30 * 2);
    assert!(w.devices.is_empty());
    let i = p.i(&w);
    w.soldiers[i].reserve[0] = 0;
    let at = w.soldiers[i].pos;
    for s in w.soldiers.iter_mut().filter(|s| s.bot.is_some()) {
        s.pos = v3(at.x, at.y, at.z - 8.0);
    }
    p.run(&mut w, 30 * 6);
    assert_eq!(w.devices.iter().filter(|d| d.kind == gear::DEV_AMMO).count(), 1, "eine Kiste genügt");
}
