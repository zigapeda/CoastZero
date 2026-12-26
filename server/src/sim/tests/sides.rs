//! Feste Seitengrößen: Bots auf beiden Seiten, Menschen auf beiden Seiten.

use super::super::round::Phase;
use super::*;
use crate::level::{Mode, MAPS};

fn sided(map: &str, back: bool, one: usize, two: usize) -> Config {
    Config { sides: Some([one, two]), difficulty: NORMAL, rotation: on(map, back), ..Config::default() }
}

fn heads(w: &World, team: u8) -> usize {
    w.soldiers.iter().filter(|s| s.team == team).count()
}

#[test]
fn bots_fill_both_sides_and_give_way_to_humans() {
    let mut w = world(sided("flusstal", false, 32, 32));
    let mut ids = vec![];
    for n in 0..64 {
        let team = (n % 2) as u8;
        let id = w.add_human_to("x", Class::Rifle, team).expect("Platz frei");
        assert_eq!(w.soldiers[w.index_of(id).unwrap()].team, team);
        ids.push(id);
        assert_eq!((heads(&w, TEAM_PLAYERS), heads(&w, TEAM_BOTS)), (32, 32), "nach {} Menschen", n + 1);
        assert!(w.snapshot_for(id).unwrap().len() <= crate::proto::MAX_PACKET);
    }
    assert!(w.soldiers.iter().all(|s| s.human.is_some()));
    assert!(w.add_human("zu viel", Class::Rifle).is_none());
    let mut unique: Vec<u8> = w.soldiers.iter().map(|s| s.id).collect();
    unique.sort();
    unique.dedup();
    assert_eq!(unique.len(), 64);
    // Die Liste passt nicht in ein Paket, kommt aber vollständig an.
    let parts = w.roster();
    assert!(parts.iter().all(|p| p.len() <= crate::proto::MAX_PACKET));
    assert_eq!(parts.iter().map(|p| p[6] as usize).sum::<usize>(), 64);
    // Wer geht, wird wieder ersetzt.
    for id in &ids[..10] {
        w.remove_human(*id);
    }
    w.sync_bots();
    assert_eq!((heads(&w, TEAM_PLAYERS), heads(&w, TEAM_BOTS)), (32, 32));
}

#[test]
fn long_names_split_the_roster() {
    let mut w = world(sided("flusstal", false, 32, 32));
    for n in 0..64 {
        w.add_human_to("🛩🛩🛩🛩🛩🛩🛩🛩🛩🛩🛩🛩🛩🛩🛩🛩", Class::Rifle, n % 2).unwrap();
    }
    let parts = w.roster();
    assert!(parts.len() > 1 && parts.iter().all(|p| p.len() <= crate::proto::MAX_PACKET));
    assert_eq!(parts.iter().map(|p| p[6] as usize).sum::<usize>(), 64);
}

#[test]
fn a_full_side_sends_the_next_human_to_the_other() {
    let mut w = world(sided("stadt", false, 1, 3));
    let team = |w: &World, id: u8| w.soldiers[w.index_of(id).unwrap()].team;
    let a = w.add_human_to("A", Class::Rifle, TEAM_PLAYERS).unwrap();
    let b = w.add_human_to("B", Class::Rifle, TEAM_PLAYERS).unwrap();
    assert_eq!((team(&w, a), team(&w, b)), (TEAM_PLAYERS, TEAM_BOTS));
    // Im Koop gibt es nur eine Seite für Menschen.
    let mut w = world(Config::default());
    let c = w.add_human_to("C", Class::Rifle, TEAM_BOTS).unwrap();
    assert_eq!(team(&w, c), TEAM_PLAYERS);
}

#[test]
fn sizes_change_while_playing_and_never_exceed_the_snapshot() {
    let mut w = world(sided("flusstal", false, 8, 56));
    let a = w.add_human_to("A", Class::Rifle, TEAM_BOTS).unwrap();
    assert!(w.set_sides(Some([56, 8])));
    for _ in 0..TICK_RATE * 5 {
        w.step();
        assert!(w.soldiers.len() <= MAX_SOLDIERS);
    }
    // Überzählige verschwinden, sobald sie fallen, dann rückt die andere Seite nach.
    for i in 0..w.soldiers.len() {
        if w.soldiers[i].bot.is_some() && w.soldiers[i].team == TEAM_BOTS {
            w.kill(i, 0);
        }
    }
    w.sync_bots();
    assert_eq!((heads(&w, TEAM_PLAYERS), heads(&w, TEAM_BOTS)), (56, 8));
    // Zurück zum Koop geht es nicht, solange jemand gegen die anderen spielt.
    assert!(!w.set_sides(None) && w.cfg.sides == Some([56, 8]));
    w.remove_human(a);
    w.add_human("B", Class::Rifle).unwrap();
    assert!(w.set_sides(None));
    assert!(w.soldiers.iter().all(|s| s.bot.is_none() || s.team == TEAM_BOTS));
}

#[test]
fn both_sides_see_the_round_from_their_own_view() {
    let mut w = world(sided("coast", false, 4, 4));
    let a = w.add_human_to("A", Class::Rifle, TEAM_PLAYERS).unwrap();
    let b = w.add_human_to("B", Class::Rifle, TEAM_BOTS).unwrap();
    w.step();
    let seen = |w: &mut World, id: u8| crate::client::parse_snapshot(&w.snapshot_for(id).unwrap()).unwrap();
    let (one, two) = (seen(&mut w, a), seen(&mut w, b));
    // Team 1 greift an: begrenzter Nachschub, je Kopf seiner Seite.
    assert_eq!((one.tickets, one.bot_tickets), (20, u16::MAX));
    assert_eq!((two.tickets, two.bot_tickets), (u16::MAX, 20));
    assert_eq!((one.progress[0], two.progress[0]), (0, 255));
    let foe = |s: &crate::client::Snapshot, id: u8| s.entities.iter().find(|e| e.id == id).unwrap().flags & 2 != 0;
    assert!(!foe(&one, a) && foe(&one, b) && foe(&two, a) && !foe(&two, b));
    w.round.phase = Phase::Won;
    assert_eq!((seen(&mut w, a).phase, seen(&mut w, b).phase), (1, 2));
}

#[test]
fn a_human_defender_starts_at_the_goals_and_returns_to_them() {
    let mut w = world(Config { difficulty: PRACTICE, ..sided("coast", false, 2, 2) });
    let b = w.add_human_to("B", Class::Rifle, TEAM_BOTS).unwrap();
    let i = w.index_of(b).unwrap();
    let o = &w.level.objectives[0];
    assert!((w.soldiers[i].pos.x - o.x).hypot(w.soldiers[i].pos.z - o.z) < 40.0, "Verteidiger beginnen vorn");
    let ids: Vec<u8> = w.rally_groups(TEAM_BOTS).iter().map(|g| g.0).collect();
    assert_eq!(ids, [1, 2, 3, 4], "Basis und alle drei Ziele");
    assert_eq!(w.rally_groups(TEAM_PLAYERS).len(), 2, "Flugzeugträger und Kriegsschiff");
}

#[test]
fn a_battle_is_won_by_holding_every_goal_for_a_while() {
    let mut w = world(Config { difficulty: DUMMY, ..sided("stadt", false, 1, 1) });
    w.add_human("A", Class::Rifle).unwrap();
    let all = |w: &mut World, team: u8| (0..w.round.stages).for_each(|k| (w.round.owner[k], w.round.progress[k]) = (team, if team == TEAM_BOTS { 0.0 } else { 1.0 }));
    all(&mut w, TEAM_BOTS);
    (0..TICK_RATE * 29).for_each(|_| w.step());
    assert!(w.round.playing());
    // Ein zurückgeholtes Ziel setzt die Frist zurück.
    (w.round.owner[0], w.round.progress[0]) = (TEAM_PLAYERS, 1.0);
    w.step();
    all(&mut w, TEAM_BOTS);
    (0..TICK_RATE * 29).for_each(|_| w.step());
    assert!(w.round.playing());
    (0..TICK_RATE * 2).for_each(|_| w.step());
    assert_eq!(w.round.phase, Phase::Lost);
}

/// Auf jeder Map und in beiden Richtungen kämpfen beide Seiten: Es gibt Ausfälle auf beiden Seiten, und
/// die Angreifer kommen an ein Ziel heran.
#[test]
fn bots_of_both_sides_fight_on_every_map() {
    let runs: Vec<_> = MAPS.iter().flat_map(|m| [false, true].map(|back| (m.id, back))).collect();
    let failures = std::sync::Mutex::new(vec![]);
    let next = std::sync::atomic::AtomicUsize::new(0);
    std::thread::scope(|s| {
        for _ in 0..4 {
            s.spawn(|| while let Some((map, back)) = runs.get(next.fetch_add(1, std::sync::atomic::Ordering::Relaxed)) {
                let mut w = world(sided(map, *back, 32, 32));
                w.add_human("Zuschauer", Class::Rifle).unwrap();
                let mut moved = false;
                for _ in 0..TICK_RATE * 150 {
                    w.step();
                    moved |= (0..w.round.stages).any(|k| w.round.is_contested(TEAM_PLAYERS, k) || w.round.is_contested(TEAM_BOTS, k));
                    assert!(w.soldiers.len() <= MAX_SOLDIERS);
                    if !w.round.playing() {
                        break;
                    }
                }
                let fallen = |team: u8| w.soldiers.iter().filter(|s| s.team == team).map(|s| s.deaths as u32).sum::<u32>();
                let (one, two) = (fallen(TEAM_PLAYERS), fallen(TEAM_BOTS));
                if one < 5 || two < 5 || !moved {
                    failures.lock().unwrap().push(format!("{map} {back}: Ausfälle {one}/{two}, umkämpft {moved}"));
                }
            });
        }
    });
    let failures = failures.into_inner().unwrap();
    assert!(failures.is_empty(), "{failures:#?}");
}

/// Ausgang ganzer Runden nur mit Bots; Ausgabe mit `--ignored --nocapture`, eine Map mit `SEITEN_MAP=coast`,
/// Größen mit `SEITEN=8:8`, der untätige Mensch sitzt mit `SEITEN_ZUSCHAUER=2` in Team 2.
#[test]
#[ignore]
fn balance_of_full_rounds() {
    let wanted = std::env::var("SEITEN_MAP").unwrap_or_default();
    let sizes: Vec<usize> = std::env::var("SEITEN").unwrap_or("32:32".into()).split(':').map(|n| n.parse().unwrap()).collect();
    let runs: Vec<_> = MAPS.iter().filter(|m| wanted.is_empty() || m.id == wanted).flat_map(|m| [false, true].map(|back| (m.id, back)))
        .flat_map(|(m, back)| [1u64, 2].map(|seed| (m, back, seed))).collect();
    let next = std::sync::atomic::AtomicUsize::new(0);
    std::thread::scope(|s| {
        for _ in 0..8 {
            s.spawn(|| while let Some((map, back, seed)) = runs.get(next.fetch_add(1, std::sync::atomic::Ordering::Relaxed)) {
                let mut w = world(Config { seed: *seed, ..sided(map, *back, sizes[0], sizes[1]) });
                // Der Zuschauer fehlt seiner Seite als Kämpfer.
                let seat = std::env::var("SEITEN_ZUSCHAUER").map_or(TEAM_PLAYERS, |t| t.parse::<u8>().unwrap() - 1);
                w.add_human_to("Zuschauer", Class::Rifle, seat).unwrap();
                let (mut slowest, mut sum, mut ticks, mut peak) = (0u128, 0u128, 0u128, 0);
                while w.round.playing() && ticks < TICK_RATE as u128 * 1800 {
                    let t = std::time::Instant::now();
                    w.step();
                    let us = t.elapsed().as_micros();
                    (slowest, sum, ticks) = (slowest.max(us), sum + us, ticks + 1);
                    peak = peak.max(w.soldiers.len());
                }
                let mode = match w.round.mode { Mode::Attack => "Team 1 greift an", Mode::Defend => "Team 2 greift an", Mode::Battle => "Gefecht" };
                println!("{map:10} {mode:17} {seed}: {:?} nach {:4.0} s, Abschnitt {}/{}, Ziele {}:{}, Nachschub verbraucht {}/{}, Takt {} us, max {slowest} us, Figuren {peak}",
                    w.round.phase, ticks as f32 / TICK_RATE as f32, w.round.section, w.level.section_count(), w.round.count(TEAM_PLAYERS), w.round.count(TEAM_BOTS),
                    w.round.used_tickets, w.round.used_bot_tickets, sum / ticks.max(1));
            });
        }
    });
}
