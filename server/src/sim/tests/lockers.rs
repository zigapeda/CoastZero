use super::*;
use crate::audit::locker_faults;
use crate::level::Level;
use crate::nav::Nav;

#[test]
fn every_goal_has_both_lockers_in_a_usable_place() {
    std::thread::scope(|scope| {
        for m in MAPS {
            scope.spawn(move || {
                let bare: String = m.text.lines().filter(|t| !t.starts_with("locker ")).map(|t| format!("{t}\n")).collect();
                let (bare, l) = (Level::parse(&bare, false).unwrap(), Level::parse(m.text, false).unwrap());
                let nav = Nav::build(&bare);
                for (g, o) in l.objectives.iter().enumerate() {
                    for medical in [false, true] {
                        assert!(l.lockers.iter().any(|k| k.goal == g && k.medical == medical), "{}: {} fehlt ein Schrank (Heilung: {medical})", m.id, o.name);
                    }
                }
                for k in &l.lockers {
                    let faults = locker_faults(&bare, &nav, k);
                    assert!(faults.is_empty(), "{}: Schrank bei {:?}: {}", m.id, k.pos, faults.join(", "));
                    // Mit allen Schränken an ihrem Platz: Von vorn kommt man noch heran.
                    let (x, z) = k.front();
                    assert!(!l.overlaps_at(x, z, k.pos.y, 0.4), "{}: vor dem Schrank bei {:?} steht etwas", m.id, k.pos);
                }
            });
        }
    });
}

/// Ein Spieler vor dem Schrank dieser Art an Ziel 0 des Flusstals, mit Blick auf die Türen.
fn before(medical: bool) -> (World, Pilot, usize) {
    let mut w = world(Config { rotation: on("flusstal", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let i = w.index_of(p.id).unwrap();
    take(&mut w, 0);
    let k = *w.level.lockers.iter().find(|k| k.goal == 0 && k.medical == medical).unwrap();
    let (x, z) = k.front();
    w.soldiers[i].pos = v3(x, w.level.rest_at(x, z, k.pos.y), z);
    p.cmd.yaw = wrap_angle(k.yaw + std::f32::consts::PI);
    p.run(&mut w, 2);
    (w, p, i)
}

fn press(w: &mut World, p: &mut Pilot) {
    p.cmd.use_ = p.cmd.use_.wrapping_add(1);
    p.run(w, 2);
}

#[test]
fn the_medical_locker_heals_only_at_a_safe_goal_of_the_own_team() {
    let (mut w, mut p, i) = before(true);
    w.soldiers[i].hp = 20.0;
    press(&mut w, &mut p);
    assert_eq!(w.soldiers[i].hp, 100.0);

    for owner in [TEAM_NONE, TEAM_BOTS] {
        w.soldiers[i].hp = 20.0;
        (w.round.owner[0], w.round.progress[0]) = (owner, if owner == TEAM_BOTS { 0.2 } else { 0.5 });
        press(&mut w, &mut p);
        assert_eq!(w.soldiers[i].hp, 20.0, "Besitzer {owner}");
    }

    // Umkämpft: gesperrt, und sofort wieder offen, sobald der Gegner weg ist.
    take(&mut w, 0);
    let foe = Pilot::join(&mut w, "B", Class::Rifle);
    let f = w.index_of(foe.id).unwrap();
    let o = w.level.objectives[0].clone();
    w.soldiers[f].team = TEAM_BOTS;
    w.soldiers[f].human.as_mut().unwrap().wanted_team = TEAM_BOTS + 1;
    w.soldiers[f].pos = v3(o.x, w.level.height(o.x, o.z), o.z);
    p.run(&mut w, 1);
    assert!(w.round.is_contested(TEAM_PLAYERS, 0));
    press(&mut w, &mut p);
    assert_eq!(w.soldiers[i].hp, 20.0, "umkämpft");
    w.soldiers[f].alive = false;
    p.run(&mut w, 1);
    press(&mut w, &mut p);
    assert_eq!(w.soldiers[i].hp, 100.0, "wieder frei");
}

#[test]
fn the_ammo_locker_refills_guns_at_once_but_gadgets_only_now_and_then() {
    let (mut w, mut p, i) = before(false);
    let empty = |s: &mut Soldier| (s.ammo, s.reserve, s.charges) = ([0; 2], [0; 2], [0; 2]);
    empty(&mut w.soldiers[i]);
    press(&mut w, &mut p);
    let s = &w.soldiers[i];
    assert_eq!((s.ammo[0], s.reserve[0]), (gun(s.primary, 0).magazine, spare(s.primary, 0)));
    assert_eq!(s.charges, [1, 0], "eine Granate, aber keine Munitionskiste");

    empty(&mut w.soldiers[i]);
    press(&mut w, &mut p);
    assert_eq!(w.soldiers[i].reserve[0], spare(w.soldiers[i].primary, 0));
    assert_eq!(w.soldiers[i].charges, [0, 0], "Granaten gibt es nicht im Sekundentakt");
    assert_eq!(w.soldiers[i].hp, 100.0);
}

#[test]
fn a_locker_needs_a_look_at_its_doors() {
    let (mut w, mut p, i) = before(true);
    w.soldiers[i].hp = 20.0;
    p.cmd.yaw = wrap_angle(p.cmd.yaw + 2.0);
    press(&mut w, &mut p);
    assert_eq!(w.soldiers[i].hp, 20.0);
}
