use super::*;
use crate::airfield::Owner;
use crate::level::Level;
use crate::sim::service::{Landing, Phase, SERVICE_PAUSE, SERVICE_SECS};
use crate::sim::vehicles::{spec, BOMBS, KIND_HELI, KIND_PLANE};

const SECOND: usize = TICK_RATE as usize;
/// Zeit für eine volle Versorgung, mit etwas Spielraum.
const FULL: usize = (SERVICE_SECS as usize + 1) * SECOND;

/// Ein Spieler am Steuer einer Maschine dieser Art, angeschlagen und ohne Bomben.
fn seated(map: &'static str, back: bool, kind: u8) -> (World, Pilot, usize) {
    let mut w = world(Config { rotation: on(map, back), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let i = p.i(&w);
    let k = w.vehicles.iter().position(|v| v.kind == kind && v.alive).unwrap();
    w.vehicles[k].home.needs = None;
    w.soldiers[i].pos = w.vehicles[k].pos;
    assert!(w.board_vehicle(i, k));
    p.cmd.yaw = w.vehicles[k].yaw;
    wear(&mut w, k);
    (w, p, k)
}

fn wear(w: &mut World, k: usize) {
    (w.vehicles[k].hp, w.vehicles[k].bombs) = (spec(w.vehicles[k].kind).hp * 0.1, 0);
}

fn park(w: &mut World, k: usize, x: f32, z: f32) {
    let y = w.level.height(x, z);
    (w.vehicles[k].pos, w.vehicles[k].speed, w.vehicles[k].vel) = (v3(x, y, z), 0.0, v3(0.0, 0.0, 0.0));
}

/// Trefferpunkte und Bomben nach so vielen Takten, von neuem angeschlagen.
fn after(w: &mut World, p: &mut Pilot, k: usize, ticks: usize) -> (f32, u8) {
    wear(w, k);
    p.run(w, ticks);
    assert!(w.vehicles[k].alive);
    (w.vehicles[k].hp, w.vehicles[k].bombs)
}

/// Mitte der ersten Fläche, die an diesem Ziel hängt.
fn field_of(w: &World, goal: usize) -> (f32, f32) {
    let f = w.level.airfields.iter().find(|f| f.owner == Owner::Goal(goal)).unwrap();
    ((f.from.0 + f.to.0) / 2.0, (f.from.1 + f.to.1) / 2.0)
}

#[test]
fn a_jet_on_its_own_carrier_is_repaired_and_rearmed_step_by_step() {
    for map in ["insel", "insel_konzept", "coast"] {
        let (mut w, mut p, k) = seated(map, false, KIND_PLANE);
        let deck = *w.level.decks.iter().find(|d| d.hull && d.bow == 0.0).unwrap();
        let (x, z) = deck.world(0.0, 6.0);
        park(&mut w, k, x, z);
        let max = spec(KIND_PLANE).hp;
        let (hp, bombs) = after(&mut w, &mut p, k, 5 * SECOND);
        assert!(hp > max * 0.5 && hp < max * 0.7 && bombs == 2, "{map}: nach der halben Zeit {hp} und {bombs} Bomben");
        p.run(&mut w, FULL);
        assert_eq!((w.vehicles[k].hp, w.vehicles[k].bombs), (max, BOMBS), "{map}: voll, aber nicht mehr");
        // Im gegnerischen Team nützt ihm derselbe Träger nichts.
        let i = p.i(&w);
        w.soldiers[i].team = TEAM_BOTS;
        w.soldiers[i].human.as_mut().unwrap().wanted_team = TEAM_BOTS + 1;
        assert_eq!(after(&mut w, &mut p, k, FULL), (max * 0.1, 0), "{map}: fremder Träger");
    }
}

#[test]
fn an_airfield_serves_only_the_team_that_holds_it_undisputed() {
    for (map, goal) in [("flugplatz", 2), ("insel", 1), ("insel", 2), ("insel", 4)] {
        let (mut w, mut p, k) = seated(map, false, KIND_PLANE);
        let (x, z) = field_of(&w, goal);
        park(&mut w, k, x, z);
        let worn = (spec(KIND_PLANE).hp * 0.1, 0);
        for owner in [TEAM_NONE, TEAM_BOTS] {
            (w.round.owner[goal], w.round.progress[goal]) = (owner, if owner == TEAM_BOTS { 0.0 } else { 0.5 });
            assert_eq!(after(&mut w, &mut p, k, FULL), worn, "{map} {goal}: Besitzer {owner}");
        }
        take(&mut w, goal);
        assert_eq!(after(&mut w, &mut p, k, FULL), (spec(KIND_PLANE).hp, BOMBS), "{map} {goal}: eingenommen");
    }
    // Umkämpft ruht die Versorgung wie an einem Schrank.
    let (mut w, mut p, k) = seated("flugplatz", false, KIND_PLANE);
    let (x, z) = field_of(&w, 2);
    park(&mut w, k, x, z);
    take(&mut w, 2);
    let foe = Pilot::join(&mut w, "B", Class::Rifle);
    let f = foe.i(&w);
    w.soldiers[f].team = TEAM_BOTS;
    w.soldiers[f].human.as_mut().unwrap().wanted_team = TEAM_BOTS + 1;
    let o = w.level.objectives[2].clone();
    w.soldiers[f].pos = v3(o.x, w.level.height(o.x, o.z), o.z);
    p.run(&mut w, 1);
    assert!(w.round.is_contested(TEAM_PLAYERS, 2));
    assert_eq!(after(&mut w, &mut p, k, 2 * SECOND).1, 0, "umkämpft");
}

#[test]
fn defenders_are_served_on_their_own_field_but_not_anywhere_on_land() {
    for back in [false, true] {
        let (mut w, mut p, k) = seated("coast", back, KIND_PLANE);
        let i = p.i(&w);
        // Vorwärts gehört das Festland Team 2, in der Gegenrichtung beginnen dort die Menschen.
        w.soldiers[i].team = if back { TEAM_PLAYERS } else { TEAM_BOTS };
        w.soldiers[i].human.as_mut().unwrap().wanted_team = w.soldiers[i].team + 1;
        park(&mut w, k, 0.0, -430.0);
        assert_eq!(after(&mut w, &mut p, k, FULL), (spec(KIND_PLANE).hp, BOMBS), "Gegenrichtung {back}: eigene Startbahn");
        // 70 m neben der Bahn ist nur Wiese.
        park(&mut w, k, 70.0, -430.0);
        assert!(w.level.height(70.0, -430.0) > 0.0);
        assert_eq!(after(&mut w, &mut p, k, FULL).1, 0, "Gegenrichtung {back}: freies Gelände");
        w.soldiers[i].team = 1 - w.soldiers[i].team;
        w.soldiers[i].human.as_mut().unwrap().wanted_team = w.soldiers[i].team + 1;
        park(&mut w, k, 0.0, -430.0);
        assert_eq!(after(&mut w, &mut p, k, FULL).1, 0, "Gegenrichtung {back}: Startbahn des Gegners");
    }
}

#[test]
fn a_rolling_or_flying_jet_gets_nothing() {
    let (mut w, mut p, k) = seated("flugplatz", false, KIND_PLANE);
    take(&mut w, 2);
    park(&mut w, k, 8.9, 0.0);
    let worn = (spec(KIND_PLANE).hp * 0.1, 0);
    // Rückwärts mit 3 m/s über die Bahn.
    p.cmd.buttons = BTN_BACK;
    assert_eq!(after(&mut w, &mut p, k, SECOND), worn, "rollt");
    assert!(w.vehicles[k].speed < -2.0);
    p.cmd.buttons = BTN_FWD;
    (w.vehicles[k].pos, w.vehicles[k].speed) = (v3(8.9, 20.0, 100.0), 30.0);
    (p.cmd.yaw, p.cmd.pitch) = (0.0, 0.0);
    w.vehicles[k].yaw = 0.0;
    assert_eq!(after(&mut w, &mut p, k, 4 * SECOND), worn, "fliegt darüber");
    assert!(w.vehicles[k].pos.y > 10.0);
}

#[test]
fn a_hit_interrupts_the_service() {
    let (mut w, mut p, k) = seated("flugplatz", false, KIND_PLANE);
    take(&mut w, 2);
    park(&mut w, k, 8.9, 0.0);
    let (hp, bombs) = after(&mut w, &mut p, k, 3 * SECOND);
    assert_eq!(bombs, 1);
    w.damage_vehicle(k, 10.0);
    p.run(&mut w, (SERVICE_PAUSE * 0.9) as usize * SECOND);
    assert_eq!((w.vehicles[k].hp, w.vehicles[k].bombs), (hp - 10.0, 1), "ruht nach dem Treffer");
    p.run(&mut w, FULL);
    assert_eq!((w.vehicles[k].hp, w.vehicles[k].bombs), (spec(KIND_PLANE).hp, BOMBS), "danach geht es weiter");
}

#[test]
fn helicopters_are_repaired_on_deck_and_on_a_captured_airfield() {
    let max = spec(KIND_HELI).hp;
    let (mut w, mut p, k) = seated("coast", false, KIND_HELI);
    let (x, z) = w.level.decks.iter().find(|d| d.hull && d.bow == 0.0).unwrap().world(0.0, 6.0);
    park(&mut w, k, x, z);
    assert_eq!(after(&mut w, &mut p, k, FULL), (max, 0), "auf dem Träger");
    let (mut w, mut p, k) = seated("flugplatz", false, KIND_HELI);
    park(&mut w, k, 8.9, 0.0);
    assert_eq!(after(&mut w, &mut p, k, FULL).0, max * 0.1, "noch nicht eingenommen");
    take(&mut w, 2);
    w.vehicles[k].pos.y += 3.0;
    wear(&mut w, k);
    p.run(&mut w, 2 * SECOND);
    assert_eq!(w.vehicles[k].hp, max * 0.1, "schwebt darüber");
    park(&mut w, k, 8.9, 0.0);
    assert_eq!(after(&mut w, &mut p, k, FULL), (max, 0), "eingenommen");
    // Auch leer steht es dort noch für seine letzte Besatzung.
    p.cmd.use_ += 1;
    p.run(&mut w, 1);
    assert!(!w.vehicles[k].occupied());
    assert_eq!(after(&mut w, &mut p, k, FULL).0, max, "abgestellt");
}

/// Ein Bot am Steuer, angeschlagen und ohne Bomben; alle Flugplätze gehören seiner Seite.
fn bot_pilot(map: &'static str, back: bool, kind: u8) -> (World, usize, usize) {
    let mut w = world(Config { rotation: on(map, back), difficulty: NORMAL, ..quiet() });
    w.add_human("Zuschauer", Class::Rifle).unwrap();
    let bot = add_bot_at(&mut w, 0.0, 0.0);
    // Hielte er im Gefecht alle Ziele, wäre die Runde mitten im Flug gewonnen.
    for goal in (0..w.round.stages).filter(|g| w.level.mode != Mode::Battle || w.level.airfields.iter().any(|f| f.owner == Owner::Goal(*g))).collect::<Vec<_>>() {
        (w.round.owner[goal], w.round.progress[goal]) = (TEAM_BOTS, 0.0);
    }
    for f in &mut w.level.airfields {
        if let Owner::Team(team) = &mut f.owner {
            *team = TEAM_BOTS;
        }
    }
    let k = w.vehicles.iter().position(|v| v.kind == kind && v.alive).unwrap();
    w.soldiers[bot].pos = w.vehicles[k].pos;
    assert!(w.board_vehicle(bot, k));
    wear(&mut w, k);
    (w, bot, k)
}

/// Lässt den Bot machen, bis er versorgt wieder in der Luft ist.
fn serve(w: &mut World, k: usize, what: &str) {
    let mut stood = false;
    for _ in 0..150 * SECOND {
        w.step();
        let v = &w.vehicles[k];
        assert!(v.alive && v.occupied(), "{what}: verloren bei {:?}", v.pos);
        let height = v.pos.y - w.level.height(v.pos.x, v.pos.z).max(0.0);
        stood |= height < 0.1 && w.at_service(k);
        if stood && height > 20.0 {
            assert_eq!(v.hp, spec(v.kind).hp, "{what}: nicht ganz repariert");
            assert_eq!(v.bombs, if v.kind == KIND_PLANE { BOMBS } else { 0 }, "{what}");
            return;
        }
    }
    panic!("{what}: nach 150 s nicht versorgt, stand {stood}, {:?}", w.vehicles[k].pos);
}

#[test]
fn a_bot_pilot_without_bombs_lands_gets_new_ones_and_takes_off_again() {
    for (map, back) in [("coast", false), ("coast", true), ("insel", false), ("insel", true), ("insel_konzept", false), ("flugplatz", false), ("flugplatz", true)] {
        let (mut w, _, k) = bot_pilot(map, back, KIND_PLANE);
        let at = w.vehicles[k].pos;
        (w.vehicles[k].pos.y, w.vehicles[k].speed) = (at.y + 50.0, 30.0);
        serve(&mut w, k, &format!("{map} {back}"));
    }
}

#[test]
fn a_bot_pilot_stays_away_when_his_side_has_no_airfield() {
    let (mut w, bot, k) = bot_pilot("flugplatz", false, KIND_PLANE);
    (w.round.owner[2], w.round.progress[2]) = (TEAM_PLAYERS, 1.0);
    w.vehicles[k].pos.y += 50.0;
    w.vehicles[k].speed = 30.0;
    for _ in 0..20 * SECOND {
        w.step();
        assert!(w.soldiers[bot].bot.as_ref().unwrap().landing.is_none());
    }
    assert!(w.vehicles[k].bombs == 0);
}

#[test]
fn bots_can_land_on_every_runway_from_any_side() {
    std::thread::scope(|scope| {
        for map in ["coast", "insel", "insel_konzept", "flugplatz"] {
            scope.spawn(move || {
                let level = Level::named(map).unwrap();
                // Jeder Flugplatz, auf dem Jäger starten, hat auch eine Bahn für Bots.
                for v in level.vehicles.iter().filter(|v| v.kind == KIND_PLANE) {
                    let goal = v.needs;
                    assert!(level.runways.iter().any(|r| !r.touches.is_empty() && match level.airfields[r.field].owner {
                        Owner::Goal(k) => Some(k) == goal,
                        Owner::Team(_) => goal.is_none() && level.airfields[r.field].contains(v.x, v.z),
                    }), "{map}: keine Bahn für den Jäger bei {} {}", v.x, v.z);
                }
                for (n, r) in level.runways.iter().enumerate().filter(|(_, r)| !r.touches.is_empty()) {
                    for side in 0..3 {
                        let (mut w, bot, k) = bot_pilot(map, false, KIND_PLANE);
                        for other in (0..w.vehicles.len()).filter(|o| *o != k && matches!(w.vehicles[*o].kind, KIND_PLANE | KIND_HELI)).collect::<Vec<_>>() {
                            (w.vehicles[other].alive, w.vehicles[other].wreck_t, w.vehicles[other].respawn_t) = (false, 0.0, 9999.0);
                        }
                        let (a, mid) = (side as f32 * 2.1, r.at(r.length / 2.0));
                        let v = &mut w.vehicles[k];
                        (v.pos, v.yaw, v.speed) = (v3(mid.x + a.sin() * 120.0, 70.0, mid.z + a.cos() * 120.0), a * 2.0, 34.0);
                        w.soldiers[bot].bot.as_mut().unwrap().landing = Some(Landing { vehicle: k, runway: n, touch: r.touches[0], phase: Phase::Inbound, t: 0.0 });
                        serve(&mut w, k, &format!("{map}, Bahn {n}, Seite {side}"));
                    }
                }
            });
        }
    });
}

#[test]
fn a_damaged_bot_helicopter_lands_for_repairs_and_flies_on() {
    for (map, back) in [("coast", false), ("coast", true), ("insel", false), ("flugplatz", false)] {
        let (mut w, _, k) = bot_pilot(map, back, KIND_HELI);
        w.vehicles[k].pos.y += 25.0;
        let mut stood = false;
        for t in 0.. {
            w.step();
            let v = &w.vehicles[k];
            assert!(v.alive && t < 120 * SECOND, "{map} {back}: {:?}, {} Trefferpunkte", v.pos, v.hp);
            stood |= w.at_service(k);
            if stood && v.hp == spec(KIND_HELI).hp && v.pos.y - w.level.height(v.pos.x, v.pos.z).max(0.0) > 8.0 {
                break;
            }
        }
    }
}
