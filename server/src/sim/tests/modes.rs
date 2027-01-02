//! Sieg und Niederlage je Modus, Abschnitte, Nachschub und Zeit.

use super::super::round::Phase;
use super::*;

fn start(map: &str, back: bool, cfg: Config) -> (World, Pilot) {
    let mut w = world(Config { rotation: on(map, back), ..cfg });
    let p = Pilot::join(&mut w, "A", Class::Rifle);
    past_the_beach(&mut w);
    (w, p)
}

/// Gibt den Bots ein Ziel; der nächste Schritt wertet es aus. Knapp unter null, weil die verlassene Leiste
/// in diesem Schritt noch etwas zurückläuft.
fn fall(w: &mut World, k: usize) {
    w.round.progress[k] = -0.01;
}

fn clear_bots(w: &mut World) {
    for i in 0..w.soldiers.len() {
        if w.soldiers[i].bot.is_some() && w.soldiers[i].alive {
            w.kill(i, 0);
        }
    }
}

#[test]
fn the_map_decides_who_attacks() {
    for m in MAPS {
        let assault = ["coast", "insel", "insel_konzept", "hafen", "staudamm", "silo", "bunker"].contains(&m.id);
        for back in [false, true] {
            let w = world(Config { rotation: on(m.id, back), ..quiet() });
            let (mode, owner) = match (assault, back) {
                (true, false) => (Mode::Attack, TEAM_BOTS),
                (true, true) => (Mode::Defend, TEAM_PLAYERS),
                _ => (Mode::Battle, TEAM_NONE),
            };
            assert_eq!((w.round.mode, w.round.count(owner)), (mode, w.round.stages), "{}", m.id);
            assert_eq!(w.round.supply_of(TEAM_PLAYERS).is_some(), mode == Mode::Attack);
            assert_eq!(w.round.supply_of(TEAM_BOTS).is_some(), mode == Mode::Defend);
        }
    }
}

#[test]
fn defenders_lose_when_every_section_has_fallen() {
    let (mut w, mut p) = start("hafen", true, quiet());
    assert!(w.round.is_open(0) && !w.round.is_open(1));
    fall(&mut w, 0);
    p.run(&mut w, 1);
    assert_eq!((w.round.section, w.round.phase), (1, Phase::Play));
    // Das erste Ziel ist weg: weder zurückzuholen noch ein Einstiegspunkt.
    assert!(!w.round.is_open(0) && !w.rally_groups(TEAM_PLAYERS).iter().any(|g| g.0 == w.goal_spawn_of(TEAM_PLAYERS, 0)));
    stand_on_objective(&mut w, &mut p, 0);
    p.run(&mut w, 30 * 20);
    assert!(w.round.owns(TEAM_BOTS, 0));
    fall(&mut w, 2);
    p.run(&mut w, 1);
    assert_eq!(w.round.phase, Phase::Play, "ein Ziel des Abschnitts steht noch");
    // Im laufenden Abschnitt lässt sich der andere zurückholen.
    stand_on_objective(&mut w, &mut p, 2);
    p.run(&mut w, 30 * 14);
    assert!(w.round.owns(TEAM_PLAYERS, 2));
    fall(&mut w, 1);
    fall(&mut w, 2);
    p.run(&mut w, 1);
    for k in [3, 4] {
        assert_eq!((w.round.section, w.round.phase), (k - 1, Phase::Play));
        fall(&mut w, k);
        p.run(&mut w, 1);
    }
    assert_eq!(w.round.phase, Phase::Lost);
}

#[test]
fn time_decides_for_the_defender_unless_an_attacker_is_inside() {
    for (back, phase) in [(false, Phase::Lost), (true, Phase::Won)] {
        let (mut w, mut p) = start("coast", back, quiet());
        w.round.time_left = 0.01;
        p.run(&mut w, 1);
        assert_eq!(w.round.phase, phase);
    }
    let (mut w, mut p) = start("coast", false, quiet());
    stand_on_objective(&mut w, &mut p, 0);
    w.round.time_left = 0.01;
    p.run(&mut w, 30 * 3);
    assert!(w.round.overtime && w.round.playing(), "Verlängerung, solange einer im Ziel steht");
    p.run(&mut w, 30 * 10);
    assert!(!w.round.overtime && w.round.section == 2, "erobert");
    assert_eq!(w.round.phase, Phase::Lost, "der Abschnitt bringt keine neue Zeit");
    // Wer geht oder vertrieben wird, beendet die Verlängerung.
    let (mut w, mut p) = start("coast", false, quiet());
    stand_on_objective(&mut w, &mut p, 0);
    w.round.time_left = 0.01;
    p.run(&mut w, 30);
    assert!(w.round.overtime && w.round.playing());
    p.place(&mut w, 0.0, 60.0);
    p.run(&mut w, 1);
    assert_eq!(w.round.phase, Phase::Lost, "vertrieben");
}

#[test]
fn a_section_rewards_the_attacker_with_supply_but_no_time() {
    let (mut w, mut p) = start("coast", false, Config { supply: 5, time_s: 600, ..quiet() });
    w.round.progress[0] = 1.01;
    p.run(&mut w, 1);
    assert_eq!(w.round.supply_of(TEAM_PLAYERS), Some(36));
    assert!((w.round.time_left - 600.0).abs() < 1.0, "{}", w.round.time_left);
    let (mut w, mut p) = start("coast", true, Config { players: 20, team_one: 0, bots: true, difficulty: DUMMY, supply: 5, ..quiet() });
    assert_eq!(w.round.supply_of(TEAM_BOTS), Some(50));
    fall(&mut w, 0);
    p.run(&mut w, 1);
    assert_eq!(w.round.supply_of(TEAM_BOTS), Some(60));
}

#[test]
fn attacking_bots_run_out_of_supply_and_defenders_never_do() {
    let (mut w, mut p) = start("coast", true, Config { players: 5, team_one: 0, bots: true, difficulty: PRACTICE, supply: 1, ..quiet() });
    assert_eq!(w.round.supply_of(TEAM_BOTS), Some(6));
    for _ in 0..30 * 90 {
        clear_bots(&mut w);
        p.run(&mut w, 1);
        if !w.round.playing() {
            break;
        }
    }
    assert_eq!((w.round.phase, w.round.supply_of(TEAM_BOTS)), (Phase::Won, Some(0)));

    let (mut w, mut p) = start("coast", true, Config { supply: 0, ..quiet() });
    for _ in 0..3 {
        let i = p.i(&w);
        w.kill(i, 0);
        p.cmd.confirm = p.cmd.confirm.wrapping_add(1);
        p.cmd.spawn = SPAWN_BASE;
        p.run(&mut w, 30 * 7);
        assert!(p.me(&w).alive && w.round.playing(), "Verteidiger steigen immer wieder ein");
    }
}

#[test]
fn without_bots_defending_lasts_until_the_time_is_up() {
    let (mut w, mut p) = start("coast", true, quiet());
    p.run(&mut w, 30 * 5);
    assert!(w.round.playing());
}

#[test]
fn a_battle_ends_with_all_objectives_or_by_count_then_lead() {
    let (mut w, mut p) = start("stadt", false, quiet());
    for k in 0..3 {
        fall(&mut w, k);
    }
    p.run(&mut w, 30 * 31);
    assert_eq!(w.round.phase, Phase::Lost);

    // (Ziele der Menschen, Ziele der Bots, Vorsprung) → Ergebnis
    for (ours, theirs, lead, phase) in [
        (2, 1, [0.0, 90.0], Phase::Won),
        (0, 1, [90.0, 0.0], Phase::Lost),
        (1, 1, [30.0, 10.0], Phase::Won),
        (1, 1, [10.0, 30.0], Phase::Lost),
        (0, 0, [0.0, 0.0], Phase::Draw),
    ] {
        let (mut w, mut p) = start("polar", false, quiet());
        for k in 0..ours + theirs {
            (w.round.owner[k], w.round.progress[k]) = if k < ours { (TEAM_PLAYERS, 1.0) } else { (TEAM_BOTS, 0.0) };
        }
        w.round.lead = lead;
        w.round.time_left = 0.01;
        p.run(&mut w, 1);
        assert_eq!(w.round.phase, phase, "{ours}:{theirs} {lead:?}");
    }
}

#[test]
fn a_contested_objective_offers_no_spawn() {
    let (mut w, mut p) = start("flusstal", false, quiet());
    take(&mut w, 1);
    let id = w.goal_spawn_of(TEAM_PLAYERS, 1);
    assert!(w.rally_groups(TEAM_PLAYERS).iter().any(|g| g.0 == id));
    let o = w.level.objectives[1].clone();
    let bot = add_bot_at(&mut w, o.x, o.z);
    w.step_round();
    assert!(!w.rally_groups(TEAM_PLAYERS).iter().any(|g| g.0 == id));
    w.kill(bot, 0);
    p.run(&mut w, 1);
    assert!(w.rally_groups(TEAM_PLAYERS).iter().any(|g| g.0 == id));
}

#[test]
fn guns_belong_to_whoever_holds_their_objective() {
    let (mut w, _) = start("coast", false, quiet());
    let on_ship = |w: &World, k: usize| w.vehicles[k].pos.z > 120.0;
    let guns: Vec<usize> = (0..w.vehicles.len()).filter(|k| matches!(w.vehicles[*k].kind, vehicles::KIND_CANNON | vehicles::KIND_AA | vehicles::KIND_MG)).collect();
    assert!(guns.iter().all(|k| w.vehicle_side(*k) == if on_ship(&w, *k) { TEAM_PLAYERS } else { TEAM_BOTS }));
    take(&mut w, 0);
    take(&mut w, 1);
    for k in guns {
        let side = if on_ship(&w, k) || w.vehicles[k].home.holder != Some(2) { TEAM_PLAYERS } else { TEAM_BOTS };
        assert_eq!(w.vehicle_side(k), side);
    }
    let (w, _) = start("coast", true, quiet());
    for (k, v) in w.vehicles.iter().enumerate().filter(|(_, v)| v.home.z > 120.0) {
        assert_eq!(w.vehicle_side(k), TEAM_BOTS, "Schiffe und Boote gehören den Angreifern: Art {}", v.kind);
    }
}

/// Ganze Runden ohne Gegenwehr: Die Bots gehen auf jeder Map durch alle Ziele.
#[test]
fn unopposed_bots_take_everything_they_attack() {
    let runs: Vec<(usize, bool)> = (0..MAPS.len()).flat_map(|m| [(m, false), (m, true)]).filter(|(m, b)| Level::load(*m, *b).mode != Mode::Attack).collect();
    std::thread::scope(|s| {
        for (map, back) in runs {
            s.spawn(move || {
                let id = MAPS[map].id;
                let (mut w, mut p) = start(id, back, Config { players: 13, team_one: 0, bots: true, difficulty: PRACTICE, time_s: 3600, ..base() });
                let base = w.level.spawns[0];
                let mut log = vec![];
                for t in 0..60 * 12 {
                    p.place(&mut w, base.x, base.z);
                    let before = w.round.count(TEAM_BOTS);
                    p.run(&mut w, 30);
                    if w.round.count(TEAM_BOTS) != before {
                        log.push((t, w.round.owner[..w.round.stages].to_vec()));
                    }
                    if !w.round.playing() {
                        break;
                    }
                }
                println!("{id} {back}: {:?} {:?}, Nachschub verbraucht {}", w.round.phase, log.iter().map(|l| l.0).collect::<Vec<_>>(), w.round.used[1]);
                assert_eq!(w.round.phase, Phase::Lost, "{id} {back}: {log:?}");
            });
        }
    });
}

/// In der Übung fällt niemand: Ein einzelner Verteidiger, der stehen bleibt, bindet trotzdem nicht alle Bots.
#[test]
fn a_lone_defender_does_not_pin_the_whole_assault() {
    std::thread::scope(|s| {
        for delay in 0..6 {
            s.spawn(move || {
                let mut w = world(Config { rotation: on("coast", true), players: 13, team_one: 0, bots: true, difficulty: PRACTICE, ..base() });
                // Je nachdem, wie lange die Bots schon unterwegs sind, laufen sie ihm anders über den Weg.
                for _ in 0..delay * 15 {
                    w.step();
                }
                let mut p = Pilot::join(&mut w, "A", Class::Rifle);
                for _ in 0..500 {
                    if w.round.playing() {
                        p.run(&mut w, 30);
                    }
                }
                assert_eq!(w.round.phase, Phase::Lost, "Beitritt nach {delay}: {:?}", w.round.owner);
            });
        }
    });
}
