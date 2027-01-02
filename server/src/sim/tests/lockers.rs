use super::*;
use crate::audit::locker_faults;
use crate::level::Level;
use crate::nav::Nav;

#[test]
fn every_map_has_its_lockers_in_usable_places() {
    std::thread::scope(|scope| {
        for m in MAPS {
            scope.spawn(move || {
                let bare: String = m.text.lines().filter(|t| !t.starts_with("locker ")).map(|t| format!("{t}\n")).collect();
                let (bare, l) = (Level::parse(&bare, false).unwrap(), Level::parse(m.text, false).unwrap());
                let nav = Nav::build(&bare);
                // Karten mit Schränken im Hauptquartier haben an den Zielen nur welche, wo ein Gebäude steht.
                let homes = l.lockers.iter().any(|k| k.hq.is_some());
                for medical in [false, true] {
                    for team in [0, 1] {
                        assert_eq!(l.lockers.iter().filter(|k| k.hq == Some(team) && k.medical == medical).count(), homes as usize, "{}: Hauptquartier {team} (Heilung: {medical})", m.id);
                    }
                }
                for (g, o) in l.objectives.iter().enumerate().filter(|_| !homes) {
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

#[test]
fn a_headquarters_locker_serves_only_the_team_that_starts_there() {
    for (map, back) in [("insel", false), ("insel", true), ("insel_konzept", false), ("flugplatz", false), ("flugplatz", true)] {
        for team in [0, 1] {
            let mut w = world(Config { rotation: on(map, back), ..quiet() });
            let mut p = Pilot::join(&mut w, "A", Class::Rifle);
            let i = w.index_of(p.id).unwrap();
            let own = w.soldiers[i].team;
            let k = *w.level.lockers.iter().find(|k| k.hq == Some(team) && k.medical).unwrap();
            // Es ist das Hauptquartier, in dem dieses Team anfängt: Dessen Startplätze liegen näher als die des Gegners.
            let gap = |t: u8| w.level.spawns.iter().filter(|_| t == own).map(|s| (s.x - k.pos.x).hypot(s.z - k.pos.z)).fold(f32::MAX, f32::min);
            assert_eq!(gap(own) < 60.0, team == own, "{map} {back}: Schrank von Team {team}");
            let (x, z) = k.front();
            w.soldiers[i].pos = v3(x, w.level.rest_at(x, z, k.pos.y), z);
            w.soldiers[i].hp = 20.0;
            p.cmd.yaw = wrap_angle(k.yaw + std::f32::consts::PI);
            p.run(&mut w, 2);
            press(&mut w, &mut p);
            assert_eq!(w.soldiers[i].hp == 100.0, team == own, "{map} {back}: Team {own} am Schrank von Team {team}");
        }
    }
}

fn press(w: &mut World, p: &mut Pilot) {
    p.cmd.use_ = p.cmd.use_.wrapping_add(1);
    p.run(w, WORK + 2);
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
fn the_ammo_locker_refills_the_reserve_but_gadgets_only_now_and_then() {
    let (mut w, mut p, i) = before(false);
    let empty = |s: &mut Soldier| (s.ammo, s.reserve, s.charges) = ([0; 2], [0; 2], [0; gear::GADGETS]);
    empty(&mut w.soldiers[i]);
    press(&mut w, &mut p);
    let s = &w.soldiers[i];
    assert_eq!((s.ammo, s.reserve), ([0; 2], [spare(s.primary, 0), spare(s.primary, 1)]), "Auffüllen lädt nicht nach");
    assert_eq!(s.charges, [1, 0, 0], "eine Granate, aber keine Munitionskiste");

    empty(&mut w.soldiers[i]);
    press(&mut w, &mut p);
    assert_eq!(w.soldiers[i].reserve[0], spare(w.soldiers[i].primary, 0));
    assert_eq!(w.soldiers[i].charges, [0, 0, 0], "Granaten gibt es nicht im Sekundentakt");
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

fn tap(w: &mut World, p: &mut Pilot, ticks: usize) {
    p.cmd.use_ = p.cmd.use_.wrapping_add(1);
    p.run(w, ticks);
}

#[test]
fn using_a_locker_takes_time_and_ends_with_a_shot_or_a_turn() {
    let (mut w, mut p, i) = before(true);
    w.soldiers[i].hp = 20.0;
    tap(&mut w, &mut p, WORK - 3);
    assert_eq!(w.soldiers[i].hp, 20.0);
    assert_eq!(w.work_byte(i) >> 5, 2, "der Balken läuft");
    // Noch einmal drücken fängt nicht von vorn an.
    tap(&mut w, &mut p, 6);
    assert_eq!((w.soldiers[i].hp, w.work_byte(i)), (100.0, 0));

    w.soldiers[i].hp = 20.0;
    tap(&mut w, &mut p, 10);
    p.cmd.shot += 1;
    p.run(&mut w, WORK);
    assert_eq!(w.soldiers[i].hp, 20.0, "Schuss bricht ab");

    tap(&mut w, &mut p, 10);
    p.cmd.yaw = wrap_angle(p.cmd.yaw + 2.0);
    p.run(&mut w, WORK);
    assert_eq!(w.soldiers[i].hp, 20.0, "abgewandt");
}

#[test]
fn reloading_first_gets_the_most_out_of_an_ammo_locker() {
    let (mut w, mut p, i) = before(false);
    (w.soldiers[i].ammo[0], w.soldiers[i].reserve[0]) = (5, 60);
    p.cmd.reload += 1;
    p.run(&mut w, 1);
    // Während des Nachladens gedrückt: Erst ist das Magazin voll, dann der Ersatz.
    let reload = (w.soldiers[i].reload_t * TICK_RATE as f32) as usize;
    tap(&mut w, &mut p, WORK);
    assert!(w.soldiers[i].reserve[0] < spare(w.soldiers[i].primary, 0), "die Zeit läuft erst nach dem Nachladen");
    p.run(&mut w, reload + 3);
    let s = &w.soldiers[i];
    assert_eq!((s.ammo[0], s.reserve[0]), (s.weapon_in(0).magazine, spare(s.primary, 0)));
}

#[test]
fn the_ammo_box_needs_time_and_leaves_the_magazine_alone() {
    let (mut w, mut p, i) = before(false);
    (w.soldiers[i].ammo[0], w.soldiers[i].reserve[0]) = (5, 60);
    let (id, pos) = (w.soldiers[i].id, w.soldiers[i].pos);
    w.spawn_device(gear::DEV_AMMO, id, pos, V3::default());
    p.run(&mut w, WORK - 3);
    assert_eq!(w.soldiers[i].reserve[0], 60);
    p.run(&mut w, 6);
    assert_eq!((w.soldiers[i].ammo[0], w.soldiers[i].reserve[0]), (5, spare(w.soldiers[i].primary, 0)));
}

/// Sanitäter mit gezogenem Defibrillator neben einem Gefallenen.
fn beside_the_fallen() -> (World, Pilot, Pilot) {
    let mut w = world(quiet());
    let mut m = Pilot::join(&mut w, "M", Class::Medic);
    let f = Pilot::join(&mut w, "F", Class::Rifle);
    let (k, at) = (f.i(&w), m.me(&w).pos);
    w.soldiers[k].pos = at;
    w.kill(k, 0);
    m.cmd.slot = 2;
    m.run(&mut w, 20);
    (w, m, f)
}

#[test]
fn the_fallen_does_not_run_out_of_time_while_a_medic_works() {
    let (mut w, mut m, f) = beside_the_fallen();
    let k = f.i(&w);
    w.soldiers[k].down_t = 0.5;
    m.cmd.shot += 1;
    m.run(&mut w, 10);
    assert_eq!((w.work_byte(m.i(&w)) >> 5, w.work_byte(k) >> 5), (4, 5), "beide sehen den Balken");
    m.run(&mut w, WORK);
    assert!(f.me(&w).alive);
}

#[test]
fn reviving_ends_when_the_medic_leaves_or_puts_the_defibrillator_away() {
    for leave in [true, false] {
        let (mut w, mut m, f) = beside_the_fallen();
        m.cmd.shot += 1;
        m.run(&mut w, 10);
        if leave {
            let k = f.i(&w);
            w.soldiers[k].pos.x += 6.0;
        } else {
            m.cmd.slot = 0;
        }
        m.run(&mut w, WORK + 5);
        assert!(!f.me(&w).alive, "weggegangen: {leave}");
    }
}
