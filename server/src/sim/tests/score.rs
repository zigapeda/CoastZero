use super::*;
use crate::sim::combat::Damage;
use crate::sim::score::*;

fn pair(a: Class, b: Class) -> (World, Pilot, Pilot, usize) {
    let mut w = world(quiet());
    let p = Pilot::join(&mut w, "A", a);
    let q = Pilot::join(&mut w, "B", b);
    let foe = w.add_human_to("C", Class::Rifle, TEAM_BOTS).unwrap();
    let foe = w.index_of(foe).unwrap();
    (w, p, q, foe)
}

fn hurt(w: &mut World, i: usize, by: u8, dmg: f32) {
    let at = w.soldiers[i].pos;
    w.damage_soldier(i, dmg, by, at, at);
}

fn tank(w: &World) -> usize {
    w.vehicles.iter().position(|v| v.kind == vehicles::KIND_TANK).unwrap()
}

/// Treffer mit genau diesem Schaden.
fn hit(w: &mut World, k: usize, by: u8, dmg: f32) {
    let (kind, at) = (w.vehicles[k].kind, w.vehicles[k].pos);
    w.hit_vehicle(k, dmg / combat::pierce(Damage::Shell, kind), Damage::Shell, by, at);
}

#[test]
fn kills_assists_and_deaths_make_up_the_points() {
    let (mut w, p, q, foe) = pair(Class::Rifle, Class::Rifle);
    hurt(&mut w, foe, p.id, 60.0);
    hurt(&mut w, foe, q.id, 60.0);
    assert!(!w.soldiers[foe].alive);
    assert_eq!((p.me(&w).kills, p.me(&w).score.assists, p.me(&w).points()), (0, 1, 50));
    assert_eq!((q.me(&w).kills, q.me(&w).score.assists, q.me(&w).points()), (1, 0, 100));
    assert_eq!((w.soldiers[foe].deaths, w.soldiers[foe].points()), (1, 0), "nicht unter null");
    let i = q.i(&w);
    w.kill(i, 0);
    assert_eq!(q.me(&w).points(), 75);
}

#[test]
fn a_scratch_or_a_healed_wound_is_no_assist() {
    let (mut w, p, q, foe) = pair(Class::Rifle, Class::Rifle);
    hurt(&mut w, foe, p.id, 20.0);
    hurt(&mut w, foe, q.id, 90.0);
    assert_eq!(p.me(&w).score.assists, 0);
    (w.soldiers[foe].alive, w.soldiers[foe].hp) = (true, 100.0);
    hurt(&mut w, foe, p.id, 60.0);
    w.soldiers[foe].hp = 100.0;
    hurt(&mut w, foe, q.id, 100.0);
    assert_eq!((p.me(&w).score.assists, q.me(&w).kills), (0, 2));
}

#[test]
fn a_tank_is_worth_more_than_a_soldier_and_helpers_get_half() {
    let (mut w, p, q, foe) = pair(Class::Engineer, Class::Engineer);
    let k = tank(&w);
    w.vehicles[k].crew_side = Some(TEAM_BOTS);
    hit(&mut w, k, p.id, 400.0);
    hit(&mut w, k, q.id, 400.0);
    assert!(!w.vehicles[k].alive);
    assert_eq!((p.me(&w).score.vehicles, p.me(&w).score.assists, p.me(&w).points()), (0, 1, 150));
    assert_eq!((q.me(&w).score.vehicles, q.me(&w).score.assists, q.me(&w).points()), (1, 0, 300));
    assert_eq!(w.soldiers[foe].points(), 0);
    assert!(vehicle_worth(vehicles::KIND_MG) > KILL);
}

#[test]
fn a_crash_after_hits_counts_as_an_assist() {
    let (mut w, p, _, _) = pair(Class::Rifle, Class::Rifle);
    let k = tank(&w);
    w.vehicles[k].crew_side = Some(TEAM_BOTS);
    hit(&mut w, k, p.id, 300.0);
    w.destroy_vehicle(k);
    assert_eq!((p.me(&w).score.vehicles, p.me(&w).points()), (0, 150));
}

#[test]
fn wrecking_and_mending_an_unused_tank_of_ones_own_side_pays_nothing() {
    let (mut w, p, q, _) = pair(Class::Rifle, Class::Engineer);
    let k = (0..w.vehicles.len()).find(|k| w.vehicle_side(*k) == TEAM_PLAYERS && w.vehicles[*k].kind != vehicles::KIND_TRANSPORT).unwrap();
    let full = vehicles::spec(w.vehicles[k].kind).hp;
    hit(&mut w, k, p.id, full * 0.5);
    let i = q.i(&w);
    w.credit_repair(i, k, full * 0.5);
    assert_eq!(q.me(&w).points(), 0);
    hit(&mut w, k, p.id, full * 2.0);
    assert!(!w.vehicles[k].alive);
    assert_eq!((p.me(&w).score.vehicles, p.me(&w).points()), (0, 0));
}

#[test]
fn repairs_count_only_for_damage_done_by_the_enemy() {
    let (mut w, mut p, _, foe) = pair(Class::Engineer, Class::Rifle);
    let k = tank(&w);
    w.vehicles[k].crew_side = Some(TEAM_PLAYERS);
    let at = w.vehicles[k].pos;
    p.place(&mut w, at.x, at.z + 3.5);
    let by = w.soldiers[foe].id;
    hit(&mut w, k, by, 300.0);
    p.cmd.slot = 2;
    p.cmd.buttons = BTN_FIRE;
    p.run(&mut w, 400);
    assert_eq!(w.vehicles[k].hp, 600.0);
    // 300 von 600 Trefferpunkten: zwei ganze Schritte zu 20 %.
    assert_eq!((p.me(&w).score.support, p.me(&w).points()), (2, 100));
    p.run(&mut w, 100);
    assert_eq!(p.me(&w).score.support, 2, "an einem heilen Panzer gibt es nichts zu verdienen");
}

#[test]
fn healing_pays_for_what_it_restores_in_others() {
    let (mut w, mut p, q, _) = pair(Class::Medic, Class::Rifle);
    p.place(&mut w, 0.0, 60.0);
    let (i, j) = (p.i(&w), q.i(&w));
    w.soldiers[j].pos = w.soldiers[i].pos.add(v3(3.0, 0.0, 0.0));
    w.soldiers[i].hp = 30.0;
    let heal = |w: &mut World, p: &mut Pilot| {
        w.soldiers[i].ability_cd = 0.0;
        p.cmd.ability += 1;
        p.run(w, WORK + 2);
    };
    heal(&mut w, &mut p);
    assert_eq!((p.me(&w).hp, p.me(&w).score.support), (85.0, 0), "sich selbst heilen zählt nicht");
    w.soldiers[j].hp = 40.0;
    heal(&mut w, &mut p);
    assert_eq!((p.me(&w).score.support, p.me(&w).points()), (1, 50));
    w.kill(j, 0);
    w.revive(p.id, j);
    assert_eq!((p.me(&w).score.support, p.me(&w).points()), (2, 150));
}

#[test]
fn a_capture_counts_for_those_who_took_part_and_a_new_round_starts_at_zero() {
    let (mut w, mut p, mut q, _) = pair(Class::Rifle, Class::Rifle);
    w.cfg.capture_secs = 2.0;
    let k = (0..w.round.stages).find(|k| w.round.is_open(*k)).unwrap();
    stand_on_objective(&mut w, &mut p, k);
    for _ in 0..90 {
        p.send(&mut w);
        q.run(&mut w, 1);
    }
    assert!(w.round.owns(TEAM_PLAYERS, k));
    assert_eq!((p.me(&w).score.captures, p.me(&w).points()), (1, 200));
    assert_eq!(q.me(&w).score.captures, 0, "wer nicht dort war, bekommt nichts");
    w.restart_round();
    assert_eq!((p.me(&w).score.captures, p.me(&w).points()), (0, 0));
}
