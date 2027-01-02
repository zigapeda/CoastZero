use super::*;
use crate::level::Mode;
use crate::proto::MAX_PACKET;

mod bunker;
mod ferry;
mod fleet;
mod goals;
mod lockers;
mod modes;
mod pings;
mod score;
mod senses;
mod service;
mod sides;

/// So viele Ticks dauern Heilen, Wiederbeleben und Auffüllen.
pub(super) const WORK: usize = (WORK_SECS * TICK_RATE as f32) as usize;

pub(super) fn world(cfg: Config) -> World {
    World::new(cfg)
}

/// Nur diese Map, immer aus derselben Richtung.
pub(super) fn on(map: &str, back: bool) -> Vec<Stop> {
    vec![Stop { map: MAPS.iter().position(|m| m.id == map).unwrap(), back, both: false, night: false, weather: Weather::Clear }]
}

/// Alle Bots in Team 2: Mit `players: n + 1` und einem Menschen in Team 1 sind es `n`.
fn base() -> Config {
    Config { players: 19, team_one: 0, capture_secs: 12.0, ..Config::default() }
}

pub(super) fn quiet() -> Config {
    Config { players: MAX_SOLDIERS, bots: false, ..base() }
}

/// So viele Bots soll Team 2 zusätzlich zu den Menschen haben.
fn set_bots(w: &mut World, n: usize) {
    (w.cfg.players, w.cfg.team_one, w.cfg.bots) = (w.humans() + n, 0, true);
}

/// Gibt den Menschen ein Ziel, als hätten sie es gerade erobert, samt Ende des Abschnitts.
fn take(w: &mut World, k: usize) {
    (w.round.owner[k], w.round.progress[k], w.round.grace[k]) = (TEAM_PLAYERS, 1.0, 8.0);
    while w.round.mode == Mode::Attack && w.round.section + 1 < w.level.section_count()
        && (0..w.round.stages).all(|k| !w.round.is_open(k) || w.round.owns(TEAM_PLAYERS, k)) {
        w.round.section += 1;
    }
    w.reassign_bots();
}

/// Küste und Insel: Der Strand ist gefallen, der Kampf um die Ziele dahinter beginnt. Die Bots werden neu verteilt.
fn past_the_beach(w: &mut World) {
    let attacker = w.round.attacker();
    for k in w.level.outposts.clone() {
        (w.round.owner[k], w.round.progress[k]) = (attacker, if attacker == TEAM_PLAYERS { 1.0 } else { 0.0 });
        w.round.section = w.round.section.max(w.level.section_of(k) + 1);
    }
    if !w.level.outposts.is_empty() {
        w.spawn_all_bots();
    }
}

/// Gibt den Bots ein Ziel und besetzt alles neu.
fn garrison(w: &mut World, k: usize) {
    (w.round.owner[k], w.round.progress[k]) = (TEAM_BOTS, 0.0);
    w.spawn_all_bots();
}

/// Steuert einen Spieler wie ein Client: fortlaufende Kommandos mit Zählern.
pub(super) struct Pilot {
    pub(super) id: u8,
    pub(super) cmd: Cmd,
}

impl Pilot {
    pub(super) fn join(w: &mut World, name: &str, class: Class) -> Pilot {
        let id = w.add_human(name, class).expect("Platz frei");
        let mut p = Pilot { id, cmd: Cmd { class: class as u8, yaw: 0.0, ..Cmd::default() } };
        p.run(w, 1); // erstes Kommando legt die Zählerbasis fest
        p
    }
    pub(super) fn send(&mut self, w: &mut World) {
        self.cmd.seq += 1;
        self.cmd.view_tick = w.tick as f32;
        w.push_cmd(self.id, self.cmd);
    }
    pub(super) fn run(&mut self, w: &mut World, ticks: usize) {
        for _ in 0..ticks {
            self.send(w);
            w.step();
        }
    }
    pub(super) fn i(&self, w: &World) -> usize {
        w.index_of(self.id).unwrap()
    }
    pub(super) fn me<'a>(&self, w: &'a World) -> &'a Soldier {
        &w.soldiers[self.i(w)]
    }
    pub(super) fn place(&mut self, w: &mut World, x: f32, z: f32) {
        let i = self.i(w);
        let y = w.level.height(x, z);
        w.soldiers[i].pos = v3(x, y, z);
        w.soldiers[i].history = [v3(x, y, z); HISTORY];
    }
    pub(super) fn aim(&mut self, w: &World, target: V3) {
        let eye = self.me(w).pos.add(v3(0.0, EYE, 0.0));
        let (yaw, pitch) = yaw_pitch_to(eye, target);
        self.cmd.yaw = yaw;
        self.cmd.pitch = pitch;
    }
}

pub(super) fn add_bot_at(w: &mut World, x: f32, z: f32) -> usize {
    set_bots(w, 1);
    w.spawn_all_bots();
    let i = w.soldiers.iter().position(|s| s.bot.is_some()).unwrap();
    let y = w.level.height(x, z);
    w.soldiers[i].pos = v3(x, y, z);
    w.soldiers[i].history = [v3(x, y, z); HISTORY];
    i
}

#[test]
fn commands_move_the_player_and_are_acknowledged() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let z0 = p.me(&w).pos.z;
    p.cmd.buttons = BTN_FWD;
    p.run(&mut w, 30);
    let me = p.me(&w);
    assert!(me.pos.z < z0 - 2.5, "bewegt: {} -> {}", z0, me.pos.z);
    assert_eq!(me.human.as_ref().unwrap().ack_seq, 31);
}

#[test]
fn a_flood_of_commands_does_not_speed_up_movement() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let z0 = p.me(&w).pos.z;
    p.cmd.buttons = BTN_FWD;
    for _ in 0..30 {
        for _ in 0..4 {
            p.send(&mut w);
        }
        w.step();
    }
    let moved = z0 - p.me(&w).pos.z;
    // Höchstens Guthaben 6 plus 30 Takte in flachem Wasser.
    assert!(moved <= 36.0 * WALK_SPEED * DT, "moved={moved}");
}

#[test]
fn counters_do_not_trigger_actions_on_join() {
    let mut w = world(quiet());
    let id = w.add_human("A", Class::Sniper).unwrap();
    w.push_cmd(id, Cmd { seq: 1, shot: 200, use_: 7, restart: 9, class: 1, ..Cmd::default() });
    w.step();
    let s = &w.soldiers[w.index_of(id).unwrap()];
    assert_eq!(s.ammo[0], 5);
    assert!(s.vehicle.is_none());
}

#[test]
fn medic_heals_nearby_allies_with_cooldown() {
    let mut w = world(quiet());
    let mut medic = Pilot::join(&mut w, "M", Class::Medic);
    let mut friend = Pilot::join(&mut w, "F", Class::Rifle);
    let mut far = Pilot::join(&mut w, "W", Class::Rifle);
    medic.place(&mut w, 0.0, 60.0);
    friend.place(&mut w, 5.0, 60.0);
    far.place(&mut w, 40.0, 60.0);
    for p in [&medic, &friend, &far] {
        let i = p.i(&w);
        w.soldiers[i].hp = 30.0;
    }
    medic.cmd.ability += 1;
    medic.run(&mut w, WORK - 2);
    assert_eq!(friend.me(&w).hp, 30.0, "Heilen braucht Zeit");
    medic.run(&mut w, 4);
    assert_eq!(friend.me(&w).hp, 85.0);
    assert_eq!(medic.me(&w).hp, 85.0);
    assert_eq!(far.me(&w).hp, 30.0);
    medic.cmd.ability += 1;
    medic.run(&mut w, WORK + 2);
    assert_eq!(friend.me(&w).hp, 85.0, "Abklingzeit");
    friend.cmd.ability += 1;
    friend.run(&mut w, WORK + 2);
    assert_eq!(far.me(&w).hp, 30.0, "nur Sanitäter heilen");
}

#[test]
fn sniper_needs_one_click_per_shot_and_kills_at_long_range() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "S", Class::Sniper);
    p.place(&mut w, 22.0, 66.0);
    let bot = add_bot_at(&mut w, 22.0, 36.0);
    w.soldiers[bot].bot.as_mut().unwrap().reaction = 100.0;
    let target = w.soldiers[bot].pos.add(v3(0.0, 1.65, 0.0));
    p.aim(&w, target);
    p.cmd.buttons = BTN_UP | BTN_FIRE;
    p.run(&mut w, 2);
    assert_eq!(p.me(&w).ammo[0], 5, "Halten allein schießt nicht");
    p.cmd.shot += 1;
    p.run(&mut w, 1);
    assert_eq!(p.me(&w).ammo[0], 4);
    assert!(!w.soldiers[bot].alive);
    assert_eq!(p.me(&w).kills, 1);
}

#[test]
fn walls_block_shots_and_friendly_fire_is_off() {
    let mut w = world(quiet());
    let mut a = Pilot::join(&mut w, "A", Class::Sniper);
    let mut b = Pilot::join(&mut w, "B", Class::Rifle);
    a.place(&mut w, -21.0, 31.0);
    b.place(&mut w, -21.0, 43.0);
    let bot = add_bot_at(&mut w, -21.0, 19.0); // hinter der Brustwehr
    let target = w.soldiers[bot].pos.add(v3(0.0, 0.5, 0.0));
    a.aim(&w, target);
    a.cmd.buttons = BTN_UP;
    a.cmd.shot += 1;
    a.run(&mut w, 1);
    assert_eq!(w.soldiers[bot].hp, 100.0);
    let friend = b.me(&w).pos.add(v3(0.0, 1.0, 0.0));
    for _ in 0..45 {
        a.run(&mut w, 1);
    }
    a.aim(&w, friend);
    a.cmd.shot += 1;
    a.run(&mut w, 1);
    assert_eq!(b.me(&w).hp, 100.0);
}

#[test]
fn lag_compensation_hits_where_the_client_saw_the_target() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "S", Class::Sniper);
    p.place(&mut w, 0.0, 80.0);
    let bot = add_bot_at(&mut w, 0.0, 60.0);
    w.cfg.difficulty = DUMMY;
    let seen_tick = w.tick as f32;
    let seen = w.soldiers[bot].pos;
    // Ziel läuft seitwärts weg; die Historie merkt sich die alten Orte.
    for k in 1..=5 {
        w.soldiers[bot].pos = v3(k as f32 * 0.5, seen.y, seen.z);
        w.soldiers[bot].bot.as_mut().unwrap().mode = bots::Mode::Guard;
        p.run(&mut w, 1);
    }
    p.aim(&w, seen.add(v3(0.0, 1.0, 0.0)));
    p.cmd.buttons = BTN_UP;
    p.cmd.shot += 1;
    p.cmd.seq += 1;
    p.cmd.view_tick = seen_tick;
    w.push_cmd(p.id, p.cmd);
    w.step();
    assert_eq!(w.soldiers[bot].hp, 20.0, "Treffer trotz Bewegung");
}

fn stand_on_objective(w: &mut World, p: &mut Pilot, k: usize) {
    let o = w.level.objectives[k].clone();
    p.place(w, o.x + 3.0, o.z + 3.0);
    if let Some(y) = o.floor {
        w.soldiers.iter_mut().find(|s| s.id == p.id).unwrap().pos.y = y;
    }
}

#[test]
fn capturing_all_objectives_wins_and_restart_resets() {
    let mut w = world(Config { capture_secs: 1.0, rotation: on("coast", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let mut q = Pilot::join(&mut w, "B", Class::Medic);
    for (n, k) in [3, 0, 1, 2].into_iter().enumerate() {
        assert_eq!((w.round.count(TEAM_PLAYERS), w.round.section), (n, n));
        stand_on_objective(&mut w, &mut p, k);
        for _ in 0..40 {
            p.send(&mut w);
            q.run(&mut w, 1);
        }
    }
    assert_eq!(w.round.phase, round::Phase::Won);
    let id = w.round.id;
    p.cmd.restart += 1;
    p.run(&mut w, 1);
    assert_eq!(w.round.id, id, "kurze Sperre nach Rundenende");
    for _ in 0..100 {
        p.run(&mut w, 1);
    }
    p.cmd.restart += 1;
    p.run(&mut w, 1);
    assert_eq!(w.round.id, id + 1);
    assert_eq!((w.round.phase, w.round.section, w.round.progress), (round::Phase::Play, 0, [0.0; MAX_OBJECTIVES]));
    assert!(p.me(&w).alive && p.me(&w).pos.z > 80.0);
}

#[test]
fn defender_bots_drive_a_tank_and_fly_a_helicopter_on_both_maps() {
    for (map, back) in [("coast", false), ("coast", true), ("flusstal", false), ("flusstal", true)] {
        let mut w = world(Config { players: 13, team_one: 0, bots: true, difficulty: NORMAL, rotation: on(map, back), ..base() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        if !w.seaborne(TEAM_BOTS) {
            past_the_beach(&mut w);
        }
        let tank = w.vehicles.iter().position(|v| v.home.defender && v.kind == vehicles::KIND_TANK).unwrap();
        let landing = w.seaborne(TEAM_BOTS);
        // Von See aus nehmen sie den an Deck, der als Ersatzfahrzeug wiederkommt.
        let heli = w.vehicles.iter().position(|v| v.home.defender && v.kind == vehicles::KIND_HELI && (v.home.restock_secs > 0.0) == landing).unwrap();
        let start = w.vehicles[tank].pos;
        // Wer unterwegs einen Gegner sieht, kämpft erst; auf der Küste setzen die Angreifer vorher über.
        for _ in 0..if landing { 90 } else { 0 } {
            if w.vehicle_team(tank).is_some() && w.vehicle_team(heli).is_some() {
                break;
            }
            p.run(&mut w, 30);
        }
        p.run(&mut w, 30 * if landing { 10 } else { 30 });
        assert_eq!(w.vehicle_team(tank), Some(TEAM_BOTS), "{map}: kein Bot im Panzer");
        assert!(w.vehicles[tank].pos.sub(start).len_xz() > 8.0, "{map}: Panzer fährt nicht, {:?} / {:?}", start, w.vehicles[tank].pos);
        assert_eq!(w.vehicle_team(heli), Some(TEAM_BOTS), "{map}: kein Bot im Hubschrauber");
        let flight = w.vehicles[heli].pos;
        assert!(flight.y - w.level.height(flight.x, flight.z) > 6.0, "{map}: Hubschrauber ist nicht abgehoben");
        let pad = w.vehicles[heli].home;
        assert!((flight.x - pad.x).hypot(flight.z - pad.z) > 8.0, "{map}: Hubschrauber hat den Startplatz nicht verlassen");
        let driver = w.vehicles[tank].seats[0];
        let at = w.vehicles[tank].pos;
        p.place(&mut w, at.x, at.z);
        assert!(!w.board_vehicle(p.i(&w), tank), "Gegnerisches Fahrzeug ist besetzt");
        assert_eq!(w.vehicles[tank].seats[0], driver);
    }
}

/// Auf Flusstal stehen die Panzer der Bots hintereinander: Der hintere fährt um den vorderen herum, keiner bleibt hängen.
#[test]
fn bot_tanks_drive_around_each_other() {
    for back in [false, true] {
        let mut w = world(Config { players: 13, team_one: 0, bots: true, difficulty: NORMAL, rotation: on("flusstal", back), ..base() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let tanks: Vec<usize> = (0..w.vehicles.len()).filter(|k| w.vehicles[*k].home.defender && w.vehicles[*k].kind == vehicles::KIND_TANK).collect();
        assert_eq!(tanks.len(), 2);
        for _ in 0..30 * 35 {
            p.run(&mut w, 1);
            let deep = vehicles::tank_depth(&w.vehicles[tanks[0]], &w.vehicles[tanks[1]]);
            assert!(deep < 0.05, "{back}: {deep} m ineinander");
        }
        for k in tanks {
            let v = &w.vehicles[k];
            assert!(v.occupied() && (v.pos.x - v.home.x).hypot(v.pos.z - v.home.z) > 40.0, "{back}: Panzer {k} kommt nicht voran, {:?}", v.pos);
        }
    }
}

#[test]
fn a_counterattack_takes_back_an_objective_of_the_running_section() {
    let mut w = world(Config { rotation: on("hafen", false), players: 9, team_one: 0, bots: true, difficulty: NORMAL, ..base() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    take(&mut w, 0);
    take(&mut w, 1);
    for s in w.soldiers.iter_mut().filter(|s| s.bot.is_some()) {
        let (x, z) = s.bot.as_ref().unwrap().post;
        s.pos = v3(x, w.level.height(x, z), z);
    }
    assert!(w.rally_groups(TEAM_PLAYERS).iter().any(|g| g.0 == w.goal_spawn_of(TEAM_PLAYERS, 1)));
    p.run(&mut w, 30 * 7);
    assert_eq!(w.round.progress[1], 1.0, "kurze Sicherungszeit nach der Einnahme");
    let mut announced = false;
    for _ in 0..30 * 90 {
        p.run(&mut w, 1);
        announced |= w.events.iter().any(|e| e.kind == EV_CAPTURE && e.a == 1 && e.b == TEAM_BOTS);
        if announced {
            break;
        }
    }
    assert!(announced && w.round.owns(TEAM_BOTS, 1), "Bots müssen das leere Ziel zurückerobern");
    assert!(w.round.is_open(1) && !w.rally_groups(TEAM_PLAYERS).iter().any(|g| g.0 == w.goal_spawn_of(TEAM_PLAYERS, 1)));
    assert!(w.round.owns(TEAM_PLAYERS, 0) && w.round.progress[0] == 1.0, "das erste Ziel ist endgültig gefallen");
}

#[test]
fn an_even_defense_pauses_a_counterattack() {
    let mut w = world(Config { rotation: on("hafen", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    take(&mut w, 0);
    take(&mut w, 1);
    let (x, z) = (w.level.objectives[1].x, w.level.objectives[1].z);
    p.place(&mut w, x, z);
    add_bot_at(&mut w, x, z + 2.0);
    w.round.progress[1] = 0.6;
    w.step_round();
    assert_eq!(w.round.progress[1], 0.6);
    assert_ne!(w.round.contested[0] & 2, 0);
}

#[test]
fn restart_with_bots_and_several_players_in_the_same_tick() {
    let mut w = world(Config { players: 13, team_one: 0, bots: true, ..base() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let mut q = Pilot::join(&mut w, "B", Class::Medic);
    w.round.phase = round::Phase::Lost;
    for _ in 0..100 {
        p.send(&mut w);
        q.run(&mut w, 1);
    }
    let id = w.round.id;
    p.cmd.restart += 1;
    q.cmd.restart += 1;
    p.send(&mut w);
    q.run(&mut w, 1);
    assert_eq!((w.round.id, w.round.phase), (id + 1, round::Phase::Play), "genau ein Neustart");
    p.send(&mut w);
    q.run(&mut w, 1);
    assert_eq!(w.soldiers.len(), 13);
    assert!(p.me(&w).alive && q.me(&w).alive);
}

#[test]
fn the_defence_gives_way_to_humans_and_reinforces_slowly() {
    let mut w = world(Config { players: 10, team_one: 0, bots: true, difficulty: DUMMY, ..base() });
    let bots = |w: &World| w.soldiers.iter().filter(|s| s.bot.is_some()).count();
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    assert_eq!(bots(&w), 9);
    let _q = Pilot::join(&mut w, "B", Class::Rifle);
    let r = Pilot::join(&mut w, "C", Class::Rifle);
    w.remove_human(r.id);
    for i in 0..w.soldiers.len() {
        if w.soldiers[i].bot.is_some() {
            w.kill(i, 0);
        }
    }
    p.run(&mut w, 30 * 13); // Wartezeit nach dem Ausfall ist um
    let alive = w.soldiers.iter().filter(|s| s.bot.is_some() && s.alive).count();
    assert!((1..=4).contains(&alive), "tröpfelnder Nachschub, nicht alle auf einmal: {alive}");
    p.run(&mut w, 30 * 30);
    assert_eq!(bots(&w), 8, "zwei Menschen");
}

#[test]
fn bots_do_not_stand_inside_each_other() {
    let w = world(Config { players: 49, team_one: 0, bots: true, ..base() });
    let posts: Vec<V3> = w.soldiers.iter().map(|s| s.pos).collect();
    for (i, a) in posts.iter().enumerate() {
        assert!(!w.level.overlaps_block(a.x, a.z, BODY_HALF));
        for b in &posts[i + 1..] {
            assert!(a.sub(*b).len_xz() > 0.7, "{a:?} {b:?}");
        }
    }
}

#[test]
fn players_at_the_landing_point_are_left_alone_until_they_shoot() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    // Nahe den Startplätzen, aber mit freiem Blick übers Deck
    p.place(&mut w, -58.0, 203.0);
    let at = p.me(&w).pos;
    let bot = add_bot_at(&mut w, at.x - 18.0, at.z);
    w.soldiers[bot].yaw = -std::f32::consts::FRAC_PI_2;
    p.run(&mut w, 60);
    assert_eq!(w.soldiers[bot].bot.as_ref().unwrap().foe, None);
    p.cmd.shot += 1;
    p.cmd.pitch = 1.0;
    p.run(&mut w, 12);
    assert!(w.soldiers[bot].bot.as_ref().unwrap().foe.is_some());
}

#[test]
fn a_slightly_early_click_still_fires() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "S", Class::Sniper);
    p.cmd.shot += 1;
    p.run(&mut w, 30);
    assert_eq!(p.me(&w).ammo[0], 4);
    p.cmd.shot += 1; // 0,2 s vor Ablauf der 1,2 s
    p.run(&mut w, 12);
    assert_eq!(p.me(&w).ammo[0], 3);
    p.cmd.shot += 1; // viel zu früh: verfällt
    p.run(&mut w, 45);
    assert_eq!(p.me(&w).ammo[0], 3);
}

#[test]
fn a_tank_stays_vulnerable_without_rocket_bots() {
    let mut w = world(Config { difficulty: NORMAL, ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_TANK);
    let at = w.vehicles[k].pos;
    add_bot_at(&mut w, at.x, at.z - 14.0);
    p.run(&mut w, 30 * 40);
    assert!(w.vehicles[k].hp < 560.0, "hp={}", w.vehicles[k].hp);
}

#[test]
fn a_killing_shot_alerts_the_neighbours() {
    let mut w = world(Config { players: 3, team_one: 0, bots: true, ..base() });
    let ids: Vec<usize> = (0..w.soldiers.len()).collect();
    for (n, i) in ids.iter().enumerate() {
        w.soldiers[*i].pos = v3(n as f32 * 3.0, 4.0, 0.0);
    }
    w.damage_soldier(ids[0], 200.0, 1, v3(0.0, 2.0, 80.0), v3(0.0, 4.0, 0.0));
    assert!(!w.soldiers[ids[0]].alive);
    assert_eq!(w.soldiers[ids[1]].bot.as_ref().unwrap().mode, bots::Mode::Search);
}

/// Während der Teamwahl gesammelte Kommandos dürfen die Eingaben danach nicht verzögern.
#[test]
fn commands_from_the_lobby_do_not_delay_the_first_input() {
    let mut w = world(quiet());
    let id = w.add_human("A", Class::Rifle).unwrap();
    for seq in 1..=8 {
        w.push_cmd(id, Cmd { seq, ..Cmd::default() });
    }
    w.step();
    let h = w.soldiers[w.index_of(id).unwrap()].human.as_ref().unwrap();
    assert_eq!((h.ack_seq, h.queue.len()), (8, 0));
}

/// Ohne Guthaben, etwa nach einem Stocken des Servers beim Mapwechsel, baut sich der Rückstand trotzdem ab.
#[test]
fn a_backlog_without_credit_does_not_stay() {
    // Im Stehen ist er sofort weg, im Laufen nach gut einer Sekunde.
    for walking in [false, true] {
        let mut w = world(quiet());
        let p = Pilot::join(&mut w, "A", Class::Rifle);
        let i = p.i(&w);
        let mut seq = w.soldiers[i].human.as_ref().unwrap().newest_seq;
        let base = Cmd { buttons: if walking { BTN_FWD } else { 0 }, ..p.cmd.clone() };
        let push = |w: &mut World, seq: &mut u32| {
            *seq += 1;
            w.push_cmd(p.id, Cmd { seq: *seq, ..base.clone() });
        };
        for _ in 0..8 {
            push(&mut w, &mut seq);
        }
        w.soldiers[i].human.as_mut().unwrap().credit = 0.0;
        for _ in 0..if walking { TICK_RATE * 2 } else { 1 } {
            push(&mut w, &mut seq);
            w.step();
        }
        let h = w.soldiers[p.i(&w)].human.as_ref().unwrap();
        assert!(seq - h.ack_seq <= 1, "läuft: {walking}, {} Kommandos Rückstand", seq - h.ack_seq);
    }
}

/// Ein kurzer Schwall bei schon länger knappem Rückstand geht nicht verloren, auch nicht der Sprung darin.
#[test]
fn a_short_burst_is_not_dropped() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    p.place(&mut w, 0.0, 60.0);
    p.cmd.buttons = BTN_FWD;
    p.send(&mut w);
    let i = p.i(&w);
    w.soldiers[i].human.as_mut().unwrap().credit = 0.0;
    for _ in 0..TICK_RATE * 2 {
        p.send(&mut w);
        w.step();
    }
    assert!(p.me(&w).human.as_ref().unwrap().backlog > TICK_RATE + 10);
    p.cmd.stance = STANCE_JUMP;
    p.send(&mut w);
    p.cmd.stance = 0;
    p.send(&mut w);
    p.send(&mut w);
    let mut jumped = false;
    for _ in 0..10 {
        w.step();
        jumped |= p.me(&w).vy > 0.0;
    }
    assert!(jumped);
}

#[test]
fn a_standing_input_backlog_is_drained() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    // Kurzer Aussetzer: nichts kommt an, danach alles auf einmal.
    for _ in 0..3 {
        w.step();
    }
    for _ in 0..3 {
        p.send(&mut w);
    }
    p.run(&mut w, 90);
    assert!(p.me(&w).human.as_ref().unwrap().queue.len() <= 1);
}

#[test]
fn bots_on_the_objective_contest_it() {
    let mut w = world(Config { capture_secs: 1.0, difficulty: DUMMY, ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    past_the_beach(&mut w);
    stand_on_objective(&mut w, &mut p, 0);
    let o = w.level.objectives[0].clone();
    add_bot_at(&mut w, o.x - 3.0, o.z);
    p.run(&mut w, 10);
    assert_eq!(w.round.contested[0], 1);
    assert_eq!(w.round.progress[0], 0.0);
}

#[test]
fn running_out_of_tickets_loses_the_round() {
    let mut w = world(Config { supply: 0, ..quiet() });
    let p = Pilot::join(&mut w, "A", Class::Rifle);
    let i = p.i(&w);
    w.damage_soldier(i, 500.0, 0, V3::default(), V3::default());
    w.step();
    assert_eq!(w.round.phase, round::Phase::Lost);
}

#[test]
fn a_new_class_works_anywhere_but_forces_a_respawn() {
    let mut w = world(Config { supply: 5, ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_TANK);
    p.run(&mut w, 30);
    p.cmd.class = Class::Medic as u8;
    p.run(&mut w, 2);
    let me = p.me(&w);
    assert!(!me.alive && me.down_t == 0.0 && me.respawn_t > 5.0 && me.deaths == 0 && me.vehicle.is_none());
    assert!(w.vehicles[k].alive && w.vehicles[k].seats.iter().all(|s| s.is_none()), "Panzer bleibt leer stehen");
    // Auf der Karte darf man sich noch umentscheiden.
    p.cmd.class = Class::Sniper as u8;
    p.cmd.spawn = SPAWN_BASE;
    p.run(&mut w, 30 * 5);
    assert!(!p.me(&w).alive, "die Wartezeit gilt");
    p.run(&mut w, 40);
    assert!(p.me(&w).alive && p.me(&w).class == Class::Sniper && w.round.tickets_left(TEAM_PLAYERS) == 29);
    // Wiederbelebt mit anderer Wunschklasse: weiterspielen, die Klasse gilt erst beim nächsten Einstieg.
    let i = p.i(&w);
    w.kill(i, 0);
    p.cmd.class = Class::Engineer as u8;
    p.run(&mut w, 2);
    w.soldiers[i].alive = true;
    w.soldiers[i].hp = 50.0;
    p.run(&mut w, 30);
    assert!(p.me(&w).alive && p.me(&w).class == Class::Sniper);
}

#[test]
fn a_class_clicked_just_as_the_wait_ends_applies_at_once_and_the_last_ticket_is_safe() {
    let mut w = world(Config { supply: 1, ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let i = p.i(&w);
    p.run(&mut w, 30);
    w.spawn_human(i);
    p.cmd.class = Class::Medic as u8;
    p.run(&mut w, 1);
    assert!(p.me(&w).alive && p.me(&w).class == Class::Medic);
    p.run(&mut w, 30);
    w.round.used[0] = 6;
    p.cmd.class = Class::Rifle as u8;
    p.run(&mut w, 5);
    assert!(p.me(&w).alive && p.me(&w).class == Class::Medic, "ohne Nachschub kein Wechsel");
}

#[test]
fn a_fresh_spawn_changes_class_only_once_for_free() {
    let mut w = world(Config { supply: 5, ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let i = p.i(&w);
    p.run(&mut w, 30);
    w.spawn_human(i);
    p.cmd.class = Class::Medic as u8;
    p.run(&mut w, 1);
    assert!(p.me(&w).alive && p.me(&w).class == Class::Medic);
    p.cmd.class = Class::Sniper as u8;
    p.run(&mut w, 1);
    assert!(!p.me(&w).alive, "der zweite Wechsel kostet einen Einstieg");
}

#[test]
fn only_as_many_players_change_class_as_can_come_back() {
    let mut w = world(Config { supply: 5, ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let mut q = Pilot::join(&mut w, "B", Class::Rifle);
    for _ in 0..30 {
        p.send(&mut w);
        q.run(&mut w, 1);
    }
    w.round.used[0] += w.round.tickets_left(TEAM_PLAYERS) - 1;
    p.cmd.class = Class::Medic as u8;
    p.run(&mut w, 2);
    q.cmd.class = Class::Medic as u8;
    q.run(&mut w, 2);
    assert!(!p.me(&w).alive && q.me(&w).alive, "ein Nachschub reicht nur für einen");
}

#[test]
fn a_shot_right_after_changing_seats_comes_from_the_new_seat() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_BOAT);
    let i = p.i(&w);
    for seat in [1, 6, 7, 0] {
        w.change_seat(i, seat);
        let at = w.soldiers[i].pos;
        w.carry_crew(k);
        assert_eq!(w.soldiers[i].vehicle, Some((k, seat)));
        assert!(at.sub(w.soldiers[i].pos).len() < 1e-4, "Platz {seat}: {at:?}");
    }
}

#[test]
fn a_falling_helicopter_never_lands_softly_on_its_last_centimetres() {
    for step in 0..30 {
        let mut w = world(quiet());
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let k = board(&mut w, &mut p, vehicles::KIND_HELI);
        let (x, z) = (0.0, 20.0);
        w.vehicles[k].pos = v3(x, w.level.height(x, z) + 10.0 + step as f32 * 0.03, z);
        let i = p.i(&w);
        w.vacate_seat(i);
        p.place(&mut w, -60.0, 60.0);
        for _ in 0..30 * 6 {
            p.run(&mut w, 1);
        }
        assert!(!w.vehicles[k].alive, "Schritt {step}: heil gelandet");
    }
}

#[test]
fn respawn_uses_a_shared_ticket() {
    let mut w = world(Config { supply: 5, ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let i = p.i(&w);
    w.damage_soldier(i, 500.0, 0, V3::default(), V3::default());
    // Liegen bleiben, dann Wartezeit, dann Wahl: ohne Wahl kein Einstieg.
    p.run(&mut w, 30 * 19);
    assert!(p.me(&w).down_t > 0.0 && p.me(&w).respawn_t == RESPAWN_SECS);
    p.run(&mut w, 30 * 9);
    assert!(!p.me(&w).alive && p.me(&w).respawn_t == 0.0);
    // Ein nicht erobertes Ziel ist kein Einstiegspunkt.
    p.cmd.spawn = w.goal_spawn_of(TEAM_PLAYERS, 0);
    p.run(&mut w, 5);
    assert!(!p.me(&w).alive);
    assert_eq!(w.round.tickets_left(TEAM_PLAYERS), 30);
    p.cmd.spawn = SPAWN_BASE;
    p.run(&mut w, 2);
    assert!(p.me(&w).alive);
    assert_eq!(w.round.tickets_left(TEAM_PLAYERS), 29);
}

#[test]
fn confirming_death_starts_the_wait_and_ends_the_chance_of_revival() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let mut m = Pilot::join(&mut w, "M", Class::Medic);
    let i = p.i(&w);
    let at = m.me(&w).pos;
    w.soldiers[i].pos = at;
    w.kill(i, 0);
    p.cmd.confirm += 1;
    p.cmd.spawn = SPAWN_BASE;
    p.run(&mut w, 2);
    assert_eq!(p.me(&w).down_t, 0.0);
    trigger(&mut m, &mut w, 2);
    assert!(!p.me(&w).alive);
    p.run(&mut w, 30 * 6);
    assert!(p.me(&w).alive && w.round.used[0] == 1);
}

#[test]
fn without_tickets_the_fallen_can_always_be_revived() {
    let mut w = world(Config { supply: 0, ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let mut m = Pilot::join(&mut w, "M", Class::Medic);
    let i = p.i(&w);
    w.soldiers[i].pos = m.me(&w).pos;
    w.kill(i, 0);
    p.cmd.confirm += 1;
    p.cmd.spawn = SPAWN_BASE;
    p.run(&mut w, 30 * 40);
    assert!(!p.me(&w).alive);
    trigger(&mut m, &mut w, 2);
    m.run(&mut w, WORK + 2);
    assert!(p.me(&w).alive);
}

#[test]
fn hits_report_the_damage_that_was_dealt() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let i = p.i(&w);
    let id = p.id;
    w.damage_soldier(i, 26.0, 9, V3::default(), V3::default());
    w.damage_soldier(i, 500.0, 9, V3::default(), V3::default());
    let hits: Vec<u8> = w.events.iter().filter(|e| e.kind == EV_HIT && e.a == id).map(|e| e.value).collect();
    assert_eq!(hits, vec![26, 74]);
    p.run(&mut w, 1);
}

#[test]
fn head_shots_deal_more_damage_and_are_reported() {
    for crouching in [false, true] {
        let mut w = world(quiet());
        let p = Pilot::join(&mut w, "A", Class::Rifle);
        let b = tough_bot(&mut w, 0.0, 40.0);
        w.soldiers[b].crouching = crouching;
        let feet = w.soldiers[b].pos;
        let drop = if crouching { CROUCH_DROP } else { 0.0 };
        for (y, damage, value) in [(1.0, 26.0, 26), (1.7, 41.6, 42 | combat::HIT_HEAD)] {
            let before = w.soldiers[b].hp;
            let origin = feet.add(v3(0.0, y - drop, 5.0));
            w.fire(combat::Shot { shooter: p.id, team: TEAM_PLAYERS, origin, dir: v3(0.0, 0.0, -1.0), range: 50.0, damage: 26.0, rewind: 0.0, vehicle_damage: 0.0, kind: combat::Damage::Bullet });
            assert!((before - w.soldiers[b].hp - damage).abs() < 0.001);
            assert_eq!(w.events.iter().rev().find(|e| e.kind == EV_HIT).unwrap().value, value);
        }
    }
}

/// Oberkörper voll, Arme und Beine weniger, aus jeder Richtung und auch im Knien.
#[test]
fn arms_and_legs_take_less_damage_than_the_torso() {
    use super::combat::{Damage, Shot, LIMB_FACTOR};
    let mut w = world(quiet());
    let p = Pilot::join(&mut w, "A", Class::Rifle);
    let b = tough_bot(&mut w, 0.0, 60.0);
    let feet = w.soldiers[b].pos;
    for crouching in [false, true] {
        w.soldiers[b].crouching = crouching;
        let (leg, chest) = if crouching { (0.2, 0.7) } else { (0.4, 1.1) };
        for turn in 0..8 {
            let dir = dir_from(turn as f32 * std::f32::consts::FRAC_PI_4, 0.0);
            let side = v3(-dir.z, 0.0, dir.x);
            for (y, aside, factor) in [(chest, 0.0, 1.0), (chest, 0.2, 1.0), (chest, -0.2, 1.0), (chest, 0.3, LIMB_FACTOR), (chest, -0.3, LIMB_FACTOR), (leg, 0.0, LIMB_FACTOR)] {
                w.soldiers[b].hp = 1000.0;
                let origin = feet.add(v3(0.0, y, 0.0)).add(side.scale(aside)).sub(dir.scale(1.2));
                w.fire(Shot { shooter: p.id, team: TEAM_PLAYERS, origin, dir, range: 10.0, damage: 20.0, rewind: 0.0, vehicle_damage: 0.0, kind: Damage::Bullet });
                let lost = 1000.0 - w.soldiers[b].hp;
                assert!((lost - 20.0 * factor).abs() < 0.001, "kniend {crouching}, Richtung {turn}, Höhe {y}, seitlich {aside}: {lost}");
            }
        }
    }
}

/// Jedes Scharfschützengewehr: Kopf sofort, Oberkörper zwei Treffer, Arme und Beine drei.
#[test]
fn sniper_rifles_need_two_torso_hits() {
    use super::combat::{HEAD_FACTOR, LIMB_FACTOR};
    for n in [0, 1, 3] {
        let damage = kit::fitted(Class::Sniper, 0, kit::Kit(n << 12)).damage;
        let shots = |factor: f32| (100.0 / (damage * factor)).ceil();
        assert_eq!((shots(HEAD_FACTOR), shots(1.0), shots(LIMB_FACTOR)), (1.0, 2.0, 3.0), "Gewehr {n}: {damage}");
    }
}

#[test]
fn coast_attackers_start_on_both_ships_and_can_choose_one() {
    let aboard = |w: &World, id: u8| {
        let s = &w.soldiers[w.index_of(id).unwrap()];
        assert!(s.alive && s.pos.y == 2.8, "nicht an Deck: {:?}", s.pos);
        s.pos.x > 30.0
    };
    {
        let mut w = world(Config { ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let ids: Vec<u8> = std::iter::once(p.id).chain((1..9).map(|k| w.add_human(&format!("P{k}"), Class::Rifle).unwrap())).collect();
        let split = [false, false, true].repeat(3);
        assert_eq!(ids.iter().map(|id| aboard(&w, *id)).collect::<Vec<_>>(), split);
        w.restart_round();
        assert_eq!(ids.iter().map(|id| aboard(&w, *id)).collect::<Vec<_>>(), split);
        for (choice, warship) in [(SPAWN_SECOND_BASE, true), (SPAWN_BASE, false)] {
            let i = p.i(&w);
            w.kill(i, 0);
            p.cmd.confirm = p.cmd.confirm.wrapping_add(1);
            p.cmd.spawn = choice;
            p.run(&mut w, 30 * 7);
            assert_eq!(aboard(&w, p.id), warship);
        }
    }
    let back = world(Config { rotation: on("coast", true), ..quiet() });
    assert_eq!(back.rally_groups(TEAM_PLAYERS).iter().map(|g| g.0).collect::<Vec<_>>(), [1, 2, 3, 4, 5], "eine Basis an Land und die vier eigenen Ziele");
}

#[test]
fn the_warship_has_its_own_boat_to_the_beach() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    p.place(&mut w, 43.0, 234.0);
    // Zu Fuß an die Deckkante, dann ins Boot daneben einsteigen und um das Heck zum Strand fahren.
    for (x, z) in [(43.0, 235.4)] {
        for _ in 0..30 * 5 {
            let at = p.me(&w).pos;
            if (at.x - x).hypot(at.z - z) < 0.4 {
                break;
            }
            p.aim(&w, v3(x, at.y + EYE, z));
            p.cmd.buttons = BTN_FWD;
            p.run(&mut w, 1);
        }
    }
    p.cmd.buttons = 0;
    p.cmd.use_ += 1;
    p.run(&mut w, 2);
    let (k, seat) = p.me(&w).vehicle.expect("kein Boot neben dem Schiff");
    assert_eq!((w.vehicles[k].kind, w.vehicles[k].home.x, seat), (vehicles::KIND_BOAT, 43.0, 0));
    p.cmd.buttons = BTN_FWD;
    p.run(&mut w, 30 * 5);
    p.cmd.buttons = BTN_FWD | BTN_LEFT;
    while w.vehicles[k].yaw.sin().abs() > 0.1 && w.tick < 30 * 60 {
        p.run(&mut w, 1);
    }
    p.cmd.buttons = BTN_FWD;
    p.run(&mut w, 30 * 25);
    assert!(w.vehicles[k].pos.z < 145.0, "{:?}", w.vehicles[k].pos);
}

#[test]
fn ordered_mode_offers_the_base_and_captured_objectives() {
    for map in MAPS.iter().map(|m| m.id) {
        let mut w = world(Config { capture_secs: 1.0, rotation: on(map, false), ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let ids = |w: &World| w.rally_groups(TEAM_PLAYERS).iter().map(|g| g.0).collect::<Vec<_>>();
        let bases = match map {
            "coast" => vec![SPAWN_BASE, SPAWN_SECOND_BASE],
            "insel" | "insel_konzept" | "bunker" => vec![SPAWN_BASE, SPAWN_SECOND_BASE],
            _ => vec![SPAWN_BASE],
        };
        assert_eq!(ids(&w), bases);
        let base = p.me(&w).pos;
        let first = (0..w.round.stages).find(|k| w.round.is_open(*k)).unwrap();
        stand_on_objective(&mut w, &mut p, first);
        p.run(&mut w, 40);
        let goal = bases.last().unwrap() + 1 + first as u8;
        assert_eq!(goal, w.goal_spawn_of(TEAM_PLAYERS, first));
        assert_eq!(ids(&w), [bases, vec![goal]].concat());
        for (choice, near_base) in [(SPAWN_BASE, true), (goal, false)] {
            let i = p.i(&w);
            w.kill(i, 0);
            p.cmd.confirm = p.cmd.confirm.wrapping_add(1);
            p.cmd.spawn = choice;
            p.run(&mut w, 30 * 7);
            assert!(p.me(&w).alive);
            assert_eq!(p.me(&w).pos.sub(base).len_xz() < 5.0, near_base, "{map} {choice}");
        }
    }
}

#[test]
fn bots_engage_a_visible_player_but_practice_levels_are_harmless() {
    for (difficulty, hurt) in [(NORMAL, true), (EASY, true), (PRACTICE, false), (DUMMY, false)] {
        let mut w = world(Config { difficulty, ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        p.place(&mut w, 20.0, 66.0);
        let bot = add_bot_at(&mut w, 20.0, 50.0);
        w.soldiers[bot].yaw = std::f32::consts::PI;
        p.run(&mut w, 150);
        assert_eq!(w.soldiers[bot].bot.as_ref().unwrap().mode, bots::Mode::Combat);
        assert_eq!(p.me(&w).hp < 100.0, hurt, "difficulty {difficulty}");
    }
}

#[test]
fn bots_do_not_see_through_walls() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    // Geduckt, denn stehend ragt der Kopf am Hang über die Mauer.
    p.cmd.stance = STANCE_CROUCH;
    p.run(&mut w, 1);
    p.place(&mut w, -84.0, 32.0);
    let bot = add_bot_at(&mut w, -84.0, 20.0);
    p.run(&mut w, 90);
    assert_eq!(w.soldiers[bot].bot.as_ref().unwrap().foe, None);
    assert_eq!(p.me(&w).hp, 100.0);
}

#[test]
fn a_bot_sees_the_head_of_someone_crouching_behind_sandbags() {
    // Auf der Staumauer hinter der Sandsackreihe bei x = 18: Geduckt schaut man über 0,9 m hinweg,
    // also sieht einen dort auch der Bot. Hinter höherer Deckung nicht.
    for (height, seen) in [(0.9, true), (1.4, false)] {
        let mut w = world(Config { difficulty: NORMAL, rotation: on("staudamm", false), ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let bot = add_bot_at(&mut w, 30.0, -42.0);
        let mut row = 0;
        for b in w.level.blocks.iter_mut().filter(|b| b.vault && (b.min.x + b.max.x - 36.0).abs() < 0.2 && b.min.z > -45.0 && b.max.z < -39.0) {
            b.max.y = 24.0 + height;
            row += 1;
        }
        assert!(row > 5, "Sandsäcke fehlen");
        p.cmd.stance = STANCE_CROUCH;
        let (mut fought, mut hit) = (false, false);
        for _ in 0..30 * 10 {
            p.place(&mut w, 17.0, -42.0);
            w.soldiers[bot].pos = v3(30.0, 24.0, -42.0);
            if !fought {
                w.soldiers[bot].yaw = std::f32::consts::FRAC_PI_2;
            }
            p.run(&mut w, 1);
            fought |= w.soldiers[bot].bot.as_ref().unwrap().mode == bots::Mode::Combat;
            hit |= p.me(&w).hp < 100.0;
        }
        assert_eq!((fought, hit), (seen, seen), "Deckung {height} m");
    }
}

#[test]
fn bots_walk_to_new_posts_around_obstacles() {
    let mut w = world(Config { players: 13, team_one: 0, bots: true, capture_secs: 0.5, difficulty: DUMMY, ..base() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    past_the_beach(&mut w);
    let objective_bots: Vec<usize> = (0..w.soldiers.len()).filter(|i| w.soldiers[*i].bot.is_some()).collect();
    for i in objective_bots {
        if w.soldiers[i].bot.as_ref().unwrap().stage == 0 {
            w.kill(i, 0);
        }
    }
    stand_on_objective(&mut w, &mut p, 0);
    p.run(&mut w, 30);
    assert_eq!(w.round.section, 2);
    p.place(&mut w, -100.0, 90.0); // weit weg, damit Nachschub kommt
    p.run(&mut w, 30 * 70);
    let arrived = w
        .soldiers
        .iter()
        .filter(|s| s.alive && s.bot.is_some())
        .filter(|s| {
            let g = w.level.guards[s.bot.as_ref().unwrap().guard];
            (s.pos.x - g.x).hypot(s.pos.z - g.z) < 3.0
        })
        .count();
    assert!(arrived >= 10, "nur {arrived} von 12 auf Posten");
}

fn board(w: &mut World, p: &mut Pilot, kind: u8) -> usize {
    let k = w.vehicles.iter().position(|v| v.kind == kind).unwrap();
    let pos = w.vehicles[k].pos;
    p.place(w, pos.x + vehicles::spec(kind).radius + 0.5, pos.z);
    p.cmd.use_ += 1;
    p.run(w, 1);
    assert_eq!(p.me(w).vehicle.map(|v| v.0), Some(k), "Einsteigen {kind}");
    k
}

#[test]
fn boat_stays_in_water_and_crew_disembarks_at_the_beach() {
    let mut w = world(quiet());
    let mut driver = Pilot::join(&mut w, "A", Class::Rifle);
    let mut guest = Pilot::join(&mut w, "B", Class::Medic);
    let k = board(&mut w, &mut driver, vehicles::KIND_BOAT);
    board(&mut w, &mut guest, vehicles::KIND_BOAT);
    assert_eq!(guest.me(&w).vehicle, Some((k, 1)));
    let start = w.vehicles[k].pos;
    driver.cmd.yaw = 0.0;
    driver.cmd.buttons = BTN_BACK;
    driver.run(&mut w, 60);
    assert!(w.vehicles[k].pos.z > start.z + 4.0, "Rückwärts aufs Meer");
    assert!(guest.me(&w).pos.sub(w.vehicles[k].pos).len_xz() < 3.0, "Gast fährt mit");
    driver.cmd.buttons = BTN_FWD;
    driver.run(&mut w, 200);
    assert!(w.vehicles[k].pos.z >= w.level.boatmin - 0.01, "kein Landgang fürs Boot");
    driver.cmd.use_ += 1;
    driver.run(&mut w, 1);
    assert!(driver.me(&w).vehicle.is_none());
    assert!(driver.me(&w).pos.z <= w.level.wade);
}

/// Mit Vollgas und Ruder in jede Richtung bleibt das Boot außerhalb von Schiffen und anderen Booten
/// und kommt danach wieder frei.
#[test]
fn boats_collide_with_ships_and_each_other() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_BOAT);
    let other = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_BOAT && v.home.x == -15.6).unwrap();
    let check = |w: &World| {
        let v = &w.vehicles[k];
        let boat = Boat { pos: v.pos, yaw: v.yaw };
        assert!(!w.level.boat_hits_deck(&boat), "im Schiff: {:?} {}", v.pos, v.yaw);
        assert!(!w.boats(Some(k)).iter().any(|b| b.overlaps(&boat)), "im anderen Boot: {:?} {}", v.pos, v.yaw);
    };
    for steer in [0, BTN_LEFT, BTN_RIGHT] {
        for (x, z, yaw) in [(-56.0, 230.0, -1.57), (-32.0, 176.0, 3.14), (-8.0, 211.0, 1.57), (-15.6, 223.0, 0.0), (6.0, 234.0, -1.0), (-48.4, 235.0, 0.0)] {
            (w.vehicles[k].pos, w.vehicles[k].yaw, w.vehicles[k].speed) = (v3(x, 0.0, z), yaw, 0.0);
            p.cmd.buttons = BTN_FWD | steer;
            for _ in 0..120 {
                p.run(&mut w, 1);
                check(&w);
            }
            let stuck = w.vehicles[k].pos;
            p.cmd.buttons = BTN_BACK;
            for _ in 0..90 {
                p.run(&mut w, 1);
                check(&w);
            }
            assert!(w.vehicles[k].pos.sub(stuck).len_xz() > 3.0, "hängt fest bei {stuck:?}");
        }
    }
    assert_eq!(w.vehicles[other].pos.x, -15.6);
}

#[test]
fn nobody_swims_through_a_parked_boat_or_ends_up_inside_one() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let i = p.i(&w);
    w.soldiers[i].pos = v3(-9.0, SWIM_FEET, 211.0);
    p.cmd.yaw = std::f32::consts::FRAC_PI_2;
    p.cmd.buttons = BTN_FWD;
    p.run(&mut w, 30 * 8);
    let x = p.me(&w).pos.x;
    assert!((x - (-15.6 + 1.65 + BODY_HALF)).abs() < 0.01, "{x}");
    // Einsteigen klappt aus dem Wasser, aussteigen führt neben das Boot.
    p.cmd.buttons = 0;
    p.cmd.use_ += 1;
    p.run(&mut w, 1);
    assert!(p.me(&w).vehicle.is_some());
    p.cmd.use_ += 1;
    p.run(&mut w, 1);
    let at = p.me(&w).pos;
    assert!(p.me(&w).vehicle.is_none() && w.boats(None).iter().all(|b| !b.contains(at.x, at.z, BODY_HALF)), "{at:?}");
}

#[test]
fn leaving_a_boat_far_out_at_sea_means_swimming() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_BOAT);
    w.vehicles[k].pos = v3(0.0, 0.0, 190.0);
    p.cmd.use_ += 1;
    p.run(&mut w, 1);
    assert!(p.me(&w).vehicle.is_none() && p.me(&w).swimming(&w.level), "{:?}", p.me(&w).pos);
    // Keine Waffen im Wasser, langsame Fahrt, und an Land geht es normal weiter.
    let ammo = p.me(&w).ammo;
    let z = p.me(&w).pos.z;
    p.cmd.shot += 1;
    p.cmd.yaw = 0.0;
    p.cmd.buttons = BTN_FWD | BTN_FIRE;
    p.cmd.stance = STANCE_JUMP | STANCE_CROUCH;
    p.run(&mut w, 30);
    let me = p.me(&w);
    assert!((z - me.pos.z - SWIM_SPEED).abs() < 0.1 && me.pos.y == SWIM_FEET && !me.crouching, "{:?}", me.pos);
    assert_eq!(me.ammo, ammo);
    p.cmd.stance = 0;
    p.run(&mut w, 30 * 14);
    assert!(!p.me(&w).swimming(&w.level) && p.me(&w).ammo[0] < ammo[0]);
}

#[test]
fn stepping_off_a_bridge_falls_into_the_river() {
    let mut w = world(Config { rotation: on("flusstal", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let deck = w.level.decks.iter().find(|d| w.level.footing(d.x, d.z, -1.3) == SWIM_FEET && (0..12).all(|i| !w.level.overlaps_block(d.x - d.sin * i as f32, d.z + d.cos * i as f32, BODY_HALF))).expect("Brücke ohne Geländer");
    let (x, z, top) = (deck.x, deck.z, deck.y);
    let across = deck.sin.atan2(-deck.cos);
    p.place(&mut w, x, z);
    p.cmd.yaw = across;
    p.cmd.buttons = BTN_FWD;
    let mut airborne = 0;
    for _ in 0..120 {
        p.run(&mut w, 1);
        let y = p.me(&w).pos.y;
        airborne += (y < top - 0.2 && y > SWIM_FEET + 0.2) as u32;
        if p.me(&w).swimming(&w.level) {
            break;
        }
    }
    assert!(p.me(&w).swimming(&w.level) && airborne >= 5, "{:?} {airborne}", p.me(&w).pos);
    // Unter der Brücke hindurch zurück, ohne auf die Fahrbahn zu springen.
    p.cmd.yaw = across + std::f32::consts::PI;
    for _ in 0..60 {
        p.run(&mut w, 1);
        assert!(p.me(&w).swimming(&w.level), "{:?}", p.me(&w).pos);
    }
}

#[test]
fn tank_drives_and_its_cannon_kills_bots() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_TANK);
    let start = w.vehicles[k].pos;
    p.cmd.buttons = BTN_FWD;
    p.run(&mut w, 45);
    assert!(w.vehicles[k].pos.z < start.z - 5.0);
    p.cmd.buttons = 0;
    p.run(&mut w, 45);
    let at = w.vehicles[k].pos;
    let bot = add_bot_at(&mut w, at.x, at.z - 9.0);
    w.cfg.difficulty = DUMMY;
    let target = w.soldiers[bot].pos.add(v3(0.0, 0.8, 0.0));
    let origin = at.add(v3(0.0, vehicles::muzzle_height(vehicles::KIND_TANK), 0.0));
    let (yaw, pitch) = yaw_pitch_to(origin, target);
    p.cmd.yaw = yaw;
    p.cmd.pitch = pitch;
    p.run(&mut w, 45);
    p.cmd.shot += 1;
    p.run(&mut w, 1);
    assert!(!w.soldiers[bot].alive);
}

#[test]
fn the_tank_machine_gun_fires_while_the_cannon_reloads() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_TANK);
    let at = w.vehicles[k].pos;
    let bot = tough_bot(&mut w, at.x, at.z - 14.0);
    let origin = at.add(v3(0.0, vehicles::muzzle_height(vehicles::KIND_TANK), 0.0));
    (p.cmd.yaw, p.cmd.pitch) = yaw_pitch_to(origin, w.soldiers[bot].pos.add(v3(0.0, 1.0, 0.0)));
    p.run(&mut w, 45);
    p.cmd.shot += 1;
    p.run(&mut w, 1);
    let after_cannon = w.soldiers[bot].hp;
    let ready = w.vehicles[k].cooldown;
    assert!(after_cannon < 1000.0 && ready > 2.0);
    p.cmd.buttons = BTN_UP;
    p.run(&mut w, 30);
    let mg = after_cannon - w.soldiers[bot].hp;
    assert!((120.0..=290.0).contains(&mg), "{mg}");
    assert!((ready - w.vehicles[k].cooldown - 1.0).abs() < 0.05, "Kanone lädt unabhängig weiter");
    p.cmd.buttons = 0;
    let hp = w.soldiers[bot].hp;
    p.run(&mut w, 15);
    assert_eq!(w.soldiers[bot].hp, hp);
}

#[test]
fn helicopter_climbs_flies_and_drops_its_pilot_safely() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_HELI);
    let ground = w.vehicles[k].pos.y;
    p.cmd.buttons = BTN_UP;
    p.run(&mut w, 60);
    assert!(w.vehicles[k].pos.y > ground + 10.0);
    p.cmd.buttons = BTN_FWD;
    p.run(&mut w, 60);
    assert!(w.vehicles[k].pos.z < w.vehicles[k].home.z - 20.0);
    assert!(p.me(&w).pos.y > ground + 10.0);
    p.cmd.use_ += 1;
    p.run(&mut w, 1);
    let me = p.me(&w);
    assert!(me.vehicle.is_none() && me.hp == 100.0 && me.chute);
    let (top, from) = (me.pos.y, me.pos.z);
    assert!(top > ground + 9.0, "springt in Flughöhe ab");
    p.run(&mut w, 30);
    let me = p.me(&w);
    assert!(me.chute && me.vy >= -CHUTE_SINK - 0.01 && top - me.pos.y < CHUTE_SINK + 0.1, "sinkt gebremst");
    assert!((me.pos.z - from).abs() > 3.0, "lässt sich lenken");
    for _ in 0..600 {
        if !p.me(&w).chute {
            break;
        }
        p.run(&mut w, 1);
    }
    let me = p.me(&w);
    assert!(!me.chute && me.hp == 100.0 && me.vy == 0.0);
    assert_eq!(me.pos.y, w.level.floor_at(me.pos.x, me.pos.z, me.pos.y));
    p.cmd.buttons = 0;
    for _ in 0..400 {
        p.run(&mut w, 1);
    }
    assert!(w.vehicles[k].pos.y <= w.level.height(w.vehicles[k].pos.x, w.vehicles[k].pos.z) + 0.1, "sinkt ohne Pilot");
}

#[test]
fn plane_takes_off_turns_and_stays_on_the_map() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_PLANE);
    p.cmd.yaw = w.vehicles[k].home.yaw;
    p.cmd.buttons = BTN_FWD;
    p.cmd.pitch = 0.3;
    p.run(&mut w, 120);
    assert!(w.vehicles[k].alive);
    assert!(w.vehicles[k].pos.y > 8.0, "abgehoben: y={}", w.vehicles[k].pos.y);
    p.cmd.pitch = 0.05;
    for _ in 0..900 {
        // Der Pilot hält auf die Kartenmitte zu, wenn er dem Rand nahe kommt.
        let at = w.vehicles[k].pos;
        if at.x.abs() > w.level.xmax - 60.0 || at.z < w.level.zmin + 60.0 || at.z > w.level.zmax - 60.0 {
            p.cmd.yaw = yaw_pitch_to(at, v3(0.0, at.y, (w.level.zmin + w.level.zmax) / 2.0)).0;
        }
        p.run(&mut w, 1);
        let v = &w.vehicles[k];
        assert!(v.alive, "abgestürzt bei {:?}", v.pos);
        assert!(v.outside_t < vehicles::OUTSIDE_SECS);
    }
    for _ in 0..300 {
        let v = &w.vehicles[k];
        if v.pos.x.abs() < w.level.xmax - 40.0 && v.pos.z > w.level.zmin + 40.0 && v.pos.z < w.level.zmax - 40.0 {
            break;
        }
        p.run(&mut w, 1);
    }
    let before = w.vehicles[k].yaw;
    p.cmd.yaw = before + 1.5;
    p.run(&mut w, 15);
    assert!(wrap_angle(w.vehicles[k].yaw - before) > 0.3, "lenkt zum Blick");
    p.cmd.use_ += 1;
    p.run(&mut w, 1);
    assert!(p.me(&w).vehicle.is_none() && p.me(&w).alive);
    for _ in 0..600 {
        p.run(&mut w, 1);
    }
    let home = w.vehicles[k].home;
    assert!(w.vehicles.iter().any(|v| v.kind == vehicles::KIND_PLANE && v.alive
        && (v.pos.x - home.x).hypot(v.pos.z - home.z) < 0.1), "Startplatz ist neu besetzt");
}

#[test]
fn coast_replaces_a_launched_boat_without_moving_the_occupied_boat() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_BOAT);
    let home = w.vehicles[k].home;
    let spare = w.vehicles.iter().enumerate().find(|(i, v)| {
        *i != k && v.kind == home.kind && v.home.x == home.x && v.home.z == home.z
    }).unwrap().0;
    p.run(&mut w, 30 * 20);
    assert!(!w.vehicles[spare].alive, "belegter Liegeplatz");
    p.cmd.buttons = BTN_FWD;
    p.run(&mut w, 30 * 21);
    assert_eq!(p.me(&w).vehicle, Some((k, 0)));
    assert!(w.vehicles[k].pos.z < 150.0);
    assert!(w.vehicles[spare].alive && w.vehicles[spare].pos.z == home.z);
    w.restart_round();
    assert!(!w.vehicles[spare].alive && w.vehicles[k].pos.z == home.z);
}

#[test]
fn coast_gun_mounts_turn_and_fire_without_moving() {
    for (kind, pitch) in [(vehicles::KIND_CANNON, -0.3), (vehicles::KIND_AA, 1.05)] {
        let mut w = world(quiet());
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let k = board(&mut w, &mut p, kind);
        let start = w.vehicles[k].pos;
        p.cmd.buttons = BTN_FWD | BTN_LEFT;
        p.cmd.yaw = 0.7;
        p.cmd.pitch = pitch;
        p.run(&mut w, 30);
        p.cmd.shot += 1;
        p.run(&mut w, 1);
        let v = &w.vehicles[k];
        assert_eq!(v.pos, start);
        assert!((v.turret_yaw - 0.7).abs() < 0.01 && (v.gun_pitch - pitch).abs() < 0.01);
        assert!(w.events.iter().any(|e| e.kind == EV_SHOT && e.a == p.id));
        p.cmd.use_ += 1;
        p.run(&mut w, 1);
        assert!(p.me(&w).vehicle.is_none() && !w.level.too_deep(p.me(&w).pos.x, p.me(&w).pos.z));
    }
}

#[test]
fn coast_guns_damage_opposing_vehicles_but_leave_friendly_crew_alone() {
    for (gun, target_kind) in [(vehicles::KIND_CANNON, vehicles::KIND_TANK), (vehicles::KIND_AA, vehicles::KIND_HELI)] {
        let mut w = world(quiet());
        let mut gunner = Pilot::join(&mut w, "A", Class::Rifle);
        let mut target_pilot = Pilot::join(&mut w, "B", Class::Rifle);
        let target = board(&mut w, &mut target_pilot, target_kind);
        let mount = board(&mut w, &mut gunner, gun);
        let pos = w.vehicles[mount].pos;
        w.vehicles[target].pos = if target_kind == vehicles::KIND_TANK {
            v3(pos.x, w.level.height(pos.x, 70.0), 70.0)
        } else {
            v3(pos.x, pos.y + 16.0, pos.z - 22.0)
        };
        let origin = pos.add(v3(0.0, vehicles::muzzle_height(gun), 0.0));
        (gunner.cmd.yaw, gunner.cmd.pitch) = yaw_pitch_to(origin, w.vehicles[target].aim_point());
        gunner.run(&mut w, 44);
        gunner.cmd.shot += 1;
        gunner.run(&mut w, 1);
        let health = w.vehicles[target].hp;
        assert_eq!(health, vehicles::spec(target_kind).hp);
        let i = target_pilot.i(&w);
        w.soldiers[i].team = TEAM_BOTS;
        gunner.run(&mut w, 80);
        gunner.cmd.shot += 1;
        gunner.run(&mut w, 1);
        assert!(w.vehicles[target].hp < health, "Geschütz {gun} trifft Fahrzeug {target_kind}");
    }
}

#[test]
fn destroyed_vehicle_ejects_crew_and_returns() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_TANK);
    w.damage_vehicle(k, 10_000.0);
    assert!(p.me(&w).vehicle.is_none());
    assert_eq!(p.me(&w).hp, 60.0);
    assert!(!w.vehicles[k].alive);
    p.run(&mut w, (vehicles::respawn_secs(vehicles::KIND_TANK) as usize + 3) * TICK_RATE as usize);
    assert!(w.vehicles[k].alive);
}

/// Voll besetzte Küste, jeder Geräteplatz belegt, dazu ständig neue Ereignisse.
fn crowded() -> (World, Vec<u8>) {
    let mut w = world(Config { players: 64, team_one: 16, bots: true, difficulty: DUMMY, supply: 500, ..base() });
    let ids: Vec<u8> = (0..16).map(|i| w.add_human(&format!("Mensch{i}"), Class::Medic).unwrap()).collect();
    // Je ein Mensch in möglichst vielen Fahrzeugen.
    for (n, id) in ids.iter().enumerate().skip(1) {
        let i = w.index_of(*id).unwrap();
        if w.vehicles[n].alive && !w.vehicles[n].occupied() {
            w.soldiers[i].pos = w.vehicles[n].pos;
            w.board_vehicle(i, n);
        }
    }
    let i = w.index_of(ids[0]).unwrap();
    for k in 0..gear::MAX_DEVICES {
        // Munitionskisten bleiben liegen; je eine an einem anderen Ort.
        w.soldiers[i].pos = v3(-40.0 + (k % 8) as f32, 2.8, 170.0 + (k / 8) as f32);
        w.soldiers[i].slot = 3;
        w.soldiers[i].charges[1] = 1;
        w.soldiers[i].cooldown = 0.0;
        w.use_gadget(i, true);
    }
    (w, ids)
}

fn seen(w: &mut World, id: u8) -> crate::client::Snapshot {
    let s = w.snapshot_for(id).unwrap();
    assert!(s.len() <= MAX_PACKET, "{}", s.len());
    crate::client::parse_snapshot(&s).unwrap()
}

#[test]
fn rolling_snapshots_complete_the_picture_despite_heavy_loss() {
    let (mut w, ids) = crowded();
    assert_eq!(w.devices.len(), gear::MAX_DEVICES);
    let mut rng = Rng::new(5);
    let mut known = crate::client::Snapshot::default();
    for t in 0..90 {
        w.step();
        for _ in 0..20 {
            w.event(EV_SHOT, 1, 0, V3::default(), V3::default());
        }
        let mut s = seen(&mut w, ids[0]);
        assert!(s.events.len() >= 8, "Ereignisse verdrängt: {}", s.events.len());
        for (k, v) in w.vehicles.iter().enumerate().filter(|(_, v)| v.occupied()) {
            assert!(s.vehicles.iter().any(|n| n.id == k as u8 && n.crew as usize == v.seats.iter().flatten().count()), "besetztes Fahrzeug {k} fehlt");
        }
        // Jedes dritte Paket geht verloren.
        if rng.next_u64() % 3 != 0 {
            s.absorb(&known);
            known = s;
        }
        if t == 30 {
            assert_eq!((known.devices.len(), known.vehicles.len()), (w.devices.len(), w.vehicles.len()), "nach einer Sekunde ist alles bekannt");
        }
    }
    assert_eq!(known.devices.len(), w.devices.len());
    for d in &w.devices {
        let n = known.devices.iter().find(|n| n.id == d.id).unwrap();
        assert!(n.kind & 0x7F == d.kind && n.pos.sub(d.pos).len() < 0.05);
    }
    for (k, v) in w.vehicles.iter().enumerate() {
        assert!(known.vehicles.iter().find(|n| n.id == k as u8).unwrap().pos.sub(v.pos).len() < 0.05);
    }
    // Verschwundenes ist mit dem nächsten Paket weg, ein neues Gerät sofort da.
    let gone = w.devices.remove(10).id;
    w.step();
    let mut s = seen(&mut w, ids[0]);
    s.absorb(&known);
    assert!(s.devices.iter().all(|d| d.id != gone) && s.devices.len() == gear::MAX_DEVICES - 1);
}

#[test]
fn changes_are_sent_at_once_and_idle_things_only_now_and_then() {
    let mut w = world(quiet());
    let id = w.add_human("A", Class::Rifle).unwrap();
    w.step();
    assert_eq!(seen(&mut w, id).vehicles.len(), w.vehicles.len(), "wer neu ist, bekommt alles");
    for _ in 0..20 {
        w.step();
        seen(&mut w, id);
    }
    let idle: usize = (0..16).map(|_| { w.step(); seen(&mut w, id).vehicles.len() }).sum();
    assert!(idle <= w.vehicles.len() * 2 + 2, "{idle}");
    let k = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_TANK).unwrap();
    w.damage_vehicle(k, 100.0);
    for _ in 0..3 {
        w.step();
        assert!(seen(&mut w, id).vehicles.iter().any(|v| v.id == k as u8));
    }
}

#[test]
fn passengers_are_sent_with_vehicle_and_seat() {
    let mut w = world(quiet());
    let ids: Vec<u8> = (0..4).map(|k| w.add_human(&format!("P{k}"), Class::Rifle).unwrap()).collect();
    let on_foot = w.snapshot_for(ids[0]).unwrap().len();
    let k = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_BOAT).unwrap();
    for id in &ids {
        let i = w.index_of(*id).unwrap();
        w.soldiers[i].pos = w.vehicles[k].pos;
        assert!(w.board_vehicle(i, k));
    }
    for id in &ids {
        w.soldiers.iter_mut().find(|s| s.id == *id).unwrap().human.as_mut().unwrap().sent = Default::default();
    }
    let s = w.snapshot_for(ids[0]).unwrap();
    assert_eq!(s.len(), on_foot - 4 * 4, "je Insasse 4 Byte weniger");
    let s = crate::client::parse_snapshot(&s).unwrap();
    for (seat, id) in ids.iter().enumerate() {
        assert_eq!(s.entities.iter().find(|e| e.id == *id).unwrap().seat, Some((k as u8, seat as u8)));
    }
    let boat = s.vehicles.iter().find(|v| v.id == k as u8).unwrap();
    assert_eq!((boat.driver, boat.crew), (ids[0], 4));
}

#[test]
fn every_vehicle_fits_the_hit_mask_and_every_seat_its_key() {
    for map in 0..MAPS.len() {
        for reversed in [false, true] {
            let all = vehicles::park(&Level::load(map, reversed));
            assert!(all.len() <= 64 && all.iter().all(|v| v.seats.len() <= 8), "{}: {} Fahrzeuge", MAPS[map].id, all.len());
        }
    }
}

#[test]
fn snapshot_fits_one_datagram_when_full() {
    let mut w = world(Config { players: 64, team_one: 16, bots: true, ..base() });
    let ids: Vec<u8> = (0..16).map(|i| w.add_human(&format!("Spieler-mit-Name{i}"), Class::Rifle).unwrap()).collect();
    for _ in 0..200 {
        w.event(EV_SHOT, 1, 0, V3::default(), V3::default());
    }
    // Volle Geräteliste: so viele, wie die Welt je zulässt.
    let i = w.index_of(ids[0]).unwrap();
    for _ in 0..gear::MAX_DEVICES + 5 {
        w.soldiers[i].slot = 2;
        w.soldiers[i].charges[0] = 1;
        w.soldiers[i].cooldown = 0.0;
        w.use_gadget(i, true);
    }
    assert_eq!(w.devices.len(), gear::MAX_DEVICES);
    for id in &ids {
        let s = w.snapshot_for(*id).unwrap();
        assert!(s.len() <= MAX_PACKET, "{}", s.len());
        assert!(s.len() > 1200, "Ereignisse füllen den Rest");
    }
    assert!(w.roster().iter().all(|part| part.len() <= MAX_PACKET));
}

#[test]
fn a_busy_round_runs_without_panics() {
    let mut w = world(Config { players: 33, team_one: 0, bots: true, difficulty: HARD, supply: 200, ..base() });
    let mut pilots: Vec<Pilot> = (0..8).map(|i| Pilot::join(&mut w, "x", Class::from_u8(i % 4))).collect();
    let mut rng = Rng::new(5);
    for t in 0..30 * 120 {
        for p in &mut pilots {
            if t % 20 == 0 {
                p.cmd.buttons = (rng.next_u64() & 0xFF) as u8 | BTN_FWD;
                p.cmd.yaw = rng.range(-1.0, 1.0);
                p.cmd.pitch = rng.range(-0.3, 0.3);
                p.cmd.shot = p.cmd.shot.wrapping_add(1);
                p.cmd.ability = p.cmd.ability.wrapping_add(1);
                p.cmd.slot = (rng.next_u64() % 5) as u8;
                p.cmd.confirm = p.cmd.confirm.wrapping_add(1);
                p.cmd.spawn = (rng.next_u64() % 5) as u8;
                if t % 200 == 0 {
                    p.cmd.use_ = p.cmd.use_.wrapping_add(1);
                }
            }
            p.send(&mut w);
        }
        w.step();
    }
    assert!(w.soldiers.iter().all(|s| s.pos.x.is_finite() && s.pos.y.is_finite() && s.pos.z.is_finite()));
}

#[test]
fn boat_helicopter_and_plane_guns_hit_bots_and_passengers_can_shoot() {
    for kind in [vehicles::KIND_BOAT, vehicles::KIND_HELI, vehicles::KIND_PLANE] {
        let mut w = world(Config { difficulty: DUMMY, ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        // Das Buggeschütz im Boot bedient der zweite Mann.
        if kind == vehicles::KIND_BOAT {
            let mut driver = Pilot::join(&mut w, "B", Class::Rifle);
            board(&mut w, &mut driver, kind);
        }
        let k = board(&mut w, &mut p, kind);
        let at = w.vehicles[k].pos;
        let yaw = w.vehicles[k].yaw;
        let dir = if kind == vehicles::KIND_HELI { v3(-1.0, 0.0, 0.0) } else { dir_from(yaw, 0.0) };
        let bot = add_bot_at(&mut w, at.x + dir.x * 14.0, at.z + dir.z * 14.0);
        if w.level.swims(w.soldiers[bot].pos) {
            w.soldiers[bot].pos.y = SWIM_FEET;
            w.soldiers[bot].history = [w.soldiers[bot].pos; HISTORY];
        }
        let target = w.soldiers[bot].pos.add(v3(0.0, 1.0, 0.0));
        let muzzle = w.vehicles[k].muzzle();
        let (ay, ap) = yaw_pitch_to(muzzle, target);
        if kind == vehicles::KIND_PLANE {
            // Am Boden zeigt die Flugzeugwaffe entlang des Rumpfs.
            w.soldiers[bot].pos = v3(muzzle.x + dir.x * 14.0, muzzle.y - 1.0, muzzle.z + dir.z * 14.0);
            w.soldiers[bot].history = [w.soldiers[bot].pos; HISTORY];
        }
        p.cmd.yaw = ay;
        p.cmd.pitch = ap;
        p.cmd.buttons = BTN_FIRE;
        let at = w.soldiers[bot].pos;
        for _ in 0..20 {
            p.run(&mut w, 1);
            w.soldiers[bot].pos = at; // im Wasser schwämme er davon
        }
        assert!(w.soldiers[bot].hp < 100.0, "Bordwaffe {kind}");
    }

    let mut w = world(Config { difficulty: DUMMY, ..quiet() });
    let mut driver = Pilot::join(&mut w, "A", Class::Rifle);
    let mut gunner = Pilot::join(&mut w, "G", Class::Rifle);
    let mut guest = Pilot::join(&mut w, "B", Class::Rifle);
    board(&mut w, &mut driver, vehicles::KIND_BOAT);
    board(&mut w, &mut gunner, vehicles::KIND_BOAT);
    board(&mut w, &mut guest, vehicles::KIND_BOAT);
    let ammo = guest.me(&w).ammo[0];
    guest.cmd.buttons = BTN_FIRE;
    guest.run(&mut w, 10);
    assert!(guest.me(&w).ammo[0] < ammo, "Mitfahrer schießt selbst");
}

#[test]
fn jump_lands_and_cannot_restart_midair() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let floor = p.me(&w).pos.y;
    p.cmd.stance = STANCE_JUMP;
    p.run(&mut w, 1);
    assert_eq!(p.me(&w).vy, 5.0);
    p.run(&mut w, 9);
    assert!(p.me(&w).pos.y > floor + 0.9);
    assert_eq!(p.me(&w).vy, 0.5);
    p.cmd.stance = 0;
    p.run(&mut w, 15);
    assert_eq!(p.me(&w).pos.y, floor);
    assert_eq!(p.me(&w).vy, 0.0);
}

#[test]
fn aiming_and_crouching_override_sprint() {
    for class in [Class::Rifle, Class::Medic, Class::Sniper] {
        let mut w = world(quiet());
        let mut p = Pilot::join(&mut w, "A", class);
        let start = p.me(&w).pos;
        let walk = start.z - w.level.move_infantry(start.x, start.z, start.y, 0.0, BTN_FWD, DT).1;
        p.cmd.buttons = BTN_FWD | BTN_UP | BTN_SPRINT;
        p.cmd.stance = STANCE_JUMP;
        p.run(&mut w, 1);
        assert!(weapon(class).spread_aim < weapon(class).spread_hip);
        // Im Zielfernrohr noch langsamer als über Kimme und Korn, und ohne Sprung.
        let pace = if class == Class::Sniper { 0.55 * SCOPE_PACE } else { 0.55 };
        assert!((start.z - p.me(&w).pos.z - walk * pace).abs() < 0.0001);
        assert_eq!(p.me(&w).vy == 0.0, class == Class::Sniper);
        let z = p.me(&w).pos.z;
        p.cmd.buttons = BTN_FWD | BTN_SPRINT;
        p.cmd.stance = STANCE_CROUCH;
        p.run(&mut w, 1);
        assert!((z - p.me(&w).pos.z - walk * 0.5).abs() < 0.0001);
        let snap = crate::client::parse_snapshot(&w.snapshot_for(p.id).unwrap()).unwrap();
        assert!(snap.crouching && snap.entities[0].crouching);
        assert_eq!(snap.vy, p.me(&w).vy);
    }
}

#[test]
fn guns_have_a_best_distance() {
    for class in [Class::Rifle, Class::Sniper, Class::Medic, Class::Engineer] {
        for g in [weapon(class), gun(class, 1)] {
            let (from, to) = g.sweet;
            assert!(from < to && to < g.range);
            assert_eq!((g.power_at(from), g.power_at(to)), (1.0, 1.0));
            assert!((g.power_at(0.0) - g.close).abs() < 0.001 && (g.power_at(g.range) - g.far).abs() < 0.001);
        }
    }
    // Schaden je Sekunde: nah führt die MP, mittig das Sturmgewehr, weit der Karabiner.
    let best = |dist: f32| {
        [Class::Rifle, Class::Medic, Class::Engineer]
            .into_iter()
            .max_by(|a, b| {
                let rate = |c: Class| {
                    let g = weapon(c);
                    // Trefferanteil auf eine 0,7 m breite, 1,8 m hohe Figur
                    let miss = 2.0 * g.spread_aim * dist;
                    g.damage * g.power_at(dist) / g.interval * (0.7 / miss).min(1.0) * (1.8 / miss).min(1.0)
                };
                rate(*a).total_cmp(&rate(*b))
            })
            .unwrap()
    };
    assert_eq!((best(6.0), best(40.0), best(110.0)), (Class::Medic, Class::Rifle, Class::Engineer));
}

#[test]
fn rifle_rounds_pass_through_people_and_lose_power() {
    // Wand: 0 = keine, 1 = zwischen beiden, 2 = vor beiden. Durch Wände geht keine Kugel.
    for (class, slot, wall, expected) in [
        (Class::Sniper, 0, 0, true),
        (Class::Engineer, 0, 0, true),
        (Class::Rifle, 0, 0, true),
        (Class::Medic, 0, 0, false),
        (Class::Rifle, 1, 0, false),
        (Class::Sniper, 0, 1, false),
        (Class::Sniper, 0, 2, false),
    ] {
        let mut w = world(Config { players: 3, team_one: 0, bots: true, difficulty: DUMMY, ..quiet() });
        w.spawn_all_bots();
        let mut p = Pilot::join(&mut w, "A", class);
        p.place(&mut w, 20.0, 70.0);
        let bots: Vec<usize> = (0..w.soldiers.len()).filter(|i| w.soldiers[*i].bot.is_some()).take(2).collect();
        for (k, i) in bots.iter().enumerate() {
            let z = 66.0 - 2.0 * k as f32;
            let at = v3(20.0, w.level.height(20.0, z), z);
            let s = &mut w.soldiers[*i];
            (s.pos, s.history, s.hp) = (at, [at; HISTORY], 1000.0);
        }
        let me = w.soldiers.iter().position(|s| s.id == p.id).unwrap();
        w.soldiers[me].slot = slot;
        w.soldiers[me].buttons = BTN_UP;
        let rise = w.soldiers[bots[1]].pos.y + 1.0 - w.soldiers[me].pos.y - EYE;
        (w.soldiers[me].yaw, w.soldiers[me].pitch) = (0.0, (rise / 6.0).atan());
        if wall > 0 {
            let z = if wall == 1 { 65.0 } else { 68.0 };
            w.level.blocks.push(crate::level::Block { min: v3(15.0, -20.0, z - 0.1), max: v3(25.0, 40.0, z + 0.1), overhead: false, vault: false });
        }
        let tick = w.tick as f32;
        w.fire_personal(me, true, tick);
        let lost: Vec<f32> = bots.iter().map(|i| 1000.0 - w.soldiers[*i].hp).collect();
        if wall == 2 {
            assert_eq!(lost, [0.0, 0.0]);
            continue;
        }
        assert!(lost[0] > 10.0, "{lost:?}");
        if expected {
            assert!(lost[1] > 5.0 && lost[1] < lost[0] * 0.7, "{lost:?}");
        } else {
            assert_eq!(lost[1], 0.0);
        }
    }
}

#[test]
fn lying_down_is_flat_slow_and_steady() {
    use super::combat::{Damage, Shot, HEAD_FACTOR, LIMB_FACTOR};
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    // Weg vom Turm, in dessen Schatten man einsteigt
    p.place(&mut w, -50.0, 208.0);
    let start = p.me(&w).pos;
    let walk = start.z - w.level.move_infantry(start.x, start.z, start.y, 0.0, BTN_FWD, DT).1;
    p.cmd.buttons = BTN_FWD | BTN_SPRINT;
    p.cmd.stance = STANCE_PRONE | STANCE_CROUCH;
    p.run(&mut w, 1);
    let me = p.me(&w);
    assert!(me.prone && !me.crouching);
    assert!((start.z - me.pos.z - walk * PRONE_PACE).abs() < 0.0001);
    let snap = crate::client::parse_snapshot(&w.snapshot_for(p.id).unwrap()).unwrap();
    assert!(snap.prone && snap.entities[0].prone && !snap.crouching);
    // Schüsse von vorn: über den Rücken hinweg daneben, flach in den Kopf, von oben in die Beine.
    let i = w.index_of(p.id).unwrap();
    w.soldiers[i].yaw = 0.0;
    let at = w.soldiers[i].pos;
    let shot = |from: V3, to: V3| Shot { shooter: 99, team: TEAM_BOTS, origin: from, dir: to.sub(from).norm(), range: 50.0, damage: 10.0, rewind: 0.0, vehicle_damage: 0.0, kind: Damage::Bullet };
    let front = |h: f32| shot(at.add(v3(0.0, h, -5.0)), at.add(v3(0.0, h, 5.0)));
    let head = 10.0 * HEAD_FACTOR;
    for (s, want) in [(front(0.8), 0.0), (front(0.3), head), (shot(at.add(v3(0.0, 4.0, 0.85)), at.add(v3(0.0, 0.0, 0.85))), 10.0 * LIMB_FACTOR), (shot(at.add(v3(0.0, 4.0, 0.25)), at.add(v3(0.0, 0.0, 0.25))), 10.0)] {
        w.soldiers[i].hp = 100.0;
        w.fire(s);
        assert!((100.0 - w.soldiers[i].hp - want).abs() < 0.01, "{} statt {want}", 100.0 - w.soldiers[i].hp);
    }
    // Springen und Aufstehen beenden das Liegen.
    p.cmd.stance = STANCE_PRONE | STANCE_JUMP;
    p.run(&mut w, 1);
    assert!(!p.me(&w).prone);
}

#[test]
fn every_map_can_be_won_and_every_objective_adds_a_spawn() {
    for (map, back) in [("coast", false), ("coast", true), ("flusstal", false), ("flusstal", true), ("flugplatz", false), ("flugplatz", true), ("silo", false), ("silo", true), ("stadt", false), ("stadt", true), ("insel", false), ("insel", true),
        ("hafen", false), ("hafen", true), ("oelfeld", false), ("oelfeld", true), ("polar", false), ("polar", true),
        ("staudamm", false), ("staudamm", true), ("dschungel", false), ("dschungel", true), ("bunker", false), ("bunker", true)] {
        let mut w = world(Config { capture_secs: 1.0, rotation: on(map, back), ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let n = w.level.objectives.len();
        assert_eq!(n, match map { "stadt" => 3, "coast" | "flugplatz" | "polar" | "silo" | "bunker" => 4, "insel" => 6, _ => 5 });
        // Die Insel bietet vorwärts Träger und Kreuzer an.
        let bases = if (map, back) == ("insel", false) || (map, back) == ("coast", false) || (map, back) == ("bunker", false) { 2 } else { 1 };
        if w.round.mode == Mode::Defend {
            assert_eq!(w.rally_groups(TEAM_PLAYERS).len(), n + 1, "{map}: Verteidiger haben alle Ziele");
            continue;
        }
        let mut order: Vec<usize> = (0..n).collect();
        order.sort_by_key(|k| w.level.section_of(*k));
        for (done, k) in order.into_iter().enumerate() {
            assert_eq!((w.round.count(TEAM_PLAYERS), w.rally_groups(TEAM_PLAYERS).len()), (done, done + bases), "{map}");
            stand_on_objective(&mut w, &mut p, k);
            p.run(&mut w, 40);
        }
        if w.round.mode == Mode::Battle {
            p.run(&mut w, 30 * 30); // alle Ziele halten
        }
        assert_eq!(w.round.phase, round::Phase::Won, "{map}");
    }
}

/// Jeder Posten, Sammel- und Nachschubpunkt hängt zusammen, auch durch Tore und Hallen.
#[test]
fn every_post_on_the_airfield_is_reachable_from_the_base() {
    let w = world(Config { rotation: on("flugplatz", false), ..quiet() });
    let l = &w.level;
    let base = &l.spawns[0];
    for g in 0..l.guards.len() {
        for from in l.bot_spawns.iter().chain([base]) {
            let (mut x, mut z) = (from.x, from.z);
            for _ in 0..600 {
                let step = w.nav.next_step(g, v3(x, w.level.height(x, z), z));
                (x, z) = (step.x, step.z);
            }
            assert!((x - l.guards[g].x).hypot(z - l.guards[g].z) < 3.0, "Posten {g} von {} {}", from.x, from.z);
        }
    }
}

#[test]
fn airfield_planes_unlock_with_their_objective_and_take_off() {
    let w = world(Config { rotation: on("flugplatz", false), ..quiet() });
    let planes: Vec<usize> = (0..w.vehicles.len()).filter(|k| w.vehicles[*k].kind == vehicles::KIND_PLANE).collect();
    assert_eq!(planes.len(), 2);
    for k in planes {
        let mut w = world(Config { rotation: on("flugplatz", false), ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let home = w.vehicles[k].home;
        p.place(&mut w, home.x, home.z);
        p.cmd.use_ += 1;
        p.run(&mut w, 1);
        assert!(p.me(&w).vehicle.is_none(), "vor dem Rollfeld gesperrt");
        assert!(w.events.iter().any(|e| e.kind == EV_MESSAGE && e.b == MSG_LOCKED));
        take(&mut w, home.needs.unwrap());
        p.cmd.use_ += 1;
        p.cmd.yaw = home.yaw;
        p.cmd.pitch = 0.3;
        p.cmd.buttons = BTN_FWD;
        p.run(&mut w, 150);
        let v = &w.vehicles[k];
        assert!(v.alive && v.occupied() && v.pos.y > home_height(&w, k) + 12.0, "{:?}", v.pos);
    }
}

#[test]
fn both_airfield_helicopters_can_be_taken_from_the_start() {
    let mut w = world(Config { rotation: on("flugplatz", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let helis: Vec<VehicleSpot> = w.vehicles.iter().filter(|v| v.kind == vehicles::KIND_HELI).map(|v| v.home).collect();
    assert_eq!(helis.len(), 2);
    for heli in helis {
        p.place(&mut w, heli.x + 3.0, heli.z);
        for inside in [true, false] {
            p.cmd.use_ += 1;
            p.run(&mut w, 1);
            assert_eq!(p.me(&w).vehicle.is_some(), inside);
        }
    }
}

/// Fliegt ein besetztes Flugzeug fest über einen Ort und liefert den Schaden nach `ticks`.
fn hover_damage(w: &mut World, p: &mut Pilot, k: usize, at: V3, ticks: usize) -> f32 {
    let full = w.vehicles[k].hp;
    for _ in 0..ticks {
        w.vehicles[k].pos = at;
        w.vehicles[k].speed = 30.0;
        p.run(w, 1);
        if !w.vehicles[k].alive {
            return full;
        }
    }
    full - w.vehicles[k].hp
}

#[test]
fn flak_crews_board_before_shooting_at_aircraft() {
    for manned in [true, false] {
        let mut w = world(Config { rotation: on("flugplatz", false), ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        take(&mut w, 2);
        let k = board(&mut w, &mut p, vehicles::KIND_PLANE);
        let gun = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_FLAK).unwrap();
        let at = w.vehicles[gun].pos;
        if manned {
            let guard = w.level.guards.iter().find(|g| w.mans_flak(**g) && (g.x - at.x).hypot(g.z - at.z) < 5.0).copied().unwrap();
            let i = add_bot_at(&mut w, guard.x, guard.z);
            // Nur die Flak zählt, nicht das Gewehr des Schützen.
            w.soldiers[i].bot.as_mut().unwrap().rocket_cd = 1e6;
        }
        let dealt = hover_damage(&mut w, &mut p, k, at.add(v3(30.0, 30.0, 30.0)), 90);
        let bursts = w.events.iter().filter(|e| e.kind == EV_SHOT && e.b == 2).count();
        assert_eq!(bursts > 0, manned, "{bursts} Schüsse");
        assert_eq!(dealt > 60.0, manned, "Schaden {dealt}");
        assert_eq!(w.vehicle_team(gun) == Some(TEAM_BOTS), manned);
    }
}

#[test]
fn ordinary_rifle_fire_can_disable_an_emplacement_by_hitting_its_gunner() {
    for (map, kind) in [("coast", vehicles::KIND_CANNON), ("coast", vehicles::KIND_AA), ("flugplatz", vehicles::KIND_FLAK)] {
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        let p = Pilot::join(&mut w, "A", Class::Rifle);
        let gun = w.vehicles.iter().position(|v| v.kind == kind).unwrap();
        let at = w.vehicles[gun].pos;
        let gunner = add_bot_at(&mut w, at.x + 2.0, at.z);
        assert!(w.board_vehicle(gunner, gun));
        w.step_vehicles();
        let head = w.soldiers[gunner].pos.add(v3(0.0, 1.65, 0.0));
        let from = (0..16).map(|k| head.add(v3((k as f32 * 0.4).cos() * 7.0, 0.0, (k as f32 * 0.4).sin() * 7.0)))
            .find(|at| w.level.line_of_sight(*at, head)).unwrap();
        let shot = combat::Shot { shooter: p.id, team: TEAM_PLAYERS, origin: from, dir: head.sub(from).norm(),
            range: 10.0, damage: 100.0, rewind: 0.0, vehicle_damage: 100.0 * combat::BULLET_BASE, kind: combat::Damage::Bullet };
        assert!(matches!(w.trace(&shot).0, combat::Target::Soldier(i) if i == gunner));
        w.fire(shot);
        assert!(!w.soldiers[gunner].alive && w.soldiers[gunner].vehicle.is_none());
        assert!(w.vehicles[gun].alive && !w.vehicles[gun].occupied());
    }
}

#[test]
fn a_player_can_man_the_flak_and_hit_bots() {
    let mut w = world(Config { rotation: on("flugplatz", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_FLAK);
    let muzzle = w.vehicles[k].pos.add(v3(0.0, vehicles::muzzle_height(vehicles::KIND_FLAK), 0.0));
    // Freies Schussfeld suchen
    let (x, z) = (0..64)
        .map(|i| (i as f32 * 0.4, 8.0 + (i % 7) as f32))
        .map(|(a, r)| (muzzle.x + a.cos() * r, muzzle.z + a.sin() * r))
        .find(|(x, z)| !w.level.overlaps_block(*x, *z, 1.0) && w.level.line_of_sight(muzzle, v3(*x, w.level.height(*x, *z) + 1.2, *z)) && yaw_pitch_to(muzzle, v3(*x, w.level.height(*x, *z) + 1.2, *z)).1 > -0.12)
        .unwrap();
    let bot = add_bot_at(&mut w, x, z);
    w.cfg.difficulty = DUMMY;
    let (yaw, pitch) = yaw_pitch_to(muzzle, w.soldiers[bot].chest());
    p.cmd.yaw = yaw;
    p.cmd.pitch = pitch;
    p.cmd.buttons = BTN_FIRE;
    p.run(&mut w, 90);
    assert_eq!(p.me(&w).kills, 1);
    p.cmd.buttons = 0;
    p.cmd.use_ += 1;
    p.run(&mut w, 1);
    assert!(p.me(&w).vehicle.is_none() && p.me(&w).alive);
}

/// Zehn Gewehrschützen dürfen ein startendes Flugzeug nicht vor dem Abheben zerlegen.
#[test]
fn a_plane_survives_rifle_fire_during_takeoff() {
    let mut w = world(Config { players: 11, team_one: 0, bots: true, difficulty: HARD, ..base() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_PLANE);
    let at = w.vehicles[k].pos;
    for (n, i) in (0..w.soldiers.len()).filter(|i| w.soldiers[*i].bot.is_some()).collect::<Vec<_>>().into_iter().enumerate() {
        let (x, z) = (at.x + 12.0, at.z - 9.0 + n as f32 * 2.0);
        let y = w.level.height(x, z);
        w.soldiers[i].pos = v3(x, y, z);
        w.soldiers[i].class = Class::Rifle;
    }
    // Der tiefste Stand zählt: Auf dem eigenen Träger wird er zwischen den Treffern wieder repariert.
    let mut hp = w.vehicles[k].hp;
    for _ in 0..30 * 8 {
        p.run(&mut w, 1);
        hp = hp.min(w.vehicles[k].hp);
    }
    assert!(w.vehicles[k].alive && hp > 450.0 && hp < 700.0, "noch {hp}");
}

fn home_height(w: &World, k: usize) -> f32 {
    w.level.height(w.vehicles[k].home.x, w.vehicles[k].home.z)
}

#[test]
fn flusstal_bots_reach_their_posts_and_stay_out_of_the_river() {
    bots_reach_their_posts("flusstal", false);
    bots_reach_their_posts("flusstal", true);
}

#[test]
fn airfield_bots_reach_their_posts() {
    bots_reach_their_posts("flugplatz", false);
    bots_reach_their_posts("flugplatz", true);
}

#[test]
fn silo_bots_reach_their_posts() {
    bots_reach_their_posts("silo", false);
    bots_reach_their_posts("silo", true);
}

/// Vom Ausguck auf dem Bunkerdach feuern Bots weiter als jeder andere: bis auf die untere Bahn des Wegs.
#[test]
fn lookouts_on_the_silo_roof_fire_down_the_mountain() {
    let mut w = world(Config { players: 21, team_one: 0, bots: true, difficulty: HARD, rotation: on("silo", false), ..base() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    // Nur wer oben steht, zählt; die anderen Bots schweigen.
    w.soldiers.retain(|s| s.bot.is_none() || s.pos.y > 47.0);
    let eyes: Vec<V3> = w.soldiers.iter().filter(|s| s.bot.is_some()).map(|s| s.pos.add(v3(0.0, EYE, 0.0))).collect();
    assert!(!eyes.is_empty(), "niemand auf dem Dach");
    let (x, z) = (-40..40).flat_map(|x| (30..45).map(move |z| (x as f32, z as f32)))
        .find(|(x, z)| !w.level.overlaps_block(*x, *z, 1.0) && eyes.iter().any(|e| w.level.line_of_sight(*e, v3(*x, w.level.height(*x, *z) + 1.2, *z))))
        .expect("keine einsehbare Stelle auf der ersten Bahn");
    let mut far = 0.0f32;
    for _ in 0..30 * 12 {
        p.place(&mut w, x, z);
        p.run(&mut w, 1);
        let at = v3(x, w.level.height(x, z), z);
        for s in w.soldiers.iter().filter(|s| s.bot.is_some() && s.alive && s.fired_t < 0.1) {
            far = far.max(s.pos.sub(at).len());
        }
    }
    assert!(far > 68.0, "weitester Schütze: {far}");
}

/// Der Hubschrauber landet auf dem Bunkerdach statt darunter, kommt nicht durchs Tor, und wer aussteigt, steht oben.
#[test]
fn the_helicopter_lands_on_the_silo_roof() {
    let mut w = world(Config { rotation: on("silo", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_HELI);
    w.vehicles[k].pos = v3(4.0, 56.0, -75.0);
    p.cmd.buttons = BTN_DOWN;
    p.run(&mut w, 120);
    assert!((w.vehicles[k].pos.y - 48.0).abs() < 0.1 && w.vehicles[k].alive, "{:?}", w.vehicles[k].pos);
    p.cmd.buttons = 0;
    p.cmd.use_ += 1;
    p.run(&mut w, 2);
    assert!(p.me(&w).vehicle.is_none() && (p.me(&w).pos.y - 48.0).abs() < 0.1, "{:?}", p.me(&w).pos);
    // Vom Vorplatz nach Norden: Vordach und Front halten ihn auf.
    let v = &mut w.vehicles[k];
    v.pos = v3(-13.0, w.level.height(-13.0, 65.0), 65.0);
    let k = board(&mut w, &mut p, vehicles::KIND_HELI);
    w.vehicles[k].pos = v3(0.0, 41.0, -17.5);
    p.cmd.buttons = BTN_FWD;
    p.cmd.yaw = 0.0;
    for _ in 0..90 {
        w.vehicles[k].yaw = 0.0;
        w.vehicles[k].aim_yaw = 0.0;
        p.run(&mut w, 1);
    }
    assert!(w.vehicles[k].pos.z > -19.0, "{:?}", w.vehicles[k].pos);
    // Aus der Luft über dem Dach abgesprungen, landet man am Schirm auf dem Dach.
    w.vehicles[k].pos = v3(4.0, 75.0, -75.0);
    p.cmd.buttons = 0;
    p.cmd.use_ += 1;
    p.run(&mut w, 30 * 8);
    assert!(!p.me(&w).chute && (p.me(&w).pos.y - 48.0).abs() < 1.1, "{:?}", p.me(&w).pos);
}

#[test]
fn city_bots_reach_their_posts() {
    bots_reach_their_posts("stadt", false);
    bots_reach_their_posts("stadt", true);
}

#[test]
fn harbour_bots_reach_their_posts() {
    bots_reach_their_posts("hafen", false);
    bots_reach_their_posts("hafen", true);
}

#[test]
fn oil_field_bots_reach_their_posts() {
    bots_reach_their_posts("oelfeld", false);
    bots_reach_their_posts("oelfeld", true);
}

#[test]
fn polar_bots_reach_their_posts() {
    bots_reach_their_posts("polar", false);
    bots_reach_their_posts("polar", true);
}

#[test]
fn dam_bots_reach_their_posts() {
    bots_reach_their_posts("staudamm", false);
    bots_reach_their_posts("staudamm", true);
}

#[test]
fn jungle_bots_reach_their_posts() {
    bots_reach_their_posts("dschungel", false);
    bots_reach_their_posts("dschungel", true);
}

/// Voll besetzt an allen Zielen zugleich: niemand bleibt an Zäunen oder Hallen hängen.
#[test]
fn a_full_airfield_garrison_reaches_every_post() {
    let mut w = world(Config { players: 49, team_one: 0, bots: true, ..free("flugplatz") });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let total = w.soldiers.iter().filter(|s| s.bot.is_some()).count();
    for i in 0..w.soldiers.len() {
        if w.soldiers[i].bot.is_some() {
            w.kill(i, 0);
        }
    }
    p.run(&mut w, 30 * 130);
    let guarding = w.soldiers.iter().filter(|s| s.bot.as_ref().is_some_and(|b| b.mode == bots::Mode::Guard) && s.alive).count();
    assert!(total >= 40 && guarding + 2 >= total, "nur {guarding} von {total} auf Posten");
}

/// Als Angreifer haben Bots zu Beginn keine Posten; ihre Wege prüft `unopposed_bots_take_everything_they_attack`.
fn bots_reach_their_posts(map: &str, back: bool) {
    let mut w = world(Config { players: 21, team_one: 0, bots: true, difficulty: DUMMY, rotation: on(map, back), ..base() });
    if w.round.mode == Mode::Defend {
        return;
    }
    for k in 0..w.round.stages {
        (w.round.owner[k], w.round.progress[k]) = (TEAM_BOTS, 0.0);
    }
    w.reassign_bots();
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    for i in 0..w.soldiers.len() {
        if w.soldiers[i].bot.is_some() {
            w.kill(i, 0);
        }
    }
    for _ in 0..30 * 130 {
        p.run(&mut w, 1);
        for s in w.soldiers.iter().filter(|s| s.bot.is_some() && s.alive) {
            assert!(!w.level.too_deep_at(s.pos.x, s.pos.z, s.pos.y), "Bot im Fluss: {:?}", s.pos);
            assert!((s.pos.y - w.level.floor_at(s.pos.x, s.pos.z, s.pos.y)).abs() < 0.01, "Bot nicht am Boden: {:?}", s.pos);
        }
    }
    let guarding = w.soldiers.iter().filter(|s| s.bot.as_ref().is_some_and(|b| b.mode == bots::Mode::Guard) && s.alive).count();
    assert!(guarding >= 18, "{map} {back}: nur {guarding} von 20 auf Posten");
}

#[test]
fn a_parachute_over_the_river_ends_in_the_water() {
    let mut w = world(Config { rotation: on("flusstal", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_HELI);
    let b = w.level.objectives[1].clone();
    let (x, z) = (b.x + 4.0, b.z + 30.0);
    assert!(w.level.too_deep(x, z), "Testpunkt liegt im Fluss");
    w.vehicles[k].pos = v3(x, 20.0, z);
    p.cmd.use_ += 1;
    p.run(&mut w, 1);
    assert!(p.me(&w).chute && p.me(&w).vehicle.is_none());
    p.run(&mut w, 200);
    let me = p.me(&w);
    assert!(!me.chute && me.swimming(&w.level) && me.hp == 100.0, "{:?}", me.pos);
}

#[test]
fn a_shot_down_crew_bails_out_and_the_dead_do_not_hang_in_the_air() {
    for hp in [100.0, 10.0] {
        let mut w = world(Config { rotation: on("flugplatz", false), ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let k = board(&mut w, &mut p, vehicles::KIND_HELI);
        w.vehicles[k].pos.y += 25.0;
        let i = p.i(&w);
        w.soldiers[i].hp = hp;
        w.damage_vehicle(k, 10_000.0);
        assert!(p.me(&w).chute && p.me(&w).pos.y > 20.0 && p.me(&w).alive == (hp > 40.0));
        p.run(&mut w, 250);
        let me = p.me(&w);
        assert!(!me.chute && me.pos.y == w.level.floor_at(me.pos.x, me.pos.z, me.pos.y), "{:?}", me.pos);
    }
}

#[test]
fn a_bot_parachutes_onto_solid_ground_and_then_fights_on() {
    let mut w = world(Config { rotation: on("flusstal", false), ..quiet() });
    Pilot::join(&mut w, "A", Class::Rifle);
    let k = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_HELI).unwrap();
    let home = w.vehicles[k].pos;
    let i = add_bot_at(&mut w, home.x + 2.0, home.z);
    assert!(w.board_vehicle(i, k));
    let b = w.level.objectives[1].clone();
    w.vehicles[k].pos = v3(b.x + 4.0, 20.0, b.z + 30.0);
    assert!(w.exit_vehicle(i));
    assert!(w.soldiers[i].chute);
    for _ in 0..200 {
        w.step();
    }
    let s = &w.soldiers[i];
    assert!(!s.chute && !w.level.too_deep(s.pos.x, s.pos.z), "{:?}", s.pos);
}

#[test]
fn an_abandoned_plane_flies_on_and_crashes_further_ahead() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_PLANE);
    (w.vehicles[k].pos, w.vehicles[k].yaw, w.vehicles[k].speed) = (v3(-60.0, 45.0, 190.0), 0.0, 30.0);
    (p.cmd.yaw, p.cmd.pitch, p.cmd.buttons) = (0.0, 0.0, BTN_FWD);
    p.run(&mut w, 10);
    p.cmd.use_ += 1;
    p.run(&mut w, 1);
    assert!(p.me(&w).vehicle.is_none() && p.me(&w).chute);
    let left = w.vehicles[k].pos;
    p.run(&mut w, 30);
    let v = &w.vehicles[k];
    assert!(v.alive && left.z - v.pos.z > 25.0 && left.y - v.pos.y < 8.0, "fliegt erst weiter: {left:?} {:?}", v.pos);
    assert!(v.pitch < -0.2, "senkt die Nase: {}", v.pitch);
    let mut ticks = 0;
    while w.vehicles[k].alive && ticks < 30 * 10 {
        p.run(&mut w, 1);
        ticks += 1;
    }
    let v = &w.vehicles[k];
    assert!(!v.alive && left.sub(v.pos).len_xz() > 70.0 && v.pos.y < 6.0, "Aufschlag nach {ticks} Ticks: {:?}", v.pos);
    assert!(p.me(&w).alive, "der Pilot hängt am Fallschirm");
}

#[test]
fn a_helicopter_without_pilot_spins_down_and_crashes_but_not_near_the_ground() {
    // (Flughöhe, Mitfahrer an Bord, stürzt ab)
    for (height, guest, crashes) in [(30.0, false, true), (30.0, true, true), (1.5, false, false)] {
        let mut w = world(quiet());
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let mut q = Pilot::join(&mut w, "B", Class::Rifle);
        let k = board(&mut w, &mut p, vehicles::KIND_HELI);
        if guest {
            let at = w.vehicles[k].pos;
            q.place(&mut w, at.x + 3.0, at.z);
            assert!(w.board_vehicle(q.i(&w), k));
        }
        let (x, z) = (0.0, 20.0);
        let ground = w.level.height(x, z);
        (w.vehicles[k].pos, w.vehicles[k].vel) = (v3(x, ground + height, z), v3(0.0, 0.0, if height > 10.0 { 12.0 } else { 0.0 }));
        let i = p.i(&w);
        w.vacate_seat(i);
        p.place(&mut w, -60.0, 60.0);
        for _ in 0..30 * 12 {
            p.send(&mut w);
            q.run(&mut w, 1);
            if !w.vehicles[k].alive {
                break;
            }
        }
        let v = &w.vehicles[k];
        assert_eq!(!v.alive, crashes, "Höhe {height}, Mitfahrer {guest}: {:?}", v.pos);
        if crashes {
            assert!(v.pos.z - z > 15.0, "treibt weiter: {:?}", v.pos);
        } else {
            assert!(v.pos.y < w.level.height(v.pos.x, v.pos.z).max(0.0) + 0.3, "steht am Boden: {:?}", v.pos);
        }
    }
}

#[test]
fn a_passenger_takes_the_free_pilot_seat_and_saves_the_helicopter() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let mut q = Pilot::join(&mut w, "B", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_HELI);
    let at = w.vehicles[k].pos;
    q.place(&mut w, at.x + 3.0, at.z);
    assert!(w.board_vehicle(q.i(&w), k));
    w.vehicles[k].pos = v3(0.0, 45.0, 20.0);
    // Besetzte und nicht vorhandene Plätze gibt es nicht.
    for wish in [1, 4, 15] {
        q.cmd.stance = wish << 4;
        q.run(&mut w, 1);
        assert_eq!(q.me(&w).vehicle, Some((k, 1)));
    }
    q.cmd.stance = 0;
    let i = p.i(&w);
    w.exit_vehicle(i);
    q.run(&mut w, 30);
    let falling = w.vehicles[k].vel.y;
    assert!(falling < -5.0, "stürzt: {falling}");
    q.cmd.stance = 1 << 4;
    q.cmd.buttons = BTN_UP;
    q.run(&mut w, 2);
    assert_eq!(q.me(&w).vehicle, Some((k, 0)));
    assert!(w.vehicles[k].seats[1].is_none());
    q.cmd.stance = 0;
    q.run(&mut w, 45);
    assert!(w.vehicles[k].alive && w.vehicles[k].vel.y > 0.0, "abgefangen: {:?}", w.vehicles[k].vel);
    // Und wieder zurück auf einen Mitfahrerplatz.
    q.cmd.stance = 3 << 4;
    q.run(&mut w, 1);
    assert_eq!(q.me(&w).vehicle, Some((k, 2)));
}

#[test]
fn an_abandoned_plane_falls_all_the_way_even_from_the_ceiling() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_PLANE);
    let high = vehicles::PLANE_CEILING - 1.0;
    (w.vehicles[k].pos, w.vehicles[k].pitch, w.vehicles[k].speed) = (v3(0.0, high, 210.0), 0.5, 34.0);
    p.cmd.use_ += 1;
    p.run(&mut w, 1);
    let mut last = w.vehicles[k].pos;
    for _ in 0..30 * 25 {
        p.run(&mut w, 1);
        if !w.vehicles[k].alive {
            break;
        }
        let at = w.vehicles[k].pos;
        assert!(at.sub(last).len() < 3.0, "springt nicht: {last:?} nach {at:?}");
        last = at;
    }
    let above = last.y - w.level.height(last.x, last.z).max(0.0);
    assert!(!w.vehicles[k].alive && above < 8.0, "aufgeschlagen, nicht zurückgesetzt: {last:?}, {above} m über Grund");
}

/// Schräglage halten: Eine Mausbewegung kippt das Flugzeug, und es kurvt weiter, bis sie zurückgenommen wird. Ohne richtet es sich auf.
#[test]
fn a_plane_keeps_its_bank_until_the_mouse_takes_it_back() {
    let fly = |hold: bool| {
        let mut w = world(quiet());
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let k = board(&mut w, &mut p, vehicles::KIND_PLANE);
        (w.vehicles[k].pos, w.vehicles[k].speed) = (v3(0.0, 60.0, 0.0), 30.0);
        p.cmd.buttons = BTN_FWD;
        p.cmd.stance = if hold { STANCE_BANK } else { 0 };
        (p.cmd.yaw, p.cmd.pitch) = (w.vehicles[k].yaw, 0.0);
        p.run(&mut w, 5);
        p.cmd.yaw += 0.8;
        p.run(&mut w, 60);
        (w, p, k)
    };
    let (w, _, k) = fly(false);
    assert!(w.vehicles[k].roll.abs() < 0.05, "richtet sich auf: {}", w.vehicles[k].roll);
    let (mut w, mut p, k) = fly(true);
    assert!((w.vehicles[k].roll - 0.8).abs() < 0.01, "bleibt schräg: {}", w.vehicles[k].roll);
    let turned = |w: &mut World, p: &mut Pilot| {
        let before = w.vehicles[k].yaw;
        p.run(w, 30);
        wrap_angle(w.vehicles[k].yaw - before)
    };
    assert!(turned(&mut w, &mut p) > 0.9, "dreht weiter nach links");
    assert!(wrap_angle(p.me(&w).yaw - w.vehicles[k].yaw).abs() < 0.05, "der Pilot blickt nach vorn");
    p.cmd.yaw -= 0.78; // nicht ganz genau zurück
    p.run(&mut w, 30);
    assert!(w.vehicles[k].roll == 0.0 && turned(&mut w, &mut p).abs() < 0.001, "wieder geradeaus");
    p.cmd.yaw -= 3.0;
    p.run(&mut w, 30);
    assert!((w.vehicles[k].roll + vehicles::PLANE_BANK).abs() < 0.01, "höchstens die größte Schräglage: {}", w.vehicles[k].roll);
    assert!(turned(&mut w, &mut p) < -1.3 && w.vehicles[k].alive, "enge Kurve nach rechts");
}

#[test]
fn planes_climb_and_dive_steeply_but_level_off_at_the_ceiling() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_PLANE);
    (w.vehicles[k].pos, w.vehicles[k].speed) = (v3(0.0, 30.0, 0.0), 30.0);
    (p.cmd.yaw, p.cmd.pitch, p.cmd.buttons) = (w.vehicles[k].yaw, 1.4, BTN_FWD);
    p.run(&mut w, 45);
    assert!((w.vehicles[k].pitch - vehicles::PLANE_PITCH).abs() < 0.01, "steil hinauf: {}", w.vehicles[k].pitch);
    p.run(&mut w, 30 * 7);
    assert!(w.vehicles[k].pitch < 0.3 && w.vehicles[k].pos.y > 145.0, "oben flach: {} in {} m", w.vehicles[k].pitch, w.vehicles[k].pos.y);
    p.cmd.pitch = -1.4;
    p.run(&mut w, 60);
    assert!((w.vehicles[k].pitch + vehicles::PLANE_PITCH).abs() < 0.01 && w.vehicles[k].alive, "steil hinab: {}", w.vehicles[k].pitch);
    p.cmd.pitch = 1.0;
    p.run(&mut w, 75);
    assert!(w.vehicles[k].alive && w.vehicles[k].pitch > 0.5, "lässt sich wieder abfangen");
}

#[test]
fn the_plane_follows_the_mouse_gradually() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_PLANE);
    w.vehicles[k].pos = v3(0.0, 30.0, 0.0);
    w.vehicles[k].speed = 28.0;
    let yaw = w.vehicles[k].yaw;
    p.cmd.yaw = yaw;
    p.cmd.pitch = 0.0;
    p.run(&mut w, 30);
    (p.cmd.yaw, p.cmd.pitch) = (yaw + 1.2, 0.5);
    p.run(&mut w, 10);
    let v = &w.vehicles[k];
    assert!(v.pitch > 0.1 && v.pitch < 0.3, "Nase {}", v.pitch);
    assert!((0.15..0.4).contains(&wrap_angle(v.yaw - yaw)), "Kurs {}", wrap_angle(v.yaw - yaw));
    p.run(&mut w, 50);
    assert!((w.vehicles[k].pitch - 0.5).abs() < 0.01);
}

#[test]
fn a_tank_crosses_every_flusstal_bridge_but_never_hangs_over_the_edge() {
    for bridge in 0..3 {
        let mut w = world(Config { rotation: on("flusstal", false), ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let k = board(&mut w, &mut p, vehicles::KIND_TANK);
        let d = w.level.decks[bridge];
        // Quer über den Rand hinaus: der Panzer bleibt auf der Fahrbahn.
        for side in [-1.0f32, 1.0] {
            w.vehicles[k].pos = v3(d.x, d.y, d.z);
            w.vehicles[k].yaw = (d.sin * side).atan2(-d.cos * side);
            p.cmd.buttons = BTN_FWD;
            p.run(&mut w, 120);
            let v = &w.vehicles[k];
            assert!(!w.level.footprint_deep(v.pos.x, v.pos.z, 2.0), "Brücke {bridge}: {:?}", v.pos);
            assert!(v.pitch.abs() < 0.6 && v.roll.abs() < 0.6, "Brücke {bridge}: Neigung {} {}", v.pitch, v.roll);
        }
        // Längs vom einen Ende zum anderen.
        let run = d.half_len - 3.0;
        w.vehicles[k].speed = 0.0;
        w.vehicles[k].pos = v3(d.x - d.cos * run, d.y, d.z - d.sin * run);
        w.vehicles[k].yaw = (-d.cos).atan2(-d.sin);
        p.run(&mut w, 30 * 12);
        let v = &w.vehicles[k];
        let along = (v.pos.x - d.x) * d.cos + (v.pos.z - d.z) * d.sin;
        assert!(along > run, "Brücke {bridge}: nur bis {along} von {run}");
    }
}

#[test]
fn a_tank_neither_tips_nor_drops_over_the_side_of_a_bridge() {
    // Auch über dem flachen Ufer, wo kein tiefes Wasser den Rand sperrt.
    for map in ["flusstal", "dschungel", "staudamm"] {
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let k = board(&mut w, &mut p, vehicles::KIND_TANK);
        for d in w.level.decks.clone().into_iter().filter(|d| !d.hull && d.half_width >= 3.5) {
            for step in -9..=9 {
                let along = d.half_len * step as f32 / 10.0;
                let (x, z) = (d.x + d.cos * along, d.z + d.sin * along);
                if w.level.height(x, z) > d.y + 0.01 || w.level.overlaps_block(x, z, 2.25) {
                    continue;
                }
                for turn in [-2.4f32, -1.57, -0.8, 0.8, 1.57, 2.4] {
                    let v = &mut w.vehicles[k];
                    v.pos = v3(x, d.y, z);
                    v.speed = 0.0;
                    v.yaw = (-d.cos).atan2(-d.sin) + turn;
                    p.cmd.buttons = BTN_FWD;
                    for _ in 0..60 {
                        let before = w.vehicles[k].pos.y;
                        p.run(&mut w, 1);
                        let v = &w.vehicles[k];
                        assert!((v.pos.y - before).abs() < 1.5, "{map} {along} {turn}: Sprung von {before} auf {:?}", v.pos);
                        if d.contains(v.pos.x, v.pos.z, 0.0) {
                            assert!(v.pitch.abs() < 0.5 && v.roll.abs() < 0.5, "{map} {along} {turn}: Neigung {} {} bei {:?}", v.pitch, v.roll, v.pos);
                        }
                    }
                }
            }
        }
    }
}

#[test]
fn a_tank_drives_onto_and_off_the_bridges_of_dschungel_and_staudamm() {
    for (map, bridges) in [("dschungel", 0..3), ("staudamm", 0..2)] {
        for bridge in bridges {
            for way in [-1.0f32, 1.0] {
                let mut w = world(Config { rotation: on(map, false), ..quiet() });
                let mut p = Pilot::join(&mut w, "A", Class::Rifle);
                let k = board(&mut w, &mut p, vehicles::KIND_TANK);
                let d = w.level.decks[bridge];
                // Vom Ufer vor der Brücke bis aufs Ufer dahinter.
                let run = d.half_len + 2.0;
                let (x, z) = (d.x - d.cos * run * way, d.z - d.sin * run * way);
                w.vehicles[k].pos = v3(x, w.level.height(x, z), z);
                w.vehicles[k].yaw = (-d.cos * way).atan2(-d.sin * way);
                p.cmd.buttons = BTN_FWD;
                p.run(&mut w, 30 * 9);
                let v = &w.vehicles[k];
                let along = ((v.pos.x - d.x) * d.cos + (v.pos.z - d.z) * d.sin) * way;
                assert!(along > d.half_len, "{map} {bridge} {way}: nur bis {along} von {run}");
            }
        }
    }
}

#[test]
fn the_reservoir_of_staudamm_can_be_swum_and_left_only_where_it_is_shallow() {
    let w = world(Config { rotation: on("staudamm", false), ..quiet() });
    let l = &w.level;
    let level = l.lakes[0].y;
    // Geradeaus mit Sprüngen; liefert die Endlage und die geschwommenen Takte.
    let run = |from: V3, yaw: f32, ticks: usize| {
        let (mut pos, mut vy, mut swum) = (from, 0.0, 0);
        for t in 0..ticks {
            (pos, vy) = l.step_foot(pos, vy, yaw, BTN_FWD | BTN_SPRINT, DT, 1.0, t % 8 == 0);
            assert!(pos.y >= level + SWIM_FEET || pos.z > -54.0, "unter Wasser: {pos:?}");
            swum += l.swims(pos) as u32;
        }
        (pos, swum)
    };
    let stand = |x: f32, z: f32| v3(x, l.height(x, z), z);
    let float = |x: f32, z: f32| v3(x, level + SWIM_FEET, z);
    let (south, west, north, east) = (std::f32::consts::PI, 1.5708, 0.0, -1.5708);
    // Hinein: über die Brüstung, die Rampen, den Strand und die Böschung am Westufer.
    for (from, yaw) in [(stand(-20.0, -51.0), north), (stand(24.0, -51.0), north), (stand(-66.0, -51.0), north), (stand(66.0, -51.0), north), (stand(-89.0, -66.0), east), (stand(-88.0, -57.0), east)] {
        let (pos, swum) = run(from, yaw, 120);
        assert!(swum > 40 && l.swims(pos), "von {from:?}: {swum} bei {pos:?}");
    }
    // Heraus: über beide Rampen und den Strand.
    for (from, yaw) in [(float(-66.0, -80.0), south), (float(66.0, -80.0), south), (float(-60.0, -66.0), west)] {
        let (pos, _) = run(from, yaw, 300);
        assert!(pos.y > 23.9, "aus dem See: {pos:?}");
    }
    // Nicht heraus: an der Staumauer und an den steilen Ufern, auch nicht schräg.
    for turn in [-1.0f32, -0.5, 0.0, 0.5, 1.0] {
        for x in (-45..50).step_by(5) {
            let (pos, _) = run(float(x as f32, -61.0), south + turn, 60);
            assert!(pos.z < -54.0, "Staumauer bei {x}, {turn}: {pos:?}");
        }
        for z in (-170..-90).step_by(5) {
            for (x, yaw) in [(-78.0, west), (87.0, east)] {
                let (pos, _) = run(float(x, z as f32), yaw + turn, 90);
                assert!(pos.y < level + 2.1, "Ufer bei {x} {z}, {turn}: {pos:?}");
            }
        }
    }
}

#[test]
fn swimming_in_the_reservoir_disarms_and_tanks_stay_out() {
    let mut w = world(Config { rotation: on("staudamm", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let at = v3(0.0, w.level.water(0.0, -80.0) + SWIM_FEET, -80.0);
    let i = w.soldiers.iter().position(|s| s.human.is_some()).unwrap();
    w.soldiers[i].pos = at;
    p.cmd.buttons = BTN_FIRE;
    p.cmd.stance = STANCE_PRONE;
    let ammo = p.me(&w).ammo;
    p.run(&mut w, 20);
    let me = p.me(&w);
    assert!(me.swimming(&w.level) && me.ammo == ammo && !me.prone && me.pos.y == at.y, "{:?}", me.pos);
    p.cmd.stance = 0;
    p.cmd.buttons = 0;
    let k = board(&mut w, &mut p, vehicles::KIND_TANK);
    for (x, z, yaw) in [(0.0, -45.0, 0.0), (60.0, -45.0, 0.5), (-66.0, -45.0, 0.0), (-91.0, -66.0, -1.57), (-91.0, -60.0, -1.2)] {
        w.vehicles[k].pos = v3(x, w.level.height(x, z), z);
        w.vehicles[k].yaw = yaw;
        p.cmd.buttons = BTN_FWD;
        p.run(&mut w, 120);
        let v = &w.vehicles[k];
        assert!(v.pos.y > w.level.water(v.pos.x, v.pos.z) + DEEP, "Panzer von {x} {z} im See: {:?}", v.pos);
    }
}

#[test]
fn a_tank_gets_up_the_staudamm_road_and_along_the_crest_without_sticking_or_tipping() {
    let mut w = world(Config { rotation: on("staudamm", false), ..quiet() });
    let k = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_TANK).unwrap();
    // Vom Tal über die Kehre bis aufs Westplateau, auf der Krone im Bogen um die Sandsäcke.
    let road = [(20.0f32, 66.0f32), (46.0, 58.0), (62.0, 66.0), (70.0, 92.0), (80.0, 122.0), (98.0, 130.0), (112.0, 112.0), (110.0, 78.0), (106.0, 40.0), (108.0, 0.0), (104.0, -30.0), (92.0, -45.0),
        (74.0, -44.0), (56.0, -48.5), (30.0, -44.5), (18.0, -48.5), (7.0, -44.0), (-14.0, -44.0), (-26.0, -48.0), (-36.0, -44.0), (-52.0, -44.0), (-80.0, -45.0)];
    for up in [true, false] {
        for lane in [-4.0f32, -2.0, 0.0, 2.0, 4.0] {
            let mut way = road.to_vec();
            if !up {
                way.reverse();
            }
            let v = &mut w.vehicles[k];
            (v.pos, v.speed) = (v3(way[0].0, 0.0, way[0].1), 0.0);
            v.yaw = (way[0].0 - way[1].0).atan2(way[0].1 - way[1].1);
            let (mut n, mut slow) = (1, 0);
            while n < way.len() {
                let (a, b) = (way[n - 1], way[n]);
                let len = (b.0 - a.0).hypot(b.1 - a.1);
                let side = if b.1 < -35.0 { lane * 0.1 } else { lane };
                let v = &mut w.vehicles[k];
                let (dx, dz) = (b.0 - (b.1 - a.1) / len * side - v.pos.x, b.1 + (b.0 - a.0) / len * side - v.pos.z);
                if dx.hypot(dz) < 5.0 {
                    n += 1;
                    continue;
                }
                let turn = wrap_angle((-dx).atan2(-dz) - v.yaw);
                v.buttons = BTN_FWD | if turn > 0.05 { BTN_LEFT } else if turn < -0.05 { BTN_RIGHT } else { 0 };
                let before = v.pos;
                w.step_tank(k);
                let v = &w.vehicles[k];
                slow = if v.pos.sub(before).len_xz() < 0.03 { slow + 1 } else { 0 };
                assert!(slow < 60, "hinauf {up}, Spur {lane}: hängt bei {:?}", v.pos);
            }
        }
    }
    // Auf der Krone in alle Richtungen: weder über eine Kante noch auf die Schwimmrampen.
    for x in (-78..=90).step_by(2) {
        for z in [-50.0f32, -47.0, -44.0, -42.0] {
            for d in 0..8 {
                let (x, yaw) = (x as f32, d as f32 * std::f32::consts::TAU / 8.0);
                if w.level.overlaps_block(x, z, 2.05) {
                    continue;
                }
                let v = &mut w.vehicles[k];
                (v.pos, v.yaw, v.speed, v.buttons) = (v3(x, w.level.height(x, z), z), yaw, 0.0, BTN_FWD);
                for _ in 0..60 {
                    w.step_tank(k);
                    let v = &w.vehicles[k];
                    if v.pos.x < -80.0 || v.pos.x > 80.0 {
                        break; // ab hier beginnen die Hänge
                    }
                    assert!(v.pitch.abs().max(v.roll.abs()) < 0.2 && v.pos.y > 23.5, "von {x} {z} mit {yaw}: Neigung {} {} bei {:?}", v.pitch, v.roll, v.pos);
                }
            }
        }
    }
}

/// Auf den Plateaus am Staudamm lagen im befahrbaren Hang einzelne gesperrte Dreiecke, an denen Panzer hängen blieben.
#[test]
fn a_tank_does_not_stick_on_the_hills_beside_the_staudamm() {
    let mut w = world(Config { rotation: on("staudamm", false), ..quiet() });
    let k = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_TANK).unwrap();
    let mut runs = 0;
    for (xs, zs) in [(100..=126, -66..=-24), (-126..=-84, -66..=-24)] {
        for (x, z) in xs.step_by(3).flat_map(|x| zs.clone().step_by(3).map(move |z| (x as f32, z as f32))) {
            if w.level.height(x, z) < 23.4 || w.level.footprint_deep(x, z, 2.0) || w.level.overlaps_block(x, z, 2.4) {
                continue;
            }
            for d in 0..16 {
                let yaw = d as f32 * std::f32::consts::TAU / 16.0;
                let v = &mut w.vehicles[k];
                (v.pos, v.yaw, v.speed, v.buttons) = (v3(x, w.level.height(x, z), z), yaw, 0.0, BTN_FWD);
                let mut slow = 0;
                runs += 1;
                for _ in 0..60 {
                    let before = w.vehicles[k].pos;
                    w.step_tank(k);
                    let p = w.vehicles[k].pos;
                    slow = if p.sub(before).len_xz() < 0.03 { slow + 1 } else { 0 };
                    if slow < 15 {
                        continue;
                    }
                    // Halten darf er nur vor Mauern, am Kartenrand und vor einer wirklichen Felswand.
                    let l = &w.level;
                    let ahead = |n: f32| (p.x - yaw.sin() * n, p.z - yaw.cos() * n);
                    let wall = (0..5).any(|n| l.overlaps_block(ahead(n as f32).0, ahead(n as f32).1, 2.1));
                    let (ax, az) = ahead(6.0);
                    let edge = ax < l.xmin + 4.0 || ax > l.xmax - 4.0;
                    let cliff = (l.height(ax, az) - p.y).abs() > 4.3 || l.footprint_deep(ax, az, 1.0);
                    assert!(wall || edge || cliff, "von {x} {z} mit {yaw}: hängt bei {p:?}");
                    break;
                }
            }
        }
    }
    assert!(runs > 1000, "nur {runs} Fahrten");
}

#[test]
fn crouch_changes_shot_origin_and_hit_box() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Medic);
    let pos = p.me(&w).pos;
    let shot = combat::Shot {
        shooter: FIRST_BOT_ID, team: TEAM_BOTS,
        origin: pos.add(v3(0.0, EYE, 2.0)), dir: v3(0.0, 0.0, -1.0),
        range: 3.0, damage: 10.0, rewind: 0.0, vehicle_damage: 0.0, kind: combat::Damage::Bullet,
    };
    assert!(matches!(w.trace(&shot).0, combat::Target::Soldier(_)));
    p.cmd.stance = STANCE_CROUCH;
    p.cmd.shot += 1;
    p.run(&mut w, 1);
    assert!(matches!(w.trace(&shot).0, combat::Target::None));
    let event = w.events.iter().find(|e| e.kind == EV_SHOT).unwrap();
    assert!((event.from.y - pos.y - 1.05).abs() < 0.001);
}

#[test]
fn a_crew_shot_down_without_a_free_spot_returns_to_the_base() {
    let mut w = world(Config { rotation: on("flusstal", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_HELI);
    w.level.wade = -1000.0; // nirgends ein Platz zum Aussteigen
    w.damage_vehicle(k, 10_000.0);
    let home = w.vehicles[k].home;
    assert!((p.me(&w).pos.x - home.x).hypot(p.me(&w).pos.z - home.z) < 0.1);
}

fn free(map: &'static str) -> Config {
    Config { capture_secs: 1.0, rotation: on(map, false), difficulty: DUMMY, ..base() }
}

#[test]
fn in_battle_any_objective_can_be_taken_and_all_are_needed() {
    for map in ["stadt", "flusstal", "dschungel", "oelfeld", "flugplatz", "polar"] {
        let mut w = world(Config { bots: false, ..free(map) });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let n = w.level.objectives.len();
        assert_eq!((w.round.mode, w.round.count(TEAM_NONE)), (Mode::Battle, n));
        for k in (0..n).rev() {
            assert_eq!(w.round.phase, round::Phase::Play);
            stand_on_objective(&mut w, &mut p, k);
            p.run(&mut w, 40);
            assert!(w.round.owns(TEAM_PLAYERS, k), "{map}: Ziel {k}");
        }
        p.run(&mut w, 30 * 30);
        assert_eq!(w.round.phase, round::Phase::Won);
        w.restart_round();
        assert_eq!(w.round.count(TEAM_NONE), n);
    }
}

#[test]
fn a_later_section_stays_locked_but_inside_one_the_order_is_free() {
    let mut w = world(Config { rotation: on("hafen", false), capture_secs: 1.0, ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    stand_on_objective(&mut w, &mut p, 2);
    p.run(&mut w, 60);
    assert_eq!((w.round.section, w.round.progress[2]), (0, 0.0), "erst das Zolltor");
    for k in [0, 2, 1, 3, 4] {
        stand_on_objective(&mut w, &mut p, k);
        p.run(&mut w, 40);
        assert!(w.round.owns(TEAM_PLAYERS, k), "Ziel {k}");
    }
    assert_eq!(w.round.phase, round::Phase::Won);
}

#[test]
fn in_battle_players_respawn_where_they_choose() {
    let mut w = world(Config { bots: false, ..free("flusstal") });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let base = p.me(&w).pos;
    let near = |w: &World, p: &Pilot, k: usize| {
        let o = &w.level.objectives[k];
        (p.me(w).pos.x - o.x).hypot(p.me(w).pos.z - o.z) <= o.radius
    };
    stand_on_objective(&mut w, &mut p, 3);
    p.run(&mut w, 40);
    for (die_at, choice, expect) in [((w.level.objectives[4].x, w.level.objectives[4].z), SPAWN_BASE, None), ((base.x, base.z), w.goal_spawn_of(TEAM_PLAYERS, 3), Some(3))] {
        p.place(&mut w, die_at.0, die_at.1);
        let i = p.i(&w);
        w.kill(i, 0);
        p.cmd.confirm += 1;
        p.cmd.spawn = choice;
        p.run(&mut w, 30 * 7);
        assert!(p.me(&w).alive);
        assert!(!w.level.overlaps_block(p.me(&w).pos.x, p.me(&w).pos.z, BODY_HALF));
        assert_eq!(near(&w, &p, 3), expect.is_some(), "{:?}", p.me(&w).pos);
    }
}

#[test]
fn bots_spread_over_the_running_section_and_only_the_defeated_garrison_moves() {
    let mut w = world(Config { players: 21, team_one: 0, bots: true, ..free("insel") });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    past_the_beach(&mut w);
    let count = |w: &World, k: usize| w.soldiers.iter().filter(|s| s.bot.as_ref().is_some_and(|b| b.stage == k)).count();
    // Drei Zehntel stehen schon im nächsten Abschnitt.
    assert_eq!((0..5).map(|k| count(&w, k)).collect::<Vec<_>>(), [5, 5, 3, 4, 3]);
    let before: Vec<(u8, usize)> = w.soldiers.iter().filter_map(|s| s.bot.as_ref().map(|b| (s.id, b.guard))).collect();
    for i in 0..w.soldiers.len() {
        if w.soldiers[i].bot.as_ref().is_some_and(|b| b.stage == 1) {
            w.kill(i, 0);
        }
    }
    stand_on_objective(&mut w, &mut p, 1);
    p.run(&mut w, 40);
    assert!(w.round.owns(TEAM_PLAYERS, 1));
    assert_eq!(count(&w, 1), 0);
    for (id, guard) in before {
        if w.level.guards[guard].stage != 1 {
            if let Some(i) = w.index_of(id) {
                assert_eq!(w.soldiers[i].bot.as_ref().unwrap().guard, guard, "Garde {id} bleibt");
            }
        }
    }
}

/// Volle Besetzung: niemand steht zu Beginn im anderen, auch nicht an der Basis der Bots.
#[test]
fn a_full_house_of_bots_starts_side_by_side() {
    for (map, back) in [("flusstal", false), ("flusstal", true), ("insel", false), ("insel", true), ("coast", true), ("silo", true), ("stadt", false), ("stadt", true)] {
        let w = world(Config { players: 49, team_one: 0, bots: true, rotation: on(map, back), ..base() });
        for (i, a) in w.soldiers.iter().enumerate() {
            for b in &w.soldiers[i + 1..] {
                assert!(a.pos.sub(b.pos).len_xz() > 0.5, "{map} {back}: {:?} {:?}", a.pos, b.pos);
            }
        }
    }
}

#[test]
fn jumping_on_flusstal_follows_slopes_and_ends_in_the_river() {
    let mut w = world(Config { rotation: on("flusstal", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let bridge = w.level.objectives[1].clone();
    let ruin = w.level.objectives[2].clone();
    // Springend den Burghügel hinauf und neben der Brücke auf den Fluss zu.
    for (x, z, yaw) in [(ruin.x - 60.0, ruin.z, -1.57), (bridge.x - 40.0, bridge.z + 25.0, -1.57)] {
        p.place(&mut w, x, z);
        p.cmd.yaw = yaw;
        p.cmd.buttons = BTN_FWD | BTN_SPRINT;
        p.cmd.stance = STANCE_JUMP;
        for _ in 0..240 {
            p.run(&mut w, 1);
            let pos = p.me(&w).pos;
            let over = pos.y - w.level.height(pos.x, pos.z);
            assert!((-0.001..4.5).contains(&over) && pos.y >= SWIM_FEET, "{pos:?} {over}");
        }
        p.cmd.stance = 0;
        p.cmd.buttons = 0;
        p.run(&mut w, 60);
        let pos = p.me(&w).pos;
        assert!((pos.y - w.level.footing(pos.x, pos.z, pos.y)).abs() < 0.001 && p.me(&w).vy == 0.0);
    }
}

/// Slot wählen, Waffe ziehen lassen und einmal auslösen.
fn trigger(p: &mut Pilot, w: &mut World, slot: u8) {
    p.cmd.slot = slot;
    p.run(w, 15);
    p.cmd.shot = p.cmd.shot.wrapping_add(1);
    p.run(w, 1);
}

fn tough_bot(w: &mut World, x: f32, z: f32) -> usize {
    w.cfg.difficulty = DUMMY;
    let b = add_bot_at(w, x, z);
    w.soldiers[b].hp = 1000.0;
    b
}

#[test]
fn every_class_has_a_pistol_with_its_own_magazine() {
    for c in 0..4 {
        let mut w = world(quiet());
        let mut p = Pilot::join(&mut w, "A", Class::from_u8(c));
        let full = p.me(&w).ammo;
        trigger(&mut p, &mut w, 1);
        assert_eq!(p.me(&w).ammo, [full[0], full[1] - 1]);
        p.cmd.reload += 1;
        p.run(&mut w, 60);
        assert_eq!(p.me(&w).ammo, full);
    }
}

#[test]
fn switching_weapons_neither_skips_the_bolt_nor_finishes_a_reload() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Sniper);
    trigger(&mut p, &mut w, 0);
    assert_eq!(p.me(&w).ammo[0], 4);
    p.cmd.slot = 1;
    p.run(&mut w, 2);
    p.cmd.slot = 0;
    p.cmd.shot += 1;
    p.run(&mut w, 25);
    assert_eq!(p.me(&w).ammo[0], 4, "Repetieren lässt sich nicht überspringen");
    p.cmd.reload += 1;
    p.run(&mut w, 5);
    p.cmd.slot = 1;
    p.run(&mut w, 120);
    assert_eq!(p.me(&w).ammo[0], 4, "Wechsel bricht das Nachladen ab");
}

#[test]
fn grenades_fly_explode_and_refill_slowly() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    p.place(&mut w, 0.0, 52.0);
    trigger(&mut p, &mut w, 2);
    assert_eq!(p.me(&w).charges[0], 1);
    p.run(&mut w, 60);
    let at = w.devices[0].pos;
    assert!(at.sub(p.me(&w).pos).len_xz() > 4.0, "{at:?}"); // nur angetippt
    assert!((at.y - w.level.height(at.x, at.z)) < 1.0);
    let b = tough_bot(&mut w, at.x + 1.5, at.z);
    p.run(&mut w, 20);
    assert!(w.devices.is_empty());
    assert!(w.soldiers[b].hp < 950.0);
    p.run(&mut w, 30 * 26);
    assert_eq!(p.me(&w).charges[0], 2);
}

#[test]
fn an_ammo_box_restocks_teammates_but_not_ammo_boxes() {
    let mut w = world(quiet());
    let mut a = Pilot::join(&mut w, "A", Class::Rifle);
    let b = Pilot::join(&mut w, "B", Class::Engineer);
    let bi = b.i(&w);
    let pos = a.me(&w).pos;
    w.soldiers[bi].pos = pos;
    w.soldiers[bi].charges[1] = 0;
    (w.soldiers[bi].ammo, w.soldiers[bi].reserve) = ([1, 1], [0, 0]);
    trigger(&mut a, &mut w, 3);
    a.run(&mut w, WORK + 3);
    let s = &w.soldiers[bi];
    assert_eq!((s.charges[1], s.reserve), (1, [spare(s.primary, 0), spare(s.primary, 1)]));
    assert_eq!(s.ammo, [1, 1], "nachladen muss jeder selbst");
    assert_eq!(a.me(&w).charges[1], 0);
}

#[test]
fn claymore_arms_and_sensor_reveals() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Sniper);
    p.place(&mut w, 0.0, 52.0);
    trigger(&mut p, &mut w, 3);
    trigger(&mut p, &mut w, 2);
    p.run(&mut w, 60);
    let mine = w.devices.iter().find(|d| d.kind == gear::DEV_CLAYMORE).unwrap().pos;
    let b = tough_bot(&mut w, mine.x + 12.0, mine.z);
    p.run(&mut w, 1);
    assert!(w.soldiers[b].spotted);
    assert_eq!(w.devices.len(), 2);
    w.soldiers[b].pos = v3(mine.x + 1.0, w.level.height(mine.x + 1.0, mine.z), mine.z);
    p.run(&mut w, 2);
    assert!(w.soldiers[b].hp < 950.0);
    assert_eq!(w.devices.len(), 1);
}

/// Die Panzermine gibt es nur beim Mechaniker; Fußsoldaten und eigene Fahrzeuge lösen sie nicht aus.
#[test]
fn only_the_engineer_lays_mines_and_they_spare_people_and_friends() {
    let mut w = world(quiet());
    let mut r = Pilot::join(&mut w, "R", Class::Rifle);
    trigger(&mut r, &mut w, 4);
    assert!(r.me(&w).slot == 0 && w.devices.is_empty());
    let mut p = Pilot::join(&mut w, "A", Class::Engineer);
    p.place(&mut w, 0.0, 52.0);
    for n in 0..gear::MAX_MINES + 1 {
        let i = p.i(&w);
        w.soldiers[i].charges[2] = 2;
        p.place(&mut w, n as f32 * 2.0, 52.0);
        trigger(&mut p, &mut w, 4);
        p.run(&mut w, 30);
        assert_eq!(p.me(&w).charges[2], 1);
    }
    assert_eq!(w.devices.iter().filter(|d| d.kind == gear::DEV_MINE).count(), gear::MAX_MINES);
    p.run(&mut w, 60);
    let at = w.devices[0].pos;
    let b = tough_bot(&mut w, at.x, at.z);
    p.run(&mut w, 2);
    assert_eq!((w.soldiers[b].hp, w.devices.len()), (1000.0, gear::MAX_MINES));
    let k = board(&mut w, &mut r, vehicles::KIND_TANK);
    w.vehicles[k].pos = at;
    r.run(&mut w, 2);
    assert_eq!((w.vehicles[k].hp, w.devices.len()), (600.0, gear::MAX_MINES));
}

#[test]
fn two_mines_destroy_an_enemy_tank_and_explosions_clear_them() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let foe = tough_bot(&mut w, 30.0, 40.0);
    let owner = w.soldiers[foe].id;
    let k = board(&mut w, &mut p, vehicles::KIND_TANK);
    let at = v3(0.0, w.level.height(0.0, 56.0), 56.0);
    let lay = |w: &mut World| {
        w.spawn_device(gear::DEV_MINE, owner, at, V3::default());
        w.devices.last_mut().unwrap().power = 1.0;
    };
    lay(&mut w);
    w.vehicles[k].pos = at;
    p.run(&mut w, 20);
    assert_eq!((w.vehicles[k].hp, w.devices.len()), (600.0, 1), "erst nach dem Scharfstellen");
    p.run(&mut w, 40);
    assert!((w.vehicles[k].hp - 600.0 * (1.0 - gear::MINE_SHARE)).abs() < 1.0 && w.devices.is_empty(), "{}", w.vehicles[k].hp);
    assert!(p.me(&w).alive);
    // Eine Granate der eigenen Seite lässt sie liegen, eine der Gegner räumt sie weg.
    lay(&mut w);
    w.vehicles[k].pos = at.add(v3(20.0, 0.0, 0.0));
    w.explode(at.add(v3(2.0, 0.2, 0.0)), 5.0, 10.0, TEAM_BOTS, owner, None);
    p.run(&mut w, 1);
    assert_eq!(w.devices.len(), 1);
    w.explode(at.add(v3(2.0, 0.2, 0.0)), 5.0, 10.0, TEAM_PLAYERS, p.id, None);
    p.run(&mut w, 1);
    assert!(w.devices.is_empty());
    lay(&mut w);
    w.vehicles[k].pos = at;
    p.run(&mut w, 60);
    assert!(!w.vehicles[k].alive);
}

/// Ein Treffer sprengt Mine und Claymore, auch bevor sie scharf sind; wer zu nah steht, bekommt es ab.
#[test]
fn shooting_a_mine_or_claymore_blows_it_up() {
    for kind in [gear::DEV_MINE, gear::DEV_CLAYMORE] {
        for (gap, aside, gone) in [(12.0, 0.0, true), (12.0, 0.6, false), (3.5, 0.0, true)] {
            let mut w = world(quiet());
            let mut p = Pilot::join(&mut w, "A", Class::Rifle);
            let foe = tough_bot(&mut w, 30.0, 40.0);
            w.cfg.difficulty = NORMAL;
            let owner = w.soldiers[foe].id;
            p.place(&mut w, 0.0, 60.0);
            let me = p.me(&w).pos;
            let (x, z) = (me.x, me.z - gap);
            w.spawn_device(kind, owner, v3(x, w.level.height(x, z), z), V3::default());
            let d = w.devices.last_mut().unwrap();
            d.power = 1.0;
            let target = d.pos.add(v3(aside, 0.08, 0.0));
            p.aim(&w, target);
            p.cmd.buttons = BTN_UP;
            p.cmd.shot += 1;
            p.run(&mut w, 2);
            assert_eq!(w.devices.is_empty(), gone, "Art {kind}, {gap} m, {aside} m daneben");
            assert_eq!(p.me(&w).hp < 100.0, gone && gap < 5.0, "Art {kind}, {gap} m: {}", p.me(&w).hp);
        }
    }
}

#[test]
fn a_medic_revives_the_fallen_without_a_ticket() {
    let mut w = world(quiet());
    let mut m = Pilot::join(&mut w, "M", Class::Medic);
    let mut f = Pilot::join(&mut w, "F", Class::Rifle);
    let at = m.me(&w).pos;
    let fi = f.i(&w);
    w.soldiers[fi].pos = at;
    w.damage_soldier(fi, 500.0, 0, at, at);
    assert!(!f.me(&w).alive);
    trigger(&mut m, &mut w, 2);
    m.run(&mut w, WORK - 5);
    assert!(!f.me(&w).alive, "Wiederbeleben braucht Zeit");
    m.run(&mut w, 7);
    f.run(&mut w, 1);
    assert!(f.me(&w).alive && f.me(&w).hp == 60.0);
    assert_eq!(w.round.used[0], 0);
}

#[test]
fn smoke_blocks_bot_sight() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Medic);
    p.place(&mut w, 0.0, 52.0);
    trigger(&mut p, &mut w, 3);
    p.run(&mut w, 60);
    let c = w.devices[0].pos;
    assert_eq!(w.devices[0].kind, gear::DEV_CLOUD);
    let up = v3(0.0, 1.5, 0.0);
    assert!(w.smoke_between(c.add(v3(10.0, 1.5, 0.0)), c.add(v3(-10.0, 1.5, 0.0))));
    assert!(!w.smoke_between(c.add(v3(10.0, 1.5, 8.0)), c.add(v3(-10.0, 1.5, 8.0))));
    p.run(&mut w, 30 * 15);
    assert!(w.devices.is_empty() && !w.smoke_between(c.add(up), c));
}

#[test]
fn smoke_starts_on_the_ground_not_in_the_air() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Medic);
    p.place(&mut w, 0.0, 52.0);
    trigger(&mut p, &mut w, 3);
    w.devices[0].pos.y += 60.0;
    p.run(&mut w, 60);
    assert_eq!(w.devices[0].kind, gear::DEV_SMOKE, "zündet nicht in der Luft");
    p.run(&mut w, 60);
    let d = &w.devices[0];
    assert_eq!(d.kind, gear::DEV_CLOUD);
    assert!((d.pos.y - w.level.height(d.pos.x, d.pos.z)).abs() < 0.3, "Wolke liegt am Boden");
}

#[test]
fn only_the_engineer_repairs_and_only_up_to_full() {
    for class in [Class::Engineer, Class::Rifle] {
        let mut w = world(quiet());
        let mut p = Pilot::join(&mut w, "A", class);
        let k = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_TANK).unwrap();
        let v = w.vehicles[k].pos;
        p.place(&mut w, v.x, v.z + 3.5);
        w.damage_vehicle(k, 300.0);
        p.cmd.slot = 2;
        p.cmd.buttons = BTN_FIRE;
        p.run(&mut w, 100);
        let gained = w.vehicles[k].hp - 300.0;
        if class == Class::Rifle {
            assert_eq!(gained, 0.0);
            continue;
        }
        assert!((100.0..170.0).contains(&gained), "{gained}");
        p.run(&mut w, 300);
        assert_eq!(w.vehicles[k].hp, 600.0);
        // Mit dem Rücken zum Panzer passiert nichts.
        w.damage_vehicle(k, 300.0);
        p.cmd.yaw = std::f32::consts::PI;
        p.run(&mut w, 60);
        assert_eq!(w.vehicles[k].hp, 300.0);
    }
}

#[test]
fn rockets_explode_on_impact_and_are_not_usable_from_a_seat() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Engineer);
    p.place(&mut w, 0.0, 52.0);
    let b = tough_bot(&mut w, 0.0, 40.0);
    p.aim(&w, w.soldiers[b].chest());
    trigger(&mut p, &mut w, 3);
    p.run(&mut w, 15);
    assert!(w.soldiers[b].hp < 900.0);
    assert!(w.devices.is_empty());
    board(&mut w, &mut p, vehicles::KIND_BOAT);
    let left = p.me(&w).charges[1];
    p.cmd.shot += 1;
    p.run(&mut w, 5);
    assert_eq!(p.me(&w).charges[1], left);
}

/// Beendet die Runde und wartet den automatischen Neustart ab.
fn finish_round(w: &mut World, p: &mut Pilot) {
    let id = w.round.id;
    w.round.time_left = 0.0;
    p.run(w, 30 * 32);
    assert_eq!(w.round.id, id + 1);
}

#[test]
fn the_rotation_changes_side_and_map_and_starts_over() {
    let rotation = rotation::parse("coast:back,flusstal:once").unwrap();
    let mut w = world(Config { players: 7, team_one: 0, bots: true, difficulty: DUMMY, rotation, ..base() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let mut starts = vec![];
    for (map, reversed, first_goal) in [("coast", true, "Strandkopf"), ("coast", false, "Strandkopf"), ("flusstal", false, "Dorf"), ("coast", true, "Strandkopf")] {
        assert_eq!((w.leg().id(), w.leg().reversed), (map, reversed));
        assert_eq!(w.level.objectives[0].name, first_goal);
        assert_eq!((w.round.phase, w.round.section, w.round.stages), (round::Phase::Play, 0, w.level.objectives.len()));
        let at = p.me(&w).pos;
        let front = w.round.mode == Mode::Defend;
        let base = if front { &w.level.guards } else { &w.level.spawns };
        assert!(p.me(&w).alive && base.iter().any(|s| (s.x - at.x).hypot(s.z - at.z) < 1.0), "{map}: falscher Start");
        assert_eq!(w.soldiers.iter().filter(|s| s.bot.is_some()).count(), 6);
        assert!(w.snapshot_for(p.id).unwrap().len() <= MAX_PACKET);
        starts.push((at.x, at.z));
        // Wer beim Wechsel im Fahrzeug sitzt, steht danach draußen.
        let k = w.vehicles.iter().position(|v| v.alive && !v.home.defender && v.kind != vehicles::KIND_CRUISER).unwrap();
        let at = w.vehicles[k].pos;
        p.place(&mut w, at.x, at.z);
        let i = p.i(&w);
        w.soldiers[i].pos.y = at.y;
        assert!(w.board_vehicle(i, k));
        finish_round(&mut w, &mut p);
        assert!(p.me(&w).vehicle.is_none() && w.vehicles.iter().all(|v| !v.occupied()));
    }
    assert!((starts[0].0 - starts[1].0).hypot(starts[0].1 - starts[1].1) > 100.0, "die Seiten liegen auseinander");
}

#[test]
fn joining_an_empty_server_keeps_the_current_round_of_the_rotation() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    finish_round(&mut w, &mut p);
    assert!(w.leg().reversed, "ohne Angabe folgt die Gegenrichtung");
    w.remove_human(p.id);
    Pilot::join(&mut w, "B", Class::Rifle);
    assert!(w.leg().reversed && w.round.playing());
}

#[test]
fn the_inland_plane_takes_off_towards_the_sea() {
    let mut w = world(Config { rotation: on("coast", true), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_PLANE);
    p.cmd.yaw = w.vehicles[k].yaw;
    p.cmd.pitch = 0.2;
    p.cmd.buttons = BTN_FWD;
    p.run(&mut w, 30 * 6);
    let v = &w.vehicles[k];
    assert!(v.alive && v.pos.y - w.level.height(v.pos.x, v.pos.z) > 8.0, "{:?}", v.pos);
}

fn stadt() -> Config {
    Config { rotation: on("stadt", false), ..quiet() }
}

/// Stellt den Spieler auf eine Etage und liefert deren Höhe.
fn place_on(w: &mut World, p: &Pilot, x: f32, z: f32, floor: f32) -> f32 {
    let y = w.level.floor_at(x, z, 2.0 + floor * 3.25);
    let i = p.i(w);
    w.soldiers[i].pos = v3(x, y, z);
    w.soldiers[i].vy = 0.0;
    y
}

#[test]
fn stadt_stairs_lead_to_the_top_floor() {
    let mut w = world(stadt());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    place_on(&mut w, &p, -20.5, 30.0, 0.0);
    // Je Etage: im linken Flügel die Treppe nach Norden hinauf, außen herum zurück, nächste Bahn.
    for (floor, lane) in [(1.0, -14.0), (2.0, -16.0), (3.0, -14.0)] {
        for (x, z) in [(-20.5, 37.5), (lane, 37.5), (lane, 28.4), (-20.5, 28.4)] {
            for _ in 0..240 {
                let at = p.me(&w).pos;
                if (at.x - x).hypot(at.z - z) < 0.3 {
                    break;
                }
                p.aim(&w, v3(x, at.y + EYE, z));
                p.cmd.buttons = BTN_FWD;
                p.run(&mut w, 1);
            }
            let at = p.me(&w).pos;
            assert!((at.x - x).hypot(at.z - z) < 0.3, "Etage {floor}: hängt bei {at:?} vor {x}/{z}");
        }
        assert!((p.me(&w).pos.y - (2.0 + floor * 3.25)).abs() < 0.01, "Etage {floor}: {:?}", p.me(&w).pos);
    }
}

#[test]
fn stadt_players_fall_off_ledges_and_bump_into_ceilings() {
    let mut w = world(stadt());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    // Durch die aufgerissene Wand der zweiten Etage in den Hof laufen.
    let top = place_on(&mut w, &p, -13.4, 28.4, 2.0);
    assert!((top - 8.5).abs() < 0.01, "Etage: {top}");
    p.cmd.yaw = -std::f32::consts::FRAC_PI_2;
    p.cmd.buttons = BTN_FWD;
    let mut last = top;
    for _ in 0..60 {
        p.run(&mut w, 1);
        let y = p.me(&w).pos.y;
        assert!(last - y < 0.8, "Fall in Stufen: {last} -> {y}");
        last = y;
    }
    assert!(p.me(&w).pos.x > -11.0 && last < 4.0, "unten: {:?}", p.me(&w).pos);
    // Unter der Decke springen: Der Kopf bleibt darunter, die Etage bleibt dieselbe.
    let floor = place_on(&mut w, &p, -21.0, 30.0, 1.0);
    p.cmd.buttons = 0;
    for k in 0..90 {
        p.cmd.stance = if k % 30 == 0 { STANCE_JUMP } else { 0 };
        p.run(&mut w, 1);
        let y = p.me(&w).pos.y;
        assert!(y >= floor && y + BODY_HEIGHT <= floor + 3.0 + 0.01, "Kopf in der Decke: {y}");
    }
    assert_eq!(p.me(&w).pos.y, floor);
}

#[test]
fn stadt_floors_stop_bullets_and_windows_do_not() {
    let l = Level::named("stadt").unwrap();
    let up = |x: f32, z: f32, y: f32| l.raycast(v3(x, y, z), v3(0.0, 1.0, 0.0), 30.0);
    assert!((up(-21.0, 30.0, 3.0) - 2.0).abs() < 0.01, "Decke über dem Erdgeschoss");
    assert!(up(0.0, 30.0, 3.0) > 29.0, "freier Himmel über dem Platz");
    // Durchgang im Hinterhaus: freie Sicht vom Platz zur Mittelstraße, daneben Wand.
    assert!(l.line_of_sight(v3(0.0, 3.6, 30.0), v3(0.0, 3.6, 7.0)));
    assert!(!l.line_of_sight(v3(3.0, 3.6, 30.0), v3(3.0, 3.6, 7.0)));
}

/// X-Sperren halten Personen auf, Schüsse gehen zwischen den Balken hindurch.
#[test]
fn stadt_hedgehogs_stop_people_but_not_shots_between_the_beams() {
    let l = Level::named("stadt").unwrap();
    let (x, z) = (11.0, 43.5);
    // Schussfeld über die ganze Silhouette: Balken halten auf, dazwischen ist Luft.
    let (mut hit, mut free) = (0, 0);
    for i in -10..=10 {
        for j in 2..=17 {
            let from = v3(x + i as f32 * 0.1, 2.0 + j as f32 * 0.1, z + 1.5);
            if l.raycast(from, v3(0.0, 0.0, -1.0), 3.0) < 2.9 { hit += 1 } else { free += 1 }
        }
    }
    assert!(hit > 60 && free > 60, "getroffen {hit}, frei {free}");
    // Aus acht Richtungen läuft niemand hindurch oder hinauf.
    for k in 0..8 {
        let yaw = k as f32 * std::f32::consts::FRAC_PI_4;
        let (sx, sz) = (x + yaw.sin() * 1.9, z + yaw.cos() * 1.9);
        if l.blocked(sx, sz, 2.0, BODY_HALF) {
            continue; // dort steht der zweite Igel des Paars
        }
        let (mut pos, mut vy) = (v3(sx, 2.0, sz), 0.0);
        for _ in 0..25 {
            (pos, vy) = l.step_foot(pos, vy, yaw, BTN_FWD, 1.0 / 30.0, 1.0, false);
        }
        let along = (pos.x - x) * yaw.sin() + (pos.z - z) * yaw.cos();
        assert!(along > 0.0 && pos.y < 2.1, "Richtung {k}: {pos:?}");
    }
}

/// Jedes Fenster lässt sich mit einem Sprung durchqueren, und danach kommt man wieder zu den Zielen.
#[test]
fn stadt_windows_can_be_jumped_through_both_ways() {
    let w = world(stadt());
    let l = &w.level;
    let windows = l.windows();
    assert!(windows.len() > 60, "nur {} Fenster gefunden", windows.len());
    let (mut through, mut walked) = (0, 0);
    let mut stuck = vec![];
    for (at, yaw) in &windows {
        for turn in [0.0, std::f32::consts::PI] {
            let yaw = yaw + turn;
            let side = |p: V3| (p.x - at.x) * -yaw.sin() + (p.z - at.z) * -yaw.cos();
            let (x, z) = (at.x + yaw.sin() * 1.6, at.z + yaw.cos() * 1.6);
            let floor = l.floor_at(x, z, at.y - 1.0);
            if (floor - (at.y - 1.0)).abs() > 0.1 || l.blocked(x, z, floor, BODY_HALF) {
                continue; // außen vor einem oberen Stockwerk oder etwas im Weg
            }
            for jump in [false, true] {
                let (mut pos, mut vy) = (v3(x, floor, z), 0.0);
                for i in 0..60 {
                    // Kurz vor der Wand abspringen, drüben stehen bleiben.
                    let keys = if side(pos) < 1.0 { BTN_FWD } else { 0 };
                    (pos, vy) = l.step_foot(pos, vy, yaw, keys, DT, 1.0, jump && i == 2);
                }
                if !jump {
                    walked += (side(pos) > 0.0) as i32;
                } else if side(pos) > 0.7 {
                    through += 1;
                    // Von Sockeln und Trümmern unter dem Fenster muss man heruntertreten können.
                    let home = |p: V3| !l.cramped(p) && (0..3).any(|k| w.nav.reachable(k, p));
                    let free = vy == 0.0 && (home(pos) || (0..8).any(|k| {
                        let (mut p, mut vy) = (pos, 0.0);
                        for _ in 0..20 {
                            (p, vy) = l.step_foot(p, vy, k as f32 * std::f32::consts::FRAC_PI_4, BTN_FWD, DT, 1.0, false);
                        }
                        vy == 0.0 && home(p)
                    }));
                    if !free {
                        stuck.push((*at, pos));
                    }
                } else {
                    stuck.push((*at, pos));
                }
            }
        }
    }
    assert_eq!(walked, 0, "ohne Sprung hält die Brüstung auf");
    assert!(stuck.is_empty(), "{through} durch, hängen geblieben: {stuck:?}");
    assert!(through > 60, "nur {through} Sprünge");
}

#[test]
fn stadt_can_be_won() {
    let mut w = world(Config { capture_secs: 1.0, ..stadt() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    assert_eq!(w.level.objectives.len(), 3);
    for k in 0..3 {
        assert_eq!(w.round.count(TEAM_PLAYERS), k);
        stand_on_objective(&mut w, &mut p, k);
        p.run(&mut w, 40);
    }
    p.run(&mut w, 30 * 30);
    assert_eq!(w.round.phase, round::Phase::Won);
}

#[test]
fn stadt_guard_posts_are_on_the_floor_the_map_names() {
    let l = Level::named("stadt").unwrap();
    let upstairs = l.guards.iter().filter(|g| g.y > 5.0).count();
    assert!(upstairs >= 12, "nur {upstairs} Posten in Obergeschossen");
    for g in &l.guards {
        assert!(l.floors_at(g.x, g.z).contains(&g.y), "kein Stand bei {g:?}");
    }
}

#[test]
fn stadt_runs_west_to_east_between_two_bases() {
    let l = Level::named("stadt").unwrap();
    for w in l.objectives.windows(2) {
        assert!(w[1].x - w[0].x >= 70.0, "{} und {} liegen zu nah", w[0].name, w[1].name);
    }
    for o in &l.objectives {
        assert!(l.spawns.iter().filter(|s| s.stage == 0).all(|s| s.z > o.z + 50.0), "Stützpunkt Süd");
        assert!(l.bot_spawns.iter().all(|s| s.z < o.z - 50.0), "Stützpunkt Nord");
    }
}

/// Wer eine Straße zum Rand läuft, bleibt vor den Panzersperren stehen.
#[test]
fn stadt_streets_end_at_tank_barriers() {
    let l = Level::named("stadt").unwrap();
    let run = |mut x: f32, mut z: f32, yaw: f32| {
        for _ in 0..200 {
            (x, z) = l.move_infantry(x, z, 2.0, yaw, BTN_FWD, 1.0 / 30.0);
        }
        (x, z)
    };
    let pi = std::f32::consts::PI;
    for (a, b) in [(-127, -121), (-87, -81), (-61, -51), (-35, -25), (25, 35), (51, 61), (81, 87), (121, 127)] {
        for k in a * 4..=b * 4 {
            let x = k as f32 / 4.0;
            assert!(run(x, l.zmin + 5.0, 0.0).1 > l.zmin + 1.85, "Nordrand bei x={x}");
            assert!(run(x, l.zmax - 5.0, pi).1 < l.zmax - 1.85, "Südrand bei x={x}");
        }
    }
    for (a, b) in [(-60, -54), (-33, -24), (-3, 8), (44, 55), (76, 86), (106, 116)] {
        for k in a * 4..=b * 4 {
            let z = k as f32 / 4.0;
            assert!(run(l.xmin + 5.0, z, pi / 2.0).0 > l.xmin + 1.85, "Westrand bei z={z}");
            assert!(run(l.xmax - 5.0, z, -pi / 2.0).0 < l.xmax - 1.85, "Ostrand bei z={z}");
        }
    }
}

/// Nachschub läuft vom Bot-Spawn über Treppen auf seine Posten, ohne abzustürzen.
fn stadt_bots_reach_their_posts(stage: usize) {
    let mut w = world(Config { players: 13, team_one: 0, bots: true, difficulty: DUMMY, ..stadt() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    garrison(&mut w, stage);
    p.place(&mut w, 0.0, 100.0);
    let bots: Vec<usize> = (0..w.soldiers.len()).filter(|i| w.soldiers[*i].bot.is_some()).collect();
    for i in &bots {
        w.kill(*i, 0);
    }
    for _ in 0..30 * 110 {
        p.run(&mut w, 1);
        for s in w.soldiers.iter().filter(|s| s.bot.is_some() && s.alive) {
            assert!((s.pos.y - w.level.floor_at(s.pos.x, s.pos.z, s.pos.y)).abs() < 0.01, "Bot in der Luft: {:?}", s.pos);
        }
    }
    for i in bots {
        let s = &w.soldiers[i];
        let b = s.bot.as_ref().unwrap();
        let g = w.level.guards[b.guard];
        assert!(s.alive && b.mode == bots::Mode::Guard, "{}: {:?} bei {:?}, Posten {g:?}", s.name, b.mode, s.pos);
        assert!((s.pos.y - g.y).abs() < 0.5 && (s.pos.x - g.x).hypot(s.pos.z - g.z) < 2.5, "{}: {:?} statt {g:?}", s.name, s.pos);
    }
}

/// Ausweichschritte im Gefecht dürfen Bots nicht von ihrer Etage auf den Erdboden setzen.
#[test]
fn stadt_bots_stay_on_their_floor_while_fighting() {
    let mut upstairs = 0;
    // Mehrere Startwerte: Kanten ohne Rückweg erreichen Bots nur auf manchen Wegen.
    for (stage, seed) in (0..3).flat_map(|stage| [1944, 3, 5].map(|seed| (stage, seed))) {
        let mut w = world(Config { players: 16, team_one: 0, bots: true, difficulty: HARD, seed, ..stadt() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        garrison(&mut w, stage);
        let obj = (w.level.objectives[stage].x, w.level.objectives[stage].z);
        for (dx, dz) in [(0.0, 24.0), (0.0, -24.0), (20.0, 0.0), (-20.0, 0.0)] {
            p.place(&mut w, obj.0 + dx, obj.1 + dz);
            for _ in 0..30 * 12 {
                let before: Vec<V3> = w.soldiers.iter().map(|s| s.pos).collect();
                let alive: Vec<bool> = w.soldiers.iter().map(|s| s.alive).collect();
                p.run(&mut w, 1);
                let me = w.soldiers.iter().position(|s| s.human.is_some()).unwrap();
                w.soldiers[me].hp = 100.0;
                for (i, s) in w.soldiers.iter().enumerate().filter(|(i, s)| s.bot.is_some() && s.alive && alive[*i]) {
                    let fight = s.bot.as_ref().unwrap().mode == bots::Mode::Combat;
                    upstairs += (fight && s.pos.y > 4.5 && s.pos.sub(before[i]).len_xz() > 0.01) as u32;
                    assert!(before[i].y - s.pos.y < 1.0, "{} fällt von {:?} auf {:?}", s.name, before[i], s.pos);
                }
            }
        }
    }
    assert!(upstairs > 60, "kaum Gefechte in oberen Etagen: {upstairs}");
}

fn mg_nests(w: &World) -> Vec<usize> {
    (0..w.vehicles.len()).filter(|k| w.vehicles[*k].kind == vehicles::KIND_MG).collect()
}

/// Je Einnahmepunkt ein MG im Kreis: einsteigen, treffen, nach hinten wieder aussteigen.
#[test]
fn stadt_every_objective_has_a_working_mg_nest() {
    // Attrappen bleiben stehen; andere Bots ducken sich hinter die Säcke.
    let mut w = world(Config { difficulty: DUMMY, ..stadt() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let nests = mg_nests(&w);
    assert_eq!(nests.len(), w.level.objectives.len());
    for (stage, k) in nests.into_iter().enumerate() {
        let (at, o) = (w.vehicles[k].pos, w.level.objectives[stage].clone());
        assert!((at.x - o.x).hypot(at.z - o.z) < o.radius, "{} liegt außerhalb", o.name);
        // Aus der Etage darüber geht es nicht.
        let i = p.i(&w);
        w.soldiers[i].pos = at.add(v3(0.0, 3.25, 0.0));
        assert!(!w.board_vehicle(i, k));
        p.place(&mut w, at.x, at.z - 1.4);
        assert!(w.board_vehicle(i, k), "{}: kein Einstieg", o.name);
        let target = add_bot_at(&mut w, at.x, at.z + 4.8);
        let chest = w.soldiers[target].chest();
        let (yaw, pitch) = yaw_pitch_to(at.add(v3(0.0, vehicles::muzzle_height(vehicles::KIND_MG), 0.0)), chest);
        (p.cmd.yaw, p.cmd.pitch, p.cmd.buttons) = (yaw, pitch, BTN_FIRE);
        p.run(&mut w, 45);
        assert!(!w.soldiers[target].alive, "{}: über die Säcke hinweg nicht getroffen", o.name);
        p.cmd.buttons = 0;
        p.run(&mut w, 1);
        assert!(w.exit_vehicle(i));
        let out = p.me(&w).pos;
        assert!(out.z < at.z && !w.level.overlaps_at(out.x, out.z, out.y, BODY_HALF), "{}: Ausstieg {out:?}", o.name);
        // Der Weg hinaus ist frei, nach vorn halten die Säcke auf.
        assert!(w.level.walk_clear(out, out.x, out.z - 1.5).is_some());
        assert!(w.level.walk_clear(at, at.x, at.z + 2.5).is_none());
    }
}

/// Turm-MG und Stand-MG: Dauerfeuer überhitzt und kostet mehr Zeit, als rechtzeitig abzusetzen; wer Pausen macht, feuert immer weiter.
#[test]
fn machine_guns_overheat_without_breaks() {
    for (kind, button) in [(vehicles::KIND_TANK, BTN_UP), (vehicles::KIND_MG, BTN_FIRE)] {
        let mut w = world(quiet());
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let k = board(&mut w, &mut p, kind);
        // Zählt die Ticks, bis `done` gilt.
        let until = |w: &mut World, p: &mut Pilot, buttons: u8, done: &dyn Fn(&vehicles::Vehicle) -> bool| {
            p.cmd.buttons = buttons;
            (1..=30 * 20).find(|_| {
                p.run(w, 1);
                done(&w.vehicles[k])
            }).expect("dauert zu lange")
        };
        let hot = until(&mut w, &mut p, button, &|v| v.overheated);
        assert!((30 * 4..=30 * 5).contains(&hot), "{kind}: überhitzt nach {hot} Ticks");
        let snap = crate::client::parse_snapshot(&w.snapshot_for(p.id).unwrap());
        assert!(snap.is_some());
        // Gedrückt halten hilft nicht, es bleibt stumm, bis es kalt ist.
        w.events.clear();
        let locked = until(&mut w, &mut p, button, &|v| !v.overheated);
        assert!((30 * 5..=30 * 6).contains(&locked), "{kind}: gesperrt für {locked} Ticks");
        until(&mut w, &mut p, button, &|v| v.heat >= 0.9);
        let rest = until(&mut w, &mut p, 0, &|v| v.heat == 0.0);
        assert!(rest * 3 < locked * 2, "{kind}: rechtzeitig absetzen muss sich lohnen ({rest} gegen {locked})");
        for _ in 0..8 {
            p.cmd.buttons = button;
            p.run(&mut w, 60);
            assert!(!w.vehicles[k].overheated, "{kind}: überhitzt trotz Pausen");
            p.cmd.buttons = 0;
            p.run(&mut w, 45);
        }
    }
}

/// Mit ruhiger Hand trifft das Stand-MG auf mittlere Entfernung; ein Bot dahinter streut mehr.
#[test]
fn the_mg_nest_is_steadier_for_people_than_for_bots() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_MG);
    let i = p.i(&w);
    let mut brain = world(Config { players: 2, team_one: 0, bots: true, ..quiet() }).soldiers.into_iter().find_map(|s| s.bot);
    assert!(brain.is_some());
    // Menschen und Bots gibt es in beiden Teams, es zählt nur, wer schießt.
    let mut rate = |bot: bool, team: u8, dist: f32| {
        // Hoch über der Map ist die Bahn frei; der Kreis entspricht der Brust.
        let y = w.vehicles[k].pos.y;
        w.vehicles[k].pos.y = 150.0;
        w.soldiers[i].team = team;
        if bot {
            w.soldiers[i].bot = brain.take();
        }
        w.vehicles[k].buttons = BTN_FIRE;
        (w.vehicles[k].turret_yaw, w.vehicles[k].gun_pitch) = (0.0, 0.0);
        let mut hits = 0;
        for _ in 0..200 {
            (w.vehicles[k].cooldown, w.vehicles[k].heat, w.vehicles[k].overheated) = (0.0, 0.0, false);
            w.events.clear();
            w.vehicle_weapon(k);
            let shot = w.events.iter().find(|e| e.kind == EV_SHOT).unwrap();
            let (a, b) = (shot.from, shot.to);
            let t = dist / b.sub(a).len();
            hits += ((b.x - a.x).abs() * t < 0.35 && (b.y - a.y).abs() * t < 0.6) as i32;
        }
        w.vehicles[k].pos.y = y;
        w.soldiers[i].team = TEAM_PLAYERS;
        if bot {
            brain = w.soldiers[i].bot.take();
        }
        hits / 2
    };
    for dist in [50.0, 80.0, 100.0, 150.0] {
        println!("MG auf {dist} m: Mensch {} %, Bot {} %", rate(false, TEAM_PLAYERS, dist), rate(true, TEAM_BOTS, dist));
    }
    // Spürbar besser als ein Bot, aber keine Scharfschützenwaffe.
    for team in [TEAM_PLAYERS, TEAM_BOTS] {
        assert!((38..=65).contains(&rate(false, team, 80.0)) && rate(false, team, 50.0) >= 75);
        assert!(rate(true, team, 80.0) <= 38);
    }
}

/// Das MG ist schmal: Kugeln treffen den Schützen dahinter, nur in der Mitte das Gerät.
#[test]
fn the_mg_nest_only_shields_its_gunner_behind_the_gun_itself() {
    let mut w = world(stadt());
    let k = mg_nests(&w)[0];
    let at = w.vehicles[k].pos;
    let gunner = add_bot_at(&mut w, at.x, at.z);
    w.soldiers[gunner].pos = w.vehicles[k].pos;
    assert!(w.board_vehicle(gunner, k));
    // Hoch über der Stadt, damit weder Säcke noch Häuser im Weg sind.
    w.vehicles[k].pos.y = 60.0;
    for yaw in [0.0f32, 0.8] {
        w.vehicles[k].turret_yaw = yaw;
        w.carry_crew(k);
        let hit = |side: f32, height: f32| {
            let origin = w.vehicles[k].pos.add(v3(yaw.cos() * side - yaw.sin() * 10.0, height, -yaw.sin() * side - yaw.cos() * 10.0));
            let dir = v3(yaw.sin(), 0.0, yaw.cos());
            w.trace(&combat::Shot { shooter: 200, team: TEAM_PLAYERS, origin, dir, range: 30.0, damage: 10.0, rewind: 0.0, vehicle_damage: 4.0, kind: combat::Damage::Bullet }).0
        };
        for (side, height) in [(0.25, 1.2), (-0.25, 1.2), (0.0, 1.6), (0.25, 0.3)] {
            assert!(matches!(hit(side, height), combat::Target::Soldier(i) if i == gunner), "Schütze bei {side}/{height}");
        }
        for height in [0.8, 1.25] {
            assert!(matches!(hit(0.0, height), combat::Target::Vehicle(n) if n == k), "MG bei {height}");
        }
        assert!(matches!(hit(0.9, 1.0), combat::Target::None), "daneben");
    }
}

/// Verteidiger bemannen das MG selbst und schießen damit auf Angreifer.
#[test]
fn stadt_bots_man_the_mg_nest_of_their_objective() {
    for stage in 0..3 {
        let mut w = world(Config { players: 16, team_one: 0, bots: true, difficulty: NORMAL, ..stadt() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        garrison(&mut w, stage);
        p.place(&mut w, 0.0, 100.0);
        let k = mg_nests(&w)[stage];
        let gunner = (0..30 * 60).find_map(|_| {
            p.run(&mut w, 1);
            w.vehicles[k].seats[0]
        });
        let gunner = gunner.unwrap_or_else(|| panic!("Ziel {stage}: MG bleibt leer"));
        let at = w.vehicles[k].pos;
        p.place(&mut w, at.x, at.z + 4.8);
        let mut shots = 0;
        for _ in 0..30 * 12 {
            // Granaten und Scharfschützen dürfen das Ziel nicht vorzeitig ausschalten.
            let me = p.i(&w);
            w.soldiers[me].hp = 1000.0;
            p.run(&mut w, 1);
            shots += (w.vehicles[k].seats[0] == Some(gunner) && w.vehicles[k].cooldown > 0.05) as u32;
        }
        assert!(shots > 20, "Ziel {stage}: nur {shots} Schüsse");
    }
}

#[test]
fn stadt_bots_reach_the_market_hall() {
    stadt_bots_reach_their_posts(0);
}

#[test]
fn stadt_bots_reach_the_square() {
    stadt_bots_reach_their_posts(1);
}

#[test]
fn stadt_bots_reach_the_church() {
    stadt_bots_reach_their_posts(2);
}

/// Setzt einen harmlosen Bot ans Steuer, damit das Fahrzeug dem Gegner gehört.
fn enemy_vehicle(w: &mut World, kind: u8) -> usize {
    let k = w.vehicles.iter().position(|v| v.kind == kind && v.alive && !v.occupied()).unwrap();
    let at = w.vehicles[k].pos;
    let bot = add_bot_at(w, at.x, at.z);
    w.soldiers[bot].pos = at;
    w.vehicles[k].seats[0] = Some(w.soldiers[bot].id);
    w.soldiers[bot].vehicle = Some((k, 0));
    k
}

#[test]
fn damage_types_favour_the_right_weapon_against_each_vehicle() {
    use combat::Damage::*;
    use vehicles::*;
    let mut w = world(Config { rotation: on("flugplatz", false), ..quiet() });
    let p = Pilot::join(&mut w, "A", Class::Rifle);
    let mut loss = |kind: u8, base: f32, damage| {
        let k = w.vehicles.iter().position(|v| v.kind == kind).unwrap();
        w.vehicles[k].hp = spec(kind).hp;
        w.vehicles[k].home.defender = true; // ein Fahrzeug der Gegner: Eigene nehmen keinen Schaden
        let at = w.vehicles[k].aim_point();
        w.hit_vehicle(k, base, damage, p.id, at);
        let e = w.events.back().unwrap();
        assert!(e.kind == EV_VEHICLE_HIT && e.a == k as u8 && e.b == p.id);
        let lost = spec(kind).hp - w.vehicles[k].hp;
        assert_eq!(e.value, lost.ceil() as u8);
        lost
    };
    assert_eq!(loss(KIND_TANK, 100.0, Bullet), 0.0);
    assert!(loss(KIND_PLANE, 100.0, Bullet) < loss(KIND_HELI, 100.0, Bullet));
    assert!(loss(KIND_TANK, 100.0, Shell) > loss(KIND_TANK, 100.0, Blast));
    assert!(loss(KIND_TANK, 100.0, Blast) > loss(KIND_TANK, 100.0, Flak));
    for air in [KIND_PLANE, KIND_HELI] {
        assert!(loss(air, 100.0, Flak) > 5.0 * loss(KIND_TANK, 100.0, Flak));
    }
}

#[test]
fn blasts_hurt_enemy_vehicles_once_and_spare_friendly_ones() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Engineer);
    let own = board(&mut w, &mut p, vehicles::KIND_TANK);
    let full = vehicles::spec(vehicles::KIND_TANK).hp;
    let near = w.vehicles[own].pos.add(v3(3.0, 0.5, 0.0));
    w.explode(near, 6.5, 130.0, TEAM_PLAYERS, p.id, None);
    assert_eq!(w.vehicles[own].hp, full);
    w.explode(near, 6.5, 130.0, TEAM_BOTS, FIRST_BOT_ID, None);
    let after = w.vehicles[own].hp;
    assert!(after < full - 30.0 && after > full - 66.0, "{after}");
    w.explode(near, 6.5, 130.0, TEAM_BOTS, FIRST_BOT_ID, Some(own));
    assert_eq!(w.vehicles[own].hp, after);
}

#[test]
fn a_rocket_cripples_an_enemy_tank_while_rifle_fire_bounces_off() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Engineer);
    let k = enemy_vehicle(&mut w, vehicles::KIND_TANK);
    let full = w.vehicles[k].hp;
    let at = w.vehicles[k].pos;
    p.place(&mut w, at.x, at.z + 14.0);
    let target = w.vehicles[k].aim_point();
    p.aim(&w, target);
    p.run(&mut w, 1);
    p.cmd.shot += 1;
    p.run(&mut w, 1);
    assert!(w.events.iter().any(|e| e.kind == EV_VEHICLE_HIT && e.b == p.id && e.value == 0), "Abpraller wird gemeldet");
    assert_eq!(w.vehicles[k].hp, full);
    p.cmd.slot = 3;
    p.run(&mut w, 20);
    p.cmd.shot += 1;
    p.run(&mut w, 40);
    assert_eq!(w.vehicles[k].hp, full - 240.0);
}

/// Bot der gewünschten Klasse mit voller Ausrüstung, sofort einsatzbereit.
fn bot_of(w: &mut World, class: Class, x: f32, z: f32) -> usize {
    let i = add_bot_at(w, x, z);
    let s = &mut w.soldiers[i];
    s.class = class;
    s.equip();
    s.yaw = std::f32::consts::PI;
    let b = s.bot.as_mut().unwrap();
    b.gadget_cd = 0.0;
    b.rocket_cd = 0.0;
    i
}

/// Zweiter Bot dicht neben dem ersten.
fn mate_of(w: &mut World, i: usize, dx: f32) -> usize {
    set_bots(w, 2);
    w.sync_bots();
    let mate = w.soldiers.iter().position(|s| s.id == FIRST_BOT_ID + 1).unwrap();
    let at = w.soldiers[i].pos;
    let y = w.level.height(at.x + dx, at.z);
    let s = &mut w.soldiers[mate];
    s.pos = v3(at.x + dx, y, at.z);
    s.alive = true;
    s.hp = 100.0;
    s.class = Class::Rifle;
    s.equip();
    mate
}

#[test]
fn bots_use_every_class_from_the_first_three_on() {
    let w = world(Config { players: 9, team_one: 0, bots: true, ..base() });
    let classes: Vec<Class> = w.soldiers.iter().map(|s| s.class).collect();
    for class in [Class::Rifle, Class::Medic, Class::Engineer] {
        assert!(classes[..3].contains(&class), "{class:?} fehlt bei einem einzelnen Menschen");
    }
    assert!(classes.contains(&Class::Sniper));
}

#[test]
fn a_bot_medic_heals_and_revives_its_comrades() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    past_the_beach(&mut w);
    let medic = bot_of(&mut w, Class::Medic, 20.0, 50.0);
    let mate = mate_of(&mut w, medic, 5.0);
    w.soldiers[mate].hp = 30.0;
    p.run(&mut w, 12);
    assert_eq!(w.soldiers[mate].hp, 30.0, "auch Bots brauchen Zeit");
    p.run(&mut w, WORK);
    assert_eq!(w.soldiers[mate].hp, 85.0);
    w.kill(mate, p.id);
    p.run(&mut w, 30 * 6 + WORK);
    assert!(w.soldiers[mate].alive, "liegt noch: {:?}", w.soldiers[medic].bot.as_ref().unwrap().job);
    assert_eq!(w.soldiers[mate].hp, 60.0);
}

#[test]
fn a_bot_engineer_repairs_its_tank() {
    let mut w = world(Config { rotation: on("flusstal", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = w.vehicles.iter().position(|v| v.home.defender && v.kind == vehicles::KIND_TANK).unwrap();
    let at = w.vehicles[k].pos;
    let bot = bot_of(&mut w, Class::Engineer, at.x + 7.0, at.z);
    w.damage_vehicle(k, 300.0);
    p.run(&mut w, 30 * 5);
    assert!(w.vehicles[k].hp > 330.0, "{}", w.vehicles[k].hp);
    p.run(&mut w, 30 * 10);
    assert_eq!(w.vehicles[k].hp, 600.0);
    assert_ne!(w.soldiers[bot].slot, 2, "Schweißgerät ist wieder weggesteckt");
}

#[test]
fn bots_man_the_machine_guns_on_every_map() {
    let new = ["hafen", "oelfeld", "polar", "staudamm", "dschungel"];
    let old = ["coast", "flusstal", "flugplatz", "silo", "stadt", "insel"];
    for (map, back) in old.into_iter().chain(new).map(|m| (m, false)).chain(new.map(|m| (m, true))) {
        let mut w = world(Config { rotation: on(map, back), players: 31, team_one: 0, bots: true, difficulty: NORMAL, ..base() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let guns: Vec<usize> = (0..w.vehicles.len()).filter(|k| w.vehicles[*k].kind == vehicles::KIND_MG).collect();
        assert!(guns.len() >= 3, "{map}: nur {} MG", guns.len());
        if new.contains(&map) {
            for o in &w.level.objectives {
                assert!(guns.iter().any(|g| (w.vehicles[*g].pos.x - o.x).hypot(w.vehicles[*g].pos.z - o.z) < 20.0), "{map}: kein MG bei {}", o.name);
            }
        }
        for g in &guns {
            let at = w.vehicles[*g].pos;
            let near = |o: &&crate::level::Spot| (o.x - at.x).hypot(o.z - at.z) < 24.0;
            assert!(w.level.guards.iter().filter(near).any(|o| w.nav.to_berth(*g, v3(o.x, o.y, o.z)).is_some()), "{map}: MG bei {at:?} ist für keinen Posten erreichbar");
        }
        if new.contains(&map) {
            // Der Weg führt wirklich ins Nest: mehrere Posten finden hin, nicht nur einer, der schon darin steht.
            for g in &guns {
                let ways = w.level.guards.iter().filter(|o| w.nav.to_berth(*g, v3(o.x, o.y, o.z)).is_some()).count();
                assert!(ways * 2 > w.level.guards.len(), "{map}: MG bei {:?} nur von {ways} Posten aus erreichbar", w.vehicles[*g].pos);
            }
        }
        let mut manned = std::collections::HashSet::new();
        // Im Gefecht gehören den Bots nur die Geschütze eingenommener Ziele.
        if w.round.mode == Mode::Battle {
            garrison(&mut w, 0);
        }
        for _ in 0..30 * 40 {
            p.run(&mut w, 1);
            manned.extend(guns.iter().copied().filter(|k| w.vehicles[*k].occupied()));
        }
        // Angreifer ziehen nach einem gefallenen Abschnitt weiter, statt sich dort ans MG zu setzen.
        assert!(!manned.is_empty() || w.round.mode == Mode::Defend, "{map} {back}: kein MG besetzt");
    }
}

#[test]
fn a_bot_engineer_stops_repairing_a_destroyed_tank() {
    let mut w = world(Config { rotation: on("flusstal", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = w.vehicles.iter().position(|v| v.home.defender && v.kind == vehicles::KIND_TANK).unwrap();
    let at = w.vehicles[k].pos;
    let bot = bot_of(&mut w, Class::Engineer, at.x + 7.0, at.z);
    w.damage_vehicle(k, 300.0);
    p.run(&mut w, 30 * 3);
    assert_eq!(w.soldiers[bot].slot, 2, "schweißt nicht");
    w.destroy_vehicle(k);
    w.soldiers[bot].hp = 100.0;
    w.soldiers[bot].alive = true;
    p.run(&mut w, 30 * 2);
    assert_ne!(w.soldiers[bot].slot, 2, "schweißt am Wrack weiter");
    assert!(w.soldiers[bot].bot.as_ref().unwrap().job.is_none());
}

#[test]
fn bots_leave_a_destroyed_vehicle_alone_but_search_for_a_hidden_one() {
    for wrecked in [true, false] {
        let mut w = world(quiet());
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        past_the_beach(&mut w);
        let k = board(&mut w, &mut p, vehicles::KIND_TANK);
        let at = w.vehicles[k].pos;
        let bot = bot_of(&mut w, Class::Rifle, at.x, at.z - 24.0);
        // Sein Posten liegt hier; vom weit entfernten Strandkopf aus ließe ihn LEASH nicht so weit suchen.
        let guard = w.soldiers[bot].bot.as_ref().unwrap().spot.0;
        (w.level.guards[guard].x, w.level.guards[guard].z) = (at.x, at.z - 24.0);
        p.run(&mut w, 30);
        assert!(w.soldiers[bot].bot.as_ref().unwrap().mode == super::bots::Mode::Combat, "sieht den Panzer nicht");
        if wrecked {
            w.destroy_vehicle(k);
        }
        // Der Fahrer ist weg, so oder so; nur der Panzer unterscheidet sich.
        let i = p.i(&w);
        w.soldiers[i].vehicle = None;
        w.vehicles[k].seats.fill(None);
        w.kill(i, 0);
        let mut nearest = f32::MAX;
        for _ in 0..30 * 6 {
            p.run(&mut w, 1);
            nearest = nearest.min(w.soldiers[bot].pos.sub(at).len_xz());
        }
        assert_eq!(nearest > 22.0, wrecked, "zerstört: {wrecked}, bis auf {nearest} m heran");
    }
}

#[test]
fn a_bot_engineer_fires_its_rocket_at_a_tank() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_TANK);
    let at = w.vehicles[k].pos;
    let bot = bot_of(&mut w, Class::Engineer, at.x, at.z - 20.0);
    p.run(&mut w, 30 * 8);
    assert!(w.soldiers[bot].charges[1] < 2, "keine Panzerfaust abgefeuert");
    assert!(w.vehicles[k].hp < 520.0, "{}", w.vehicles[k].hp);
}

#[test]
fn bot_grenades_hurt_people_but_not_in_practice_mode() {
    for (difficulty, hurt) in [(NORMAL, true), (PRACTICE, false), (DUMMY, false)] {
        let mut w = world(Config { difficulty, ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        p.place(&mut w, 20.0, 66.0);
        let bot = bot_of(&mut w, Class::Rifle, 20.0, 50.0);
        let mut blast = 0.0;
        for _ in 0..30 * 40 {
            let before = p.me(&w).hp;
            p.run(&mut w, 1);
            if w.events.iter().any(|e| e.tick == w.tick && e.kind == EV_EXPLOSION) {
                blast += before - p.me(&w).hp;
            }
            let i = p.i(&w);
            w.soldiers[i].hp = 100.0;
            w.soldiers[bot].hp = 100.0;
        }
        assert!(w.soldiers[bot].charges[0] < 2 || blast > 0.0, "keine Granate geworfen");
        assert_eq!(blast > 15.0, hurt, "difficulty {difficulty}: {blast}");
    }
}

#[test]
fn a_bot_sniper_secures_its_post_and_its_sensor_calls_the_others() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    p.place(&mut w, -140.0, 90.0);
    let bot = bot_of(&mut w, Class::Sniper, 20.0, 50.0);
    p.run(&mut w, 30 * 45);
    let kinds: Vec<u8> = w.devices.iter().filter(|d| d.team == TEAM_BOTS && d.owner == w.soldiers[bot].id).map(|d| d.kind).collect();
    assert!(kinds.contains(&gear::DEV_CLAYMORE), "{kinds:?}");
    // Der Sensor des Bots meldet Menschen, nicht Bots.
    w.soldiers[bot].charges[1] = 1;
    w.soldiers[bot].slot = 3;
    w.soldiers[bot].cooldown = 0.0;
    w.use_gadget(bot, true);
    let at = w.soldiers[bot].pos;
    p.place(&mut w, at.x + 6.0, at.z);
    w.step();
    assert!(p.me(&w).spotted);
    assert!(!w.soldiers[bot].spotted);
}

#[test]
fn a_wounded_bot_medic_hides_behind_smoke() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    p.place(&mut w, 20.0, 70.0);
    let bot = bot_of(&mut w, Class::Medic, 20.0, 50.0);
    w.soldiers[bot].hp = 40.0;
    w.soldiers[bot].ability_cd = 20.0;
    p.run(&mut w, 30 * 5);
    assert!(w.devices.iter().any(|d| d.kind == gear::DEV_CLOUD && d.team == TEAM_BOTS));
    let (a, b) = (w.soldiers[bot].chest(), p.me(&w).chest());
    assert!(w.smoke_between(a, b), "Rauch liegt nicht zwischen Bot und Mensch");
}

#[test]
fn bots_reload_and_draw_the_pistol_up_close() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    p.place(&mut w, 20.0, 60.0);
    let bot = bot_of(&mut w, Class::Medic, 20.0, 50.0);
    w.soldiers[bot].ammo[0] = 0;
    p.run(&mut w, 60);
    assert_eq!(w.soldiers[bot].slot, 1);
    assert!(w.soldiers[bot].ammo[1] < 12);
    p.place(&mut w, -100.0, 90.0);
    p.run(&mut w, 30 * 12);
    let full = w.soldiers[bot].weapon_in(0).magazine;
    assert_eq!((w.soldiers[bot].slot, w.soldiers[bot].ammo), (0, [full, 12]));
}

#[test]
fn every_difficulty_step_after_practice_hits_harder() {
    let lost = |difficulty: u8| {
        let mut w = world(Config { difficulty, ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        p.place(&mut w, 20.0, 66.0);
        bot_of(&mut w, Class::Engineer, 20.0, 50.0);
        let mut sum = 0.0;
        for _ in 0..30 * 40 {
            p.run(&mut w, 1);
            let i = p.i(&w);
            sum += 100.0 - w.soldiers[i].hp;
            w.soldiers[i].hp = 100.0;
        }
        sum
    };
    let steps: Vec<f32> = (0..=MAX_DIFFICULTY).map(lost).collect();
    assert!(steps[..2] == [0.0, 0.0] && steps[1..].windows(2).all(|s| s[0] < s[1]), "{steps:?}");
}

/// Kosten eines Takts mit vollem Server; Ausgabe mit `--ignored --nocapture`.
#[test]
#[ignore]
fn bench_full_battle() {
    for map in ["coast", "stadt"] {
        let mut w = world(Config { players: 64, team_one: 16, bots: true, difficulty: EXTREME, supply: 500, rotation: on(map, false), ..base() });
        let mut pilots: Vec<Pilot> = (0..16).map(|i| Pilot::join(&mut w, "x", Class::from_u8(i as u8 % 4))).collect();
        let posts: Vec<Spot> = w.level.guards.iter().copied().filter(|g| g.stage == 0).collect();
        let mut times = vec![];
        for t in 0..30 * 60 {
            for (n, p) in pilots.iter_mut().enumerate() {
                if t % 300 == 0 {
                    let g = posts[n % posts.len()];
                    p.place(&mut w, g.x + 12.0, g.z + n as f32);
                }
                let i = p.i(&w);
                w.soldiers[i].hp = 100.0;
                p.send(&mut w);
            }
            let start = std::time::Instant::now();
            w.step();
            times.push(start.elapsed().as_micros());
        }
        times.sort();
        println!("{map}: p50 {} us, p99 {} us, max {} us", times[times.len() / 2], times[times.len() * 99 / 100], times[times.len() - 1]);
    }
}

#[test]
fn harder_bots_use_more_devices_but_leave_room_for_humans() {
    let sum = |m: &tactics::Limits| m.frag + m.smoke + m.claymore + m.sensor + m.ammo;
    for d in 0..=MAX_DIFFICULTY {
        let m = tactics::limits(d);
        // Beide Teams zusammen lassen die Hälfte der Plätze frei.
        assert!(m.total >= sum(&m) && m.total <= gear::MAX_DEVICES / 4, "Stufe {d}");
        if d > EASY {
            let easier = tactics::limits(d - 1);
            assert!(m.total > easier.total && m.frag >= easier.frag && m.claymore >= easier.claymore);
        }
    }
}

#[test]
fn guards_lay_as_many_mines_as_the_difficulty_allows() {
    let mines = |difficulty: u8| {
        let mut w = world(Config { players: 49, team_one: 0, bots: true, difficulty, ..free("staudamm") });
        w.add_human("A", Class::Rifle).unwrap();
        for _ in 0..30 * 60 {
            w.step();
        }
        w.devices.iter().filter(|d| d.team == TEAM_BOTS && d.kind == gear::DEV_CLAYMORE).count()
    };
    let (easy, hard) = (mines(DUMMY), mines(EXTREME));
    assert!(easy >= 2 && hard > easy, "{easy} {hard}");
}

/// Anteil der freien Schüsse auf Kopf, Brust und Bauch, die den Schützen statt des Geschützes treffen,
/// je Blickrichtung relativ zum Rohr (0 = von vorn, 4 = von hinten).
fn gunner_hits(map: &str, kind: u8, turret: f32, rise: f32) -> [[Option<bool>; 3]; 8] {
    let mut w = world(Config { rotation: on(map, false), ..quiet() });
    let p = Pilot::join(&mut w, "A", Class::Rifle);
    let gun = w.vehicles.iter().position(|v| v.kind == kind).unwrap();
    // Es geht nur um dieses Geschütz: Unbenutzte daneben sind neutral und fingen sonst Kugeln ab.
    for (_, v) in w.vehicles.iter_mut().enumerate().filter(|(k, _)| *k != gun) {
        v.crew_side = Some(TEAM_PLAYERS);
    }
    let at = w.vehicles[gun].pos;
    let gunner = add_bot_at(&mut w, at.x + 2.0, at.z);
    assert!(w.board_vehicle(gunner, gun));
    w.vehicles[gun].turret_yaw = turret;
    w.vehicles[gun].aim_yaw = turret;
    w.step_vehicles();
    let feet = w.soldiers[gunner].pos;
    std::array::from_fn(|k| {
        let yaw = w.vehicles[gun].turret_yaw + k as f32 * std::f32::consts::FRAC_PI_4;
        [1.7, 1.4, 1.0].map(|up| {
            let aim = feet.add(v3(0.0, up, 0.0));
            let from = aim.add(dir_from(yaw, 0.0).scale(12.0)).add(v3(0.0, rise, 0.0));
            w.level.line_of_sight(from, aim).then(|| {
                let shot = combat::Shot { shooter: p.id, team: TEAM_PLAYERS, origin: from, dir: aim.sub(from).norm(),
                    range: 50.0, damage: 30.0, rewind: 0.0, vehicle_damage: 30.0 * combat::BULLET_BASE, kind: combat::Damage::Bullet };
                matches!(w.trace(&shot).0, combat::Target::Soldier(i) if i == gunner)
            })
        })
    })
}

#[test]
fn rifle_fire_reaches_the_visible_body_of_a_gunner() {
    use vehicles::*;
    for (map, kind) in [("coast", KIND_CANNON), ("coast", KIND_AA), ("flugplatz", KIND_FLAK)] {
        for turret in [0.0, 0.8] {
            for rise in [0.0, 3.0] {
                let hits = gunner_hits(map, kind, turret, rise);
                let missed = |k: usize, part: usize| hits[k][part] == Some(false);
                let label = format!("Geschütz {kind}, Turm {turret}, Höhe {rise}: {hits:?}");
                assert!(hits.iter().flatten().flatten().count() > 12, "{label}");
                for k in 0..8 {
                    assert!(!missed(k, 0), "Kopf aus Richtung {k}, {label}");
                }
                // Seite und Rücken sind ganz offen.
                for k in 2..=6 {
                    assert!((0..3).all(|part| !missed(k, part)), "Körper aus Richtung {k}, {label}");
                }
                // Von vorn schützen die hohen Küstengeschütze den Bauch; die Flak ist dafür zu niedrig.
                assert!(kind == KIND_FLAK || hits[0][2] != Some(true), "{label}");
            }
        }
    }
}

/// Besetzt ein Fahrzeug bis auf den letzten Platz, hoch in der Luft und ohne Deckung ringsum.
fn full_vehicle(kind: u8) -> (World, usize, Vec<usize>) {
    let mut w = world(quiet());
    let k = w.vehicles.iter().position(|v| v.kind == kind).unwrap();
    let mut crew = vec![];
    for n in 0..vehicles::spec(kind).seats {
        let id = w.add_human(&format!("P{n}"), Class::Rifle).unwrap();
        let i = w.index_of(id).unwrap();
        w.soldiers[i].pos = w.vehicles[k].pos;
        assert!(w.board_vehicle(i, k));
        crew.push(i);
    }
    (w, k, crew)
}

fn bullet_at(w: &World, i: usize, from: V3) -> combat::Target {
    let s = &w.soldiers[i];
    let head = s.pos.add(v3(0.0, BODY_HEIGHT - s.stance_drop() - 0.2, 0.0));
    let origin = head.add(from);
    w.trace(&combat::Shot {
        shooter: 200, team: TEAM_BOTS, origin, dir: head.sub(origin).norm(), range: 60.0, damage: 10.0, rewind: 0.0, vehicle_damage: 4.0, kind: combat::Damage::Bullet,
    }).0
}

#[test]
fn crews_of_open_vehicles_can_be_hit_but_a_tank_protects_them() {
    for (kind, seats) in [(vehicles::KIND_BOAT, 8), (vehicles::KIND_HELI, 3), (vehicles::KIND_PLANE, 1), (vehicles::KIND_TANK, 3)] {
        let (mut w, k, crew) = full_vehicle(kind);
        assert_eq!(crew.len(), seats);
        // In Schräglage müssen die Insassen genauso sitzen wie im gedrehten Modell.
        for (pitch, roll) in [(0.0, 0.0), (0.2, 0.0), (0.0, -0.25)] {
            let v = &mut w.vehicles[k];
            (v.pos.y, v.yaw, v.pitch, v.roll) = (40.0, 0.7, pitch, roll);
            w.vehicles[k].speed = 0.0;
            w.carry_crew(k);
            for i in &crew {
                // Von links, rechts und hinten; mindestens eine Seite ist frei.
                let hit = [0.0f32, 1.57, 3.14, 4.71].iter().any(|a| {
                    let from = v3((a + 0.7).sin() * 12.0, 2.0, (a + 0.7).cos() * 12.0);
                    matches!(bullet_at(&w, *i, from), combat::Target::Soldier(n) if n == *i)
                });
                assert_eq!(hit, kind != vehicles::KIND_TANK, "Fahrzeug {kind}, Sitz {:?}", w.soldiers[*i].vehicle);
            }
        }
    }
}

#[test]
fn the_hull_stops_bullets_and_shells_hit_the_vehicle_first() {
    let (mut w, k, crew) = full_vehicle(vehicles::KIND_BOAT);
    w.vehicles[k].pos.y = 40.0;
    w.carry_crew(k);
    let feet = w.soldiers[crew[2]].pos.add(v3(0.0, 0.3, 0.0));
    let side = w.vehicles[k].yaw;
    let origin = feet.add(v3(-side.cos() * 10.0, 0.0, side.sin() * 10.0));
    let mut shot = combat::Shot { shooter: 200, team: TEAM_BOTS, origin, dir: feet.sub(origin).norm(), range: 60.0, damage: 10.0, rewind: 0.0, vehicle_damage: 4.0, kind: combat::Damage::Bullet };
    assert!(matches!(w.trace(&shot).0, combat::Target::Vehicle(n) if n == k), "Bordwand");
    shot.origin.y += 0.8;
    assert!(matches!(w.trace(&shot).0, combat::Target::Soldier(_)), "über die Bordwand");
    for kind in [combat::Damage::Shell, combat::Damage::Flak] {
        shot.kind = kind;
        assert!(matches!(w.trace(&shot).0, combat::Target::Vehicle(n) if n == k), "{kind:?}");
    }
}

#[test]
fn a_pilot_shot_in_the_air_falls_out_and_the_seat_is_free() {
    let (mut w, k, crew) = full_vehicle(vehicles::KIND_HELI);
    w.vehicles[k].pos.y += 25.0;
    w.carry_crew(k);
    w.kill(crew[0], 0);
    assert_eq!(w.vehicles[k].seats[0], None);
    let s = &w.soldiers[crew[0]];
    assert!(!s.alive && s.chute && !s.crouching && s.vehicle.is_none());
    assert_eq!(w.soldiers[crew[1]].vehicle, Some((k, 1)), "die anderen bleiben an Bord");
}

#[test]
fn in_a_boat_one_drives_and_the_second_man_shoots() {
    let mut w = world(Config { difficulty: DUMMY, ..quiet() });
    let mut driver = Pilot::join(&mut w, "A", Class::Rifle);
    let mut gunner = Pilot::join(&mut w, "B", Class::Rifle);
    let k = board(&mut w, &mut driver, vehicles::KIND_BOAT);
    board(&mut w, &mut gunner, vehicles::KIND_BOAT);
    let shots = |w: &World| w.events.iter().filter(|e| e.kind == EV_SHOT).count();
    driver.cmd.buttons = BTN_FIRE | BTN_BACK;
    driver.cmd.shot += 1;
    driver.run(&mut w, 10);
    assert_eq!(shots(&w), 0, "der Fahrer hat keine Waffe");
    assert!(w.vehicles[k].speed < -1.0);
    gunner.cmd.buttons = BTN_FIRE | BTN_FWD;
    gunner.cmd.yaw = 1.0;
    gunner.run(&mut w, 10);
    assert!(shots(&w) > 0);
    assert!(w.vehicles[k].speed < -1.0 && w.vehicles[k].aim_yaw == 1.0, "der Schütze lenkt nicht");
}

#[test]
fn walkers_cannot_pass_through_a_parked_tank() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_TANK).unwrap();
    let t = w.vehicles[k].pos;
    p.place(&mut w, t.x, t.z + 7.0);
    p.cmd.yaw = 0.0; // vorwärts ist -z, mitten auf den Panzer zu
    p.cmd.buttons = BTN_FWD;
    for _ in 0..150 {
        p.run(&mut w, 1);
        let at = p.me(&w).pos;
        assert!(w.vehicles[k].footprint().push(at.x, at.z, at.y, BODY_HALF - 0.1).is_none(), "im Panzer: {at:?}");
    }
    assert!(p.me(&w).pos.z < t.z + 6.0, "nicht losgelaufen");
}

#[test]
fn fast_vehicles_run_over_enemies_but_only_push_friends() {
    for enemy in [true, false] {
        let mut w = world(quiet());
        let mut driver = Pilot::join(&mut w, "A", Class::Rifle);
        let mut walker = Pilot::join(&mut w, "B", Class::Rifle);
        let k = board(&mut w, &mut driver, vehicles::KIND_TANK);
        let team = driver.me(&w).team;
        let i = walker.i(&w);
        w.soldiers[i].team = if enemy { 1 - team } else { team };
        let (t, yaw) = (w.vehicles[k].pos, w.vehicles[k].yaw);
        walker.place(&mut w, t.x - yaw.sin() * 14.0, t.z - yaw.cos() * 14.0);
        driver.cmd.buttons = BTN_FWD;
        for _ in 0..150 {
            driver.run(&mut w, 1);
            walker.send(&mut w);
        }
        assert!(w.vehicles[k].speed >= vehicles::RUN_OVER_SPEED, "zu langsam: {}", w.vehicles[k].speed);
        assert_eq!(walker.me(&w).alive, !enemy, "Gegner überfahren, Kamerad nur beiseitegeschoben");
        assert_eq!(driver.me(&w).kills, u16::from(enemy));
    }
}

#[test]
fn island_planes_take_off_from_the_airfield_the_hangar_and_the_carrier() {
    let w = world(Config { rotation: on("insel", false), ..quiet() });
    let planes: Vec<usize> = (0..w.vehicles.len()).filter(|k| w.vehicles[*k].kind == vehicles::KIND_PLANE).collect();
    assert_eq!(planes.len(), 8);
    let strip: Vec<usize> = planes.iter().copied().filter(|k| w.vehicles[*k].home.needs == Some(4)).collect();
    assert_eq!(strip.len(), 2, "zwei Jäger auf der Graspiste, an Ziel E gebunden");
    assert!(strip.iter().all(|k| w.home_of(TEAM_BOTS, *k)), "zu Beginn hält Rot E und damit die Jäger");
    let on_deck = planes.iter().filter(|k| w.vehicles[**k].home.needs.is_none()).count();
    assert_eq!(on_deck, 2, "zwei Jäger auf dem Träger, sofort startklar");
    for k in planes {
        let mut w = world(Config { rotation: on("insel", false), ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let home = w.vehicles[k].home;
        if let Some(goal) = home.needs {
            take(&mut w, goal);
        }
        p.place(&mut w, home.x, home.z + 3.0);
        p.cmd.use_ += 1;
        p.cmd.yaw = home.yaw;
        p.cmd.pitch = 0.3;
        p.cmd.buttons = BTN_FWD;
        for _ in 0..240 {
            p.run(&mut w, 1);
            // Halle um (-160.5, 76.4), 42 x 44 m, Wände 9,5 m: Erst draußen darf es steigen.
            let at = w.vehicles[k].pos;
            if (at.x + 160.5).abs() < 21.0 && (at.z - 76.4).abs() < 22.0 {
                assert!(at.y < home_height(&w, k) + 7.0, "durchs Hallendach: {at:?}");
            }
        }
        let v = &w.vehicles[k];
        assert!(v.alive && v.occupied() && v.pos.y > home_height(&w, k) + 12.0, "Flugzeug {k} bei {:?}: {:?}", (home.x, home.z), v.pos);
    }
}

/// Platz auf dem Träger der Insel, der schräg liegt: `u` Meter zum Heck, `v` zur Seeseite, auf Deckhöhe.
fn aboard(w: &World, u: f32, v: f32) -> V3 {
    let d = w.level.decks.iter().find(|d| d.hull && d.bow == 0.0).expect("Träger");
    let (x, z) = d.world(u, v);
    v3(x, d.y, z)
}

#[test]
fn planes_land_with_the_brake_and_take_off_again() {
    // Von jedem Startplatz unter freiem Himmel (Träger, Graspiste): starten, 30 m vor dem Platz wieder anfliegen, aufsetzen.
    let w = world(Config { rotation: on("insel", false), ..quiet() });
    let open: Vec<usize> = (0..w.vehicles.len())
        .filter(|k| w.vehicles[*k].kind == vehicles::KIND_PLANE && matches!(w.vehicles[*k].home.needs, None | Some(4))).collect();
    assert_eq!(open.len(), 4);
    for k in open {
        for (land, gas) in [(true, BTN_BACK), (true, 0), (false, BTN_FWD)] {
            let mut w = world(Config { rotation: on("insel", false), ..quiet() });
            let mut p = Pilot::join(&mut w, "A", Class::Rifle);
            let home = w.vehicles[k].home;
            if let Some(goal) = home.needs {
                take(&mut w, goal);
            }
            p.place(&mut w, home.x, home.z + 3.0);
            p.cmd.use_ += 1;
            p.cmd.yaw = home.yaw;
            p.run(&mut w, 1);
            assert!(w.vehicles[k].occupied());
            let floor = home_height(&w, k);
            (w.vehicles[k].pos.y, w.vehicles[k].speed) = (floor + 2.0, 24.0);
            if v3(home.x, floor, home.z).sub(aboard(&w, -13.0, -3.0)).len() < 0.1 {
                w.vehicles[k].pos = aboard(&w, 15.0, 7.8).add(v3(0.0, 2.0, 0.0)); // der vordere auf dem Träger: auf der Bahn, am Turm vorbei
            }
            let from = w.vehicles[k].pos;
            (p.cmd.pitch, p.cmd.buttons) = (-0.15, gas);
            p.run(&mut w, 22);
            let v = &w.vehicles[k];
            assert!(v.alive, "Flugzeug {k} zerschellt");
            let height = v.pos.y - w.level.height(v.pos.x, v.pos.z);
            assert_eq!(height < 0.1, land, "Flugzeug {k}: Höhe {height}");
            if !land {
                continue;
            }
            p.cmd.buttons = BTN_BACK;
            for _ in 0..90 {
                if w.vehicles[k].speed > 0.0 {
                    p.run(&mut w, 1);
                }
            }
            let v = &w.vehicles[k];
            let run = (v.pos.x - from.x).hypot(v.pos.z - from.z);
            assert!(v.alive && v.speed == 0.0 && run < 60.0, "steht nach {run} m: lebt {}, {} m/s, {:?}", v.alive, v.speed, v.pos);
            println!("Landung {k}: Ausrollen bis {run:.0} m");
            // S weiter halten: langsam rückwärts, ohne S steht es wieder.
            let stop = v.pos;
            p.run(&mut w, 60);
            let v = &w.vehicles[k];
            let back = v.pos.sub(stop).len_xz();
            assert!(v.alive && v.speed == -3.0 && back > 3.0 && back < 6.0, "rückwärts: {back} m, {} m/s", v.speed);
            p.cmd.buttons = 0;
            p.run(&mut w, 15);
            assert_eq!(w.vehicles[k].speed, 0.0);
            // Im Stand mit A drehen und zurück, dann wieder starten.
            p.cmd.buttons = BTN_LEFT;
            p.run(&mut w, 15);
            let turned = wrap_angle(w.vehicles[k].yaw - home.yaw);
            assert!(turned > 0.3, "am Boden lenken: {turned}");
            w.vehicles[k].yaw = home.yaw;
            w.vehicles[k].pos = v3(home.x, floor, home.z);
            (p.cmd.pitch, p.cmd.buttons) = (0.3, BTN_FWD);
            while w.vehicles[k].alive && w.vehicles[k].pos.y < w.level.height(w.vehicles[k].pos.x, w.vehicles[k].pos.z) + 0.05 {
                p.run(&mut w, 1);
            }
            let v = &w.vehicles[k];
            println!("Start {k}: hebt nach {:.0} m mit {:.0} m/s ab", (v.pos.x - home.x).hypot(v.pos.z - home.z), v.speed);
            assert!(v.speed >= vehicles::PLANE_TAKEOFF && v.pos.sub(v3(home.x, v.pos.y, home.z)).len_xz() < 36.0, "hebt aus eigener Kraft ab, nicht über die Deckkante");
            p.run(&mut w, 120);
            assert!(w.vehicles[k].alive && w.vehicles[k].pos.y > floor + 8.0, "startet wieder");
        }
    }
}

#[test]
fn a_reversing_plane_stops_at_the_carrier_tower() {
    let mut w = world(Config { rotation: on("insel", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let home = w.vehicles[9].home;
    p.place(&mut w, home.x, home.z + 3.0);
    p.cmd.use_ += 1;
    p.run(&mut w, 1);
    assert!(w.vehicles[9].occupied());
    // Bug vom Turm (Wand bei v = -7,1) weg, also rückwärts darauf zu.
    let across = aboard(&w, 0.0, 1.0).sub(aboard(&w, 0.0, 0.0));
    let out = |w: &World| { let p = w.vehicles[9].pos.sub(aboard(w, 0.0, 0.0)); p.x * across.x + p.z * across.z };
    (w.vehicles[9].pos, w.vehicles[9].yaw, w.vehicles[9].speed) = (aboard(&w, 13.0, 1.0), (-across.x).atan2(-across.z), 0.0);
    p.cmd.buttons = BTN_BACK;
    p.run(&mut w, 240);
    let v = &w.vehicles[9];
    let stop = out(&w);
    assert!(v.alive && stop > -5.0 && stop < -0.5, "{stop} bei {:?}", v.pos);
    p.cmd.buttons = BTN_FWD;
    p.run(&mut w, 20);
    assert!(out(&w) > stop + 1.0, "kommt wieder weg: {:?}", w.vehicles[9].pos);
}

#[test]
fn planes_stay_down_after_a_fast_landing_and_never_roll_on_water() {
    let start = |at: V3, yaw: f32, speed: f32| {
        let mut w = world(Config { rotation: on("insel", false), ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let home = w.vehicles[9].home;
        p.place(&mut w, home.x, home.z + 3.0);
        p.cmd.use_ += 1;
        p.run(&mut w, 1);
        assert!(w.vehicles[9].occupied());
        (w.vehicles[9].pos, w.vehicles[9].yaw, w.vehicles[9].speed) = (at, yaw, speed);
        (p.cmd.yaw, p.cmd.pitch) = (yaw, 0.0);
        (w, p)
    };
    let (ship, bow) = { let w = world(Config { rotation: on("insel", false), ..quiet() }); let yaw = w.vehicles[9].home.yaw; (w, yaw) };
    let deck = home_height(&ship, 9);
    // Schnell aufgesetzt, W und S losgelassen: bleibt unten.
    let (mut w, mut p) = start(aboard(&ship, 15.0, 7.8), bow, 33.0);
    p.run(&mut w, 30);
    assert!(w.vehicles[9].alive && (w.vehicles[9].pos.y - deck).abs() < 0.01, "{:?}", w.vehicles[9].pos);
    // Rückwärts über die Bugkante: kein Satz nach vorn, es fällt ins Wasser.
    let (mut w, mut p) = start(aboard(&ship, -47.0, 0.0), bow + std::f32::consts::PI, 0.0);
    p.cmd.buttons = BTN_BACK;
    // Abstand zur Schiffsmitte längs, zum Bug hin
    let forward = |w: &World| { let (p, d) = (w.vehicles[9].pos.sub(aboard(w, 0.0, 0.0)), dir_from(bow, 0.0)); p.x * d.x + p.z * d.z };
    let mut x = forward(&w);
    for _ in 0..120 {
        p.run(&mut w, 1);
        if !w.vehicles[9].alive {
            break;
        }
        let now = forward(&w);
        assert!(x - now < 0.15, "Satz nach vorn: {} m", x - now);
        x = now;
    }
    assert!(!w.vehicles[9].alive && x > 48.0, "im Wasser: {x} m vor der Schiffsmitte");
    // Über die Wasserlinie gerollt: versinkt, statt auf dem Meer zu fahren.
    let (mut w, mut p) = start(v3(20.0, 0.0, 300.0), 0.0, 5.0);
    assert!(w.level.height(20.0, 300.0) < -0.6);
    p.run(&mut w, 2);
    assert!(!w.vehicles[9].alive);
}

#[test]
fn without_gas_a_plane_slows_down_and_sinks() {
    let fly = |buttons: u8, pitch: f32| {
        let mut w = world(quiet());
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let k = board(&mut w, &mut p, vehicles::KIND_PLANE);
        (w.vehicles[k].pos, w.vehicles[k].speed, w.vehicles[k].pitch) = (v3(0.0, 60.0, 0.0), 34.0, pitch);
        (p.cmd.yaw, p.cmd.pitch, p.cmd.buttons) = (w.vehicles[k].yaw, pitch, buttons);
        p.run(&mut w, 150);
        let v = &w.vehicles[k];
        assert!(v.alive);
        println!("Tasten {buttons}, Neigung {pitch}: nach 5 s {:.0} m/s, {:.1} m Höhe", v.speed, v.pos.y - 60.0);
        (v.speed, v.pos.y)
    };
    let (gas, idle, brake) = (fly(BTN_FWD, 0.0), fly(0, 0.0), fly(BTN_BACK, 0.0));
    assert!(gas.0 > 33.0 && (gas.1 - 60.0).abs() < 0.5);
    assert!(idle.0 < 23.0 && idle.1 < 59.0);
    assert!(brake.0 < idle.0 && brake.1 < idle.1);
    assert!(fly(0, 0.4).0 < idle.0 && fly(0, -0.3).0 > idle.0, "Steigen kostet Fahrt, Sinken bringt sie");
}

#[test]
fn a_steep_landing_and_water_are_no_runway() {
    for (at, pitch) in [((0.0f32, 0.0f32), -0.55f32), ((0.0, 0.0), -0.2)] {
        let mut w = world(quiet());
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let k = board(&mut w, &mut p, vehicles::KIND_PLANE);
        let steep = pitch < -0.4;
        let (x, z) = if steep { (w.vehicles[k].pos.x, w.vehicles[k].pos.z) } else { (at.0, w.level.zmax - 30.0) };
        let floor = w.level.height(x, z);
        assert_eq!(floor > 0.0, steep, "Boden {floor}");
        (w.vehicles[k].pos, w.vehicles[k].speed, w.vehicles[k].pitch) = (v3(x, floor.max(0.0) + 3.0, z), 24.0, pitch);
        (p.cmd.yaw, p.cmd.pitch, p.cmd.buttons) = (w.vehicles[k].yaw, pitch, BTN_BACK);
        p.run(&mut w, 30);
        let v = &w.vehicles[k];
        assert!(!v.alive, "Neigung {pitch}");
    }
}

#[test]
fn planes_have_room_to_turn_outside_the_map_but_not_forever() {
    for back_in_time in [true, false] {
        let mut w = world(quiet());
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let k = board(&mut w, &mut p, vehicles::KIND_PLANE);
        p.run(&mut w, 1);
        // Hoch über dem Meer, Kurs aus dem Kampfgebiet nach Osten (vorwärts ist -z, yaw -90° zeigt nach +x).
        let y = 40.0;
        (w.vehicles[k].pos, w.vehicles[k].yaw, w.vehicles[k].speed, w.vehicles[k].pitch) = (v3(w.level.xmax - 5.0, y, 0.0), -std::f32::consts::FRAC_PI_2, 30.0, 0.0);
        (p.cmd.yaw, p.cmd.pitch, p.cmd.buttons) = (-std::f32::consts::FRAC_PI_2, 0.0, BTN_FWD);
        let mut outside = 0;
        for tick in 0..600 {
            // Weit über dem Rand noch ohne Countdown: Platz für eine Kehre.
            if back_in_time && tick == 100 {
                assert!(w.vehicles[k].pos.x > w.level.xmax + 60.0 && w.vehicles[k].outside_t == 0.0);
                p.cmd.yaw = std::f32::consts::FRAC_PI_2; // umkehren, zurück nach Westen
            }
            p.run(&mut w, 1);
            let v = &w.vehicles[k];
            if !v.alive {
                break;
            }
            assert!(v.pos.x > w.level.xmax - 40.0 || back_in_time && tick > 100, "keine Wand mehr am Rand: {:?}", v.pos);
            outside += usize::from(!v.in_battle_area(&w.level));
            if back_in_time && v.pos.x < w.level.xmax - 60.0 && tick > 100 {
                break;
            }
        }
        assert!(outside > 30, "war draußen: {outside} Schritte");
        assert_eq!(w.vehicles[k].alive, back_in_time, "rechtzeitig zurück überlebt, sonst Absturz");
        assert_eq!(p.me(&w).alive, back_in_time);
    }
}

#[test]
fn planes_drop_bombs_that_blow_up_on_the_ground() {
    let mut w = world(quiet());
    let mut pilot = Pilot::join(&mut w, "A", Class::Rifle);
    let mut target = Pilot::join(&mut w, "B", Class::Rifle);
    let k = board(&mut w, &mut pilot, vehicles::KIND_PLANE);
    let team = pilot.me(&w).team;
    let j = target.i(&w);
    w.soldiers[j].team = 1 - team;
    // In 40 m Höhe über dem Meer, Rechtsklick gehalten: höchstens eine Bombe je BOMB_INTERVAL.
    let start = v3(0.0, 40.0, 60.0);
    (w.vehicles[k].pos, w.vehicles[k].speed, w.vehicles[k].pitch) = (start, 30.0, 0.0);
    (pilot.cmd.yaw, pilot.cmd.pitch, pilot.cmd.buttons) = (w.vehicles[k].yaw, 0.0, BTN_FWD | BTN_UP);
    pilot.run(&mut w, 1);
    let bombs = |w: &World| w.devices.iter().filter(|d| d.kind == gear::DEV_BOMB).count();
    assert_eq!(bombs(&w), 1, "Bombe ausgeklinkt");
    let bomb = w.devices.iter().find(|d| d.kind == gear::DEV_BOMB).unwrap();
    assert!(bomb.vel.len() > 25.0, "fliegt mit der Fahrt weiter: {:?}", bomb.vel);
    pilot.run(&mut w, 30);
    assert!(bombs(&w) <= 1, "nicht schneller als BOMB_INTERVAL");
    // Höchstens BOMBS je Flugzeug, auch ohne Wartezeit.
    let mut dropped = 1;
    for _ in 0..10 {
        (w.vehicles[k].pos, w.vehicles[k].speed, w.vehicles[k].mg_cooldown) = (start, 30.0, 0.0);
        let before = w.devices.len();
        pilot.run(&mut w, 1);
        dropped += usize::from(w.devices.iter().filter(|d| d.kind == gear::DEV_BOMB).count() > 0 && w.devices.len() > before);
    }
    assert_eq!((dropped, w.vehicles[k].bombs), (usize::from(vehicles::BOMBS), 0), "fünf Bomben je Flugzeug");
    // Eine Bombe genau über dem Gegner trifft ihn.
    w.devices.clear();
    pilot.cmd.buttons = BTN_FWD;
    target.place(&mut w, 10.0, -20.0);
    let at = target.me(&w).pos;
    let owner = pilot.id;
    w.spawn_device(gear::DEV_BOMB, owner, at.add(v3(0.0, 15.0, 0.0)), v3(0.0, -2.0, 0.0));
    let mut boom = false;
    for _ in 0..60 {
        pilot.run(&mut w, 1);
        target.send(&mut w);
        boom |= w.events.iter().any(|e| e.kind == EV_EXPLOSION);
    }
    assert!(boom && bombs(&w) == 0, "explodiert");
    assert!(!target.me(&w).alive, "Gegner unter der Bombe");
}

#[test]
fn primary_ammo_runs_out_and_needs_a_new_weapon() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "R", Class::Rifle);
    p.place(&mut w, 22.0, 66.0);
    let i = p.i(&w);
    assert_eq!((w.soldiers[i].ammo[0], w.soldiers[i].reserve[0]), (30, 120));
    // Leer schießen und nachladen, bis nichts mehr da ist.
    p.cmd.buttons = BTN_FIRE;
    p.run(&mut w, 30 * 40);
    let s = p.me(&w);
    assert_eq!((s.ammo[0], s.reserve[0], s.reload_t > 0.0), (0, 0, false), "leer und kein Nachladen");
    // Pistole hat ihren eigenen Vorrat.
    assert_eq!((s.ammo[1], s.reserve[1]), (12, 36));
    // Die Munitionskiste füllt wieder auf.
    let i = p.i(&w);
    w.soldiers[i].equip();
    assert_eq!(p.me(&w).reserve[0], 120);
}

#[test]
fn fallen_soldiers_drop_their_weapon_and_it_can_be_swapped() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "M", Class::Medic);
    p.place(&mut w, 22.0, 66.0);
    let bot = add_bot_at(&mut w, 23.0, 66.0);
    w.soldiers[bot].class = Class::Sniper;
    w.soldiers[bot].primary = Class::Sniper;
    w.soldiers[bot].ammo[0] = 5;
    w.kill(bot, 0);
    let drop = w.devices.iter().find(|d| gear::is_weapon(d.kind)).expect("Waffe liegt");
    assert_eq!((drop.kind, drop.rounds, drop.spare), (gear::DEV_WEAPON + Class::Sniper as u8, 5, 20));
    // Ein paar Schuss verbraucht, dann tauschen.
    let i = p.i(&w);
    w.soldiers[i].ammo[0] = 10;
    w.soldiers[i].reserve[0] = 6;
    p.cmd.use_ += 1;
    p.run(&mut w, 1);
    let s = p.me(&w);
    assert_eq!((s.primary, s.class, s.ammo[0], s.reserve[0]), (Class::Sniper, Class::Medic, 5, 20));
    let left = w.devices.iter().find(|d| gear::is_weapon(d.kind)).expect("eigene Waffe liegt jetzt dort");
    assert_eq!((left.kind, left.rounds, left.spare), (gear::DEV_WEAPON + Class::Medic as u8, 10, 6));
    // Mit der aufgehobenen Waffe wird geschossen, wie sie ist.
    assert_eq!(gun(s.primary, 0).magazine, 5);
    // Wiederaufstehen am Sammelpunkt gibt die eigene Waffe zurück.
    let i = p.i(&w);
    w.soldiers[i].equip();
    assert_eq!((p.me(&w).primary, p.me(&w).reserve[0]), (Class::Medic, 128));
}

#[test]
fn a_revived_soldier_takes_back_his_weapon_or_stands_up_empty() {
    let mut w = world(quiet());
    let mut a = Pilot::join(&mut w, "A", Class::Rifle);
    let mut b = Pilot::join(&mut w, "B", Class::Engineer);
    a.place(&mut w, 22.0, 66.0);
    b.place(&mut w, 30.0, 66.0);
    let ia = a.i(&w);
    w.kill(ia, 0);
    assert!(w.devices.iter().any(|d| gear::is_weapon(d.kind) && d.owner == a.id));
    let medic = w.soldiers[b.i(&w)].id;
    w.revive(medic, ia);
    assert!(w.soldiers[ia].alive && !w.devices.iter().any(|d| gear::is_weapon(d.kind)), "Waffe zurückgenommen, keine Kopie");
    assert_eq!(w.soldiers[ia].reserve[0], 120);
    // Diesmal tauscht jemand vorher: Dann steht er ohne Munition auf, und keine Waffe entsteht doppelt.
    w.kill(ia, 0);
    let at = w.soldiers[ia].pos;
    b.place(&mut w, at.x, at.z);
    b.cmd.use_ += 1;
    b.run(&mut w, 1);
    assert_eq!(b.me(&w).primary, Class::Rifle);
    w.revive(medic, ia);
    let s = &w.soldiers[ia];
    assert!(s.alive && s.ammo[0] == 0 && s.reserve[0] == 0);
    assert_eq!(w.devices.iter().filter(|d| gear::is_weapon(d.kind)).count(), 1, "nur der getauschte Karabiner liegt");
}

fn cruiser(w: &World) -> usize {
    w.vehicles.iter().position(|v| v.kind == vehicles::KIND_CRUISER).expect("Kreuzer auf der Küste")
}

#[test]
fn a_cruiser_sails_and_carries_whoever_stands_on_deck() {
    let mut w = world(quiet());
    let k = cruiser(&w);
    let d = w.vehicles[k].deck.unwrap();
    let mut captain = Pilot::join(&mut w, "K", Class::Rifle);
    let mut sailor = Pilot::join(&mut w, "M", Class::Rifle);
    let helm = w.vehicles[k].flat_world(vehicles::CRUISER_HELM);
    captain.place(&mut w, helm.x, helm.z);
    assert_eq!(w.level.height(helm.x, helm.z), w.level.decks[d].y, "Steuerstand liegt an Deck");
    let stern = w.vehicles[k].flat_world(v3(4.0, 0.0, 24.0));
    sailor.place(&mut w, stern.x, stern.z);
    captain.cmd.use_ += 1;
    captain.run(&mut w, 1);
    assert_eq!(captain.me(&w).vehicle.map(|v| v.0), Some(k), "an Bord gegangen");
    let (start, yaw0) = (w.vehicles[k].pos, w.vehicles[k].yaw);
    captain.cmd.buttons = BTN_FWD | BTN_LEFT;
    for _ in 0..30 * 12 {
        captain.send(&mut w);
        sailor.run(&mut w, 1);
    }
    let v = &w.vehicles[k];
    let moved = v.pos.sub(start).len_xz();
    assert!(moved > 5.0 && (v.yaw - yaw0).abs() > 0.05, "fährt und dreht: {moved} m");
    let deck = w.level.decks[d];
    assert!((deck.x - v.pos.x).abs() < 0.01 && (deck.z - v.pos.z).abs() < 0.01, "Deck fährt mit");
    // Der Matrose steht noch an derselben Stelle des Schiffs.
    let want = v.flat_world(v3(4.0, 0.0, 24.0));
    let at = sailor.me(&w).pos;
    assert!(at.sub(want).len_xz() < 0.2 && (at.y - deck.y).abs() < 0.01, "mitgenommen: {at:?} statt {want:?}");
}

#[test]
fn a_sailing_cruiser_takes_along_the_fallen_and_a_medic_can_revive_them() {
    let mut w = world(quiet());
    let k = cruiser(&w);
    let mut captain = Pilot::join(&mut w, "K", Class::Rifle);
    let mut sailor = Pilot::join(&mut w, "M", Class::Rifle);
    let mut medic = Pilot::join(&mut w, "S", Class::Medic);
    let helm = w.vehicles[k].flat_world(vehicles::CRUISER_HELM);
    captain.place(&mut w, helm.x, helm.z);
    let berth = v3(4.0, 0.0, 24.0);
    let (at, near) = (w.vehicles[k].flat_world(berth), w.vehicles[k].flat_world(v3(4.0, 0.0, 22.5)));
    sailor.place(&mut w, at.x, at.z);
    medic.place(&mut w, near.x, near.z);
    captain.cmd.use_ += 1;
    captain.run(&mut w, 1);
    let i = sailor.i(&w);
    w.kill(i, 0);
    let start = w.vehicles[k].pos;
    captain.cmd.buttons = BTN_FWD | BTN_LEFT;
    medic.cmd.slot = 2;
    for tick in 0..30 * 12 {
        if tick == 30 * 6 {
            let v = &w.vehicles[k];
            assert!(v.pos.sub(start).len_xz() > 5.0, "der Kreuzer fährt");
            let (want, pos) = (v.flat_world(berth), sailor.me(&w).pos);
            assert!(!sailor.me(&w).alive && pos.sub(want).len_xz() < 0.2, "liegt bei {pos:?} statt {want:?}");
            medic.cmd.shot += 1;
        }
        captain.send(&mut w);
        medic.send(&mut w);
        sailor.run(&mut w, 1);
    }
    let me = sailor.me(&w);
    let want = w.vehicles[k].flat_world(berth);
    assert!(me.alive && me.pos.sub(want).len_xz() < 0.2, "in Fahrt wiederbelebt");
}

/// Sitz 1 und 2 des Kreuzers: Jede Flak holt Flugzeuge auf ihrer Seite herunter, schießt nicht über die Mittellinie,
/// und ihr Schütze steht offen. Der Kapitän fährt dabei weiter.
#[test]
fn the_deck_guns_of_a_cruiser_shoot_down_planes_on_their_side() {
    let mut w = world(quiet());
    let k = cruiser(&w);
    let helm = w.vehicles[k].flat_world(vehicles::CRUISER_HELM);
    let mut crew: Vec<Pilot> = ["K", "L", "R"].iter().map(|n| Pilot::join(&mut w, n, Class::Rifle)).collect();
    for (seat, p) in crew.iter_mut().enumerate() {
        p.place(&mut w, helm.x, helm.z);
        p.cmd.use_ += 1;
        p.run(&mut w, 1);
        assert_eq!(p.me(&w).vehicle, Some((k, seat)), "nächster freier Platz");
    }
    let target = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_PLANE).unwrap();
    let foe = add_bot_at(&mut w, 0.0, 0.0);
    w.vehicles[target].seats[0] = Some(w.soldiers[foe].id);
    w.soldiers[foe].vehicle = Some((target, 0));
    let from = w.vehicles[k].pos;
    for seat in 1..3 {
        let side = if seat == 1 { -1.0 } else { 1.0 };
        for (across, hits) in [(side, true), (-side, false)] {
            w.vehicles[target].hp = 700.0;
            let mut shots = 0;
            crew[seat].cmd.buttons = BTN_FIRE;
            for _ in 0..30 {
                let at = w.vehicles[k].flat_world(v3(across * 60.0, 30.0, -10.0));
                w.vehicles[target].pos = at;
                let gun = w.vehicles[k].flat_world(vehicles::CRUISER_AA[seat - 1].add(v3(0.0, 1.25, 0.0)));
                let (yaw, pitch) = yaw_pitch_to(gun, at.add(v3(0.0, 1.7, 0.0)));
                (crew[seat].cmd.yaw, crew[seat].cmd.pitch) = (yaw, pitch);
                crew[0].cmd.buttons = BTN_FWD;
                for p in crew.iter_mut() {
                    p.send(&mut w);
                }
                // Nur der Kreuzer rechnet, das Ziel hängt fest in der Luft.
                for p in 0..w.soldiers.len() {
                    if w.soldiers[p].human.is_some() {
                        w.run_human(p);
                    }
                }
                w.tick += 1;
                w.vehicles[k].cooldown -= DT;
                let before = w.events.len();
                w.step_cruiser(k);
                w.carry_crew(k);
                shots += w.events.iter().skip(before).filter(|e| e.kind == EV_SHOT).count();
            }
            crew[seat].cmd.buttons = 0;
            let lost = 700.0 - w.vehicles[target].hp;
            println!("Bordflak {seat}, Seite {across}: {shots} Schüsse, {lost} Schaden");
            assert_eq!(shots > 0, hits, "schießt nur zur eigenen Seite");
            assert!(!hits || (60.0..=110.0).contains(&lost), "{lost} Schaden in einer Sekunde");
        }
    }
    assert!(w.vehicles[k].pos.sub(from).len_xz() > 1.0, "das Schiff fährt weiter");
    // Der Schütze ist offen zu treffen, der Kapitän nicht.
    let at = crew[2].me(&w).pos;
    let hit = |w: &World, p: V3| {
        let origin = p.add(v3(0.0, 30.0, 0.0)).add(w.vehicles[k].flat_world(v3(10.0, 0.0, 0.0)).sub(w.vehicles[k].pos));
        let dir = p.add(v3(0.0, 1.0, 0.0)).sub(origin).norm();
        w.trace(&combat::Shot { shooter: 0, team: TEAM_BOTS, origin, dir, range: 100.0, damage: 10.0, rewind: 0.0, vehicle_damage: 0.0, kind: combat::Damage::Wing }).0
    };
    assert!(matches!(hit(&w, at), combat::Target::Soldier(_)), "Schütze ist treffbar");
    assert!(!matches!(hit(&w, crew[0].me(&w).pos), combat::Target::Soldier(_)), "Kapitän steht geschützt");
}

/// Flak am Bug und Heck des Trägers vor der Insel: vom Deck aus zu bemannen, frei von Startplätzen und den Bahnen der Jäger.
#[test]
fn the_island_carrier_has_flak_beside_the_runway() {
    let mut w = world(Config { rotation: on("insel", false), ..quiet() });
    let deck = *w.level.decks.iter().find(|d| d.hull && d.bow == 0.0).expect("Träger");
    let on_deck = |w: &World, kind: u8| (0..w.vehicles.len()).filter(|k| w.vehicles[*k].kind == kind && deck.contains(w.vehicles[*k].pos.x, w.vehicles[*k].pos.z, 0.0)).collect::<Vec<_>>();
    let guns = on_deck(&w, vehicles::KIND_AA);
    assert_eq!(guns.len(), 2);
    let mut me = Pilot::join(&mut w, "F", Class::Rifle);
    for k in guns {
        let at = w.vehicles[k].pos;
        assert!((at.y - deck.y).abs() < 0.01, "steht auf dem Deck: {at:?}");
        assert!(!w.level.overlaps_at(at.x, at.z, at.y, 1.5), "frei von Aufbauten");
        for s in &w.level.spawns {
            assert!((s.x - at.x).hypot(s.z - at.z) > 3.0, "Startplatz am Geschütz");
        }
        for p in on_deck(&w, vehicles::KIND_PLANE) {
            let (p, ahead) = (w.vehicles[p].pos, dir_from(w.vehicles[p].yaw, 0.0));
            let along = (at.x - p.x) * ahead.x + (at.z - p.z) * ahead.z;
            assert!(along < -4.0 || at.sub(p).sub(ahead.scale(along)).len_xz() > 5.15 + 1.4, "in der Startbahn");
        }
        me.place(&mut w, at.x, at.z - 2.0);
        me.cmd.use_ += 1;
        me.cmd.pitch = 0.8;
        me.run(&mut w, 1);
        assert_eq!(me.me(&w).vehicle, Some((k, 0)), "bemannt");
        me.cmd.buttons = BTN_FIRE;
        let before = w.events.len();
        me.run(&mut w, 30);
        assert!(w.events.iter().skip(before).any(|e| e.kind == EV_SHOT) || w.vehicles[k].cooldown > -DT, "feuert");
        me.cmd.buttons = 0;
        me.cmd.use_ += 1;
        me.run(&mut w, 1);
        assert_eq!(me.me(&w).vehicle, None);
        assert!((me.me(&w).pos.y - deck.y).abs() < 0.1, "steigt an Deck aus");
    }
}

#[test]
fn both_cruiser_turrets_meet_at_the_crosshair_and_reload() {
    let mut w = world(quiet());
    let k = cruiser(&w);
    let mut captain = Pilot::join(&mut w, "K", Class::Rifle);
    let helm = w.vehicles[k].flat_world(vehicles::CRUISER_HELM);
    captain.place(&mut w, helm.x, helm.z);
    captain.cmd.use_ += 1;
    captain.run(&mut w, 1);
    // Ein Punkt auf dem Wasser seitlich voraus, so dass beide Türme hinkommen.
    let v = &w.vehicles[k];
    let eye = v.pos.add(v3(0.0, vehicles::CRUISER_EYE, 0.0));
    let aim = v.flat_world(v3(-120.0, -v.pos.y, -60.0));
    let (yaw, pitch) = yaw_pitch_to(eye, aim);
    captain.cmd.yaw = yaw;
    captain.cmd.pitch = pitch;
    captain.run(&mut w, 30 * 8);
    let v = &w.vehicles[k];
    assert!(v.target.sub(aim).len() < 3.0, "Ziel {:?} statt {aim:?}", v.target);
    for (n, along) in vehicles::CRUISER_TURRETS.into_iter().enumerate() {
        let pivot = v.flat_world(v3(0.0, 1.3, along));
        let (want, _) = yaw_pitch_to(pivot, v.target);
        let has = if n == 0 { v.turret_yaw } else { v.turret2_yaw };
        assert!(wrap_angle(want - has).abs() < 0.01, "Turm {n} zielt daneben: {want} statt {has}");
    }
    let id = captain.id;
    let mut salvo = |w: &mut World, wait: usize| {
        captain.run(w, wait);
        let count = |w: &World| w.events.iter().filter(|e| e.kind == EV_SHOT && e.a == id).count();
        let before = count(w);
        captain.cmd.shot += 1;
        captain.run(w, 1);
        count(w) - before
    };
    assert_eq!(salvo(&mut w, 0), 2, "beide Türme feuern zusammen");
    assert_eq!(salvo(&mut w, 30), 0, "erst nach dem Nachladen wieder");
    assert_eq!(salvo(&mut w, 30 * vehicles::CRUISER_RELOAD as usize), 2);
}

#[test]
fn cruiser_shells_fly_in_an_arc_and_one_turret_fires_where_the_other_cannot_reach() {
    // (Ziel vom Schiff aus, Türme, die hinkommen): seitlich beide, voraus nur der vordere, achteraus nur der hintere.
    for (x, z, guns) in [(-260.0f32, -40.0f32, 2usize), (0.0, -170.0, 1), (0.0, 110.0, 1)] {
        let mut w = world(quiet());
        let k = cruiser(&w);
        let mut captain = Pilot::join(&mut w, "K", Class::Rifle);
        let helm = w.vehicles[k].flat_world(vehicles::CRUISER_HELM);
        captain.place(&mut w, helm.x, helm.z);
        captain.cmd.use_ += 1;
        captain.run(&mut w, 1);
        let v = &w.vehicles[k];
        let eye = v.pos.add(v3(0.0, vehicles::CRUISER_EYE, 0.0));
        (captain.cmd.yaw, captain.cmd.pitch) = yaw_pitch_to(eye, v.flat_world(v3(x, -v.pos.y, z)));
        captain.run(&mut w, 30 * 8);
        let target = w.vehicles[k].target;
        let (want, _) = yaw_pitch_to(w.vehicles[k].flat_world(v3(0.0, 1.3, vehicles::CRUISER_TURRETS[1])), target);
        let off = wrap_angle(want - w.vehicles[k].turret2_yaw).abs();
        assert!(off < 0.02, "der hintere Turm dreht ringsum, nach ({x}, {z}) fehlen {off}");
        captain.cmd.shot += 1;
        captain.run(&mut w, 2);
        let shells = |w: &World| w.devices.iter().filter(|d| d.kind == gear::DEV_SHELL).map(|d| d.pos).collect::<Vec<_>>();
        let start = shells(&w);
        assert_eq!(start.len(), guns, "Türme nach ({x}, {z})");
        for p in &start {
            let away = vehicles::CRUISER_TURRETS.map(|along| p.sub(w.vehicles[k].flat_world(v3(0.0, 1.3, along))).len());
            let away = away[0].min(away[1]);
            assert!(away >= vehicles::CRUISER_BARREL - 0.1, "Granate beginnt {away:.1} m vom Drehpunkt, also noch im Turm");
        }
        let (mut top, mut ticks, mut hits) = (start[0].y, 0, vec![]);
        while !shells(&w).is_empty() {
            top = shells(&w).iter().fold(top, |t, p| t.max(p.y));
            captain.run(&mut w, 1);
            ticks += 1;
            hits.extend(w.events.iter().filter(|e| e.tick == w.tick && e.kind == EV_EXPLOSION).map(|e| (e.to, e.b)));
            assert!(ticks < 30 * 10, "schlägt nie ein");
        }
        println!("Schiffsgranate: Ziel {target:?}, {ticks} Takte, Scheitel {top:.1} m, Einschläge {hits:?}");
        assert!(hits.len() == guns && hits.iter().all(|h| h.0.sub(target).len() < x.hypot(z) * vehicles::CRUISER_SPREAD + 4.0), "daneben: {hits:?} statt {target:?}");
        assert!(hits.iter().all(|h| h.1 == vehicles::SHOT_NAVAL), "Einschläge als Schiffsgranaten gekennzeichnet");
        assert!(ticks > 20, "kein Lichtstrahl mehr");
        if x != 0.0 {
            assert!(top > start[0].y.max(target.y) + 4.0, "kein Bogen: Scheitel {top}");
        }
    }
}

/// Der hintere Turm kommt von genau voraus zurück in seinen Bereich: Er feuert erst, wenn das Rohr selbst darin steht.
#[test]
fn cruiser_rear_turret_never_fires_through_its_own_ship() {
    let mut w = world(quiet());
    let k = cruiser(&w);
    let mut captain = Pilot::join(&mut w, "K", Class::Rifle);
    let helm = w.vehicles[k].flat_world(vehicles::CRUISER_HELM);
    captain.place(&mut w, helm.x, helm.z);
    captain.cmd.use_ += 1;
    captain.run(&mut w, 1);
    let aim = |w: &World, captain: &mut Pilot, x: f32, z: f32| {
        let v = &w.vehicles[k];
        let eye = v.pos.add(v3(0.0, vehicles::CRUISER_EYE, 0.0));
        (captain.cmd.yaw, captain.cmd.pitch) = yaw_pitch_to(eye, v.flat_world(v3(x, -v.pos.y, z)));
    };
    let off = |w: &World| wrap_angle(w.vehicles[k].turret2_yaw - w.vehicles[k].yaw - std::f32::consts::PI).abs();
    aim(&w, &mut captain, 0.0, -170.0);
    captain.run(&mut w, 30 * 8);
    assert!(off(&w) > vehicles::CRUISER_ARC + 0.4, "der Turm zeigt nach vorn");
    // Ziel knapp innerhalb des erlaubten Winkels
    let bow = std::f32::consts::PI - vehicles::CRUISER_ARC + 0.02;
    aim(&w, &mut captain, -170.0 * bow.sin(), vehicles::CRUISER_TURRETS[1] - 170.0 * bow.cos());
    for _ in 0..30 * 6 {
        captain.cmd.shot += 1;
        captain.run(&mut w, 1);
        let shells = w.devices.iter().filter(|d| d.kind == gear::DEV_SHELL).count();
        if shells > 0 {
            assert_eq!(shells, 2, "beide Türme erreichen das Ziel");
            assert!(off(&w) <= vehicles::CRUISER_ARC + 0.002, "Schuss bei {} rad", off(&w));
            return;
        }
    }
    panic!("kein Schuss");
}

/// Streuung einer Salve: nie außerhalb des Kreises, gleichmäßig verteilt und je Turm verschieden.
#[test]
fn cruiser_salvos_scatter_more_the_farther_they_fly() {
    let mut w = world(quiet());
    let k = cruiser(&w);
    let mut captain = Pilot::join(&mut w, "K", Class::Rifle);
    let helm = w.vehicles[k].flat_world(vehicles::CRUISER_HELM);
    captain.place(&mut w, helm.x, helm.z);
    captain.cmd.use_ += 1;
    captain.run(&mut w, 1);
    let mut before = 0.0;
    for (far, lob) in [(100.0f32, true), (250.0, true), (250.0, false)] {
        // Quer übers offene Wasser, wo beide Türme hinkommen
        let eye = w.vehicles[k].pos.add(v3(0.0, vehicles::CRUISER_EYE, 0.0));
        let aim = w.vehicles[k].flat_world(v3(-far, -w.vehicles[k].pos.y, 0.0));
        (captain.cmd.yaw, captain.cmd.pitch) = yaw_pitch_to(eye, aim);
        captain.cmd.buttons = if lob { BTN_UP } else { 0 };
        if lob {
            captain.cmd.pitch = vehicles::CRUISER_LOOK.0 + (far - vehicles::LOB_NEAR) / (vehicles::LOB_FAR - vehicles::LOB_NEAR) * (vehicles::CRUISER_LOOK.1 - vehicles::CRUISER_LOOK.0);
        }
        captain.run(&mut w, 30 * 9);
        let target = w.vehicles[k].target;
        let mut off = vec![];
        for _ in 0..25 {
            w.vehicles[k].cooldown = 0.0;
            captain.cmd.shot += 1;
            captain.run(&mut w, 2);
            // Ereignisse verfallen nach drei Takten, die beiden Granaten landen aber nicht zugleich.
            let mut salvo: Vec<f32> = vec![];
            while w.devices.iter().any(|d| d.kind == gear::DEV_SHELL) {
                captain.run(&mut w, 1);
                salvo.extend(w.events.iter().filter(|e| e.tick == w.tick && e.kind == EV_EXPLOSION).map(|e| e.to.sub(target).len_xz()));
            }
            assert_eq!(salvo.len(), 2, "beide Türme");
            assert!((salvo[0] - salvo[1]).abs() > 0.001, "jede Granate streut für sich");
            off.extend(salvo);
        }
        let (mean, most) = (off.iter().sum::<f32>() / off.len() as f32, off.iter().fold(0.0f32, |a, b| a.max(*b)));
        println!("Streuung {far} m, Bogen {lob}: im Mittel {mean:.1} m, höchstens {most:.1} m");
        assert!(most < far * vehicles::CRUISER_SPREAD * 1.1 + 1.0, "{far} m: {most} m daneben");
        assert!(mean > far * vehicles::CRUISER_SPREAD * 0.45, "{far} m: streut kaum, {mean} m");
        assert!(mean > before * 0.8, "weiter weg streut es mehr");
        before = mean;
    }
}

/// Auch an Hängen, Mauern und Häusern schlägt jede Granate in dem Kreis ein, den die Zielkarte zeigt.
#[test]
fn cruiser_shells_land_inside_the_circle_on_any_ground() {
    let mut slowest = 0.0f32;
    for map in ["coast", "insel"] {
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        let k = cruiser(&w);
        let mut captain = Pilot::join(&mut w, "K", Class::Rifle);
        let helm = w.vehicles[k].flat_world(vehicles::CRUISER_HELM);
        captain.place(&mut w, helm.x, helm.z);
        captain.cmd.use_ += 1;
        captain.run(&mut w, 1);
        let (mut shells, mut land, mut far_out, mut sum) = (0, 0, 0.0f32, 0.0);
        for n in 0..160 {
            let lob = n % 2 == 0;
            captain.cmd.buttons = if lob { BTN_UP } else { 0 };
            captain.cmd.yaw = n as f32 * 0.39;
            captain.cmd.pitch = if lob { -0.5 + (n % 13) as f32 * 0.035 } else { -0.13 + (n % 17) as f32 * 0.008 };
            captain.run(&mut w, 2);
            // Türme gleich in die Richtung stellen, statt sie jedes Mal drehen zu lassen
            for _ in 0..240 {
                w.aim_cruiser(k);
            }
            w.vehicles[k].cooldown = 0.0;
            captain.cmd.shot += 1;
            let clock = std::time::Instant::now();
            captain.run(&mut w, 1);
            slowest = slowest.max(clock.elapsed().as_secs_f32() * 1000.0);
            let circles: Vec<(V3, f32)> = w.events.iter().filter(|e| e.tick == w.tick && e.kind == EV_SHOT && e.b == vehicles::SHOT_NAVAL).map(|e| (e.to, e.to.sub(e.from).len_xz() * vehicles::CRUISER_SPREAD)).collect();
            while w.devices.iter().any(|d| d.kind == gear::DEV_SHELL) {
                captain.run(&mut w, 1);
                for e in w.events.iter().filter(|e| e.tick == w.tick && e.kind == EV_EXPLOSION && e.b == vehicles::SHOT_NAVAL) {
                    let over = circles.iter().map(|(at, r)| e.to.sub(*at).len_xz() - r).fold(f32::MAX, f32::min);
                    let share = circles.iter().map(|(at, r)| e.to.sub(*at).len_xz() / r).fold(f32::MAX, f32::min);
                    shells += 1;
                    land += (e.to.y > 0.5) as i32;
                    sum += share;
                    far_out = far_out.max(over);
                }
            }
            w.level.rebuild();
        }
        println!("Streukreis {map}: {shells} Granaten, {land} an Land, höchstens {far_out:.2} m außerhalb, im Mittel bei {:.2} des Radius", sum / shells as f32);
        assert!(shells > 100 && land > 30, "{map}: nur {shells} Granaten, {land} an Land");
        assert!(far_out < 0.8, "{map}: {far_out} m außerhalb des Kreises");
        assert!(sum / shells as f32 > 0.4, "{map}: streut kaum");
    }
    println!("Streukreis: langsamster Takt beim Schuss {slowest:.2} ms");
}

#[test]
fn a_sailing_cruiser_takes_along_who_hangs_on_its_ladder() {
    let mut w = world(quiet());
    let k = cruiser(&w);
    let mut captain = Pilot::join(&mut w, "K", Class::Rifle);
    let swimmer = Pilot::join(&mut w, "S", Class::Rifle);
    let helm = w.vehicles[k].flat_world(vehicles::CRUISER_HELM);
    captain.place(&mut w, helm.x, helm.z);
    captain.cmd.use_ += 1;
    captain.run(&mut w, 1);
    // Steuerbord an der Leiter achtern, die Füße auf halber Höhe.
    let ladder = v3(8.42, 0.0, vehicles::CRUISER_HALF_LEN * 0.6);
    let i = swimmer.i(&w);
    let at = w.vehicles[k].flat_world(ladder);
    (w.soldiers[i].pos, w.soldiers[i].vy) = (v3(at.x, 1.0, at.z), 0.0);
    captain.cmd.buttons = BTN_FWD | BTN_LEFT;
    captain.run(&mut w, 30 * 12);
    let v = &w.vehicles[k];
    assert!((v.pos.x - v.home.x).hypot(v.pos.z - v.home.z) > 5.0, "der Kreuzer ist gefahren");
    let (want, pos) = (v.flat_world(ladder), swimmer.me(&w).pos);
    assert!((pos.x - want.x).hypot(pos.z - want.z) < 0.05 && pos.y == 1.0, "hängt bei {pos:?} statt {want:?}");
}

#[test]
fn the_target_map_lobs_shells_onto_spots_the_captain_cannot_see() {
    let mut w = world(quiet());
    let k = cruiser(&w);
    let mut captain = Pilot::join(&mut w, "K", Class::Rifle);
    let helm = w.vehicles[k].flat_world(vehicles::CRUISER_HELM);
    captain.place(&mut w, helm.x, helm.z);
    captain.cmd.use_ += 1;
    captain.run(&mut w, 1);
    captain.cmd.buttons = BTN_UP;
    let (mut hidden, mut hit, mut widest) = (0, 0, 0.0f32);
    for far in [240.0f32, 280.0, 320.0, 360.0, 400.0] {
        for turn in [-0.5f32, -0.25, 0.0, 0.25] {
            let v = &w.vehicles[k];
            let eye = v.pos.add(v3(0.0, vehicles::CRUISER_EYE, 0.0));
            captain.cmd.yaw = turn;
            captain.cmd.pitch = vehicles::CRUISER_LOOK.0 + (far - vehicles::LOB_NEAR) / (vehicles::LOB_FAR - vehicles::LOB_NEAR) * (vehicles::CRUISER_LOOK.1 - vehicles::CRUISER_LOOK.0);
            captain.run(&mut w, 30 * 7);
            let target = w.vehicles[k].target;
            assert!((target.sub(eye).len_xz() - far).abs() < 0.5, "Entfernung {} statt {far}", target.sub(eye).len_xz());
            let way = target.sub(eye);
            // Nur Stellen, die der Blick vom Schiff nicht erreicht.
            if w.level.raycast(eye, way.norm(), way.len()) > way.len() - 10.0 {
                continue;
            }
            hidden += 1;
            let since = w.tick;
            captain.cmd.shot += 1;
            // Ereignisse verfallen nach kurzer Zeit, deshalb während des Flugs nachsehen.
            let mut near = f32::MAX;
            for _ in 0..30 * vehicles::CRUISER_RELOAD as usize {
                captain.run(&mut w, 1);
                near = w.events.iter().filter(|e| e.tick > since && e.kind == EV_EXPLOSION && e.b == vehicles::SHOT_NAVAL).map(|e| e.to.sub(target).len()).fold(near, f32::min);
            }
            assert!(near < f32::MAX, "kein Einschlag bei {far} m");
            println!("Zielkarte {far} m, {turn}: {near:.1} m daneben");
            // Im Streukreis, aber nicht immer genau in der Mitte.
            hit += (near < far * vehicles::CRUISER_SPREAD + 3.0) as i32;
            widest = widest.max(near);
        }
    }
    println!("Zielkarte: {hit} von {hidden} verdeckten Stellen getroffen");
    assert!(widest > 2.0, "keine Streuung: höchstens {widest} m daneben");
    assert!(hidden >= 4 && hit * 4 >= hidden * 3, "nur {hit} von {hidden} verdeckten Stellen getroffen");
}

#[test]
fn ship_spawns_follow_the_cruiser() {
    let mut w = world(quiet());
    let k = cruiser(&w);
    let home = w.vehicles[k].home;
    let spot = Spot { stage: 0, x: home.x - 6.0, y: f32::NAN, z: home.z, yaw: 0.0, second_base: true, lookout: false };
    assert_eq!(w.ship_spot(spot).map(|s| (s.x, s.z)), Some((spot.x, spot.z)));
    w.vehicles[k].pos.x += 30.0;
    let moved = w.ship_spot(spot).unwrap();
    assert!((moved.x - (spot.x + 30.0)).abs() < 0.01 && moved.y == w.level.decks[w.vehicles[k].deck.unwrap()].y);
    w.destroy_vehicle(k);
    assert!(w.ship_spot(spot).is_none(), "versenkt: kein Platz an Deck");
    let land = Spot { x: 0.0, z: 0.0, ..spot };
    assert!(w.ship_spot(land).is_some());
}

#[test]
fn a_sunk_cruiser_respawns_on_its_own_deck_and_nobody_spawns_in_the_sea() {
    let mut w = world(quiet());
    let k = cruiser(&w);
    let d = w.vehicles[k].deck;
    let p = Pilot::join(&mut w, "S", Class::Rifle);
    let i = p.i(&w);
    // Weit weg gefahren und versenkt: Beim Neuerscheinen gehört ihm dasselbe Deck, am Liegeplatz.
    w.vehicles[k].pos.x += 200.0;
    w.level.decks[d.unwrap()].x += 200.0;
    w.destroy_vehicle(k);
    let home = w.vehicles[k].home;
    let spot = Spot { stage: 0, x: home.x - 6.0, y: f32::NAN, z: home.z, yaw: 0.0, second_base: true, lookout: false };
    w.spawn_at(i, vec![spot]);
    let pos = p.me(&w).pos;
    // Der Träger ist ein festes Deck im Meer, er zählt als Boden.
    assert!(!w.on_ship(Spot { x: pos.x, z: pos.z, ..spot }) && w.level.height(pos.x, pos.z) > 0.0, "Schiff versenkt: Einstieg an Land oder auf dem Träger, nicht im Meer");
    w.reset_vehicle(k);
    assert_eq!(w.vehicles[k].deck, d, "eigenes Deck behalten");
    let deck = w.level.decks[d.unwrap()];
    assert!(deck.active && (deck.x - home.x).abs() < 0.01 && (deck.z - home.z).abs() < 0.01, "Deck wieder am Liegeplatz");
}

#[test]
fn island_attackers_start_on_the_carrier_or_a_cruiser() {
    let mut w = world(Config { capture_secs: 1.0, rotation: on("insel", false), ..quiet() });
    let carrier = *w.level.decks.iter().find(|d| d.hull && d.bow == 0.0).expect("Die Insel hat einen Träger");
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    assert_eq!(w.rally_groups(TEAM_PLAYERS).iter().map(|g| g.0).collect::<Vec<_>>(), vec![SPAWN_BASE, SPAWN_SECOND_BASE]);
    assert!(p.me(&w).pos.y == 2.8, "Start an Deck: {:?}", p.me(&w).pos);
    for (choice, on_carrier) in [(SPAWN_BASE, true), (SPAWN_SECOND_BASE, false)] {
        let i = p.i(&w);
        w.kill(i, 0);
        p.cmd.confirm = p.cmd.confirm.wrapping_add(1);
        p.cmd.spawn = choice;
        p.run(&mut w, 30 * 7);
        let me = p.me(&w);
        assert!(me.alive && me.pos.y == 2.8, "nicht an Deck: {:?}", me.pos);
        assert_eq!(carrier.contains(me.pos.x, me.pos.z, 0.0), on_carrier, "{choice}");
    }
}

#[test]
fn every_sunk_cruiser_comes_back_although_boats_and_guns_lie_at_its_berth() {
    for map in ["coast", "insel"] {
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let ships: Vec<usize> = (0..w.vehicles.len()).filter(|k| w.vehicles[*k].kind == vehicles::KIND_CRUISER).collect();
        assert!(!ships.is_empty(), "{map}");
        for &k in &ships {
            w.destroy_vehicle(k);
        }
        // Versenkte Kreuzer warten ihre Zeit ab (respawn_secs), dann nur noch auf den freien Liegeplatz.
        p.run(&mut w, (vehicles::respawn_secs(vehicles::KIND_CRUISER) as usize + 3) * TICK_RATE as usize);
        for &k in &ships {
            let h = w.vehicles[k].home;
            let near: Vec<_> = w.vehicles.iter().enumerate().filter(|(n, o)| *n != k && o.alive && (o.pos.x - h.x).hypot(o.pos.z - h.z) < 40.0).map(|(n, o)| (n, o.kind, o.pos)).collect();
            assert!(w.vehicles[k].alive, "{map}: Kreuzer {k} wartet auf seinen Liegeplatz, nah: {near:?}, rt {}", w.vehicles[k].respawn_t);
        }
    }
}

#[test]
fn guns_on_a_cruiser_sail_and_sink_with_it() {
    let mut w = world(quiet());
    let k = cruiser(&w);
    // Keine Karte stellt noch feste Geschütze auf einen Kreuzer, möglich bleibt es.
    for (kind, along) in [(vehicles::KIND_CANNON, -5.0), (vehicles::KIND_AA, 5.0)] {
        let spare = w.vehicles.iter().find(|v| v.kind == kind).unwrap().home;
        let at = w.vehicles[k].flat_world(v3(6.0, 0.0, along));
        let gun = vehicles::Vehicle::new(VehicleSpot { x: at.x, z: at.z, ..spare }, &w.level);
        w.vehicles.push(gun);
    }
    let guns: Vec<usize> = (0..w.vehicles.len()).filter(|g| w.deck_carrier(*g) == Some(k)).collect();
    assert_eq!(guns.len(), 2, "Festgeschütz und Flak an Deck");
    // Lage jedes Geschützes im Schiff vor der Fahrt.
    let local: Vec<(f32, f32, f32)> = guns.iter().map(|g| {
        let (gun, ship) = (&w.vehicles[*g], &w.vehicles[k]);
        let (s, c) = ship.yaw.sin_cos();
        let (dx, dz) = (gun.pos.x - ship.pos.x, gun.pos.z - ship.pos.z);
        (c * dx - s * dz, s * dx + c * dz, gun.yaw - ship.yaw)
    }).collect();
    let mut captain = Pilot::join(&mut w, "K", Class::Rifle);
    let helm = w.vehicles[k].flat_world(vehicles::CRUISER_HELM);
    captain.place(&mut w, helm.x, helm.z);
    captain.cmd.use_ += 1;
    captain.run(&mut w, 1);
    captain.cmd.buttons = BTN_FWD | BTN_LEFT;
    captain.run(&mut w, 30 * 12);
    let ship = &w.vehicles[k];
    assert!((ship.pos.x - ship.home.x).hypot(ship.pos.z - ship.home.z) > 5.0, "der Kreuzer ist gefahren");
    for (g, (u, v, turn)) in guns.iter().zip(&local) {
        let gun = &w.vehicles[*g];
        let (s, c) = ship.yaw.sin_cos();
        let (dx, dz) = (gun.pos.x - ship.pos.x, gun.pos.z - ship.pos.z);
        assert!((c * dx - s * dz - u).abs() < 0.01 && (s * dx + c * dz - v).abs() < 0.01, "Geschütz {g} bleibt an seinem Platz an Deck");
        assert!((gun.yaw - ship.yaw - turn).abs() < 0.001, "Geschütz {g} dreht mit");
        assert_eq!(gun.pos.y, 2.8);
    }
    // Versenkt: Die Geschütze gehen mit unter und kommen mit dem Schiff wieder.
    w.destroy_vehicle(k);
    captain.run(&mut w, 2);
    assert!(guns.iter().all(|g| !w.vehicles[*g].alive));
    captain.run(&mut w, (vehicles::respawn_secs(vehicles::KIND_CRUISER) as usize + 3) * TICK_RATE as usize);
    assert!(w.vehicles[k].alive && guns.iter().all(|g| w.vehicles[*g].alive), "alles wieder da");
}

#[test]
fn direct_hits_spare_own_vehicles_and_bullets_bounce_off_the_cruiser() {
    let mut w = world(quiet());
    let p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = cruiser(&w);
    let full = w.vehicles[k].hp;
    w.vehicles[k].crew_side = Some(p.me(&w).team);
    w.hit_vehicle(k, 500.0, combat::Damage::Shell, p.id, w.vehicles[k].pos);
    assert_eq!(w.vehicles[k].hp, full, "Kreuzer der eigenen Leute, auch verlassen");
    let bot = add_bot_at(&mut w, 0.0, 0.0);
    let id = w.soldiers[bot].id;
    w.hit_vehicle(k, 500.0, combat::Damage::Bullet, id, w.vehicles[k].pos);
    assert_eq!(w.vehicles[k].hp, full, "Kugeln prallen ab");
    w.hit_vehicle(k, 500.0, combat::Damage::Shell, id, w.vehicles[k].pos);
    assert_eq!(w.vehicles[k].hp, full - 500.0, "Granaten der Gegner treffen");
}

#[test]
fn a_bot_pilot_takes_off_and_bombs_the_attackers_ships() {
    for k in [0usize, 1] {
        let mut w = world(Config { rotation: on("insel", false), difficulty: NORMAL, ..quiet() });
        w.add_human("Zuschauer", Class::Rifle).unwrap();
        let plane = w.vehicles.iter().enumerate().filter(|(_, v)| v.home.needs == Some(4) && v.kind == vehicles::KIND_PLANE).nth(k).unwrap().0;
        let home = w.vehicles[plane].home;
        let bot = add_bot_at(&mut w, home.x, home.z);
        assert!(w.board_vehicle(bot, plane), "Bot steigt in den roten Jäger");
        let ground = home_height(&w, plane);
        let before: Vec<f32> = w.vehicles.iter().map(|v| v.hp).collect();
        let mut highest = 0.0f32;
        for _ in 0..30 * 70 {
            w.step();
            let v = &w.vehicles[plane];
            assert!(v.alive, "roter Jäger {k} abgestürzt bei {:?}", v.pos);
            highest = highest.max(v.pos.y - ground);
            if v.bombs == 0 {
                break;
            }
        }
        let v = &w.vehicles[plane];
        assert!(highest > 25.0, "roter Jäger {k} steigt nicht: höchstens {highest} m");
        assert!(v.bombs < 5, "roter Jäger {k} wirft keine Bomben auf die Schiffe");
        assert_eq!(w.soldiers[bot].vehicle.map(|seat| seat.0), Some(plane));
        for _ in 0..30 * 4 {
            w.step(); // letzte Bombe fallen lassen
        }
        let hit = w.vehicles.iter().zip(&before).enumerate().any(|(n, (v, hp))| !w.home_of(TEAM_BOTS, n) && (v.hp < *hp || !v.alive));
        assert!(hit, "roter Jäger {k}: keine Bombe hat ein Fahrzeug der Spieler getroffen");
    }
}

const MAP_IDS: [&str; 12] = ["coast", "flusstal", "flugplatz", "silo", "stadt", "insel", "hafen", "oelfeld", "polar", "staudamm", "dschungel", "bunker"];

#[test]
fn nobody_walks_into_fixed_guns_but_everybody_can_man_them() {
    for map in MAP_IDS {
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let i = p.i(&w);
        for k in (0..w.vehicles.len()).filter(|k| vehicles::fixed_gun(w.vehicles[*k].kind)).collect::<Vec<_>>() {
            let (at, kind) = (w.vehicles[k].pos, w.vehicles[k].kind);
            let half = crate::level::footprint_parts(kind)[0][2];
            let yaw = w.vehicles[k].yaw;
            // Schub aus dem Geschütz, etwas kleiner als der Körper: Berühren ist erlaubt.
            let gun = w.vehicles[k].footprint();
            let inside = |s: V3| gun.push(s.x, s.z, s.y, BODY_HALF - 0.05).is_some();
            // Aus acht Richtungen darauf zulaufen, auf der Höhe, auf der das Geschütz steht.
            let mut tried = 0;
            for n in 0..8 {
                let a = n as f32 * std::f32::consts::FRAC_PI_4;
                let from = v3(at.x + a.sin() * (half + 0.4) * 1.45, at.y, at.z + a.cos() * (half + 0.4) * 1.45);
                if w.level.overlaps_at(from.x, from.z, from.y, BODY_HALF) || inside(from) {
                    continue;
                }
                tried += 1;
                w.soldiers[i].pos = from;
                w.soldiers[i].vy = 0.0;
                p.cmd.yaw = a;
                p.cmd.buttons = BTN_FWD;
                for _ in 0..45 {
                    p.run(&mut w, 1);
                    let s = p.me(&w).pos;
                    assert!(!inside(s), "{map}, Geschütz {kind}, Richtung {n}: steht im Geschütz, {s:?} bei {at:?}");
                }
            }
            assert!(tried >= 2, "{map}, Geschütz {kind} bei {at:?}: nur {tried} Richtungen frei");
            p.cmd.buttons = 0;
            // Dicht dahinter steigt man noch ein.
            let back = half + 0.45;
            w.soldiers[i].pos = v3(at.x + yaw.sin() * back, at.y, at.z + yaw.cos() * back);
            assert!(w.board_vehicle(i, k), "{map}: Einsteigen {kind} bei {at:?}");
            assert!(w.exit_vehicle(i), "{map}: Aussteigen {kind} bei {at:?}");
            let s = p.me(&w).pos;
            assert!(w.vehicles[k].footprint().push(s.x, s.z, s.y, BODY_HALF).is_none(), "{map}: Aussteigen {kind} bei {at:?}");
        }
    }
}

/// Wo man um ein Geschütz herum laufen konnte, kommt man auch mit seiner Kollision noch hin.
#[test]
fn fixed_guns_block_no_passage() {
    const CELL: f32 = 0.1;
    const N: usize = 121;
    let mut shut = vec![];
    for map in MAP_IDS {
        let w = world(Config { rotation: on(map, false), ..quiet() });
        for v in w.vehicles.iter().filter(|v| vehicles::fixed_gun(v.kind)) {
            let feet = v.home.floor.unwrap_or(w.level.height(v.pos.x, v.pos.z));
            let at = |c: usize| (v.pos.x + ((c % N) as f32 - 60.0) * CELL, v.pos.z + ((c / N) as f32 - 60.0) * CELL);
            let open: Vec<bool> = (0..N * N).map(|c| !w.level.overlaps_at(at(c).0, at(c).1, feet, BODY_HALF)).collect();
            let free: Vec<bool> = (0..N * N).map(|c| open[c] && v.footprint().push(at(c).0, at(c).1, feet, BODY_HALF).is_none()).collect();
            let areas = |ok: &[bool]| {
                let mut area = vec![0usize; N * N];
                let mut next = 0;
                for start in 0..N * N {
                    if !ok[start] || area[start] != 0 {
                        continue;
                    }
                    next += 1;
                    let mut todo = vec![start];
                    area[start] = next;
                    while let Some(c) = todo.pop() {
                        let (x, z) = (c % N, c / N);
                        for (go, n) in [(x > 0, c.wrapping_sub(1)), (x < N - 1, c + 1), (z > 0, c.wrapping_sub(N)), (z < N - 1, c + N)] {
                            if go && ok[n] && area[n] == 0 {
                                area[n] = next;
                                todo.push(n);
                            }
                        }
                    }
                }
                area
            };
            let (before, after) = (areas(&open), areas(&free));
            // Je früherem Gebiet: alles außer dem größten Rest ist abgeschnitten.
            for old in 1..=before.iter().copied().max().unwrap_or(0) {
                let mut parts = std::collections::HashMap::new();
                for c in (0..N * N).filter(|c| before[*c] == old && after[*c] != 0) {
                    *parts.entry(after[c]).or_insert(0usize) += 1;
                }
                let cut = parts.values().sum::<usize>() - parts.values().copied().max().unwrap_or(0);
                // Der Zipfel zwischen MG und Sandsäcken (höchstens 0,41 m²) ist eine Sackgasse, kein Weg.
                if cut as f32 * CELL * CELL > 0.5 {
                    shut.push(format!("{map}: Geschütz {} bei {:.1} {:.1} schneidet {:.2} m² ab", v.kind, v.pos.x, v.pos.z, cut as f32 * CELL * CELL));
                }
            }
        }
    }
    assert!(shut.is_empty(), "{}", shut.join("\n"));
}

#[test]
fn a_destroyed_tank_lies_as_a_solid_wreck_for_ten_seconds() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_TANK).unwrap();
    let at = w.vehicles[k].pos;
    w.destroy_vehicle(k);
    assert!(!w.vehicles[k].alive && w.vehicles[k].solid());
    // Wer aufs Wrack zuläuft, kommt nicht hinein, und einsteigen geht nicht.
    p.place(&mut w, at.x + 7.0, at.z);
    p.cmd.yaw = std::f32::consts::FRAC_PI_2; // nach -x, aufs Wrack zu
    p.cmd.buttons = BTN_FWD;
    for _ in 0..30 * 3 {
        p.run(&mut w, 1);
        let s = w.soldiers[p.i(&w)].pos;
        assert!(w.vehicles[k].footprint().push(s.x, s.z, s.y, 0.0).is_none(), "läuft ins Wrack: {s:?}");
    }
    let stop = w.soldiers[p.i(&w)].pos;
    assert!(stop.x > at.x + 1.0, "kein Hindernis: {stop:?}");
    p.cmd.buttons = 0;
    assert!(!w.board_vehicle(p.i(&w), k), "ins Wrack steigt man nicht ein");
    // Kugeln bleiben im Wrack hängen, ohne Schaden zu machen.
    let from = at.add(v3(0.0, 1.2, 12.0));
    let shot = combat::Shot { shooter: 0, team: TEAM_BOTS, origin: from, dir: at.add(v3(0.0, 1.2, 0.0)).sub(from).norm(), range: 30.0, damage: 10.0, rewind: 0.0, vehicle_damage: 100.0, kind: combat::Damage::Shell };
    let (_, dist) = w.trace(&shot);
    assert!(dist < 12.0, "Wrack deckt nicht: {dist}");
    for _ in 0..(30.0 * vehicles::WRECK_TIME) as usize + 2 {
        w.step();
    }
    assert!(!w.vehicles[k].alive && !w.vehicles[k].solid(), "nach zehn Sekunden ist das Wrack weg");
}

#[test]
fn a_half_taken_objective_falls_back_to_neutral_not_to_red() {
    let mut w = world(quiet());
    let _p = Pilot::join(&mut w, "A", Class::Rifle);
    past_the_beach(&mut w);
    // Über die Mitte hinaus erobert, dann verlassen: sinkt nur bis neutral.
    w.round.progress[0] = 0.8;
    for _ in 0..30 * 30 {
        w.step();
    }
    assert!((w.round.progress[0] - round::NEUTRAL).abs() < 1e-4, "{}", w.round.progress[0]);
    assert!(!w.round.owns(TEAM_PLAYERS, 0));
    // Noch nicht neutral: fällt ganz an Rot zurück.
    (w.round.owner[0], w.round.progress[0]) = (TEAM_BOTS, 0.3);
    for _ in 0..30 * 20 {
        w.step();
    }
    assert_eq!(w.round.progress[0], 0.0);
}

#[test]
fn the_grass_strip_fighters_change_hands_with_objective_e() {
    let mut w = world(Config { rotation: on("insel", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let plane = w.vehicles.iter().position(|v| v.home.needs == Some(4) && v.kind == vehicles::KIND_PLANE).unwrap();
    let home = w.vehicles[plane].home;
    let bot = add_bot_at(&mut w, home.x + 3.0, home.z);
    assert_eq!(w.vehicle_side(plane), TEAM_BOTS);
    p.place(&mut w, home.x - 3.0, home.z);
    assert!(!w.board_vehicle(p.i(&w), plane), "solange Rot E hält, ist der Jäger gesperrt");
    // Neutral: gehört keinem Bot mehr.
    (w.round.owner[4], w.round.progress[4]) = (TEAM_NONE, 0.7);
    assert!(!w.home_of(TEAM_BOTS, plane));
    assert!(!w.board_vehicle(bot, plane), "neutral steigt kein Bot ein");
    assert_eq!(w.vehicle_side(plane), TEAM_NONE, "neutral gehört der Jäger keiner Seite");
    assert!(!w.board_vehicle(p.i(&w), plane), "neutral steigt auch kein Spieler ein");
    // Erobert: Spieler fliegen ihn.
    take(&mut w, 4);
    assert_eq!(w.vehicle_side(plane), TEAM_PLAYERS);
    assert!(w.board_vehicle(p.i(&w), plane), "nach der Einnahme gehört der Jäger den Spielern");
}

#[test]
fn an_abandoned_half_lost_objective_returns_to_neutral() {
    let mut w = world(Config { rotation: on("hafen", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    take(&mut w, 0);
    take(&mut w, 1);
    // Noch über der Mitte gehört es weiter Blau und füllt sich wieder.
    w.round.progress[1] = 0.6;
    p.run(&mut w, 30 * 20);
    assert!(w.round.owns(TEAM_PLAYERS, 1) && w.round.progress[1] == 1.0);
    w.round.progress[1] = 0.2;
    p.run(&mut w, 30 * 20);
    assert!((w.round.progress[1] - round::NEUTRAL).abs() < 1e-3, "{}", w.round.progress[1]);
    assert!(w.round.owns(TEAM_NONE, 1));
}

#[test]
fn every_plane_takes_off_straight_ahead_on_every_map() {
    for map in ["coast", "insel", "flugplatz"] {
        for back in [false, true] {
            let first = world(Config { rotation: on(map, back), ..quiet() });
            for k in (0..first.vehicles.len()).filter(|k| first.vehicles[*k].kind == vehicles::KIND_PLANE && first.vehicles[*k].alive) {
                let mut w = world(Config { rotation: on(map, back), ..quiet() });
                let mut p = Pilot::join(&mut w, "A", Class::Rifle);
                let home = w.vehicles[k].home;
                if let Some(goal) = home.needs {
                    take(&mut w, goal);
                }
                p.place(&mut w, home.x, home.z + 3.0);
                let i = p.i(&w);
                w.soldiers[i].pos = w.vehicles[k].pos;
                assert!(w.board_vehicle(i, k), "{map} {back} {k}: besteigen");
                (p.cmd.yaw, p.cmd.pitch, p.cmd.buttons) = (home.yaw, 0.0, BTN_FWD);
                for t in 0..210 {
                    if t > 45 {
                        p.cmd.pitch = 0.3;
                    }
                    p.run(&mut w, 1);
                }
                let v = &w.vehicles[k];
                assert!(v.alive && v.occupied() && v.pos.y > home_height(&w, k) + 6.0, "{map} {back} {k} von {:?}: {:?}", (home.x, home.z), v.pos);
            }
        }
    }
}

#[test]
fn a_fighter_is_hit_on_its_wings_and_loses_them_on_a_wall() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_PLANE);
    (w.vehicles[k].pos, w.vehicles[k].yaw) = (v3(0.0, 40.0, 80.0), 0.0);
    let ray = |w: &World, x: f32, y: f32| w.vehicles[k].ray_hit(v3(x, 40.0 + y, 60.0), v3(0.0, 0.0, 1.0), combat::Damage::Bullet).is_some();
    assert!(ray(&w, 4.8, 1.5) && ray(&w, -4.8, 1.5), "Flügelspitzen");
    assert!(ray(&w, 0.0, 1.7), "Rumpf");
    assert!(!ray(&w, 4.8, 3.0) && !ray(&w, 5.6, 1.5) && !ray(&w, 3.0, 0.3), "daneben");
    // Eine Mauer, die nur die linke Flügelspitze streift
    w.level.blocks.push(Block { min: v3(-6.0, 30.0, 20.0), max: v3(-4.0, 60.0, 30.0), overhead: false, vault: false });
    (w.vehicles[k].speed, p.cmd.yaw, p.cmd.pitch, p.cmd.buttons) = (30.0, 0.0, 0.0, BTN_FWD);
    p.run(&mut w, 60);
    assert!(!w.vehicles[k].alive, "Flügel bleibt hängen: {:?}", w.vehicles[k].pos);
}

/// Alle 95 Abstände über die Spannweite, auf vier Tests verteilt: Jeder nimmt ab `first` jeden vierten.
fn trunks_across_a_fighters_wing(first: usize) {
    for step in (first..=94).step_by(4) {
        let across = step as f32 * 0.1 - 4.7;
        let mut w = world(quiet());
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let k = board(&mut w, &mut p, vehicles::KIND_PLANE);
        (w.vehicles[k].pos, w.vehicles[k].yaw, w.vehicles[k].speed) = (v3(0.0, 40.0, 80.0), 0.0, 30.0);
        w.level.blocks.push(Block { min: v3(across - 0.25, 30.0, 40.0), max: v3(across + 0.25, 60.0, 40.5), overhead: false, vault: false });
        (p.cmd.yaw, p.cmd.pitch, p.cmd.buttons) = (0.0, 0.0, BTN_FWD);
        p.run(&mut w, 60);
        assert!(!w.vehicles[k].alive, "Stamm bei {across:.1} m: {:?}", w.vehicles[k].pos);
    }
}

#[test]
fn no_trunk_slips_between_the_probes_of_a_fighters_wing_1() {
    trunks_across_a_fighters_wing(0);
}

#[test]
fn no_trunk_slips_between_the_probes_of_a_fighters_wing_2() {
    trunks_across_a_fighters_wing(1);
}

#[test]
fn no_trunk_slips_between_the_probes_of_a_fighters_wing_3() {
    trunks_across_a_fighters_wing(2);
}

#[test]
fn no_trunk_slips_between_the_probes_of_a_fighters_wing_4() {
    trunks_across_a_fighters_wing(3);
}

#[test]
fn a_floating_boat_wreck_blocks_other_boats_until_it_has_sunk() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_BOAT);
    let other = w.vehicles.iter().enumerate().position(|(n, v)| n != k && v.kind == vehicles::KIND_BOAT && v.alive).unwrap();
    w.vehicles[other].pos = v3(90.0, 0.0, 180.0);
    w.destroy_vehicle(other);
    (w.vehicles[k].pos, w.vehicles[k].yaw) = (v3(90.0, 0.0, 188.5), 0.0);
    p.cmd.buttons = BTN_FWD;
    p.run(&mut w, 45);
    assert!(w.vehicles[k].pos.z > 187.0, "fährt durchs Wrack: {:?}", w.vehicles[k].pos);
    p.run(&mut w, 30 * 5);
    assert!(w.vehicles[k].pos.z < 175.0, "hängt noch am versunkenen Wrack: {:?}", w.vehicles[k].pos);
}

#[test]
fn a_sunken_aircraft_wreck_stays_below_a_passing_ship() {
    let mut w = world(quiet());
    let k = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_HELI && v.home.restock_secs > 0.0).unwrap();
    let deck = w.level.decks.iter().position(|d| d.hull).unwrap();
    let (x, z) = (w.level.decks[deck].x, w.level.decks[deck].z);
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    p.run(&mut w, 1);
    w.level.decks[deck].x += 500.0; // noch weit weg
    w.vehicles[k].alive = true;
    w.vehicles[k].pos = v3(x, 0.2, z);
    w.destroy_vehicle(k);
    p.run(&mut w, 60);
    let under = w.vehicles[k].pos.y;
    assert!(under < 0.0, "geht unter: {under}");
    w.level.decks[deck].x = x;
    p.run(&mut w, 30);
    assert!(w.vehicles[k].pos.y < under, "springt aufs Deck: {:?}", w.vehicles[k].pos);
}

/// Die Pipeline im Ölfeld sperrt niemanden aus: Treppen führen ohne Sprung hinüber, unter dem Bogen fährt ein Panzer durch.
#[test]
fn the_oil_pipeline_can_be_crossed_on_foot_and_by_tank() {
    let mut w = world(Config { rotation: on("oelfeld", false), ..quiet() });
    let l = &w.level;
    for (x, z) in [(-64.0, -12.0), (-32.0, -32.0), (-22.0, -32.0), (21.0, -32.0), (31.0, -32.0), (61.0, -12.0), (-93.5, -24.0), (-93.5, 8.0), (101.5, -30.0)] {
        for (side, yaw) in [(1.0, 0.0), (-1.0, std::f32::consts::PI)] {
            let start = z + side * 2.6;
            let (mut pos, mut vy, mut top) = (v3(x, l.height(x, start), start), 0.0, 0.0f32);
            for _ in 0..60 {
                (pos, vy) = l.step_foot(pos, vy, yaw, BTN_FWD, 1.0 / 30.0, 1.0, false);
                top = top.max(pos.y - l.height(x, z));
                if (pos.z - z) * side < -2.2 {
                    break;
                }
            }
            assert!((pos.z - z) * side < -2.2 && top > 1.1, "Treppe {x} {z}: bleibt bei {pos:?} hängen, höchstens {top} m hoch");
        }
    }
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_TANK);
    (w.vehicles[k].pos, w.vehicles[k].yaw) = (v3(3.0, w.level.height(3.0, -27.0), -27.0), 0.0);
    p.cmd.buttons = BTN_FWD;
    p.run(&mut w, 120);
    assert!(w.vehicles[k].pos.z < -38.0, "Panzer bleibt am Bogen hängen: {:?}", w.vehicles[k].pos);
}

#[test]
fn a_tank_fells_trees_until_the_next_round() {
    // Laubbaum, Palme, verschneite Tanne, Tanne, Dschungelbaum
    for map in ["flusstal", "oelfeld", "polar", "staudamm", "dschungel"] {
        fells_a_tree(map);
    }
}

fn fells_a_tree(map: &str) {
    let mut w = world(Config { rotation: on(map, false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_TANK);
    // Ein Baum auf flachem Boden ohne Nachbarn
    let n = (0..w.level.trees.len()).find(|n| {
        let c = w.level.trees[*n].standing.min.add(v3(0.45, 0.5, 0.45));
        let l = &w.level;
        let free = l.blocks.iter().filter(|b| b.max.x > c.x - 5.0 && b.min.x < c.x + 5.0 && b.max.z > c.z - 5.0 && b.min.z < c.z + 14.0).count() == 1;
        free && (0..14).all(|d| (l.height(c.x, c.z + d as f32) - l.height(c.x, c.z)).abs() < 0.8 && l.height(c.x, c.z + d as f32) > 0.3)
    }).unwrap_or_else(|| panic!("{map}: kein freistehender Baum"));
    let tree = w.level.trees[n].standing;
    let (x, z) = ((tree.min.x + tree.max.x) / 2.0, (tree.min.z + tree.max.z) / 2.0);
    let through = |w: &World| {
        let from = v3(x + 6.0, tree.max.y - 3.0, z);
        w.level.raycast(from, v3(-1.0, 0.0, 0.0), 12.0)
    };
    let blocked = through(&w);
    (w.vehicles[k].pos, w.vehicles[k].yaw) = (v3(x, w.level.height(x, z + 11.0), z + 11.0), 0.0);
    p.cmd.buttons = BTN_FWD;
    p.run(&mut w, 75);
    assert!(w.level.trees[n].felled, "{map}: Baum steht noch, Panzer bei {:?}", w.vehicles[k].pos);
    assert!(w.vehicles[k].pos.z < z, "Panzer fährt über den Stamm: {:?}", w.vehicles[k].pos);
    assert_ne!(format!("{blocked:?}"), format!("{:?}", through(&w)), "Schüsse gehen durch");
    let mut seen_down = false;
    for _ in 0..8 {
        p.run(&mut w, 1);
        let (window, mask) = seen(&mut w, p.id).trees;
        seen_down |= window as usize == n / 64 && mask >> (n % 64) & 1 == 1;
    }
    assert!(seen_down, "der Client erfährt davon");
    w.restart_round();
    assert!(w.level.trees.iter().all(|t| !t.felled) && w.level.blocks[w.level.trees[n].block].max.y == tree.max.y, "neue Runde: alle stehen");
}

#[test]
fn aircraft_wrecks_fall_and_boat_wrecks_sink() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    p.run(&mut w, 1);
    let find = |w: &World, kind: u8| w.vehicles.iter().position(|v| v.kind == kind && v.alive && (kind == vehicles::KIND_PLANE || v.home.restock_secs == 0.0)).unwrap();
    for kind in [vehicles::KIND_HELI, vehicles::KIND_PLANE] {
        let k = find(&w, kind);
        (w.vehicles[k].pos, w.vehicles[k].speed, w.vehicles[k].yaw) = (v3(-60.0, 30.0, 0.0), 30.0, 0.0);
        w.destroy_vehicle(k);
        let start = w.vehicles[k].pos;
        for _ in 0..15 {
            w.step();
        }
        assert!(w.vehicles[k].pos.y < start.y - 0.5 && w.vehicles[k].solid(), "{kind} fällt");
        for _ in 0..30 * 6 {
            w.step();
        }
        let at = w.vehicles[k].pos;
        assert!(at.y <= w.level.floor_at(at.x, at.z, at.y).max(0.0) + 1.0 && at.y < start.y - 12.0, "{kind} liegt: {at:?}");
        assert_eq!(kind == vehicles::KIND_PLANE, (start.z - at.z).abs() > 10.0, "nur das Flugzeug segelt weiter");
    }
    let k = find(&w, vehicles::KIND_BOAT);
    w.destroy_vehicle(k);
    for _ in 0..30 * 6 {
        w.step();
    }
    assert!(w.vehicles[k].pos.y < -1.0, "Boot geht unter: {:?}", w.vehicles[k].pos);
    for _ in 0..30 * 15 {
        w.step();
    }
    assert!(w.vehicles[k].alive && w.vehicles[k].pos.y > -0.6, "Boot liegt wieder bereit");
}

#[test]
fn the_island_works_backwards() {
    let mut w = world(Config { rotation: on("insel", true), players: 25, team_one: 0, bots: true, difficulty: NORMAL, ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    p.run(&mut w, 5);
    let me = p.me(&w).pos;
    assert!(me.y > 0.5, "Start an Land: {me:?}");
    // Wer rückwärts verteidigt, hat ebenfalls Flugzeuge; niemand startet auf den Schiffen.
    let planes: Vec<usize> = (0..w.vehicles.len()).filter(|k| w.vehicles[*k].kind == vehicles::KIND_PLANE).collect();
    println!("Start {me:?}, Ziele {:?}", w.level.objectives.iter().map(|o| (o.x, o.z)).collect::<Vec<_>>());
    for k in &planes {
        println!("Flugzeug {:?} Ziel {:?} rot {}", (w.vehicles[*k].home.x, w.vehicles[*k].home.z), w.vehicles[*k].home.needs, w.home_of(TEAM_BOTS, *k));
    }
    assert!(planes.iter().any(|k| w.home_of(TEAM_BOTS, *k)), "auch rückwärts hat Rot Jäger");
    for _ in 0..30 * 60 {
        w.step();
    }
    assert!(w.soldiers.iter().filter(|s| s.bot.is_some() && s.alive).all(|s| s.vehicle.is_some() || s.pos.y > -1.6), "Bots bleiben an Land");
}

#[test]
fn an_admin_changes_the_map_at_any_time() {
    let index = |id: &str| MAPS.iter().position(|m| m.id == id).unwrap();
    let mut rotation = on("coast", false);
    rotation.extend(on("flusstal", false));
    rotation.extend(on("stadt", false));
    let mut w = world(Config { players: 7, team_one: 0, bots: true, rotation, ..base() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    p.run(&mut w, 10);
    let round = w.round.id;

    // Ein Abstecher auf eine Map außerhalb der Reihenfolge; im Silo verteidigen die Menschen dann.
    w.change_map(Leg { map: index("silo"), reversed: true, night: false, weather: Weather::Clear });
    p.run(&mut w, 30);
    assert_eq!((w.leg().id(), w.leg().reversed), ("silo", true));
    assert_ne!(w.round.id, round);
    assert!(w.round.mode == Mode::Defend && w.round.playing() && w.soldiers[w.index_of(p.id).unwrap()].alive);
    assert_eq!(w.next_leg().id(), "flusstal", "danach geht die Reihenfolge weiter");
    w.next_round();
    assert_eq!(w.leg().id(), "flusstal");
    assert_eq!(w.round.mode, Mode::Battle);

    // Eine Map der Reihenfolge: Es geht von dort weiter.
    w.change_map(Leg { map: index("stadt"), reversed: false, night: false, weather: Weather::Clear });
    assert_eq!((w.leg().id(), w.next_leg().id()), ("stadt", "coast"));
    p.run(&mut w, 30);
}

/// Zwei Panzer auf ebenem Boden; der erste ist bemannt und steht bei `off` neben dem zweiten.
fn two_tanks(off: (f32, f32), yaw: f32, other_yaw: f32) -> (World, Pilot, usize, usize) {
    let mut w = world(Config { rotation: on("flugplatz", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_TANK);
    let n = (0..w.vehicles.len()).find(|n| *n != k && w.vehicles[*n].kind == vehicles::KIND_TANK).unwrap();
    let l = &w.level;
    let flat = |x: f32, z: f32| (-6..=6).all(|i| (-6..=6).all(|j| {
        let (px, pz) = (x + i as f32 * 3.0, z + j as f32 * 3.0);
        let y = l.height(px, pz);
        (y - l.height(x, z)).abs() < 1.0 && y > 0.5 && !l.overlaps_at(px, pz, y, 2.0) && l.trees_at(px, pz, 2.5).is_empty()
    }));
    let (x, z) = (-30..30).flat_map(|i| (-30..30).map(move |j| (i as f32 * 5.0, j as f32 * 5.0)))
        .find(|(x, z)| *x > l.xmin + 30.0 && *x < l.xmax - 30.0 && *z > l.zmin + 30.0 && *z < l.tankmax - 30.0 && flat(*x, *z)).expect("ebener Platz");
    let at = |x: f32, z: f32| v3(x, l.height(x, z), z);
    let (first, second) = (at(x + off.0, z + off.1), at(x, z));
    (w.vehicles[k].pos, w.vehicles[k].yaw) = (first, yaw);
    (w.vehicles[n].pos, w.vehicles[n].yaw) = (second, other_yaw);
    (w, p, k, n)
}

#[test]
fn tanks_do_not_drive_into_each_other() {
    use std::f32::consts::{FRAC_PI_2, FRAC_PI_4, PI};
    for wreck in [false, true] {
        for other in [0.0, 0.6, FRAC_PI_4, FRAC_PI_2] {
            for n in 0..8 {
                for (gas, turn) in [(BTN_FWD, 0.0), (BTN_BACK, PI)] {
                    let a = n as f32 * FRAC_PI_4;
                    let (mut w, mut p, k, o) = two_tanks((a.sin() * 9.0, a.cos() * 9.0), a + turn, other);
                    if wreck {
                        w.destroy_vehicle(o);
                    }
                    let start = w.vehicles[o].pos;
                    p.cmd.buttons = gas;
                    let mut deepest: f32 = 0.0;
                    let mut nearest = f32::MAX;
                    for _ in 0..30 * 5 {
                        p.run(&mut w, 1);
                        deepest = deepest.max(vehicles::tank_depth(&w.vehicles[k], &w.vehicles[o]));
                        nearest = nearest.min(w.vehicles[k].pos.sub(start).len_xz());
                    }
                    let label = format!("Wrack {wreck}, Richtung {n}, Winkel {other}, Tasten {gas}");
                    assert!(deepest < 0.03, "{label}: {deepest} m ineinander");
                    assert!(nearest < 7.5, "{label}: hält schon {nearest} m davor");
                    assert!(w.vehicles[o].pos.sub(start).len_xz() < 0.01, "{label}: verschiebt den anderen");
                    // Zurück geht es immer.
                    let stop = w.vehicles[k].pos;
                    p.cmd.buttons = if gas == BTN_FWD { BTN_BACK } else { BTN_FWD };
                    p.run(&mut w, 60);
                    assert!(w.vehicles[k].pos.sub(stop).len_xz() > 3.0, "{label}: kommt nicht mehr weg");
                }
            }
        }
    }
}

#[test]
fn a_tank_slides_along_another_and_turning_does_not_swing_into_it() {
    // Schräg gegen die Flanke: Es geht daran entlang weiter.
    let (mut w, mut p, k, o) = two_tanks((8.0, 6.0), 0.5, 0.0);
    let start = w.vehicles[k].pos;
    p.cmd.buttons = BTN_FWD;
    p.run(&mut w, 30 * 4);
    assert!(start.z - w.vehicles[k].pos.z > 8.0, "bleibt an der Flanke hängen: {:?}", w.vehicles[k].pos.sub(w.vehicles[o].pos));
    // Dicht nebeneinander auf der Stelle drehen
    let (mut w, mut p, k, o) = two_tanks((4.9, 0.0), 0.0, 0.0);
    p.cmd.buttons = BTN_LEFT;
    for _ in 0..120 {
        p.run(&mut w, 1);
        let deep = vehicles::tank_depth(&w.vehicles[k], &w.vehicles[o]);
        assert!(deep < 0.03, "dreht sich {deep} m hinein");
    }
}

/// Boote, Luftfahrzeuge am Boden und feste Geschütze halten einen Panzer auf, heil wie als Wrack; hoch darüber stört nichts.
#[test]
fn tanks_stop_at_everything() {
    use std::f32::consts::FRAC_PI_4;
    for kind in [vehicles::KIND_BOAT, vehicles::KIND_HELI, vehicles::KIND_PLANE, vehicles::KIND_FLAK, vehicles::KIND_CANNON, vehicles::KIND_AA, vehicles::KIND_MG] {
        for (wreck, above) in [(false, false), (true, false), (false, true)] {
            // Zerstörte Geschütze verschwinden.
            if wreck && vehicles::fixed_gun(kind) {
                continue;
            }
            for n in 0..8 {
                let a = n as f32 * FRAC_PI_4;
                let (mut w, mut p, k, far) = two_tanks((a.sin() * 11.0, a.cos() * 11.0), a, 0.0);
                let at = w.vehicles[far].pos;
                w.vehicles[far].pos.x += 40.0;
                let o = w.vehicles.iter().position(|v| v.kind == kind && v.alive).unwrap_or_else(|| {
                    // Diese Art gibt es auf der Karte nicht: ein Fahrzeug umwidmen.
                    let o = w.vehicles.iter().position(|v| vehicles::fixed_gun(v.kind)).unwrap();
                    (w.vehicles[o].kind, w.vehicles[o].seats) = (kind, vec![None; vehicles::spec(kind).seats]);
                    o
                });
                (w.vehicles[o].pos, w.vehicles[o].yaw) = (at, 0.3);
                if wreck {
                    w.destroy_vehicle(o);
                }
                let start = w.vehicles[k].pos;
                p.cmd.buttons = BTN_FWD;
                let mut deepest = f32::MIN;
                for _ in 0..30 * 4 {
                    if above {
                        w.vehicles[o].pos = at.add(v3(0.0, 8.0, 0.0));
                    }
                    p.run(&mut w, 1);
                    if kind == vehicles::KIND_BOAT {
                        w.vehicles[o].pos = at; // an Land läge es nicht auf dieser Höhe
                    }
                    deepest = deepest.max(vehicles::tank_depth(&w.vehicles[k], &w.vehicles[o]));
                }
                let label = format!("Art {kind}, Wrack {wreck}, darüber {above}, Richtung {n}");
                if above {
                    assert!(w.vehicles[k].pos.sub(start).len_xz() > 20.0, "{label}: hält unter der Maschine");
                    continue;
                }
                assert!(deepest > -0.5 && deepest < 0.05, "{label}: {deepest} m ineinander");
                let stop = w.vehicles[k].pos;
                p.cmd.buttons = BTN_BACK;
                p.run(&mut w, 60);
                assert!(w.vehicles[k].pos.sub(stop).len_xz() > 3.0, "{label}: kommt nicht mehr weg");
            }
        }
    }
}

/// Auch Hubschrauber, Flugzeuge und Boote gehen nicht durch andere Fahrzeuge.
#[test]
fn aircraft_and_boats_do_not_pass_through_vehicles() {
    // Hubschrauber: waagerecht dagegen bleibt er stehen, von oben setzt er auf und kommt wieder weg.
    let (mut w, mut p, k, o) = two_tanks((30.0, 30.0), 0.0, 0.0);
    assert!(w.exit_vehicle(p.i(&w)));
    let _ = k;
    let at = w.vehicles[o].pos;
    let h = board(&mut w, &mut p, vehicles::KIND_HELI);
    for (from, buttons, axis) in [(v3(0.0, 1.0, 14.0), BTN_FWD, 2), (v3(0.0, 9.0, 0.0), BTN_DOWN, 1)] {
        (w.vehicles[h].pos, w.vehicles[h].vel, w.vehicles[h].yaw) = (at.add(from), V3::default(), 0.0);
        (p.cmd.yaw, p.cmd.buttons) = (0.0, buttons);
        p.run(&mut w, 60);
        let gap = w.vehicles[h].pos.sub(at);
        assert!(w.vehicles[h].alive, "heil geblieben");
        if axis == 2 {
            assert!(gap.z > 5.0 && gap.z < 8.0, "hält vor dem Panzer: {gap:?}");
        } else {
            assert!(gap.y > 2.6 && gap.y < 3.2, "steht auf dem Panzer: {gap:?}");
            p.cmd.buttons = BTN_UP;
            p.run(&mut w, 60);
            assert!(w.vehicles[h].pos.y - at.y > 8.0, "hebt wieder ab");
        }
    }
    // Flugzeug: schnell zerschellt es, langsam bleibt es stehen.
    for (speed, crashed) in [(20.0, true), (3.0, false)] {
        let (mut w, _p, _, o) = two_tanks((30.0, 30.0), 0.0, 0.0);
        let at = w.vehicles[o].pos;
        let f = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_PLANE).unwrap();
        (w.vehicles[f].pos, w.vehicles[f].yaw, w.vehicles[f].speed) = (at.add(v3(0.0, 0.0, 7.6)), 0.0, speed);
        (0..60).for_each(|_| w.step());
        assert_eq!(!w.vehicles[f].alive, crashed, "{speed} m/s");
        assert!(crashed || w.vehicles[f].pos.z - at.z > 6.5, "rollt hinein: {:?}", w.vehicles[f].pos.sub(at));
    }
}

/// Die Wege der Bot-Panzer führen an jedem festen Geschütz vorbei, und jedes Ziel bleibt erreichbar.
#[test]
fn bot_tanks_have_routes_past_the_guns() {
    for map in MAP_IDS {
        for back in [false, true] {
            let w = world(Config { rotation: on(map, back), ..quiet() });
            for v in w.vehicles.iter().filter(|v| v.kind == vehicles::KIND_TANK) {
                for o in 0..w.level.objectives.len() {
                    assert!(w.nav.drive_to(o, v.home.x, v.home.z).is_some() || w.nav.drive_done(o, v.home.x, v.home.z), "{map} {back}: Panzer bei {} {} hat keinen Weg zu {}", v.home.x, v.home.z, w.level.objectives[o].name);
                }
            }
        }
    }
}

/// Noch nie bestiegene Fahrzeuge sind neutral: Beide Seiten können sie treffen. Danach schützt die letzte Besatzung sie nur vor den eigenen Leuten.
#[test]
fn empty_enemy_vehicles_can_be_shot() {
    let mut seen = std::collections::HashSet::new();
    for map in ["coast", "flugplatz", "insel"] {
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        let p = Pilot::join(&mut w, "A", Class::Rifle);
        for k in 0..w.vehicles.len() {
            if !w.vehicles[k].alive {
                continue;
            }
            let (kind, side) = (w.vehicles[k].kind, w.vehicle_side(k));
            // Hoch über der Karte ist die Bahn frei.
            w.vehicles[k].pos.y = 200.0;
            let aim = if kind == vehicles::KIND_MG { w.vehicles[k].pos.add(v3(0.0, 0.8, 0.0)) } else { w.vehicles[k].aim_point() };
            let from = aim.add(v3(0.0, 0.0, 45.0));
            let i = p.i(&w);
            for (crew, team) in [(None, side), (None, enemy_of(side)), (Some(side), side), (Some(side), enemy_of(side))] {
                w.soldiers[i].team = team;
                w.vehicles[k].crew_side = crew;
                let full = w.vehicles[k].hp;
                w.fire(combat::Shot { shooter: p.id, team, origin: from, dir: v3(0.0, 0.0, -1.0), range: 90.0, damage: 0.0, rewind: 0.0, vehicle_damage: 50.0, kind: combat::Damage::Shell });
                assert_eq!(w.vehicles[k].hp < full, crew != Some(team), "{map}: Art {kind}, Schütze {team}, zuletzt gefahren von {crew:?}");
            }
            w.vehicles[k].alive = false;
            seen.insert(kind);
        }
    }
    assert_eq!(seen.len(), 9, "alle Arten: {seen:?}");
}

/// Setzt der Server einen Panzer auf einen anderen, kommt der wieder heraus.
#[test]
fn overlapping_tanks_can_separate() {
    for n in 0..8 {
        let a = n as f32 * std::f32::consts::FRAC_PI_4;
        for off in [(0.0, 0.0), (1.0, 0.5), (-2.0, 1.5)] {
            for gas in [BTN_FWD, BTN_BACK] {
                let (mut w, mut p, k, o) = two_tanks(off, a, 0.3);
                p.cmd.buttons = gas;
                p.run(&mut w, 30 * 5);
                let free = vehicles::tank_depth(&w.vehicles[k], &w.vehicles[o]) <= 0.0;
                p.cmd.buttons = if gas == BTN_FWD { BTN_BACK } else { BTN_FWD };
                p.run(&mut w, 30 * 8);
                assert!(free || vehicles::tank_depth(&w.vehicles[k], &w.vehicles[o]) <= 0.0, "Richtung {n}, Versatz {off:?}: steckt fest");
            }
        }
    }
}

#[test]
fn a_tank_never_gets_wedged() {
    // Ziellos über die Maps fahren, auch schräg gegen Wände: Irgendein Manöver befreit ihn immer.
    let drive = |map: &'static str, seed: u32| {
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let k = board(&mut w, &mut p, vehicles::KIND_TANK);
        let mut r = seed;
        let mut roll = |n: u32| {
            r = r.wrapping_mul(1664525).wrapping_add(1013904223);
            (r >> 16) % n
        };
        let spots: Vec<_> = w.level.objectives.iter().map(|o| (o.x, o.z)).collect();
        for leg in 0..60 {
            if leg % 6 == 0 {
                let (x, z) = spots[leg / 6 % spots.len()];
                let free = (0..200).map(|_| (x + roll(60) as f32 - 30.0, z + roll(60) as f32 - 30.0)).find(|(x, z)| {
                    let y = w.level.height(*x, *z);
                    let l = &w.level;
                    let inside = *x > l.xmin + 5.0 && *x < l.xmax - 5.0 && *z > l.zmin + 5.0 && *z < l.tankmax - 5.0;
                    inside && y > 0.5 && !w.level.overlaps_at(*x, *z, y, 3.4)
                });
                let Some((x, z)) = free else { continue };
                (w.vehicles[k].pos, w.vehicles[k].yaw) = (v3(x, w.level.height(x, z), z), roll(628) as f32 / 100.0);
            }
            for _ in 0..5 {
                p.cmd.buttons = [BTN_FWD, BTN_FWD | BTN_LEFT, BTN_FWD | BTN_RIGHT, BTN_BACK | BTN_LEFT][roll(4) as usize];
                for _ in 0..30 {
                    let was = w.vehicles[k].pos;
                    p.run(&mut w, 1);
                    let step = w.vehicles[k].pos.sub(was).len_xz();
                    assert!(step < 0.6, "{map}: springt {step} m bei {was:?}");
                }
            }
            if w.soldiers[0].vehicle.is_none() {
                break; // im Wasser oder zerstört
            }
            let start = w.vehicles[k].pos;
            let mut best: f32 = 0.0;
            // Rangieren wie ein Mensch: abwechselnd vor und zurück, dabei lenken.
            for n in 0..16 {
                let gas = if n % 2 == 0 { BTN_BACK } else { BTN_FWD };
                p.cmd.buttons = gas | [0, BTN_LEFT, BTN_RIGHT][roll(3) as usize];
                for _ in 0..60 {
                    p.run(&mut w, 1);
                    best = best.max(w.vehicles[k].pos.sub(start).len_xz());
                }
                if best > 4.0 {
                    break;
                }
            }
            assert!(best > 3.0, "{map}: steckt bei {start:?}, Richtung {}, nur {best} m", w.vehicles[k].yaw);
        }
    };
    let maps = ["coast", "flusstal", "flugplatz", "insel", "hafen", "oelfeld", "polar", "staudamm", "dschungel"];
    let runs: Vec<_> = maps.into_iter().map(|m| (m, std::thread::spawn(move || (1..4).for_each(|s| drive(m, s))))).collect();
    let bad: Vec<_> = runs.into_iter().filter_map(|(m, t)| t.join().err().map(|_| m)).collect();
    assert!(bad.is_empty(), "festgefahren auf {bad:?}");
}

#[test]
fn helicopters_and_tanks_have_room_at_their_pads() {
    let mut bad = vec![];
    for (m, info) in crate::level::MAPS.iter().enumerate() {
        for reversed in [false, true] {
            let l = crate::level::Level::load(m, reversed);
            for (n, v) in l.vehicles.iter().enumerate().filter(|(_, v)| matches!(v.kind, vehicles::KIND_HELI | vehicles::KIND_TANK)) {
                let half = if v.kind == vehicles::KIND_HELI { 2.05 } else { 2.0 };
                let floor = l.height(v.x, v.z);
                // Ein Hallendach hoch darüber stört nicht.
                if l.blocks.iter().any(|b| b.max.y > floor + 0.3 && b.min.y < floor + 6.0 && v.x + half > b.min.x && v.x - half < b.max.x && v.z + half > b.min.z && v.z - half < b.max.z) {
                    bad.push(format!("{} {reversed}: Art {} bei {} {} steht in einem Hindernis", info.id, v.kind, v.x, v.z));
                }
                for o in l.vehicles.iter().skip(n + 1) {
                    let gap = (o.x - v.x).hypot(o.z - v.z);
                    if gap < vehicles::spec(v.kind).radius + vehicles::spec(o.kind).radius {
                        bad.push(format!("{} {reversed}: Art {} bei {} {} nur {gap:.1} m neben Art {}", info.id, v.kind, v.x, v.z, o.kind));
                    }
                }
            }
        }
    }
    assert!(bad.is_empty(), "{}", bad.join("\n"));
}

#[test]
fn a_tank_is_hit_along_its_whole_length_but_not_beside_it() {
    let mut w = world(quiet());
    let k = enemy_vehicle(&mut w, vehicles::KIND_TANK);
    for yaw in [0.0, 0.8, 1.5] {
        let v = &mut w.vehicles[k];
        (v.yaw, v.pitch, v.roll) = (yaw, 0.0, 0.0);
        let (ahead, right) = (v3(-yaw.sin(), 0.0, -yaw.cos()), v3(yaw.cos(), 0.0, -yaw.sin()));
        let hit = |along: f32, up: f32| v.ray_hit(v.pos.add(right.scale(10.0)).add(ahead.scale(along)).add(v3(0.0, up, 0.0)), right.scale(-1.0), combat::Damage::Shell);
        for along in [-3.1, 0.0, 3.1] {
            assert!(hit(along, 1.0).is_some_and(|d| (d - 7.66).abs() < 0.02), "Kette bei {along} m, Drehung {yaw}");
        }
        assert!(hit(0.0, 2.6).is_some(), "Turm");
        assert!(hit(3.5, 1.0).is_none() && hit(3.0, 2.6).is_none(), "daneben und über dem Bug");
    }
}

#[test]
fn a_tank_only_runs_people_over_while_it_really_moves() {
    for blocked in [true, false] {
        let mut w = world(quiet());
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let k = board(&mut w, &mut p, vehicles::KIND_TANK);
        p.cmd.buttons = BTN_FWD;
        p.run(&mut w, 40);
        let v = &w.vehicles[k];
        let (at, yaw) = (v.pos, v.yaw);
        assert!(v.speed > 6.0, "fährt ({})", v.speed);
        let foe = add_bot_at(&mut w, at.x + yaw.cos() * 2.5, at.z - yaw.sin() * 2.5);
        let hp = w.soldiers[foe].hp;
        if blocked {
            // Mauer direkt vor dem Bug: Der Motor dreht weiter, der Panzer steht.
            let wall = v3(at.x - yaw.sin() * 5.5, at.y, at.z - yaw.cos() * 5.5);
            let (min, max) = (wall.add(v3(-3.0, -2.0, -3.0)), wall.add(v3(3.0, 4.0, 3.0)));
            w.level.blocks.push(crate::level::Block { min, max, overhead: false, vault: false });
        }
        p.run(&mut w, 1);
        assert_eq!(w.soldiers[foe].hp < hp, !blocked, "blockiert: {blocked}");
    }
}

/// Felder jeder Wandart: vor einer Explosion versperrt, danach frei für Schüsse und Leute, zur neuen Runde wieder da.
#[test]
fn explosions_open_house_walls_until_the_next_round() {
    for map in crate::level::MAPS.iter().map(|m| m.id) {
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        assert!(w.level.walls.len() > 8, "{map}: {} Wandstücke", w.level.walls.len());
        let half = w.level.walls.len() / 2;
        let facing = |b: &crate::level::Block| {
            (b.min.add(b.max).scale(0.5), if b.max.x - b.min.x >= b.max.z - b.min.z { v3(0.0, 0.0, 1.0) } else { v3(1.0, 0.0, 0.0) })
        };
        // Keine Hausecke: Dort steht hinter dem Loch noch die Querwand.
        let free = |n: &usize| {
            let (c, out) = facing(&w.level.walls[*n].standing);
            w.level.raycast(c.add(out.scale(0.4)), out, 0.5) > 0.4
        };
        let n = (0..w.level.walls.len()).filter(|n| !w.level.walls[*n].frame && !w.level.walls[*n].panel && free(n)).min_by_key(|n| n.abs_diff(half)).unwrap();
        let b = w.level.walls[n].standing;
        let (c, out) = facing(&b);
        let through = |w: &World| w.level.raycast(c.add(out.scale(0.4)), out.scale(-1.0), 0.8);
        assert!(through(&w) < 0.2, "{map}: Wand steht");
        w.explode(c.add(out.scale(0.6)), 6.0, 0.0, TEAM_PLAYERS, p.id, None);
        assert!(!w.level.walls[n].felled, "{map}: ohne Schaden kein Loch");
        w.fire(combat::Shot { shooter: p.id, team: TEAM_PLAYERS, origin: c.add(out.scale(1.0)), dir: out.scale(-1.0), range: 5.0, damage: 500.0, rewind: 0.0, vehicle_damage: 500.0, kind: combat::Damage::Bullet });
        assert!(!w.level.walls[n].felled, "{map}: Kugeln reißen nichts auf");
        for _ in 0..w.level.walls[n].tough {
            assert!(!w.level.walls[n].felled, "{map}: zu früh offen");
            w.explode(c.add(out.scale(0.6)), 6.0, 140.0, TEAM_PLAYERS, p.id, None);
        }
        assert!(w.level.walls[n].felled && through(&w) > 0.7, "{map}: Loch {b:?} {}", through(&w));
        let gone = w.level.walls.iter().filter(|x| x.felled).count();
        assert!(gone <= 24, "{map}: nur in der Nähe, nicht {gone}");
        let k = w.level.trees.len() + n;
        let mut seen_down = false;
        for _ in 0..8 {
            p.run(&mut w, 1);
            let (window, mask) = seen(&mut w, p.id).trees;
            seen_down |= window as usize == k / 64 && mask >> (k % 64) & 1 == 1;
        }
        assert!(seen_down, "{map}: der Client erfährt davon");
        let round = w.round.id;
        w.restart_round();
        assert_ne!(w.round.id, round, "{map}: daran erkennt der Client den Wiederaufbau");
        assert!(!w.level.walls[n].felled && through(&w) < 0.2, "{map}: neue Runde, alles steht");
    }
}

/// Durch das Loch einer Panzergranate passt ein Mensch aufrecht hindurch.
#[test]
fn a_shell_hole_is_wide_enough_to_walk_through() {
    for map in ["flusstal", "hafen", "oelfeld", "insel", "stadt"] {
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        let tough = |x: &crate::level::Wall| w.level.walls.iter().filter(|y| y.house == x.house && x.house.is_some()).map(|y| y.tough).max().unwrap_or(1);
        let spots: Vec<_> = w.level.walls.iter().map(|x| (x.standing, tough(x))).collect();
        let (mut open, mut tried) = (0, 0);
        for (b, shells) in spots {
            let c = b.min.add(b.max).scale(0.5);
            let along_x = b.max.x - b.min.x >= b.max.z - b.min.z;
            let out = if along_x { v3(0.0, 0.0, 1.0) } else { v3(1.0, 0.0, 0.0) };
            let from = c.add(out.scale(1.1));
            let feet = w.level.floor_at(from.x, from.z, c.y);
            let from = v3(from.x, feet, from.z);
            // Nur Wände in Brusthöhe mit freiem Platz auf beiden Seiten
            let far = c.add(out.scale(-1.1));
            if c.y - feet > 1.8 || (w.level.floor_at(far.x, far.z, c.y) - feet).abs() > 0.3 || w.level.overlaps_at(from.x, from.z, feet, 0.4) || w.level.overlaps_at(far.x, far.z, feet, 0.4) || !w.level.overlaps_at(c.x, c.z, feet, 0.4) {
                continue;
            }
            tried += 1;
            for _ in 0..shells {
                w.explode(v3(c.x, feet + 1.3, c.z).add(out.scale(0.55)), 6.0, 140.0, TEAM_PLAYERS, 1, None);
            }
            let yaw = if along_x { 0.0 } else { std::f32::consts::FRAC_PI_2 };
            let (mut at, mut vy) = (from, 0.0);
            for _ in 0..30 {
                (at, vy) = w.level.step_foot(at, vy, yaw, BTN_FWD, DT, 1.0, false);
            }
            open += ((at.x - from.x) * out.x + (at.z - from.z) * out.z < -2.0) as i32;
            w.level.rebuild();
        }
        println!("{map}: {open} von {tried} ({} Wandstücke)", w.level.walls.len());
        assert!(tried > 5 && open * 10 >= tried * 9, "{map}: nur {open} von {tried} Löchern begehbar");
    }
}

#[test]
fn a_house_collapses_once_half_its_walls_are_gone() {
    let mut maps = 0;
    for map in crate::level::MAPS.iter().map(|m| m.id) {
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        println!("{map}: {} Häuser", w.level.houses.len());
        let Some(h) = w.level.houses.iter().position(|h| h.parts.len() > 12) else { continue };
        maps += 1;
        let house = w.level.houses[h].clone();
        let me = Pilot::join(&mut w, "A", Class::Rifle);
        let c = house.roof.min.add(house.roof.max).scale(0.5);
        let ground = w.level.height(c.x, c.z);
        let foe = add_bot_at(&mut w, c.x, c.z);
        w.soldiers[foe].pos = v3(c.x, ground, c.z);
        let i = w.index_of(me.id).unwrap();
        w.soldiers[i].pos = v3(c.x + 0.8, ground, c.z);
        let fields: Vec<usize> = house.parts.iter().copied().filter(|p| !w.level.walls[*p].frame && !w.level.walls[*p].panel).collect();
        for (k, p) in fields.iter().enumerate() {
            let down = |w: &World| fields.iter().filter(|p| w.level.walls[**p].felled).count();
            if w.level.houses[h].fallen {
                break;
            }
            assert!(down(&w) * 2 < fields.len(), "{map}: steht noch bei {} von {}", down(&w), fields.len());
            assert!(w.level.raycast(v3(c.x, ground + 0.5, c.z), v3(0.0, 1.0, 0.0), 30.0) < 30.0, "{map}: Dach hält");
            assert!(k < fields.len() - 1, "{map}: stürzt nie ein");
            let b = w.level.walls[*p].standing;
            // Knapper Radius, damit niemand in der Mitte Splitter abbekommt
            w.explode(b.min.add(b.max).scale(0.5), 0.5, 1.0, TEAM_PLAYERS, me.id, None);
        }
        assert!(w.level.houses[h].fallen && house.parts.iter().all(|p| w.level.walls[*p].felled), "{map}: alles liegt");
        assert_eq!(w.level.raycast(v3(c.x, ground + 0.5, c.z), v3(0.0, 1.0, 0.0), 30.0), 30.0, "{map}: freier Himmel");
        assert!(!w.soldiers[foe].alive, "{map}: Gegner verschüttet");
        assert!(w.soldiers[i].alive && w.soldiers[i].hp < 60.0, "{map}: eigener Spieler angeschlagen, {} LP", w.soldiers[i].hp);
        w.restart_round();
        assert!(w.level.walls.iter().all(|x| !x.felled) && !w.level.houses[h].fallen, "{map}: neue Runde");
        assert!(w.level.raycast(v3(c.x, ground + 0.5, c.z), v3(0.0, 1.0, 0.0), 30.0) < 30.0, "{map}: Dach wieder da");
    }
    assert!(maps >= 8, "nur {maps} Maps mit Häusern");
}

/// Nur Starthallen, HQ-Bauten, Tempel, Torbögen und Stationsmodule halten ewig; jedes andere Haus stürzt irgendwann ein.
#[test]
fn every_ordinary_house_can_be_brought_down() {
    for (map, sturdy) in [("coast", 1), ("insel", 4), ("insel_konzept", 4), ("flugplatz", 2), ("flusstal", 2), ("hafen", 2), ("polar", 6), ("staudamm", 0), ("dschungel", 4), ("oelfeld", 4), ("bunker", 1), ("silo", 0)] {
        let text = crate::level::MAPS.iter().find(|m| m.id == map).unwrap().text;
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        let mut firm = vec![];
        for line in text.lines().filter(|l| l.starts_with("roof ")) {
            let p: Vec<f32> = line.split_whitespace().skip(1).map(|v| v.parse().unwrap()).collect();
            if p[5] == 28.0 {
                continue; // hohe Rohre der Pipeline, kein Haus
            }
            let middle = |h: &crate::level::House| h.roof.min.add(h.roof.max).scale(0.5);
            if !w.level.houses.iter().any(|h| (middle(h).x - p[0]).hypot(middle(h).z - p[1]) < 0.1) {
                firm.push((p[0], p[1]));
            }
        }
        assert_eq!(firm.len(), sturdy, "{map}: unzerstörbar sind {firm:?}");
        for h in 0..w.level.houses.len() {
            let parts = w.level.houses[h].parts.clone();
            for p in parts.iter().copied().filter(|p| !w.level.walls[*p].frame && !w.level.walls[*p].panel).collect::<Vec<_>>() {
                let b = w.level.walls[p].standing;
                for _ in 0..w.level.walls[p].tough {
                    w.explode(b.min.add(b.max).scale(0.5), 0.5, 1.0, TEAM_PLAYERS, 1, None);
                }
            }
            assert!(w.level.houses[h].fallen && parts.iter().all(|p| w.level.walls[*p].felled), "{map}: Haus {h} bei {:?} steht noch", w.level.houses[h].roof);
        }
    }
}

/// Schiffsgranaten: Haus nach einem Treffer aufs Dach oder zwei an die Wand, Bunker und Kontrollturm nach höchstens drei aufs Dach.
#[test]
fn cruiser_shells_bring_houses_down_within_a_few_hits() {
    for map in ["coast", "insel"] {
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        // Hier zählt nur, was die Häuser aushalten: auch die im sonst gesperrten HQ.
        w.level.hqs.clear();
        let me = Pilot::join(&mut w, "K", Class::Rifle);
        let ship = cruiser(&w);
        let mut kinds = std::collections::HashMap::new();
        for h in 0..w.level.houses.len() {
            let house = w.level.houses[h].clone();
            let tough = house.parts.iter().map(|p| w.level.walls[*p].tough).max().unwrap();
            let (roof, middle) = (house.roof, house.roof.min.add(house.roof.max).scale(0.5));
            let hangar = roof.max.x - roof.min.x > 40.0;
            let wall = house.parts.iter().map(|p| &w.level.walls[*p]).find(|x| !x.frame).unwrap().standing;
            let (c, along_x) = (wall.min.add(wall.max).scale(0.5), wall.max.x - wall.min.x >= wall.max.z - wall.min.z);
            let out = if along_x { v3(0.0, 0.0, (c.z - middle.z).signum()) } else { v3((c.x - middle.x).signum(), 0.0, 0.0) };
            // Von oben mitten aufs Dach, dann nach dem Wiederaufbau waagerecht immer an dieselbe Stelle der Wand
            for (above, from, vel) in [(true, v3(middle.x + 0.4, roof.max.y + 6.0, middle.z + 0.4), v3(0.0, -60.0, 0.0)), (false, c.add(out.scale(1.5)), out.scale(-60.0))] {
                let mut shots = 0;
                while !w.level.houses[h].fallen && shots < 12 {
                    shots += 1;
                    w.spawn_device(gear::DEV_SHELL, me.id, from, vel);
                    let d = w.devices.last_mut().unwrap();
                    (d.rounds, d.team) = (ship as u16, TEAM_PLAYERS);
                    while !w.devices.is_empty() {
                        let n = w.devices.len() - 1;
                        if !w.step_shell(n) {
                            w.devices.remove(n);
                        }
                    }
                }
                let most = match (tough, above) {
                    _ if hangar => if above { 3 } else { 6 },
                    (1, true) => 1,
                    (1, false) => 2,
                    (3, false) => 6,
                    _ => 3,
                };
                assert!(shots <= most, "{map}: Haus {h} bei {middle:?} (zäh {tough}, von oben {above}) braucht {shots} statt {most}");
                assert!(tough != 3 || shots > 1, "{map}: Bunker {h} fällt zu leicht");
                *kinds.entry((tough, above, shots)).or_insert(0) += 1;
                w.level.rebuild();
            }
            // Eine Panzergranate aufs Dach reicht weiterhin nicht.
            if tough == 1 && !hangar && house.parts.len() > 12 {
                w.explode(v3(middle.x, roof.max.y + 0.3, middle.z), 6.0, 140.0, TEAM_PLAYERS, me.id, None);
                assert!(!w.level.houses[h].fallen, "{map}: Panzergranate wirft Haus {h} um");
                w.level.rebuild();
            }
        }
        println!("{map}: (zäh, von oben, Treffer) -> Häuser {kinds:?}");
    }
}

#[test]
fn every_wall_reaches_the_clients_even_under_constant_fire() {
    let mut w = world(Config { rotation: on("stadt", false), ..quiet() });
    let last = w.level.trees.len() + w.level.walls.len() - 1;
    w.mark_fallen(last);
    // Dauerfeuer: Jeden Schritt ändert sich etwas in den ersten fünf Fenstern.
    let mut seen = std::collections::HashSet::new();
    for k in 0..40usize {
        w.tick += 1;
        w.mark_fallen(k % 5 * 64);
        if k > 12 {
            seen.insert(w.fallen_window());
        }
    }
    assert!(seen.contains(&(last / 64)), "altes Fenster verdrängt: {seen:?}");
    assert!((0..5).all(|f| seen.contains(&f)), "frische Fenster fehlen: {seen:?}");
    w.restart_round();
    assert!(w.fallen_at.is_empty());
}

/// Ziel E liegt auf der Brücke: Wer im Maschinenraum darunter oder an Deck steht, nimmt es nicht ein.
#[test]
fn the_freighter_is_only_taken_on_its_bridge() {
    let mut w = world(Config { capture_secs: 1.0, rotation: on("hafen", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    for k in [0, 1, 2, 3] {
        stand_on_objective(&mut w, &mut p, k);
        p.run(&mut w, 40);
    }
    let i = p.i(&w);
    for (x, y, z) in [(-75.0, 1.0, -81.0), (-75.0, 6.0, -78.0), (-75.0, 9.25, -79.0)] {
        assert!(w.level.floors_at(x, z).contains(&y), "kein Boden auf {y}");
        w.soldiers[i].pos = v3(x, y, z);
        p.run(&mut w, 40);
        assert!((w.soldiers[i].pos.y - y).abs() < 0.01 && w.round.progress[4] == 0.0, "zählt auf Höhe {y}: {:?}", w.round.progress);
    }
    stand_on_objective(&mut w, &mut p, 4);
    p.run(&mut w, 40);
    assert_eq!(w.round.phase, round::Phase::Won);
}

/// Der Hubschrauber landet auf dem Hauptdeck statt durch es hindurch, und wer aussteigt, steht an Deck.
#[test]
fn a_helicopter_lands_on_the_freighter() {
    let mut w = world(Config { rotation: on("hafen", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_HELI);
    w.vehicles[k].pos = v3(3.0, 14.0, -83.0);
    p.cmd.buttons = BTN_DOWN;
    p.run(&mut w, 30 * 3);
    assert!((w.vehicles[k].pos.y - 6.0).abs() < 0.01, "{:?}", w.vehicles[k].pos);
    p.cmd.buttons = 0;
    p.cmd.use_ += 1;
    p.run(&mut w, 2);
    let me = p.me(&w);
    assert!(me.vehicle.is_none() && !me.chute && (me.pos.y - 6.0).abs() < 0.01, "{:?}", me.pos);
    // Gegen den Aufbau fliegt er nicht hinein.
    assert!(w.board_vehicle(p.i(&w), k));
    w.vehicles[k].pos = v3(-55.0, 13.0, -81.0);
    w.vehicles[k].yaw = std::f32::consts::FRAC_PI_2;
    p.cmd.yaw = w.vehicles[k].yaw;
    p.cmd.buttons = BTN_FWD | BTN_UP;
    p.run(&mut w, 15);
    p.cmd.buttons = BTN_FWD;
    p.run(&mut w, 5);
    assert!(w.vehicles[k].pos.x > -63.5, "{:?}", w.vehicles[k].pos);
}

/// Wachtürme fallen, wenn zwei der vier Pfosten weg sind, Hangars nach `HOUSE_BREAKS` Feldern; jeder Turm und Hangar gehört dazu.
#[test]
fn towers_and_hangars_can_be_blown_up() {
    let mut seen = [0, 0, 0];
    for m in crate::level::MAPS.iter() {
        let mut w = world(Config { rotation: on(m.id, false), ..quiet() });
        let me = Pilot::join(&mut w, "A", Class::Rifle);
        for h in 0..w.level.houses.len() {
            let house = w.level.houses[h].clone();
            let width = house.roof.max.x - house.roof.min.x;
            let kind = if (width - 4.4).abs() < 0.01 && house.parts.len() == 5 { 0 } else if (width - 43.0).abs() < 0.01 { 1 } else if (width - 12.4).abs() < 0.01 { 2 } else { continue };
            seen[kind] += 1;
            let fields: Vec<usize> = house.parts.iter().copied().filter(|p| !w.level.walls[*p].frame && !w.level.walls[*p].panel).collect();
            let mut shells = 0;
            for p in (0..5).flat_map(|_| fields.clone()) {
                if w.level.houses[h].fallen {
                    break;
                }
                if w.level.walls[p].felled {
                    continue;
                }
                let b = w.level.walls[p].standing;
                w.explode(v3((b.min.x + b.max.x) / 2.0, b.min.y + 1.5, (b.min.z + b.max.z) / 2.0), 6.0, 140.0, TEAM_PLAYERS, me.id, None);
                shells += 1;
            }
            println!("{}: {} nach {shells} Panzergranaten", m.id, ["Turm", "Hangar", "Kontrollturm"][kind]);
            assert!(w.level.houses[h].fallen && shells <= [2, 20, 12][kind] && (kind != 2 || shells == 12), "{}: {shells}", m.id);
            assert!(house.parts.iter().all(|p| w.level.walls[*p].felled));
        }
        w.restart_round();
        assert!(w.level.walls.iter().all(|x| !x.felled), "{}: neue Runde", m.id);
    }
    println!("Türme und Hangars: {seen:?}");
    assert_eq!(seen[1..], [6, 3]);
    assert!(seen[0] >= 20, "{seen:?}");
}

#[test]
fn watchtowers_can_be_climbed_defended_and_shot_down() {
    let mut n = 0;
    for m in crate::level::MAPS.iter() {
        let mut w = world(Config { rotation: on(m.id, false), ..quiet() });
        for k in 0..w.level.lookouts.len() {
            n += 1;
            let l = &w.level;
            let t = l.lookouts[k].clone();
            let name = format!("{} {} {}", m.id, t.x, t.z);
            let start = v3(t.x, l.height(t.x, t.z - 3.6), t.z - 3.6);
            assert!(!l.overlaps_block(start.x, start.z, BODY_HALF) && !l.too_deep(start.x, start.z), "{name}: Leiter verstellt");
            let run = |mut p: V3, yaw: f32, keys: u8, ticks: usize| {
                let mut vy = 0.0;
                for _ in 0..ticks {
                    (p, vy) = l.step_foot(p, vy, yaw, keys, DT, 1.0, false);
                }
                (p, vy)
            };
            let pi = std::f32::consts::PI;
            // Loslassen hält auf halber Höhe, weiter Vorwärts führt hinauf in die Kanzel.
            let (half, _) = run(start, pi, BTN_FWD, 45);
            assert!(half.y > start.y + 1.0 && half.y < t.deck - 0.5, "{name}: {half:?}");
            assert_eq!(run(half, pi, 0, 60), (half, 0.0), "{name}: hängt nicht");
            let (top, _) = run(half, pi, BTN_FWD, 120);
            assert_eq!(top.y, t.deck, "{name}: {top:?}");
            // Die Brüstung hält nach allen Seiten außer zur Leiter; schräg nach vorn geht es von dort weg.
            for yaw in [pi, pi / 2.0, -pi / 2.0, 0.7, -0.7, 2.3] {
                let side = if yaw == 0.7 { -1.0 } else { 1.0 };
                let (at, _) = run(v3(t.x + side, t.deck, t.z), yaw, BTN_FWD | BTN_SPRINT, 60);
                assert!(at.y == t.deck && (at.x - t.x).abs() < 1.7 && (at.z - t.z).abs() < 1.7, "{name} {yaw}: {at:?}");
            }
            // Blick nach draußen und Vorwärts: die Leiter hinunter statt in die Tiefe.
            let (mut p, mut vy) = (v3(t.x, t.deck, t.z), 0.0);
            for _ in 0..150 {
                (p, vy) = l.step_foot(p, vy, 0.0, BTN_FWD, DT, 1.0, false);
                assert!(vy == 0.0 || p.y < t.deck - 4.0, "{name}: stürzt ab {p:?}");
            }
            assert!(p.y < t.deck - 3.5 && p.z < t.z - 3.0, "{name}: {p:?}");
            // Wer auf der Brüstung landet, steht danach drinnen und läuft nicht durch sie hinaus.
            for (x, z, yaw) in [(1.9, 0.0, -pi / 2.0), (-2.2, 1.9, pi / 2.0), (2.0, -2.0, 0.0)] {
                let (mut p, mut vy) = (v3(t.x + x, t.deck + 0.4, t.z + z), -2.0);
                for i in 0..60 {
                    (p, vy) = l.step_foot(p, vy, yaw, if i < 15 { 0 } else { BTN_FWD }, DT, 1.0, false);
                }
                assert_eq!(p.y, t.deck, "{name}: {x} {z} {p:?}");
            }
            // Boden und Brüstung halten Schüsse auf, der Einsturz nimmt alles mit.
            let (o, d) = (v3(t.x + 1.0, t.deck - 3.0, t.z + 0.5), v3(0.0, 1.0, 0.0));
            assert!((l.raycast(o, d, 5.0) - 2.7).abs() < 0.01, "{name}");
            let me = Pilot::join(&mut w, "A", Class::Rifle);
            assert_eq!(w.place_ahead(v3(t.x, t.deck, t.z), 1.0).y, t.deck, "{name}: Kiste fällt durch");
            w.devices.clear();
            w.drop_weapon(Class::Medic, kit::Kit::default(), (10, 10), v3(t.x + 0.5, t.deck, t.z), 0);
            assert_eq!(w.devices[0].pos.y, t.deck, "{name}: Waffe fällt durch");
            for (x, z) in [(-1.6, -1.6), (1.6, 1.6), (-1.6, 1.6), (1.6, -1.6)] {
                w.explode(v3(t.x + x, t.deck - 4.0, t.z + z), 3.0, 0.1, TEAM_BOTS, me.id, None);
                w.explode(v3(t.x + x, t.deck - 4.0, t.z + z), 6.0, 140.0, TEAM_BOTS, me.id, None);
            }
            assert_eq!(w.level.raycast(o, d, 5.0), 5.0, "{name}");
            assert!(w.devices[0].pos.y < t.deck - 3.0, "{name}: Waffe schwebt");
            let (p, _) = (0..60).fold((top, 0.0), |(p, vy), _| w.level.step_foot(p, vy, 0.0, 0, DT, 1.0, false));
            assert!(p.y < t.deck - 3.0, "{name}: schwebt");
        }
    }
    println!("Wachtürme: {n}");
    assert!(n >= 29);
}

#[test]
fn island_bunkers_fall_but_the_headquarters_stands() {
    let mut w = world(Config { rotation: on("insel", false), ..quiet() });
    let me = Pilot::join(&mut w, "A", Class::Rifle);
    let mut bunkers = 0;
    for h in 0..w.level.houses.len() {
        let house = w.level.houses[h].clone();
        if (house.roof.max.x - house.roof.min.x - 7.6).abs() > 0.01 || (house.roof.max.z - house.roof.min.z - 7.6).abs() > 0.01 {
            continue;
        }
        bunkers += 1;
        // Drinnen auf Augenhöhe sieht man durch die Scharte nach Süden, geduckt ist man gedeckt.
        let (x, z) = ((house.roof.min.x + house.roof.max.x) / 2.0, (house.roof.min.z + house.roof.max.z) / 2.0);
        let floor = w.level.height(x, z);
        let out = |up: f32| w.level.raycast(v3(x, floor + up, z), v3(0.0, 0.0, 1.0), 4.0);
        assert_eq!(out(EYE), 4.0, "{x} {z}: Scharte zu");
        assert!(out(EYE - CROUCH_DROP) < 3.0, "{x} {z}: keine Deckung");
        // Ein Feld hält zwei Granaten aus, erst die dritte öffnet es; von Bomben reichen zwei.
        let first = house.parts.iter().copied().find(|p| !w.level.walls[*p].frame && !w.level.walls[*p].panel).unwrap();
        let b = w.level.walls[first].standing;
        let c = b.min.add(b.max).scale(0.5);
        for (reach, needed) in [(1.62, 3), (4.0, 2)] {
            for n in 1..=needed {
                w.level.breach(c, reach);
                assert_eq!(w.level.walls[first].felled, n == needed, "Treffer {n} von {needed}");
            }
            w.level.rebuild();
        }
        let mut shells = 0;
        for _ in 0..3 {
            for p in house.parts.iter().copied() {
                if w.level.houses[h].fallen {
                    break;
                }
                if w.level.walls[p].felled || w.level.walls[p].frame || w.level.walls[p].panel {
                    continue;
                }
                let b = w.level.walls[p].standing;
                w.explode(v3((b.min.x + b.max.x) / 2.0, b.min.y + 1.5, (b.min.z + b.max.z) / 2.0), 6.0, 140.0, TEAM_PLAYERS, me.id, None);
                shells += 1;
            }
        }
        println!("Bunker nach {shells} Panzergranaten");
        assert!(w.level.houses[h].fallen && (5..=14).contains(&shells), "{shells}");
    }
    assert_eq!(bunkers, 20);
    // Rings um die drei Bauten des roten Hauptquartiers eine Bombe nach der anderen: nichts bricht heraus.
    for (x, z, half) in [(108.44, -254.82, (13.0, 10.0)), (129.7, -286.88, (9.0, 9.0)), (87.18, -222.77, (7.0, 7.0))] {
        let walls = w.level.blocks.iter().filter(|b| !b.overhead && (b.min.x - x).abs() < half.0 + 1.0 && (b.min.z - z).abs() < half.1 + 1.0 && (b.max.x - b.min.x).min(b.max.z - b.min.z) > 0.7).count();
        assert!(walls >= 6, "{x} {z}: {walls}");
        let before = w.level.fallen().filter(|f| *f).count();
        for (dx, dz) in [(-half.0, 0.0), (half.0, 0.0), (0.0, -half.1), (0.0, half.1), (0.0, 0.0)] {
            for _ in 0..6 {
                w.explode(v3(x + dx, w.level.height(x, z) + 1.5, z + dz), 15.0, 220.0, TEAM_PLAYERS, me.id, None);
            }
        }
        assert_eq!(w.level.fallen().filter(|f| *f).count(), before, "{x} {z}");
    }
}

#[test]
fn players_man_the_machine_guns_in_the_coast_bunkers() {
    let mut w = world(Config { rotation: on("coast", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    for side in [-18.0, 18.0] {
        let gun = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_MG && (v.pos.x - side).abs() < 1.0 && v.pos.z > 0.0).expect("MG im Bunker");
        assert!(dir_from(w.vehicles[gun].turret_yaw, 0.0).z > 0.99, "{side}: Mündung zeigt nicht zum Strand");
        let at = w.vehicles[gun].pos;
        p.place(&mut w, at.x, at.z - 1.2);
        w.toggle_vehicle(p.i(&w));
        assert_eq!(p.me(&w).vehicle, Some((gun, 0)), "{side}: kein Zugriff");
        // Freies Schussfeld über Sandsäcke und Brüstung hinweg bis weit auf den Strand, seitlich an der Ufermauer vorbei
        let muzzle = at.add(v3(0.0, 1.25, 0.0));
        for (dx, dz) in [(0.0, 40.0), (-18.0, 40.0), (18.0, 40.0), (side * 0.8, 90.0)] {
            let target = v3(at.x + dx, w.level.height(at.x + dx, at.z + dz) + 1.2, at.z + dz);
            assert!(w.level.line_of_sight(muzzle, target), "{side}: verdeckt nach {dx} {dz}");
        }
        w.toggle_vehicle(p.i(&w));
        assert_eq!(p.me(&w).vehicle, None);
    }
}

/// Flugzeugbomben zünden auf dem Hangardach und auf der Kanzel des Kontrollturms; erst nach dem Einsturz ist der Weg frei.
#[test]
fn hangar_and_control_tower_roofs_stop_bombs() {
    let (mut hangars, mut towers) = (0, 0);
    for map in ["insel", "flugplatz"] {
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        let me = Pilot::join(&mut w, "A", Class::Rifle);
        for h in 0..w.level.houses.len() {
            let house = w.level.houses[h].clone();
            let (width, depth) = (house.roof.max.x - house.roof.min.x, house.roof.max.z - house.roof.min.z);
            let hangar = (width - 43.0).abs() < 0.01;
            if !hangar && (width - 12.4).abs() > 0.01 {
                continue;
            }
            *(if hangar { &mut hangars } else { &mut towers }) += 1;
            let (cx, cz) = ((house.roof.min.x + house.roof.max.x) / 2.0, (house.roof.min.z + house.roof.max.z) / 2.0);
            let ground = w.level.height(cx, cz);
            let (low, cols) = if hangar { (ground + 9.0, 12) } else { (ground + 19.0, 6) };
            let foe = add_bot_at(&mut w, cx + 3.0, cz);
            let hp = w.soldiers[foe].hp;
            // Senkrecht und schräg abgeworfen, dicht nebeneinander über das ganze Dach.
            for (i, j) in (0..=cols).flat_map(|i| (0..=cols).map(move |j| (i, j))) {
                let (x, z) = (house.roof.min.x + 0.3 + (width - 0.6) * i as f32 / cols as f32, house.roof.min.z + 0.6 + (depth - 1.2) * j as f32 / cols as f32);
                for vel in [v3(0.0, -20.0, 0.0), v3(0.0, -30.0, if j * 2 < cols { 12.0 } else { -12.0 })] {
                    w.events.clear();
                    let from = v3(x, ground + 32.0, z).sub(vel.scale(0.2));
                    w.spawn_device(gear::DEV_BOMB, me.id, v3(from.x, ground + 32.0, from.z), vel);
                    let mut hit = None;
                    for _ in 0..90 {
                        w.step_devices();
                        hit = w.events.iter().find(|e| e.kind == EV_EXPLOSION).map(|e| e.from);
                        if hit.is_some() {
                            break;
                        }
                    }
                    let hit = hit.expect("Bombe zündet");
                    assert!(hit.y > low, "{map}: Bombe bei {x} {z} erst auf {} über dem Boden", hit.y - ground);
                    w.level.rebuild(); // jede Bombe trifft ein heiles Dach
                }
            }
            // Treffer von oben sammeln sich, dann stürzt alles ein; bis dahin ist man darunter sicher.
            let top = v3(cx, ground + if hangar { 12.95 } else { 23.4 }, cz);
            for (radius, damage, needed) in [(6.0, 140.0, 12), (gear::BOMB_RADIUS, 220.0, 3)] {
                (w.soldiers[foe].hp, w.soldiers[foe].alive) = (hp, true);
                for n in 1..=needed {
                    w.explode(top, radius, damage, TEAM_PLAYERS, me.id, None);
                    if hangar && n == 1 {
                        assert_eq!(w.soldiers[foe].hp, hp, "{map}: unter dem heilen Dach geschützt");
                    }
                    assert_eq!(w.level.houses[h].fallen, n == needed, "{map}: Treffer {n} von {needed}");
                }
                assert!(house.parts.iter().all(|p| w.level.walls[*p].felled));
                w.level.rebuild();
            }
            if !hangar {
                // Drei Bomben, egal ob an Fuß, Schaft oder Kanzel und auch gemischt; ebenso zwölf Granaten.
                let (foot, middle) = (v3(cx + 5.0, ground + 0.3, cz), v3(cx, ground + 11.0, cz - 4.6));
                for spots in [[foot; 3], [middle; 3], [top, middle, foot], [foot, top, top]] {
                    for (n, at) in spots.into_iter().enumerate() {
                        w.explode(at, gear::BOMB_RADIUS, 220.0, TEAM_PLAYERS, me.id, None);
                        assert_eq!(w.level.houses[h].fallen, n == 2, "{map}: Bombe {} auf {at:?}", n + 1);
                    }
                    w.level.rebuild();
                }
                for n in 1..=12 {
                    w.explode([foot, middle, top][n % 3], 6.0, 140.0, TEAM_PLAYERS, me.id, None);
                    assert_eq!(w.level.houses[h].fallen, n == 12, "{map}: Granate {n}");
                }
                w.level.rebuild();
            }
            for p in (0..5).flat_map(|_| house.parts.clone()).filter(|p| !w.level.walls[*p].frame && !w.level.walls[*p].panel).collect::<Vec<_>>() {
                let b = w.level.walls[p].standing;
                w.explode(v3((b.min.x + b.max.x) / 2.0, b.min.y + 1.5, (b.min.z + b.max.z) / 2.0), 6.0, 140.0, TEAM_PLAYERS, me.id, None);
            }
            assert!(w.level.houses[h].fallen);
            let down = |w: &World| w.level.raycast(v3(cx + 4.0, ground + 40.0, cz + 4.0), v3(0.0, -1.0, 0.0), 60.0);
            assert!(down(&w) > 38.0, "{map}: Dach eingestürzt, trotzdem versperrt");
            w.level.rebuild();
            assert!(down(&w) < 31.0, "{map}: neue Runde, Dach wieder da");
        }
    }
    assert_eq!((hangars, towers), (3, 2));
}

/// Jäger, die unter einem Hangardach stehen, rollen weiter heil hinaus.
#[test]
fn planes_taxi_out_from_under_the_hangar_roof() {
    let mut w = world(Config { rotation: on("insel", false), ..quiet() });
    let mut tried = 0;
    for k in 0..w.vehicles.len() {
        let p = w.vehicles[k].pos;
        let inside = w.level.houses.iter().any(|h| h.roof.max.x - h.roof.min.x > 42.0 && p.x > h.roof.min.x && p.x < h.roof.max.x && p.z > h.roof.min.z && p.z < h.roof.max.z);
        if w.vehicles[k].kind != vehicles::KIND_PLANE || !inside {
            continue;
        }
        tried += 1;
        let mut pilot = Pilot::join(&mut w, &format!("P{k}"), Class::Rifle);
        w.round.owner.fill(TEAM_PLAYERS);
        pilot.place(&mut w, p.x + 3.0, p.z);
        let i = pilot.i(&w);
        assert!(w.board_vehicle(i, k));
        pilot.cmd.buttons = BTN_FWD;
        pilot.cmd.yaw = w.vehicles[k].yaw;
        for _ in 0..200 {
            if !w.vehicles[k].alive || w.vehicles[k].pos.sub(p).len_xz() > 40.0 {
                break;
            }
            pilot.run(&mut w, 1);
        }
        let v = &w.vehicles[k];
        assert!(v.alive && v.pos.sub(p).len_xz() > 40.0, "Jäger {k}: {} m, heil {}", v.pos.sub(p).len_xz(), v.alive);
    }
    assert_eq!(tried, 2);
}

/// Die Bordkanone holt einen Jäger in wenigen Sekunden herunter, Handwaffen und das Stand-MG kratzen ihn nur.
#[test]
fn wing_guns_hurt_planes_but_ground_fire_still_barely_does() {
    let mut w = world(Config { rotation: on("insel", false), ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    w.round.owner.fill(TEAM_PLAYERS);
    let k = board(&mut w, &mut p, vehicles::KIND_PLANE);
    w.round.owner.fill(TEAM_BOTS);
    let target = (0..w.vehicles.len()).find(|n| *n != k && w.vehicles[*n].kind == vehicles::KIND_PLANE && w.vehicle_side(*n) == TEAM_BOTS).unwrap();
    let at = w.vehicles[target].pos;
    let foe = add_bot_at(&mut w, at.x + 3.0, at.z);
    assert!(w.board_vehicle(foe, target), "Gegner am Steuer");
    w.vehicles[k].pos = v3(0.0, 90.0, 0.0);
    (w.vehicles[k].yaw, w.vehicles[k].pitch) = (0.0, 0.0);
    w.vehicles[target].pos = v3(0.0, 90.0, -60.0);
    w.vehicles[k].buttons = BTN_FIRE;
    let mut shots = 0;
    while w.vehicles[target].alive && shots < 400 {
        w.vehicles[k].cooldown = 0.0;
        let before = w.vehicles[target].hp;
        w.vehicle_weapon(k);
        let lost = before - w.vehicles[target].hp;
        assert!(lost == 0.0 || (11.0..=13.0).contains(&lost) || !w.vehicles[target].alive, "{lost} je Treffer");
        shots += 1;
    }
    let seconds = shots as f32 * vehicles::spec(vehicles::KIND_PLANE).interval;
    println!("Jäger abgeschossen nach {shots} Schüssen, {seconds:.1} s");
    assert!((4.0..=9.0).contains(&seconds), "{seconds}");
    use combat::{pierce, Damage, BULLET_BASE};
    assert!(26.0 * BULLET_BASE * pierce(Damage::Bullet, vehicles::KIND_PLANE) < 2.0);
    for kind in [vehicles::KIND_TANK, vehicles::KIND_HELI, vehicles::KIND_BOAT, vehicles::KIND_MG, vehicles::KIND_CRUISER] {
        assert_eq!(pierce(Damage::Wing, kind), pierce(Damage::Bullet, kind), "nur gegen Jäger stärker");
    }
}

/// Eine Granate zwischen lauter liegenden Waffen: Sie tötet, neue Waffen verdrängen alte, und sie explodiert trotzdem nur einmal.
#[test]
fn a_shell_explodes_once_even_when_it_makes_weapons_drop() {
    let mut w = world(quiet());
    let k = cruiser(&w);
    let me = Pilot::join(&mut w, "K", Class::Rifle);
    for n in 0..12 {
        w.drop_weapon(Class::Rifle, kit::Kit::default(), (10, 10), v3(20.0 + n as f32, w.level.height(20.0, 0.0), 30.0), 0);
    }
    let lying = w.devices.len();
    assert_eq!(lying, 12);
    let spot = v3(-10.0, w.level.height(-10.0, 0.0), 0.0);
    for n in 0..4 {
        let bot = add_bot_at(&mut w, spot.x + n as f32 * 0.8, spot.z);
        w.soldiers[bot].hp = 5.0;
    }
    w.spawn_device(gear::DEV_SHELL, me.id, spot.add(v3(0.0, 9.0, 0.0)), v3(0.0, -60.0, 0.0));
    w.devices.last_mut().unwrap().rounds = k as u16;
    let mut booms = 0;
    for _ in 0..30 {
        w.step();
        booms += w.events.iter().filter(|e| e.tick == w.tick && e.kind == EV_EXPLOSION).count();
    }
    assert_eq!(booms, 1);
    assert!(w.devices.iter().all(|d| d.kind != gear::DEV_SHELL), "die Granate ist weg");
    println!("Waffen danach: {}", w.devices.len());
    assert_eq!(w.devices.len(), 12, "kein anderes Gerät verschwand mit ihr");
}

/// Stürzt ein Haus ein, während eine zweite Granate darüber fliegt, fliegt diese weiter.
#[test]
fn a_collapsing_house_leaves_passing_shells_in_the_air() {
    let mut w = world(quiet());
    w.level.hqs.clear(); // Das Haus steht in der Basis der Verteidiger.
    let k = cruiser(&w);
    let me = Pilot::join(&mut w, "K", Class::Rifle);
    let middle = |h: &crate::level::House| h.roof.min.add(h.roof.max).scale(0.5);
    let h = w.level.houses.iter().position(|h| (middle(h).x - 14.0).hypot(middle(h).z + 397.0) < 0.1).unwrap();
    let (roof, c) = (w.level.houses[h].roof, middle(&w.level.houses[h]));
    for (at, vel) in [(v3(c.x, roof.max.y + 1.0, c.z), v3(0.0, -60.0, 0.0)), (v3(c.x, roof.max.y + 15.0, c.z), v3(30.0, 5.0, 0.0))] {
        w.spawn_device(gear::DEV_SHELL, me.id, at, vel);
        w.devices.last_mut().unwrap().rounds = k as u16;
    }
    for _ in 0..3 {
        w.step();
    }
    assert!(w.level.houses[h].fallen);
    let flying: Vec<V3> = w.devices.iter().filter(|d| d.kind == gear::DEV_SHELL).map(|d| d.pos).collect();
    assert!(flying.len() == 1 && flying[0].y > roof.max.y + 10.0, "{flying:?}");
}

/// Der Kreuzer feuert nicht ins gegnerische HQ, dicht daneben schon, und auch dann landet nichts darin.
#[test]
fn the_cruiser_cannot_shell_the_enemy_hq() {
    let mut w = world(Config { rotation: on("insel", false), ..quiet() });
    let hq = w.level.hqs[0];
    let k = cruiser(&w);
    let mut captain = Pilot::join(&mut w, "K", Class::Rifle);
    let helm = w.vehicles[k].flat_world(vehicles::CRUISER_HELM);
    captain.place(&mut w, helm.x, helm.z);
    captain.cmd.use_ += 1;
    captain.run(&mut w, 1);
    // Näher heran, östlich vor die Küste
    let (mx, mz) = ((hq.x0 + hq.x1) / 2.0, (hq.z0 + hq.z1) / 2.0);
    let (east, south) = (hq.x0.max(hq.x1), hq.z0.max(hq.z1));
    let mut fired = 0;
    // (Ziel, erlaubt)
    for (x, z, open) in [(mx, mz, false), (east - 2.0, mz, false), (east + 5.0, mz, false), (mx, south - 1.0, false), (mx, south + 11.0, true), (east + 11.0, mz, true)] {
        for lob in [true, false] {
            let eye = w.vehicles[k].pos.add(v3(0.0, vehicles::CRUISER_EYE, 0.0));
            let aim = v3(x, w.level.top_below(x, z), z);
            let far = aim.sub(eye).len_xz();
            (captain.cmd.yaw, captain.cmd.pitch) = yaw_pitch_to(eye, aim);
            captain.cmd.buttons = if lob { BTN_UP } else { 0 };
            if lob {
                captain.cmd.pitch = vehicles::CRUISER_LOOK.0 + (far - vehicles::LOB_NEAR) / (vehicles::LOB_FAR - vehicles::LOB_NEAR) * (vehicles::CRUISER_LOOK.1 - vehicles::CRUISER_LOOK.0);
            }
            captain.run(&mut w, 2);
            for _ in 0..240 {
                w.aim_cruiser(k);
            }
            for _ in 0..12 {
                w.vehicles[k].cooldown = 0.0;
                captain.cmd.shot += 1;
                captain.run(&mut w, 1);
                let shells = w.devices.iter().filter(|d| d.kind == gear::DEV_SHELL).count();
                if lob {
                    assert_eq!(shells > 0, open, "Ziel ({x}, {z}), {far} m: {shells} Granaten");
                    assert!(open || w.vehicles[k].cooldown <= 0.0, "gesperrt heißt auch nicht nachladen");
                }
                fired += shells;
                while w.devices.iter().any(|d| d.kind == gear::DEV_SHELL) {
                    captain.run(&mut w, 1);
                    for e in w.events.iter().filter(|e| e.tick == w.tick && e.kind == EV_EXPLOSION) {
                        assert!(!hq.near(e.to.x, e.to.z, 7.9), "Einschlag am HQ bei {:?}", e.to);
                    }
                }
                captain.run(&mut w, 15);
            }
            w.level.rebuild();
        }
    }
    println!("HQ-Sperre: {fired} Granaten daneben erlaubt, keine im HQ");
    assert!(fired >= 24);
    // Fliegt doch eine hinein, richtet sie nichts an.
    let bot = add_bot_at(&mut w, mx, mz);
    let hp = w.soldiers[bot].hp;
    let at = w.soldiers[bot].pos;
    w.spawn_device(gear::DEV_SHELL, captain.id, at.add(v3(0.3, 5.0, 0.3)), v3(0.0, -60.0, 0.0));
    w.devices.last_mut().unwrap().rounds = k as u16;
    captain.run(&mut w, 10);
    assert!(w.soldiers[bot].alive && w.soldiers[bot].hp == hp, "Granate im HQ verpufft");
}

#[test]
fn whoever_enters_the_enemy_island_hq_has_eight_seconds_to_leave() {
    for back in [false, true] {
        let mut w = world(Config { rotation: on("insel", back), ..quiet() });
        let hq = w.level.hqs[0];
        assert_eq!(hq.team, if back { TEAM_PLAYERS } else { TEAM_BOTS });
        let (x, z) = ((hq.x0 + hq.x1) / 2.0, (hq.z0 + hq.z1) / 2.0);
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        p.place(&mut w, x, z);
        p.run(&mut w, 30 * 4);
        let i = p.i(&w);
        if back {
            assert!(w.soldiers[i].alive && w.soldiers[i].hq_t == 0.0, "im eigenen HQ läuft nichts");
            continue;
        }
        assert!(w.soldiers[i].alive && w.soldiers[i].hq_t > 3.5, "nach 4 s läuft der Countdown: {}", w.soldiers[i].hq_t);
        // Wer rechtzeitig geht, überlebt.
        p.place(&mut w, hq.x0.min(hq.x1) - 20.0, (hq.z0.max(hq.z1)) + 20.0);
        p.run(&mut w, 2);
        assert_eq!(w.soldiers[p.i(&w)].hq_t, 0.0);
        // Wer bleibt, stirbt nach acht Sekunden.
        p.place(&mut w, x, z);
        p.run(&mut w, 30 * 9);
        assert!(!w.soldiers[p.i(&w)].alive, "nach acht Sekunden im gegnerischen HQ ist man tot");
    }
}

/// Teile gelten erst ab dem nächsten Einstieg, gehen mit der Waffe in andere Hände und kosten nichts außer ihren Nachteilen.
#[test]
fn weapon_parts_come_with_the_next_spawn_and_stay_on_the_weapon() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "M", Class::Rifle);
    let standard = p.me(&w).ammo[0];
    // Trommel, kurzer Schalldämpfer; die Nummer 7 am Visier gibt es nicht.
    p.cmd.kit = 7 | 1 << 3 | 2 << 8;
    p.run(&mut w, 30);
    assert_eq!((p.me(&w).kit, p.me(&w).ammo[0]), (kit::Kit::default(), standard), "im Einsatz bleibt die Waffe, wie sie ist");
    // Erst mit dem Wunsch nach Wiedereinstieg nimmt der Server ihn heraus, danach nicht noch einmal.
    p.cmd.kit |= kit::KIT_NOW;
    p.cmd.spawn = 1;
    p.run(&mut w, 1);
    assert!(!p.me(&w).alive);
    for _ in 0..30 * 20 {
        if p.me(&w).alive {
            break;
        }
        p.cmd.confirm = p.cmd.confirm.wrapping_add(1);
        p.run(&mut w, 1);
    }
    p.run(&mut w, 30);
    assert!(p.me(&w).alive);
    assert_eq!((p.me(&w).kit, p.me(&w).ammo[0]), (kit::Kit(1 << 3 | 2 << 8), 60));
    // Der Schuss ist als leise gemeldet, der mit der Pistole nicht.
    w.events.clear();
    trigger(&mut p, &mut w, 0);
    assert_eq!(w.events.iter().find(|e| e.kind == EV_SHOT).map(|e| e.b), Some(combat::SHOT_QUIET));
    w.events.clear();
    trigger(&mut p, &mut w, 1);
    assert_eq!(w.events.iter().find(|e| e.kind == EV_SHOT).map(|e| e.b), Some(0));
    // Zurück zur leisen Waffe: Der laute Schuss bleibt ein lauter.
    p.cmd.slot = 0;
    p.run(&mut w, 2);
    assert!(p.me(&w).quiet() && !p.me(&w).fired_quiet);
    // Ein anderer hebt die Waffe samt Teilen auf.
    p.place(&mut w, 22.0, 66.0);
    let i = p.i(&w);
    w.kill(i, 0);
    let mut other = Pilot::join(&mut w, "N", Class::Medic);
    other.place(&mut w, 22.0, 66.0);
    other.cmd.use_ += 1;
    other.run(&mut w, 1);
    assert_eq!((other.me(&w).primary, other.me(&w).kit), (Class::Rifle, kit::Kit(1 << 3 | 2 << 8)));
}

/// Mit Rotpunkt statt Zielfernrohr geht der Scharfschütze beim Zielen schneller.
#[test]
fn only_the_heavy_scope_slows_the_sniper() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "S", Class::Sniper);
    let mut walked = |w: &mut World, kit: u16| {
        p.cmd.kit = kit;
        p.run(w, 1);
        let i = p.i(w);
        w.soldiers[i].equip();
        p.place(w, 22.0, 66.0);
        p.cmd.buttons = BTN_UP | BTN_FWD;
        let from = p.me(w).pos;
        p.run(w, 15);
        p.cmd.buttons = 0;
        p.me(w).pos.sub(from).len()
    };
    let (scope, dot) = (walked(&mut w, 0), walked(&mut w, 1));
    assert!(dot > scope * 1.3, "Rotpunkt {dot}, Zielfernrohr {scope}");
}

#[test]
fn windows_let_shots_and_sight_through() {
    for map in ["insel_konzept", "insel", "flugplatz", "flusstal", "coast", "bunker", "hafen", "oelfeld", "polar", "staudamm", "dschungel"] {
        let w = world(Config { rotation: on(map, false), ..quiet() });
        // Fensterfelder sind die einzigen Steinwände, die bei 1,1 m enden.
        let mut open = 0;
        for wall in w.level.walls.iter().filter(|w| !w.frame) {
            let b = wall.standing;
            let (x, z) = ((b.min.x + b.max.x) / 2.0, (b.min.z + b.max.z) / 2.0);
            let thick = (b.max.x - b.min.x).min(b.max.z - b.min.z);
            if (b.max.y - w.level.height(x, z) - 1.1).abs() > 0.4 || b.vault || thick > 0.62 {
                continue;
            }
            let thin_x = b.max.x - b.min.x < b.max.z - b.min.z;
            let ray = |y: f32| {
                let (o, d) = if thin_x { (v3(x - 0.6, y, z), v3(1.0, 0.0, 0.0)) } else { (v3(x, y, z - 0.6), v3(0.0, 0.0, 1.0)) };
                w.level.raycast(o, d, 1.2)
            };
            if ray(b.max.y + 0.5) < 1.2 {
                continue;
            }
            assert!(ray(b.max.y - 0.1) < 1.0, "{map} {x} {z}: Brüstung");
            assert!(ray(b.max.y + 1.1) < 1.0, "{map} {x} {z}: Sturz");
            open += 1;
        }
        println!("{map}: {open} Fenster");
        assert!(open > 0, "{map}: {open}");
    }
}

/// Eine Bombe reißt ein Loch in jedes Dach, durch das man schießen und die nächste Bombe werfen kann; das Haus steht noch.
#[test]
fn bombs_tear_holes_into_roofs() {
    let (mut flat, mut arched, mut small) = (0, 0, 0);
    for map in ["insel_konzept", "flugplatz", "coast", "flusstal"] {
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        let me = Pilot::join(&mut w, "A", Class::Rifle);
        for h in 0..w.level.houses.len() {
            let house = w.level.houses[h].clone();
            let panels: Vec<usize> = house.parts.iter().copied().filter(|p| w.level.walls[*p].panel).collect();
            if panels.is_empty() {
                continue; // Türme fallen nur im Ganzen
            }
            let c = house.roof.min.add(house.roof.max).scale(0.5);
            let ground = w.level.height(c.x, c.z);
            let down = |w: &World| w.level.raycast(v3(c.x + 0.1, ground + 30.0, c.z + 0.1), v3(0.0, -1.0, 0.0), 60.0);
            let holes = |w: &World| panels.iter().filter(|p| w.level.walls[**p].felled).count();
            let top = 30.0 - down(&w);
            assert!(top > 2.0, "{map}: Dach hält auf");
            // Eine Granate öffnet höchstens das Feld, auf dem sie liegt, und die daneben.
            w.explode(v3(c.x + 0.1, ground + top + 0.2, c.z + 0.1), 5.0, 110.0, TEAM_PLAYERS, me.id, None);
            let thick = w.level.walls[panels[0]].tough > 1;
            assert!(if thick { holes(&w) == 0 } else { (1..=4).contains(&holes(&w)) }, "{map}: Granate öffnet {}", holes(&w));
            w.level.rebuild();
            w.spawn_device(gear::DEV_BOMB, me.id, v3(c.x + 0.1, ground + 28.0, c.z + 0.1), v3(0.0, -30.0, 0.0));
            for _ in 0..60 {
                w.step_devices();
            }
            let n = holes(&w);
            if panels.len() <= 20 && w.level.houses[h].fallen {
                small += 1; // Ein Schuppen ist kleiner als das Loch: Mit dem Dach ist auch die halbe Wand weg.
                w.level.rebuild();
                continue;
            }
            assert!((4..=24).contains(&n) && n < panels.len(), "{map}: Bombe öffnet {n} von {} Feldern", panels.len());
            assert!(!w.level.houses[h].fallen, "{map}: Haus steht");
            assert!(down(&w) > 29.0, "{map}: freier Blick bis auf den Boden, {}", down(&w));
            *(if house.roof.max.x - house.roof.min.x > 42.0 { &mut arched } else { &mut flat }) += 1;
            w.level.rebuild();
            assert!(holes(&w) == 0 && (30.0 - down(&w) - top).abs() < 0.01, "{map}: neue Runde, Dach heil");
        }
    }
    println!("Dächer {flat}, Hangars {arched}");
    assert_eq!(small, 1, "nur der kleine Schuppen auf coast");
    assert!(flat > 40 && arched >= 3);
}

#[test]
fn devices_on_a_roof_seam_fall_once_both_panels_are_gone() {
    let mut w = world(Config { rotation: on("insel_konzept", false), ..quiet() });
    let me = Pilot::join(&mut w, "A", Class::Rifle);
    let panels: Vec<(usize, crate::level::Block)> = w.level.walls.iter().enumerate().filter(|(_, p)| p.panel && p.tough <= 1).map(|(n, p)| (n, p.standing)).collect();
    // Zwei Nachbarn mit gemeinsamer Kante in x
    let (a, b) = panels.iter().find_map(|a| panels.iter().find(|b| a.1.max.x == b.1.min.x && a.1.min.z == b.1.min.z && a.1.max.y == b.1.max.y).map(|b| (*a, *b))).expect("Fuge");
    let seam = v3(a.1.max.x, a.1.max.y, (a.1.min.z + a.1.max.z) / 2.0);
    w.spawn_device(gear::DEV_BOMB, me.id, seam, V3::default());
    let d = w.devices.len() - 1;
    w.devices[d].kind = gear::DEV_CLAYMORE;
    // Jeweils am äußeren Rand gesprengt, damit das andere Stück stehen bleibt.
    let blow = |w: &mut World, x: f32| w.explode(v3(x, seam.y + 0.2, seam.z), 2.0, 1.0, TEAM_PLAYERS, me.id, None);
    blow(&mut w, a.1.min.x + 0.05);
    assert!(w.level.walls[a.0].felled && !w.level.walls[b.0].felled, "nur das erste Stück weg");
    assert_eq!((w.devices.len(), w.devices[d].pos.y), (d + 1, seam.y), "das Nachbarstück hält es noch");
    blow(&mut w, b.1.max.x - 0.05);
    assert!(w.level.walls[b.0].felled, "zweites Stück weg");
    assert!(w.devices.len() == d + 1 && w.devices[d].pos.y < seam.y - 1.0, "fällt durch das Loch");
}

/// In jeder runden Sandsackstellung der Küste steht ein MG: einsteigen, über die Säcke treffen, hinten wieder hinaus.
#[test]
fn coast_every_round_sandbag_position_has_a_working_mg() {
    let mut w = world(Config { difficulty: DUMMY, ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    [3, 0, 1, 2].into_iter().for_each(|k| take(&mut w, k));
    let nests = mg_nests(&w);
    assert_eq!(nests.len(), 6, "zwei in der Festung, eins am Bauernhof, drei im Funklager");
    for k in nests {
        let (at, yaw) = (w.vehicles[k].pos, w.vehicles[k].home.yaw);
        let ahead = |d: f32| (at.x - yaw.sin() * d, at.z - yaw.cos() * d);
        let bags = w.level.blocks.iter().filter(|b| ((b.min.x + b.max.x) / 2.0 - at.x).hypot((b.min.z + b.max.z) / 2.0 - at.z) < 2.2 && b.max.x - b.min.x < 0.6 && b.vault).count();
        assert!(bags >= 23, "{at:?}: nur {bags} Sandsäcke im Ring");
        let i = p.i(&w);
        let (x, z) = ahead(-1.4);
        p.place(&mut w, x, z);
        assert!(w.board_vehicle(i, k), "{at:?}: kein Einstieg");
        let (x, z) = ahead(4.8);
        let target = add_bot_at(&mut w, x, z);
        let chest = w.soldiers[target].chest();
        (p.cmd.yaw, p.cmd.pitch) = yaw_pitch_to(at.add(v3(0.0, vehicles::muzzle_height(vehicles::KIND_MG), 0.0)), chest);
        p.cmd.buttons = BTN_FIRE;
        p.run(&mut w, 60);
        assert!(!w.soldiers[target].alive, "{at:?}: über die Säcke hinweg nicht getroffen");
        p.cmd.buttons = 0;
        p.run(&mut w, 1);
        assert!(w.exit_vehicle(i));
        let out = p.me(&w).pos;
        assert!((out.x - at.x) * yaw.sin() + (out.z - at.z) * yaw.cos() > 0.0 && !w.level.overlaps_at(out.x, out.z, out.y, BODY_HALF), "{at:?}: Ausstieg {out:?}");
    }
}

/// Nur die östliche Brücke trägt Panzer; die beiden eingestürzten überquert man zu Fuß.
#[test]
fn coast_tanks_cross_only_the_eastern_bridge_and_people_every_one() {
    // Mitte, Richtung hinüber, seitlicher Versatz des Stegs, heil
    for ((bx, bz), (dx, dz), lane, intact) in [((-88.0f32, -434.0f32), (-1.0f32, 0.0f32), 1.0f32, false), ((0.0, -345.0), (0.0, -1.0), 1.0, false), ((135.0, -345.0), (0.0, -1.0), 0.0, true)] {
        for way in [1.0f32, -1.0] {
            let (dx, dz) = (dx * way, dz * way);
            let yaw = (-dx).atan2(-dz);
            let shift = |off: f32, back: f32| (bx - dx * back + dz.abs() * off, bz - dz * back + dx.abs() * off);
            for off in if intact { vec![0.0] } else { vec![-2.5f32, -1.0, 0.0, 1.0, 2.5] } {
                let mut w = world(quiet());
                let mut p = Pilot::join(&mut w, "A", Class::Rifle);
                let k = board(&mut w, &mut p, vehicles::KIND_TANK);
                let (x, z) = shift(off, 14.0);
                (w.vehicles[k].pos, w.vehicles[k].yaw) = (v3(x, w.level.height(x, z), z), yaw);
                p.cmd.buttons = BTN_FWD;
                p.run(&mut w, 30 * 12);
                let at = w.vehicles[k].pos;
                let along = (at.x - bx) * dx + (at.z - bz) * dz;
                assert!(if intact { along > 10.0 } else { along < 0.0 }, "Panzer an der Brücke {bx} {bz} Versatz {off}: {along}");
            }
            let mut w = world(quiet());
            let mut p = Pilot::join(&mut w, "A", Class::Rifle);
            let (x, z) = shift(lane, 12.0);
            p.place(&mut w, x, z);
            (p.cmd.yaw, p.cmd.buttons) = (yaw, BTN_FWD);
            for _ in 0..30 * 5 {
                p.run(&mut w, 1);
                assert!(p.me(&w).pos.y > 1.2, "zu Fuß in den Fluss gefallen: {:?}", p.me(&w).pos);
            }
            let at = p.me(&w).pos;
            assert!((at.x - bx) * dx + (at.z - bz) * dz > 10.0, "zu Fuß an der Brücke {bx} {bz}: {at:?}");
        }
    }
}

/// Die Panzersperren riegeln den linken Weg ab: Panzer müssen über den rechten zum Bauernhof.
#[test]
fn coast_tanks_reach_the_farm_only_on_the_right_road() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_TANK);
    for n in 0..=19 {
        let x = -117.0 + n as f32 * 2.0;
        (w.vehicles[k].pos, w.vehicles[k].yaw, w.vehicles[k].speed) = (v3(x, w.level.height(x, -92.0), -92.0), 0.0, 0.0);
        p.cmd.buttons = BTN_FWD;
        p.run(&mut w, 30 * 7);
        assert!(w.vehicles[k].pos.z > -112.0, "Panzer kommt bei x {x} durch die Sperre: {:?}", w.vehicles[k].pos);
    }
    let (mut x, mut z, mut east) = (-94.0f32, -92.0f32, f32::MIN);
    for _ in 0..600 {
        let Some(next) = w.nav.drive_to(1, x, z) else { break };
        (x, z) = next;
        east = east.max(x);
        if w.nav.drive_done(1, x, z) {
            break;
        }
    }
    assert!(w.nav.drive_done(1, x, z) && east > 60.0, "Weg endet bei {x} {z}, östlichster Punkt {east}");
}

/// Vor den Geschützen der Küste ist das Schussfeld frei: 60 Grad zu jeder Seite sieht man die Brust eines Gegners in 50 m.
#[test]
fn coast_guns_have_a_clear_field_of_fire() {
    let w = world(quiet());
    let l = &w.level;
    for v in w.vehicles.iter().filter(|v| v.pos.z < 60.0 && matches!(v.kind, vehicles::KIND_MG | vehicles::KIND_CANNON | vehicles::KIND_AA)) {
        let eye = v.pos.add(v3(0.0, vehicles::muzzle_height(v.kind), 0.0));
        let rays: Vec<bool> = (-30..=30).map(|n| {
            let yaw = v.home.yaw + (n as f32 * 2.0).to_radians();
            let at = |d: f32| (v.pos.x - yaw.sin() * d, v.pos.z - yaw.cos() * d);
            let (x, z) = at(50.0);
            // Die eigenen Sandsäcke liegen unter dem Lauf.
            let (sx, sz) = at(3.0);
            l.line_of_sight(v3(sx, eye.y, sz), v3(x, l.height(x, z) + 1.2, z))
        }).collect();
        let free = rays.iter().filter(|r| **r).count() * 100 / rays.len();
        println!("{} {:?}: {free} % frei", v.kind, v.pos);
        for o in w.vehicles.iter().filter(|o| v.pos.z < -20.0 && o.pos != v.pos && o.alive) {
            let (dx, dz) = (o.pos.x - v.pos.x, o.pos.z - v.pos.z);
            let ahead = -v.home.yaw.sin() * dx - v.home.yaw.cos() * dz;
            assert!(dx.hypot(dz) > 45.0 || ahead < dx.hypot(dz) * 0.45, "Geschütz {} bei {:?}: davor steht Fahrzeug {} bei {:?}", v.kind, v.pos, o.kind, o.pos);
        }
        let least = if v.kind == vehicles::KIND_MG { 88 } else { 75 };
        assert!(free >= least, "Geschütz {} bei {:?}: nur {free} % frei", v.kind, v.pos);
    }
}

/// Wurfweite einer Granate, wenn die Taste so viele Takte gehalten wird.
fn throw_distance(class: Class, slot: u8, held: usize) -> f32 {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", class);
    p.place(&mut w, 0.0, 52.0);
    p.cmd.slot = slot;
    p.cmd.pitch = 0.4;
    p.run(&mut w, 15);
    p.cmd.shot += 1;
    p.cmd.buttons = if held > 0 { BTN_FIRE } else { 0 };
    p.run(&mut w, held.max(1));
    if held > 0 {
        assert!(w.devices.is_empty(), "geworfen wird erst beim Loslassen");
        p.cmd.buttons = 0;
        p.run(&mut w, 1);
    }
    assert_eq!(w.devices.len(), 1);
    p.run(&mut w, 40);
    assert_eq!(p.me(&w).charges[slot as usize - 2], 1, "nur eine");
    w.devices[0].pos.sub(p.me(&w).pos).len_xz()
}

#[test]
fn holding_the_button_throws_grenades_farther_up_to_a_limit() {
    for (class, slot) in [(Class::Rifle, 2), (Class::Medic, 3)] {
        let far: Vec<f32> = [0, 10, 20, 30, 90].map(|held| throw_distance(class, slot, held)).to_vec();
        assert!(far[0] > 5.0 && far.windows(2).take(3).all(|w| w[1] > w[0] + 2.0), "{far:?}");
        assert!((far[4] - far[3]).abs() < 0.5, "ab einer Sekunde nicht weiter: {far:?}");
    }
}

#[test]
fn switching_the_slot_cancels_a_throw() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    p.cmd.slot = 2;
    p.run(&mut w, 15);
    p.cmd.shot += 1;
    p.cmd.buttons = BTN_FIRE;
    p.run(&mut w, 20);
    p.cmd.slot = 1;
    p.cmd.buttons = 0;
    p.run(&mut w, 1);
    p.cmd.slot = 2;
    p.run(&mut w, 30);
    assert!(w.devices.is_empty() && p.me(&w).charges[0] == 2);
}

/// Ein Fahrzeug bleibt nach dem Aussteigen das seiner letzten Besatzung, auch wenn es von der anderen Seite stammt.
#[test]
fn a_stolen_vehicle_can_be_destroyed_after_the_thief_leaves() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_TANK);
    let side = p.me(&w).team;
    w.vehicles[k].home.defender = side == TEAM_PLAYERS;
    let i = p.i(&w);
    assert!(w.exit_vehicle(i));
    assert_eq!(w.vehicle_side(k), side);
    let owner = Pilot::join(&mut w, "B", Class::Engineer);
    let o = owner.i(&w);
    w.soldiers[o].team = enemy_of(side);
    let full = w.vehicles[k].hp;
    let at = w.vehicles[k].aim_point();
    w.hit_vehicle(k, 50.0, combat::Damage::Shell, owner.id, at);
    assert!(w.vehicles[k].hp < full, "sein früherer Besitzer trifft ihn");
    w.reset_vehicle(k);
    assert_eq!(w.vehicle_side(k), enemy_of(side), "der neue gehört wieder dorthin, wo er steht");
}

/// Alles, womit man schießen oder sprengen kann, schadet leeren gegnerischen Fahrzeugen; nur Kugeln prallen an Panzer und Kreuzer ab.
#[test]
fn every_weapon_hurts_every_empty_enemy_vehicle() {
    use combat::Damage::*;
    use vehicles::*;
    for map in ["coast", "flugplatz", "insel"] {
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        w.level.hqs.clear(); // In gesperrten Basen verpuffen Schiffsgranaten, manche Panzer stehen darin.
        let p = Pilot::join(&mut w, "A", Class::Engineer);
        let i = p.i(&w);
        for k in 0..w.vehicles.len() {
            if !w.vehicles[k].alive || w.vehicles[k].kind == KIND_CRUISER {
                continue;
            }
            let (kind, team) = (w.vehicles[k].kind, enemy_of(w.vehicle_side(k)));
            w.soldiers[i].team = team;
            w.vehicles[k].pos.y = 200.0;
            let full = w.vehicles[k].hp;
            let aim = if kind == KIND_MG { w.vehicles[k].pos.add(v3(0.0, 0.8, 0.0)) } else { w.vehicles[k].aim_point() };
            let from = aim.add(v3(0.0, 0.0, 12.0));
            for ammo in [Bullet, Wing, Shell, Flak] {
                w.vehicles[k].hp = full;
                w.fire(combat::Shot { shooter: p.id, team, origin: from, dir: v3(0.0, 0.0, -1.0), range: 90.0, damage: 0.0, rewind: 0.0, vehicle_damage: 5.0, kind: ammo });
                let bounces = kind == KIND_TANK && ammo.is_bullet();
                assert_eq!(w.vehicles[k].hp < full, !bounces, "{map}: {ammo:?} gegen Art {kind}");
            }
            // Panzerfaust, Bombe und Schiffsgranate fliegen als Gerät.
            for dev in [gear::DEV_ROCKET, gear::DEV_BOMB, gear::DEV_SHELL] {
                w.vehicles[k].hp = 5000.0;
                w.spawn_device(dev, p.id, from, v3(0.0, 0.0, -48.0));
                w.devices.last_mut().unwrap().rounds = u16::MAX;
                for _ in 0..20 {
                    w.step_devices();
                }
                assert!(w.vehicles[k].hp < 5000.0 - 200.0, "{map}: Gerät {dev} gegen Art {kind}, {} übrig", w.vehicles[k].hp);
                w.devices.clear();
            }
            w.vehicles[k].alive = false;
        }
    }
}

/// Von außerhalb der Karte anfliegen und ein Ziel direkt am Rand treffen.
#[test]
fn planes_attack_the_map_edge_from_outside() {
    for map in ["coast", "flugplatz", "insel"] {
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let k = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_PLANE && v.alive).unwrap();
        let i = p.i(&w);
        w.vehicles[k].home.needs = None;
        w.soldiers[i].pos = w.vehicles[k].pos;
        assert!(w.board_vehicle(i, k));
        // Freie Stelle am Ostrand; der Anflug kommt aus dem Osten.
        let x = w.level.xmax - 3.0;
        let (start, target) = (0..100)
            .map(|n| w.level.zmin + 20.0 + n as f32 * (w.level.zmax - w.level.zmin - 40.0) / 100.0)
            .map(|z| (v3(x + 100.0, w.level.height(x, z).max(0.0) + 30.0, z), v3(x, w.level.height(x, z).max(0.0) + 1.0, z)))
            .find(|(a, b)| w.level.line_of_sight(*a, *b)).expect("freie Bahn");
        let (yaw, pitch) = yaw_pitch_to(start.add(v3(0.0, 1.4, 0.0)), target);
        let v = &mut w.vehicles[k];
        (v.pos, v.yaw, v.pitch, v.speed) = (start, yaw, pitch, 30.0);
        (p.cmd.yaw, p.cmd.pitch, p.cmd.buttons) = (yaw, pitch, BTN_FWD | BTN_FIRE);
        let mut hit = false;
        for _ in 0..45 {
            p.run(&mut w, 1);
            assert!(w.vehicles[k].alive && w.vehicles[k].outside_t == 0.0, "{map}");
            hit |= w.events.iter().any(|e| e.kind == EV_SHOT && e.a == p.id && {
                // Über Wasser endet die Bahn erst am Grund: Es zählt, wie nah sie am Ziel vorbeiführt.
                let way = e.to.sub(e.from);
                let along = ((target.x - e.from.x) * way.x + (target.y - e.from.y) * way.y + (target.z - e.from.z) * way.z) / way.len().powi(2);
                e.from.add(way.scale(along.clamp(0.0, 1.0))).sub(target).len() < 3.0
            });
        }
        assert!(hit, "{map}: kein Treffer am Rand");
    }
}

/// Der Kreuzer vor der Küste zerstört den Panzer am Strand, solange ihn niemand bestiegen hat; einen der eigenen Leute verschont er.
#[test]
fn the_cruiser_hurts_an_unused_tank_on_the_beach_but_not_one_of_its_team() {
    for unused in [true, false] {
        let mut w = world(quiet());
        let k = cruiser(&w);
        let mut p = Pilot::join(&mut w, "K", Class::Rifle);
        let helm = w.vehicles[k].flat_world(vehicles::CRUISER_HELM);
        p.place(&mut w, helm.x, helm.z);
        p.cmd.use_ += 1;
        p.run(&mut w, 1);
        assert_eq!(p.me(&w).vehicle, Some((k, 0)));
        let tank = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_TANK && (v.pos.x - 27.0).abs() < 1.0 && (v.pos.z - 114.0).abs() < 1.0).expect("Panzer am Strand");
        assert_eq!(w.vehicle_side(tank), p.me(&w).team, "er steht dort für die Angreifer bereit");
        w.vehicles[tank].crew_side = if unused { None } else { Some(p.me(&w).team) };
        let full = w.vehicles[tank].hp;
        let eye = w.vehicles[k].pos.add(v3(0.0, vehicles::CRUISER_EYE, 0.0));
        (p.cmd.yaw, p.cmd.pitch) = yaw_pitch_to(eye, w.vehicles[tank].aim_point());
        p.run(&mut w, 30 * 8);
        let mut hurt = false; // laufend prüfen: Zerstört kommt er nach 20 s neu
        for _ in 0..3 {
            p.cmd.shot += 1;
            for _ in 0..30 * 10 {
                p.run(&mut w, 1);
                hurt |= !w.vehicles[tank].alive || w.vehicles[tank].hp < full;
            }
        }
        assert_eq!(hurt, unused);
    }
}

#[test]
fn planes_bomb_from_high_above() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_PLANE);
    (w.vehicles[k].pos, w.vehicles[k].yaw, w.vehicles[k].speed) = (v3(0.0, 100.0, 60.0), 0.0, 30.0);
    (p.cmd.yaw, p.cmd.pitch, p.cmd.buttons) = (0.0, 0.5, BTN_FWD);
    p.run(&mut w, 30 * 6);
    let high = w.vehicles[k].pos.y;
    assert!(high > 145.0 && high <= vehicles::PLANE_CEILING, "{high}");
    p.cmd.pitch = 0.0;
    p.cmd.buttons = BTN_FWD | BTN_UP;
    p.run(&mut w, 2);
    p.cmd.buttons = BTN_FWD;
    assert_eq!(w.devices.iter().filter(|d| d.kind == gear::DEV_BOMB).count(), 1);
    let mut low = high;
    for _ in 0..30 * 8 {
        p.run(&mut w, 1);
        match w.devices.iter().find(|d| d.kind == gear::DEV_BOMB) {
            Some(d) => low = d.pos.y,
            None => break,
        }
    }
    assert!(w.devices.is_empty() && low - w.level.height(0.0, 0.0).max(0.0) < 40.0, "schlägt unten auf: {low}");
}

/// Ein Volltreffer des Kreuzers zerstört jedes Fahrzeug, ein naher Einschlag beschädigt einen Panzer schwer; andere Kreuzer halten viel aus.
#[test]
fn naval_shells_wreck_any_vehicle_but_a_cruiser() {
    for map in ["coast", "flugplatz", "insel"] {
        let mut w = world(Config { rotation: on(map, false), ..quiet() });
        w.level.hqs.clear(); // In gesperrten Basen verpuffen Schiffsgranaten, manche Panzer stehen darin.
        let p = Pilot::join(&mut w, "A", Class::Rifle);
        for k in 0..w.vehicles.len() {
            if !w.vehicles[k].alive {
                continue;
            }
            let (kind, full) = (w.vehicles[k].kind, w.vehicles[k].hp);
            w.vehicles[k].pos.y = 200.0;
            let aim = if kind == vehicles::KIND_MG { w.vehicles[k].pos.add(v3(0.0, 0.8, 0.0)) } else { w.vehicles[k].aim_point() };
            // Nah genug, dass sie auf dem Weg nicht unter dem Ziel durchfällt; der Kreuzer ist 58 m lang.
            let far = if kind == vehicles::KIND_CRUISER { 45.0 } else { 15.0 };
            w.spawn_device(gear::DEV_SHELL, p.id, aim.add(v3(0.0, 0.0, far)), v3(0.0, 0.0, -110.0));
            w.devices.last_mut().unwrap().rounds = u16::MAX;
            for _ in 0..20 {
                w.step_devices();
            }
            if kind == vehicles::KIND_CRUISER {
                assert!((w.vehicles[k].hp - (full - 320.0)).abs() < 1.0, "{map}: Kreuzer hat noch {}", w.vehicles[k].hp);
            } else {
                assert!(!w.vehicles[k].alive, "{map}: Art {kind} hat noch {}", w.vehicles[k].hp);
            }
            w.vehicles[k].alive = false;
            w.vehicles[k].wreck_t = 0.0; // sonst fängt das Wrack die nächste Granate ab
            w.devices.clear();
        }
    }
    let mut w = world(quiet());
    let p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_TANK && v.alive).unwrap();
    w.vehicles[k].pos.y = 200.0;
    let (full, beside) = (w.vehicles[k].hp, w.vehicles[k].hit_box().1.add(v3(4.0, 0.0, 0.0)));
    w.detonate(beside, 8.0, 200.0, p.me(&w).team, p.id, None, true);
    let lost = full - w.vehicles[k].hp;
    assert!(lost > 200.0 && w.vehicles[k].alive, "{lost}");
}

#[test]
fn vehicle_damage_fits_into_a_byte() {
    assert_eq!([0.0, 1.0, 200.0, 320.0, 600.0, 700.0, 4000.0].map(combat::hit_byte), [0, 1, 200, 212, 240, 250, 255]);
}

/// Wartet, bis die Mörsergranate eingeschlagen ist, und liefert den letzten Ort.
fn mortar_lands(w: &mut World, p: &mut Pilot) -> V3 {
    let mut at = V3::default();
    for _ in 0..30 * 20 {
        let Some(d) = w.devices.iter().find(|d| d.kind == gear::DEV_MORTAR) else { break };
        at = d.pos;
        p.run(w, 1);
    }
    assert!(w.devices.iter().all(|d| d.kind != gear::DEV_MORTAR));
    at
}

#[test]
fn a_mortar_shell_lands_where_the_map_points() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Sniper);
    p.place(&mut w, -40.0, 100.0);
    p.cmd.slot = 4;
    p.run(&mut w, 15);
    let from = p.me(&w).pos;
    for (pitch, want) in [(-0.6, mortar::MORTAR_NEAR), (-0.15, 85.0), (1.0, mortar::MORTAR_FAR)] {
        let i = p.i(&w);
        w.soldiers[i].charges[2] = 3;
        p.cmd.pitch = pitch;
        p.cmd.buttons = BTN_FWD;
        p.cmd.shot = p.cmd.shot.wrapping_add(1);
        p.run(&mut w, 3);
        assert!(w.devices.is_empty(), "im Laufen nicht");
        p.cmd.buttons = 0;
        p.place(&mut w, -40.0, 100.0);
        p.run(&mut w, 3);
        p.cmd.shot = p.cmd.shot.wrapping_add(1);
        p.run(&mut w, 2);
        assert_eq!((w.devices.len(), p.me(&w).charges[2]), (1, 2), "{want} m");
        let gap = mortar_lands(&mut w, &mut p).sub(from).len_xz();
        assert!((gap - want).abs() < want * 0.025 + 2.5, "{gap} statt {want} m");
        p.run(&mut w, 30 * 3);
    }
}

/// Wegstecken und wieder ziehen lädt den Mörser nicht schneller.
#[test]
fn switching_weapons_does_not_speed_up_the_mortar() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Sniper);
    p.place(&mut w, -40.0, 100.0);
    trigger(&mut p, &mut w, 4);
    assert_eq!(p.me(&w).charges[2], 2);
    p.cmd.slot = 1;
    p.run(&mut w, 2);
    trigger(&mut p, &mut w, 4);
    p.run(&mut w, 15);
    assert_eq!(p.me(&w).charges[2], 2, "lädt noch");
    p.run(&mut w, 30 * 2);
    trigger(&mut p, &mut w, 4);
    assert_eq!(p.me(&w).charges[2], 1);
}

#[test]
fn a_mortar_needs_open_sky_and_hurts_people_around_the_impact() {
    let mut w = world(Config { difficulty: crate::sim::NORMAL, ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Sniper);
    p.place(&mut w, -40.0, 100.0);
    p.cmd.slot = 4;
    p.cmd.pitch = -0.4;
    p.run(&mut w, 15);
    p.cmd.shot = p.cmd.shot.wrapping_add(1);
    p.run(&mut w, 2);
    let at = mortar_lands(&mut w, &mut p);
    let b = tough_bot(&mut w, at.x + 1.0, at.z);
    w.spawn_device(gear::DEV_MORTAR, p.id, at.add(v3(0.0, 6.0, 0.0)), v3(0.0, -40.0, 0.0));
    p.run(&mut w, 8);
    let hurt = 1000.0 - w.soldiers[b].hp;
    assert!(hurt > 70.0 && hurt <= 130.0, "{hurt}");
    // Unter einem Dach bleibt die Granate im Rohr.
    let roof = w.level.walls.iter().find(|b| b.panel && b.standing.min.y - w.level.height((b.standing.min.x + b.standing.max.x) / 2.0, (b.standing.min.z + b.standing.max.z) / 2.0) > 2.0).map(|b| b.standing);
    let roof = roof.expect("ein Haus mit Dach");
    p.place(&mut w, (roof.min.x + roof.max.x) / 2.0, (roof.min.z + roof.max.z) / 2.0);
    p.run(&mut w, 30 * 3);
    let (shots, k) = (p.me(&w).charges[2], w.devices.len());
    p.cmd.shot = p.cmd.shot.wrapping_add(1);
    p.run(&mut w, 2);
    assert_eq!((p.me(&w).charges[2], w.devices.len()), (shots, k));
}

#[test]
fn a_destroyed_tank_is_missed_for_a_minute() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = w.vehicles.iter().position(|v| v.kind == vehicles::KIND_TANK && v.alive).unwrap();
    w.destroy_vehicle(k);
    p.run(&mut w, 30 * 58);
    assert!(!w.vehicles[k].alive);
    p.run(&mut w, 30 * 4);
    assert!(w.vehicles[k].alive);
}
