//! Plätze, Verhältnis und Teamwahl: Bots und Menschen auf beiden Seiten.

use super::super::round::Phase;
use super::*;
use crate::level::{Mode, MAPS};

fn sided(map: &str, back: bool, one: usize, two: usize) -> Config {
    Config { players: one + two, team_one: one, difficulty: NORMAL, rotation: on(map, back), ..Config::default() }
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
fn bots_keep_the_ratio_and_humans_need_not() {
    let mut w = world(sided("stadt", false, 2, 6));
    let counts = |w: &World| (w.target_bots(TEAM_PLAYERS), w.target_bots(TEAM_BOTS));
    assert_eq!(counts(&w), (2, 6));
    let mut ids = vec![];
    // Über den eigenen Anteil hinaus nehmen Menschen dem anderen Team die Plätze.
    for want in [(1, 6), (0, 6), (0, 5), (0, 4)] {
        ids.push(w.add_human_to("A", Class::Rifle, TEAM_PLAYERS).unwrap());
        assert_eq!(counts(&w), want);
    }
    assert!(ids.iter().all(|id| w.soldiers[w.index_of(*id).unwrap()].team == TEAM_PLAYERS));
    for _ in 0..4 {
        w.add_human_to("B", Class::Rifle, TEAM_PLAYERS).unwrap();
    }
    assert_eq!(counts(&w), (0, 0));
    assert!(w.add_human_to("C", Class::Rifle, TEAM_BOTS).is_none(), "alle Plätze haben Menschen");
    // Ohne Bots spielen nur Menschen, und zwar wo sie wollen.
    let mut w = world(Config { bots: false, ..sided("stadt", false, 2, 6) });
    w.add_human_to("A", Class::Rifle, TEAM_BOTS).unwrap();
    assert_eq!((counts(&w), w.soldiers.len()), ((0, 0), 1));
}

#[test]
fn an_empty_server_rests_and_the_first_human_starts_afresh() {
    let mut w = world(sided("flusstal", false, 16, 16));
    let still = |w: &World| (w.soldiers.iter().map(|s| (s.id, s.pos.x, s.pos.z, s.hp)).collect::<Vec<_>>(), w.round.time_left, w.round.id);
    let before = still(&w);
    (0..TICK_RATE * 20).for_each(|_| w.step());
    assert_eq!(still(&w), before);
    let a = w.add_human("A", Class::Rifle).unwrap();
    let round = w.round.id;
    (0..TICK_RATE * 20).for_each(|_| w.step());
    assert_ne!(still(&w).0, before.0, "mit einem Menschen geht es los");
    w.remove_human(a);
    let left = still(&w);
    (0..TICK_RATE * 20).for_each(|_| w.step());
    assert_eq!(still(&w), left);
    w.add_human("B", Class::Rifle).unwrap();
    assert_eq!(w.round.id, round + 1);
}

#[test]
fn a_newcomer_chooses_where_to_start_and_pays_nothing() {
    let mut w = world(Config { difficulty: DUMMY, supply: 0, ..sided("coast", false, 1, 1) });
    let id = w.enlist("A", Class::Medic, TEAM_PLAYERS).unwrap();
    let mut p = Pilot { id, cmd: Cmd { class: Class::Medic as u8, team: 1, ..Cmd::default() } };
    p.run(&mut w, 60);
    assert!(!p.me(&w).alive && w.round.playing(), "wartet auf die Wahl");
    w.restart_round();
    assert!(!p.me(&w).alive);
    p.cmd.class = Class::Sniper as u8;
    p.cmd.spawn = SPAWN_SECOND_BASE;
    p.run(&mut w, 1);
    assert!(p.me(&w).alive && p.me(&w).class == Class::Sniper);
    assert_eq!(w.round.used, [0, 0]);
    let spot = w.level.base(TEAM_PLAYERS).iter().find(|s| s.second_base).unwrap();
    assert!((p.me(&w).pos.x - spot.x).hypot(p.me(&w).pos.z - spot.z) < 40.0);
}

#[test]
fn changing_teams_costs_the_new_team_like_changing_class() {
    let mut w = world(Config { difficulty: DUMMY, ..sided("coast", false, 4, 4) });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    p.cmd.team = 1;
    p.run(&mut w, 30);
    assert!(p.me(&w).alive, "das eigene Team ist kein Wechsel");
    p.cmd.team = 2;
    p.run(&mut w, 1);
    assert!(!p.me(&w).alive && p.me(&w).team == TEAM_BOTS && p.me(&w).deaths == 0);
    assert_eq!((w.target_bots(TEAM_PLAYERS), w.target_bots(TEAM_BOTS)), (4, 3));
    p.cmd.spawn = SPAWN_BASE;
    p.run(&mut w, 30 * 5);
    assert!(!p.me(&w).alive);
    p.run(&mut w, 30 * 2);
    assert!(p.me(&w).alive);
    assert_eq!(w.round.used[1], 1);
    // Den Angreifern fehlt der Nachschub: Der Wechsel zurück wird abgelehnt.
    w.round.used[0] += w.round.tickets_left(TEAM_PLAYERS);
    p.cmd.team = 1;
    p.run(&mut w, 1);
    assert!(p.me(&w).alive && p.me(&w).team == TEAM_BOTS);
}

#[test]
fn supply_counts_half_of_all_fighters_whatever_the_ratio() {
    for (one, two, supply) in [(1, 1, 30), (6, 6, 30), (16, 16, 80), (0, 32, 80), (4, 28, 80), (28, 4, 80), (8, 9, 42)] {
        for (back, attacker) in [(false, TEAM_PLAYERS), (true, TEAM_BOTS)] {
            let mut w = world(sided("coast", back, one, two));
            for _ in 0..4.min(one + two - 1) {
                w.add_human("A", Class::Rifle).unwrap();
            }
            w.step();
            assert_eq!((w.round.supply_of(attacker), w.round.supply_of(1 - attacker)), (Some(supply), None), "{one}:{two} {back}");
            // Auch ein Teamwechsel ändert nichts am Vorrat.
            w.soldiers.iter_mut().find(|s| s.human.is_some()).unwrap().team = TEAM_BOTS;
            w.step();
            assert_eq!(w.round.supply_of(attacker), Some(supply), "{one}:{two} {back} nach Wechsel");
        }
    }
    // Ohne Bots zählen die Menschen, und wer geht, nimmt nichts mit.
    let mut w = world(quiet());
    let ids: Vec<u8> = (0..16).map(|_| w.add_human("A", Class::Rifle).unwrap()).collect();
    w.remove_human(ids[0]);
    w.step();
    assert_eq!(w.round.supply_of(TEAM_PLAYERS), Some(40));
}

#[test]
fn sizes_change_while_playing_and_never_exceed_the_snapshot() {
    let mut w = world(sided("flusstal", false, 8, 56));
    w.add_human_to("A", Class::Rifle, TEAM_BOTS).unwrap();
    assert!(w.set_crew(64, true, 56));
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
    w.add_human("B", Class::Rifle).unwrap();
    w.add_human("C", Class::Rifle).unwrap();
    for (players, one) in [(1, 0), (65, 1), (8, 9), (2, 1)] {
        assert!(!w.set_crew(players, true, one), "{players} {one}");
    }
    assert!(w.set_crew(3, false, 1));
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
    assert_eq!((one.tickets, one.bot_tickets), (30, u16::MAX));
    assert_eq!((two.tickets, two.bot_tickets), (u16::MAX, 30));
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
    assert_eq!(ids, [1, 2, 3, 4, 5], "Basis und alle vier Ziele, der Strand nur auf Wunsch");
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
/// die Angreifer kommen an ein Ziel heran. Auf drei Tests verteilt: Jeder nimmt ab `first` jede dritte Map aus `MAPS`.
fn both_sides_fight(first: usize) {
    let runs: Vec<_> = MAPS.iter().skip(first).step_by(3).flat_map(|m| [false, true].map(|back| (m.id, back))).collect();
    let failures = std::sync::Mutex::new(vec![]);
    let next = std::sync::atomic::AtomicUsize::new(0);
    std::thread::scope(|s| {
        for _ in 0..4 {
            s.spawn(|| while let Some((map, back)) = runs.get(next.fetch_add(1, std::sync::atomic::Ordering::Relaxed)) {
                // Auf großen Maps wechseln sich die Trupps je nach Zufall ab, ohne sich an einem Ziel zu treffen:
                // im Ölfeld etwa bei jedem fünften Start. Erst drei solche Starts sind ein Fehler.
                let fight = |seed: u64| {
                    let mut w = world(Config { seed, ..sided(map, *back, 32, 32) });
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
                    (one < 5 || two < 5 || !moved).then(|| format!("{map} {back}: Ausfälle {one}/{two}, umkämpft {moved}"))
                };
                let tries: Vec<String> = [1944, 1, 2].into_iter().map_while(fight).collect();
                if tries.len() == 3 {
                    failures.lock().unwrap().extend(tries);
                }
            });
        }
    });
    let failures = failures.into_inner().unwrap();
    assert!(failures.is_empty(), "{failures:#?}");
}

#[test]
fn bots_of_both_sides_fight_on_every_map_1() {
    both_sides_fight(0);
}

#[test]
fn bots_of_both_sides_fight_on_every_map_2() {
    both_sides_fight(1);
}

#[test]
fn bots_of_both_sides_fight_on_every_map_3() {
    both_sides_fight(2);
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
                    w.round.used[0], w.round.used[1], sum / ticks.max(1));
            });
        }
    });
}

/// Startplätze an der Basis selbst; der im Transportflugzeug ist eine eigene Wahl und fliegt.
fn ground(w: &World, team: u8) -> Vec<Spot> {
    ground_of(&w.level, team)
}

fn ground_of(l: &Level, team: u8) -> Vec<Spot> {
    let flies = l.vehicles.iter().any(|v| v.kind == vehicles::KIND_TRANSPORT);
    l.base(team).iter().copied().filter(|s| !(flies && s.second_base)).collect()
}

fn both_ways() -> impl Iterator<Item = (&'static str, bool)> {
    MAPS.iter().flat_map(|m| [(m.id, false), (m.id, true)])
}

/// Keiner steht in jemand anderem oder in Geometrie, und jeder kommt weg.
fn check_places(w: &World, nav: &Nav, ids: &[u8], what: &str) {
    let places: Vec<V3> = ids.iter().map(|id| w.soldiers[w.index_of(*id).unwrap()].pos).collect();
    for (n, p) in places.iter().enumerate() {
        assert!(places[..n].iter().all(|q| q.sub(*p).len() > 0.85), "{what}: zwei an derselben Stelle {p:?}");
        assert!(!w.level.overlaps_at(p.x, p.z, p.y, BODY_HALF), "{what}: steckt fest {p:?}");
        let afloat = w.level.decks.iter().any(|d| d.contains(p.x, p.z, 0.0));
        let out = nav.node(*p).is_some_and(|n| (0..w.level.objectives.len()).any(|f| nav.reachable(f, nav.place(n))));
        assert!(afloat || out, "{what}: kein Weg hinaus {p:?}");
        if afloat {
            assert!((p.y - w.level.height(p.x, p.z)).abs() < 0.6 || p.y > 1.0, "{what}: nicht an Deck {p:?}");
        }
    }
}

#[test]
fn thirty_two_players_per_team_fit_at_every_base() {
    for (map, back) in both_ways() {
        let mut w = world(Config { rotation: on(map, back), ..quiet() });
        for team in [TEAM_PLAYERS, TEAM_BOTS] {
            let ids: Vec<u8> = (0..32).map(|_| w.add_human_to("x", Class::Rifle, team).unwrap()).collect();
            // Alle an die Basis, auch auf Maps, wo Verteidiger sonst an den Zielen beginnen.
            for id in &ids {
                let i = w.index_of(*id).unwrap();
                w.soldiers[i].alive = false;
            }
            for id in &ids {
                let i = w.index_of(*id).unwrap();
                let spots = ground(&w, team);
                w.spawn_at(i, spots);
            }
            check_places(&w, &w.nav, &ids, &format!("{map} back={back} Team {}", team + 1));
        }
        // Alle zugleich zum Rundenbeginn, wie es der Server macht.
        w.restart_round();
        let ids: Vec<u8> = w.soldiers.iter().map(|s| s.id).collect();
        check_places(&w, &w.nav, &ids, &format!("{map} back={back} Rundenbeginn"));
    }
}

/// Selten, aber möglich: Alle wählen dieselbe Seite. Auch dann hat jeder seinen eigenen Platz.
#[test]
fn sixty_four_players_of_one_team_fit_at_every_base() {
    for (map, back) in both_ways() {
        for team in [TEAM_PLAYERS, TEAM_BOTS] {
            let mut w = world(Config { rotation: on(map, back), ..quiet() });
            let ids: Vec<u8> = (0..MAX_SOLDIERS).map(|_| w.add_human_to("x", Class::Rifle, team).unwrap()).collect();
            w.soldiers.iter_mut().for_each(|s| s.alive = false);
            for id in &ids {
                let (i, spots) = (w.index_of(*id).unwrap(), ground(&w, team));
                w.spawn_at(i, spots);
            }
            let what = format!("{map} back={back} Team {} allein", team + 1);
            check_places(&w, &w.nav, &ids, &what);
            if let Some(hq) = w.level.hqs.iter().find(|h| h.team == team) {
                assert!(w.soldiers.iter().all(|s| hq.encloses(s.pos)), "{what}: außerhalb der Sperrzone");
            }
        }
    }
}

/// Wer an der Basis einsteigt, steht in Deckung: kaum einsehbar, nicht im Blick von Zielen oder Gegnerbasis, und mit
/// zwei Wegen hinaus. Auf den Schiffsmaps gilt das für den Träger, der Kreuzer ist eine eigene Wahl. Messen mit `cargo run --release --example spots -- shelter MAP`.
#[test]
fn bases_are_sheltered() {
    std::thread::scope(|threads| {
        for (map, m) in MAPS.iter().enumerate() {
            for team in [TEAM_PLAYERS, TEAM_BOTS] {
                threads.spawn(move || {
                    let faults = crate::audit::shelter(map, false, team).faults();
                    assert!(faults.is_empty(), "{} Team {}: {}", m.id, team + 1, faults.join("; "));
                });
            }
        }
    });
}

#[test]
fn eight_players_fit_at_every_goal() {
    for (map, back) in both_ways() {
        let mut w = world(Config { rotation: on(map, back), ..quiet() });
        let ids: Vec<u8> = (0..8).map(|_| w.add_human("x", Class::Rifle).unwrap()).collect();
        for k in 0..w.round.stages {
            w.round.owner[k] = TEAM_PLAYERS;
            let spots = w.rally_groups(TEAM_PLAYERS).into_iter().find(|g| g.0 == w.goal_spawn_of(TEAM_PLAYERS, k)).unwrap().1;
            for id in &ids {
                let i = w.index_of(*id).unwrap();
                w.soldiers[i].alive = false;
            }
            for id in &ids {
                let i = w.index_of(*id).unwrap();
                w.spawn_at(i, spots.clone());
            }
            check_places(&w, &w.nav, &ids, &format!("{map} back={back} Ziel {k}"));
        }
    }
}

#[test]
fn newcomers_appear_out_of_sight_of_nearby_enemies() {
    let mut w = world(Config { rotation: on("flusstal", false), ..quiet() });
    let a = w.add_human("A", Class::Rifle).unwrap();
    let foe = w.add_human_to("B", Class::Sniper, TEAM_BOTS).unwrap();
    let spots = w.level.base(TEAM_PLAYERS).to_vec();
    let (i, j) = (w.index_of(a).unwrap(), w.index_of(foe).unwrap());
    let mut spared = 0;
    for s in &spots {
        // Der Gegner lauert 20 m vor einem Platz.
        let (x, z) = (s.x + 14.0, s.z - 14.0);
        w.soldiers[j].pos = v3(x, w.level.height(x, z), z);
        w.spawn_at(i, spots.clone());
        let seen = |p: V3| w.level.line_of_sight(w.soldiers[j].head(), p.add(v3(0.0, 1.1, 0.0)));
        let any_hidden = spots.iter().any(|p| !seen(v3(p.x, p.y, p.z)));
        assert!(!any_hidden || !seen(w.soldiers[i].pos), "steigt im Blickfeld ein, obwohl es Deckung gibt");
        spared += any_hidden as u32;
    }
    assert!(spared > 0, "der Test prüft etwas");
}

/// Im Gefecht liegt das umkämpfte Ziel für beide Seiten etwa gleich weit, und auch danach hat keine einen großen Vorsprung.
#[test]
fn both_sides_reach_battle_goals_in_similar_time() {
    // Map, umkämpftes Ziel, erlaubter Unterschied dort und je Rang der Entfernung (nächstes Ziel gegen nächstes Ziel usw.), in Metern
    for (map, middle, there, each) in [
        ("flusstal", "Steinbrücke", 15.0, 25.0),
        ("flugplatz", "Rollfeld", 15.0, 25.0),
        ("dschungel", "Tempel", 15.0, 25.0),
        ("stadt", "Platz", 15.0, 25.0),
        ("oelfeld", "Karawanserei", 35.0, 25.0),
        ("polar", "Flugzeugwrack", 25.0, 30.0),
    ] {
        let l = Level::load(crate::level::MAPS.iter().position(|m| m.id == map).unwrap(), false);
        let [mut a, mut b] = crate::audit::ways(&l, &crate::nav::Nav::build(&l));
        let k = l.objectives.iter().position(|o| o.name == middle).unwrap();
        assert!((a[k] - b[k]).abs() <= there, "{map}, {middle}: {:.0} m und {:.0} m", a[k], b[k]);
        a.sort_by(f32::total_cmp);
        b.sort_by(f32::total_cmp);
        for (n, (x, y)) in a.iter().zip(&b).enumerate() {
            assert!((x - y).abs() <= each, "{map}, {}. Ziel: {x:.0} m und {y:.0} m", n + 1);
        }
    }
}

#[test]
fn bases_on_land_are_closed_to_the_enemy() {
    for (map, back) in both_ways() {
        let l = Level::load(MAPS.iter().position(|m| m.id == map).unwrap(), back);
        let nav = Nav::build(&l);
        for team in [TEAM_PLAYERS, TEAM_BOTS] {
            let afloat = l.base(team).iter().any(|s| l.decks.iter().any(|d| d.contains(s.x, s.z, 0.0)));
            // Die Silokammer liegt direkt neben dem letzten Ziel.
            let chamber = map == "silo" && (team == TEAM_BOTS) != back;
            let hq = l.hqs.iter().find(|h| h.team == team);
            assert_eq!(hq.is_none(), afloat || chamber, "{map} back={back} Team {}", team + 1);
            let Some(hq) = hq else { continue };
            let closed = |s: &Spot| hq.encloses(v3(s.x, s.y, s.z));
            assert!(ground_of(&l, team).iter().all(closed));
            assert!(!l.guards.iter().any(closed), "{map}: Posten in der Sperrzone");
            assert!(l.base(enemy_of(team)).iter().chain(l.reinforcements(enemy_of(team))).all(|s| !closed(s)), "{map}: Gegner beginnt in der Sperrzone");
            // Kein üblicher Weg zwischen zwei Zielen führt hindurch.
            for (f, g) in (0..l.guards.len()).flat_map(|f| l.guards.iter().map(move |g| (f, g))).filter(|(f, g)| l.guards[*f].stage != g.stage) {
                let Some(n) = nav.node(v3(g.x, g.y, g.z)) else { continue };
                assert!(nav.usual_way(f, n).into_iter().all(|n| !hq.encloses(nav.place(n))), "{map}: Weg durch die Sperrzone");
            }
        }
    }
}

/// Auch angreifende Bots beginnen in der geschützten Basis und nicht irgendwo vor dem ersten Ziel.
#[test]
fn attacking_bots_start_inside_their_base() {
    for (map, back) in both_ways() {
        let w = world(Config { players: 64, difficulty: crate::sim::DUMMY, rotation: on(map, back), ..base() });
        for team in [TEAM_PLAYERS, TEAM_BOTS].into_iter().filter(|t| w.round.attacks(*t) && !w.seaborne(*t)) {
            let spots = w.level.base(team);
            // Wer im Transportflugzeug beginnt, sitzt auch wirklich darin.
            let flying = |s: &Soldier| s.vehicle.is_some_and(|(k, _)| w.vehicles[k].kind == vehicles::KIND_TRANSPORT);
            for s in w.soldiers.iter().filter(|s| s.team == team && s.bot.is_some() && !flying(s)) {
                let far = spots.iter().map(|p| (p.x - s.pos.x).hypot(p.z - s.pos.z)).fold(f32::MAX, f32::min);
                assert!(far < 10.0, "{map} back={back}: Bot beginnt {far:.0} m neben der Basis bei ({:.0}, {:.0})", s.pos.x, s.pos.z);
                assert!(w.level.hqs.iter().filter(|h| h.team == team).all(|h| h.contains(s.pos.x, s.pos.z)), "{map}: außerhalb der Sperrzone: {:?}", s.pos);
            }
        }
    }
}

/// Bots laufen in vollen Gefechten nicht in die Sperrzone der Gegner.
#[test]
fn bots_stay_out_of_the_enemy_base() {
    std::thread::scope(|threads| {
        for (map, back) in both_ways() {
            threads.spawn(move || {
                let mut w = world(Config { rotation: on(map, back), players: MAX_SOLDIERS, team_one: MAX_SOLDIERS / 2, ..Config::default() });
                w.add_human("x", Class::Rifle).unwrap();
                let mut dropped = vec![false; w.soldiers.len()];
                for _ in 0..TICK_RATE * 60 {
                    w.step();
                    // Wen es abgeschossen am Schirm dorthin verschlägt, der ist nicht hineingelaufen.
                    for (d, s) in dropped.iter_mut().zip(&w.soldiers) {
                        *d = s.alive && (s.chute || *d && s.hq_t > 0.0);
                    }
                    let trespasser = w.soldiers.iter().zip(&dropped).find(|(s, d)| s.bot.is_some() && !**d && s.hq_t >= 2.0).map(|t| t.0);
                    assert!(trespasser.is_none(), "{map} back={back}: {:?}", trespasser.map(|s| (&s.name, s.team, s.pos, s.vehicle)));
                }
            });
        }
    });
}

#[test]
fn a_parked_player_keeps_number_score_and_place() {
    let mut w = world(quiet());
    let mut a = Pilot::join(&mut w, "A", Class::Medic);
    let _b = Pilot::join(&mut w, "B", Class::Rifle);
    let i = a.i(&w);
    (w.soldiers[i].kills, w.soldiers[i].deaths, w.soldiers[i].hp) = (4, 2, 37.0);
    let (x, z) = (w.level.objectives[0].x, w.level.objectives[0].z);
    a.place(&mut w, x, z);
    a.run(&mut w, 5);
    let at = a.me(&w).pos;
    w.park(a.id);
    assert!(w.index_of(a.id).is_none());
    // Die Nummer bleibt vergeben, auch wenn jemand Neues kommt.
    let c = w.add_human("C", Class::Rifle).unwrap();
    assert_ne!(c, a.id);
    for _ in 0..90 {
        w.step();
    }
    assert!(w.unpark(a.id));
    assert!(!w.unpark(a.id), "nur einmal");
    let me = a.me(&w);
    assert_eq!((me.class, me.kills, me.deaths, me.hp, me.alive), (Class::Medic, 4, 2, 37.0, true));
    assert_eq!(me.pos, at);
    a.run(&mut w, 5);
    assert_eq!(a.me(&w).human.as_ref().unwrap().ack_seq, a.cmd.seq, "Eingaben kommen wieder an");
}

#[test]
fn a_parked_player_who_was_down_or_aboard_returns_accordingly() {
    let mut w = world(quiet());
    let mut a = Pilot::join(&mut w, "A", Class::Rifle);
    let mut b = Pilot::join(&mut w, "B", Class::Rifle);
    let _c = Pilot::join(&mut w, "C", Class::Rifle);
    let i = a.i(&w);
    w.kill(i, a.id);
    a.run(&mut w, 30);
    let down = a.me(&w).down_t;
    assert!(down > 0.0);
    w.park(a.id);
    assert!(w.unpark(a.id));
    assert!(!a.me(&w).alive && a.me(&w).down_t == down, "liegt weiter am Boden");

    let j = b.i(&w);
    let v = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_TANK || v.kind == vehicles::KIND_BOAT).unwrap();
    w.soldiers[j].vehicle = Some((v, 0));
    w.vehicles[v].seats[0] = Some(b.id);
    w.park(b.id);
    assert!(w.vehicles[v].seats[0].is_none(), "der Sitz wird frei");
    assert!(w.unpark(b.id));
    let me = b.me(&w);
    assert!(!me.alive && me.respawn_t == 0.0 && me.human.as_ref().unwrap().fresh, "wählt kostenlos neu");
    b.run(&mut w, 1);
}

#[test]
fn parked_places_count_and_end_with_the_round() {
    let mut w = world(Config { players: 2, bots: false, ..base() });
    let a = Pilot::join(&mut w, "A", Class::Rifle);
    let _b = Pilot::join(&mut w, "B", Class::Rifle);
    let round = w.round.id;
    w.park(a.id);
    assert!(w.add_human("C", Class::Rifle).is_none(), "der Platz ist reserviert");
    assert_eq!(w.round.id, round);
    w.restart_round();
    assert!(!w.unpark(a.id));
    assert!(w.add_human("C", Class::Rifle).is_some());
}
