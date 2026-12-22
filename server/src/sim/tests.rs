use super::*;
use crate::proto::MAX_PACKET;

fn world(cfg: Config) -> World {
    World::new(cfg)
}

fn quiet() -> Config {
    Config { bots: 0, ..Config::default() }
}

/// Steuert einen Spieler wie ein Client: fortlaufende Kommandos mit Zählern.
struct Pilot {
    id: u8,
    cmd: Cmd,
}

impl Pilot {
    fn join(w: &mut World, name: &str, class: Class) -> Pilot {
        let id = w.add_human(name, class).expect("Platz frei");
        let mut p = Pilot { id, cmd: Cmd { class: class as u8, yaw: 0.0, ..Cmd::default() } };
        p.run(w, 1); // erstes Kommando legt die Zählerbasis fest
        p
    }
    fn send(&mut self, w: &mut World) {
        self.cmd.seq += 1;
        self.cmd.view_tick = w.tick as f32;
        w.push_cmd(self.id, self.cmd);
    }
    fn run(&mut self, w: &mut World, ticks: usize) {
        for _ in 0..ticks {
            self.send(w);
            w.step();
        }
    }
    fn i(&self, w: &World) -> usize {
        w.index_of(self.id).unwrap()
    }
    fn me<'a>(&self, w: &'a World) -> &'a Soldier {
        &w.soldiers[self.i(w)]
    }
    fn place(&mut self, w: &mut World, x: f32, z: f32) {
        let i = self.i(w);
        let y = w.level.height(z);
        w.soldiers[i].pos = v3(x, y, z);
        w.soldiers[i].history = [v3(x, y, z); HISTORY];
    }
    fn aim(&mut self, w: &World, target: V3) {
        let eye = self.me(w).pos.add(v3(0.0, EYE, 0.0));
        let (yaw, pitch) = yaw_pitch_to(eye, target);
        self.cmd.yaw = yaw;
        self.cmd.pitch = pitch;
    }
}

fn add_bot_at(w: &mut World, x: f32, z: f32) -> usize {
    w.cfg.bots = 1;
    w.spawn_all_bots();
    let i = w.soldiers.iter().position(|s| s.bot.is_some()).unwrap();
    let y = w.level.height(z);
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
    assert_eq!(s.ammo, 5);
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
    medic.run(&mut w, 1);
    assert_eq!(friend.me(&w).hp, 85.0);
    assert_eq!(medic.me(&w).hp, 85.0);
    assert_eq!(far.me(&w).hp, 30.0);
    medic.cmd.ability += 1;
    medic.run(&mut w, 1);
    assert_eq!(friend.me(&w).hp, 85.0, "Abklingzeit");
    friend.cmd.ability += 1;
    friend.run(&mut w, 1);
    assert_eq!(far.me(&w).hp, 30.0, "nur Sanitäter heilen");
}

#[test]
fn sniper_needs_one_click_per_shot_and_kills_at_long_range() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "S", Class::Sniper);
    p.place(&mut w, 20.0, 70.0);
    let bot = add_bot_at(&mut w, 20.0, 50.0);
    w.soldiers[bot].bot.as_mut().unwrap().reaction = 100.0;
    let target = w.soldiers[bot].pos.add(v3(0.0, 1.0, 0.0));
    p.aim(&w, target);
    p.cmd.buttons = BTN_UP | BTN_FIRE;
    p.run(&mut w, 2);
    assert_eq!(p.me(&w).ammo, 5, "Halten allein schießt nicht");
    p.cmd.shot += 1;
    p.run(&mut w, 1);
    assert_eq!(p.me(&w).ammo, 4);
    assert!(!w.soldiers[bot].alive);
    assert_eq!(p.me(&w).kills, 1);
}

#[test]
fn walls_block_shots_and_friendly_fire_is_off() {
    let mut w = world(quiet());
    let mut a = Pilot::join(&mut w, "A", Class::Sniper);
    let mut b = Pilot::join(&mut w, "B", Class::Rifle);
    a.place(&mut w, 30.0, 44.0);
    b.place(&mut w, 20.0, 60.0);
    let bot = add_bot_at(&mut w, 30.0, 30.0); // hinter der Ufermauer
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
    w.cfg.difficulty = 0;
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
    assert!(!w.soldiers[bot].alive, "Treffer trotz Bewegung");
}

fn stand_on_objective(w: &mut World, p: &mut Pilot, k: usize) {
    let o = w.level.objectives[k].clone();
    p.place(w, o.x + 3.0, o.z + 3.0);
}

#[test]
fn capturing_all_objectives_wins_and_restart_resets() {
    let mut w = world(Config { capture_secs: 1.0, ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let mut q = Pilot::join(&mut w, "B", Class::Medic);
    for k in 0..3 {
        assert_eq!(w.round.stage, k);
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
    assert_eq!((w.round.phase, w.round.stage, w.round.progress), (round::Phase::Play, 0, [0.0; 3]));
    assert!(p.me(&w).alive && p.me(&w).pos.z > 80.0);
}

#[test]
fn restart_with_bots_and_several_players_in_the_same_tick() {
    let mut w = world(Config { bots: 12, ..Config::default() });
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
    assert_eq!(w.soldiers.len(), 14);
    assert!(p.me(&w).alive && q.me(&w).alive);
}

#[test]
fn automatic_defence_scales_with_players_and_reinforces_slowly() {
    let mut w = world(Config { auto_bots: true, bots: MAX_BOTS, difficulty: 0, ..Config::default() });
    let bots = |w: &World| w.soldiers.iter().filter(|s| s.bot.is_some()).count();
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    assert_eq!(bots(&w), 8);
    let _q = Pilot::join(&mut w, "B", Class::Rifle);
    let r = Pilot::join(&mut w, "C", Class::Rifle);
    p.run(&mut w, 30 * 20);
    assert_eq!(bots(&w), 14);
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
    assert_eq!(bots(&w), 11, "zwei Menschen");
}

#[test]
fn bots_do_not_stand_inside_each_other() {
    let w = world(Config { bots: MAX_BOTS, ..Config::default() });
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
    let at = p.me(&w).pos;
    let bot = add_bot_at(&mut w, at.x, at.z - 30.0);
    w.soldiers[bot].yaw = std::f32::consts::PI;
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
    assert_eq!(p.me(&w).ammo, 4);
    p.cmd.shot += 1; // 0,2 s vor Ablauf der 1,2 s
    p.run(&mut w, 12);
    assert_eq!(p.me(&w).ammo, 3);
    p.cmd.shot += 1; // viel zu früh: verfällt
    p.run(&mut w, 45);
    assert_eq!(p.me(&w).ammo, 3);
}

#[test]
fn a_tank_stays_vulnerable_without_rocket_bots() {
    let mut w = world(Config { difficulty: 1, ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_TANK);
    let at = w.vehicles[k].pos;
    add_bot_at(&mut w, at.x, at.z - 14.0);
    p.run(&mut w, 30 * 40);
    assert!(w.vehicles[k].hp < 560.0, "hp={}", w.vehicles[k].hp);
}

#[test]
fn a_killing_shot_alerts_the_neighbours() {
    let mut w = world(Config { bots: 2, ..Config::default() });
    let ids: Vec<usize> = (0..w.soldiers.len()).collect();
    for (n, i) in ids.iter().enumerate() {
        w.soldiers[*i].pos = v3(n as f32 * 3.0, 4.0, 0.0);
    }
    w.damage_soldier(ids[0], 200.0, 1, v3(0.0, 2.0, 80.0), v3(0.0, 4.0, 0.0));
    assert!(!w.soldiers[ids[0]].alive);
    assert_eq!(w.soldiers[ids[1]].bot.as_ref().unwrap().mode, bots::Mode::Search);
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
    let mut w = world(Config { capture_secs: 1.0, difficulty: 0, ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    stand_on_objective(&mut w, &mut p, 0);
    let o = w.level.objectives[0].clone();
    add_bot_at(&mut w, o.x - 3.0, o.z);
    p.run(&mut w, 10);
    assert!(w.round.contested);
    assert_eq!(w.round.progress[0], 0.0);
}

#[test]
fn running_out_of_tickets_loses_the_round() {
    let mut w = world(Config { tickets: 0, ..quiet() });
    let p = Pilot::join(&mut w, "A", Class::Rifle);
    let i = p.i(&w);
    w.damage_soldier(i, 500.0, 0, V3::default(), V3::default());
    w.step();
    assert_eq!(w.round.phase, round::Phase::Lost);
}

#[test]
fn respawn_uses_a_shared_ticket() {
    let mut w = world(Config { tickets: 5, ..quiet() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let i = p.i(&w);
    w.damage_soldier(i, 500.0, 0, V3::default(), V3::default());
    p.run(&mut w, 200);
    assert!(p.me(&w).alive);
    assert_eq!(w.round.tickets_left(), 4);
}

#[test]
fn bots_engage_a_visible_player_and_difficulty_zero_is_harmless() {
    for (difficulty, hurt) in [(1u8, true), (0u8, false)] {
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
    p.place(&mut w, 30.0, 41.0);
    let bot = add_bot_at(&mut w, 30.0, 30.0);
    p.run(&mut w, 90);
    assert_eq!(w.soldiers[bot].bot.as_ref().unwrap().foe, None);
    assert_eq!(p.me(&w).hp, 100.0);
}

#[test]
fn bots_walk_to_new_posts_around_obstacles() {
    let mut w = world(Config { bots: 12, capture_secs: 0.5, difficulty: 0, ..Config::default() });
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let objective_bots: Vec<usize> = (0..w.soldiers.len()).filter(|i| w.soldiers[*i].bot.is_some()).collect();
    for i in objective_bots {
        if w.soldiers[i].bot.as_ref().unwrap().stage == 0 {
            w.kill(i, 0);
        }
    }
    stand_on_objective(&mut w, &mut p, 0);
    p.run(&mut w, 30);
    assert_eq!(w.round.stage, 1);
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

#[test]
fn leaving_a_boat_far_out_at_sea_is_refused() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_BOAT);
    w.vehicles[k].pos = v3(0.0, 0.0, 130.0);
    p.cmd.use_ += 1;
    p.run(&mut w, 1);
    assert!(p.me(&w).vehicle.is_some());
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
    w.cfg.difficulty = 0;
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
    assert!(me.vehicle.is_none() && me.hp == 100.0);
    assert_eq!(me.pos.y, w.level.height(me.pos.z));
    for _ in 0..400 {
        p.run(&mut w, 1);
    }
    assert!(w.vehicles[k].pos.y <= w.level.height(w.vehicles[k].pos.z) + 0.1, "sinkt ohne Pilot");
}

#[test]
fn plane_takes_off_turns_and_stays_on_the_map() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Rifle);
    let k = board(&mut w, &mut p, vehicles::KIND_PLANE);
    p.cmd.yaw = w.vehicles[k].home.yaw;
    p.cmd.buttons = BTN_FWD;
    p.cmd.pitch = 0.3;
    p.run(&mut w, 90);
    assert!(w.vehicles[k].alive);
    assert!(w.vehicles[k].pos.y > 8.0, "abgehoben: y={}", w.vehicles[k].pos.y);
    p.cmd.pitch = 0.05;
    for _ in 0..900 {
        p.run(&mut w, 1);
        let v = &w.vehicles[k];
        assert!(v.alive, "abgestürzt bei {:?}", v.pos);
        assert!(v.pos.x >= w.level.xmin && v.pos.x <= w.level.xmax && v.pos.z >= w.level.zmin && v.pos.z <= w.level.zmax);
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
    assert!((w.vehicles[k].pos.x - w.vehicles[k].home.x).abs() < 0.1, "kehrt zurück");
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
    p.run(&mut w, 30 * 21);
    assert!(w.vehicles[k].alive);
}

#[test]
fn snapshot_fits_one_datagram_when_full() {
    let mut w = world(Config { bots: MAX_BOTS, max_players: MAX_HUMANS, ..Config::default() });
    let ids: Vec<u8> = (0..MAX_HUMANS).map(|i| w.add_human(&format!("Spieler-mit-Name{i}"), Class::Rifle).unwrap()).collect();
    assert!(w.add_human("zu viel", Class::Rifle).is_none());
    for _ in 0..200 {
        w.event(EV_SHOT, 1, 0, V3::default(), V3::default());
    }
    for id in &ids {
        let s = w.snapshot_for(*id).unwrap();
        assert!(s.len() <= MAX_PACKET, "{}", s.len());
        assert!(s.len() > 1200, "Ereignisse füllen den Rest");
    }
    assert!(w.roster().len() <= MAX_PACKET);
}

#[test]
fn a_busy_round_runs_without_panics() {
    let mut w = world(Config { bots: 32, difficulty: 2, tickets: 200, ..Config::default() });
    let mut pilots: Vec<Pilot> = (0..8).map(|i| Pilot::join(&mut w, "x", Class::from_u8(i % 3))).collect();
    let mut rng = Rng::new(5);
    for t in 0..30 * 120 {
        for p in &mut pilots {
            if t % 20 == 0 {
                p.cmd.buttons = (rng.next_u64() & 0xFF) as u8 | BTN_FWD;
                p.cmd.yaw = rng.range(-1.0, 1.0);
                p.cmd.pitch = rng.range(-0.3, 0.3);
                p.cmd.shot = p.cmd.shot.wrapping_add(1);
                p.cmd.ability = p.cmd.ability.wrapping_add(1);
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
        let mut w = world(Config { difficulty: 0, ..quiet() });
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        let k = board(&mut w, &mut p, kind);
        let at = w.vehicles[k].pos;
        let yaw = w.vehicles[k].yaw;
        let dir = dir_from(yaw, 0.0);
        let bot = add_bot_at(&mut w, at.x + dir.x * 14.0, at.z + dir.z * 14.0);
        let target = w.soldiers[bot].pos.add(v3(0.0, 1.0, 0.0));
        let muzzle = at.add(v3(0.0, vehicles::muzzle_height(kind), 0.0));
        let (ay, ap) = yaw_pitch_to(muzzle, target);
        if kind == vehicles::KIND_PLANE {
            // Am Boden zeigt die Flugzeugwaffe entlang des Rumpfs.
            w.soldiers[bot].pos = v3(muzzle.x + dir.x * 14.0, muzzle.y - 1.0, muzzle.z + dir.z * 14.0);
            w.soldiers[bot].history = [w.soldiers[bot].pos; HISTORY];
        }
        p.cmd.yaw = ay;
        p.cmd.pitch = ap;
        p.cmd.buttons = BTN_FIRE;
        p.run(&mut w, 20);
        assert!(w.soldiers[bot].hp < 100.0, "Bordwaffe {kind}");
    }

    let mut w = world(Config { difficulty: 0, ..quiet() });
    let mut driver = Pilot::join(&mut w, "A", Class::Rifle);
    let mut guest = Pilot::join(&mut w, "B", Class::Rifle);
    board(&mut w, &mut driver, vehicles::KIND_BOAT);
    board(&mut w, &mut guest, vehicles::KIND_BOAT);
    let ammo = guest.me(&w).ammo;
    guest.cmd.buttons = BTN_FIRE;
    guest.run(&mut w, 10);
    assert!(guest.me(&w).ammo < ammo, "Mitfahrer schießt selbst");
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
        let walk = start.z - w.level.move_infantry(start.x, start.z, 0.0, BTN_FWD, DT).1;
        p.cmd.buttons = BTN_FWD | BTN_UP | BTN_SPRINT;
        p.cmd.stance = STANCE_JUMP;
        p.run(&mut w, 1);
        assert!(weapon(class).spread_aim < weapon(class).spread_hip);
        if class == Class::Sniper {
            assert_eq!(start, p.me(&w).pos);
        } else {
            assert!((start.z - p.me(&w).pos.z - walk * 0.55).abs() < 0.0001);
        }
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
fn crouch_changes_shot_origin_and_hit_box() {
    let mut w = world(quiet());
    let mut p = Pilot::join(&mut w, "A", Class::Medic);
    let pos = p.me(&w).pos;
    let shot = combat::Shot {
        shooter: FIRST_BOT_ID, team: TEAM_BOTS,
        origin: pos.add(v3(0.0, EYE, 2.0)), dir: v3(0.0, 0.0, -1.0),
        range: 3.0, damage: 10.0, rewind: 0.0, vehicle_damage: 0.0,
    };
    assert!(matches!(w.trace(&shot).0, combat::Target::Soldier(_)));
    p.cmd.stance = STANCE_CROUCH;
    p.cmd.shot += 1;
    p.run(&mut w, 1);
    assert!(matches!(w.trace(&shot).0, combat::Target::None));
    let event = w.events.iter().find(|e| e.kind == EV_SHOT).unwrap();
    assert!((event.from.y - pos.y - 1.05).abs() < 0.001);
}
