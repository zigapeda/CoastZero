//! Wie voll wird eine Map? Rechnet Runden ohne Netz und schreibt Standbilder als Text für client/tests/crowd_shots.gd.
//! Aufruf: cargo run --release --example crowd -- ORDNER [MAP[:64|:16] …]     (alles zusammen: tools/crowd_shots.sh)
//!
//! Die Bots spielen mit der echten KI. Die Menschen sind ein einfacher Ersatz: Sie laufen über das Wegenetz zu
//! den offenen Zielen und schießen auf sichtbare Gegner. Fahrzeuge benutzen sie nicht; wer auf einem Schiff
//! beginnt, wird nach der Fahrzeit eines Boots an Land gesetzt. Das letzte Ziel lässt sich nicht ganz einnehmen,
//! damit keine Runde vor dem letzten Bild endet.

use std::fmt::Write;

use coastzero_server::level::{Mode, BTN_FIRE, BTN_FWD, BTN_SPRINT, MAPS};
use coastzero_server::math::{dir_from, v3, wrap_angle, yaw_pitch_to, Rng, V3};
use coastzero_server::rotation::{Stop, Weather};
use coastzero_server::sim::{Class, Cmd, Config, World, EYE, TEAM_BOTS, TEAM_PLAYERS, TICK_RATE};

/// Menschen und Bots je Besetzung.
const CROWDS: [(usize, usize); 2] = [(16, 48), (4, 12)];
const SHOTS: [u32; 3] = [30, 90, 180];
const SEEDS: u64 = 3;
const SIGHT: f32 = 80.0;
const NEAR: f32 = 50.0;
const BOAT_SPEED: f32 = 10.0;

#[derive(Default, Clone)]
struct Mind {
    cmd: Cmd,
    guard: usize,
    think: u32,
    afloat: u32,
    foe: Option<u8>,
    /// Erst ab diesem Tick geht es los, damit nicht alle in derselben Spur laufen.
    wait: u32,
    shore: Option<V3>,
}

fn eye(p: V3) -> V3 {
    p.add(v3(0.0, EYE, 0.0))
}

fn choose_post(w: &World, n: usize, rng: &mut Rng) -> usize {
    let open: Vec<usize> = (0..w.round.stages).filter(|k| w.round.is_open(*k)).collect();
    let wanted: Vec<usize> = open.iter().copied().filter(|k| !w.round.owns(TEAM_PLAYERS, *k)).collect();
    let goals = if wanted.is_empty() { open } else { wanted };
    if goals.is_empty() {
        return 0;
    }
    let goal = goals[n % goals.len()];
    let o = &w.level.objectives[goal];
    let posts: Vec<usize> = (0..w.level.guards.len()).filter(|g| w.level.guards[*g].stage == goal).collect();
    let inside: Vec<usize> = posts.iter().copied().filter(|g| (w.level.guards[*g].x - o.x).hypot(w.level.guards[*g].z - o.z) < o.radius).collect();
    let posts = if inside.is_empty() { posts } else { inside };
    posts[(rng.unit() * posts.len() as f32) as usize % posts.len()]
}

/// Nächster Landpunkt mit Weg zum Posten, vom Schiff aus gesehen.
fn landing(w: &World, guard: usize, from: V3, spread: f32) -> Option<V3> {
    let l = &w.level;
    let mut best: Option<(f32, V3)> = None;
    let mut z = l.zmin + 2.0;
    while z < l.zmax - 2.0 {
        let mut x = l.xmin + 2.0;
        while x < l.xmax - 2.0 {
            let p = v3(x, l.height(x, z), z);
            let d = (x - from.x - spread).hypot(z - from.z);
            if best.is_none_or(|b| d < b.0) && p.y > 0.0 && w.nav.reachable(guard, p) && !l.overlaps_at(x, z, p.y, 0.5) {
                best = Some((d, p));
            }
            x += 2.0;
        }
        z += 2.0;
    }
    best.map(|b| b.1)
}

fn play(w: &mut World, i: usize, n: usize, mind: &mut Mind, rng: &mut Rng) {
    let tick = w.tick;
    mind.cmd.seq += 1;
    mind.cmd.view_tick = tick as f32;
    mind.cmd.class = (n % 4) as u8;
    mind.cmd.buttons = 0;
    mind.cmd.stance = 0;
    let (pos, alive, id) = (w.soldiers[i].pos, w.soldiers[i].alive, w.soldiers[i].id);
    if !alive {
        mind.think = 0;
        mind.afloat = 0;
        mind.shore = None;
        mind.wait = tick + (rng.unit() * 90.0) as u32;
        // Am vordersten eigenen Ziel wieder einsteigen, sonst an der Basis.
        let held = (0..w.round.stages).rev().find(|k| w.round.owns(TEAM_PLAYERS, *k));
        mind.cmd.spawn = held.map_or(1, |k| w.goal_spawn(k));
        if tick % 90 == 0 {
            mind.cmd.confirm = mind.cmd.confirm.wrapping_add(1);
        }
        w.push_cmd(id, mind.cmd);
        return;
    }
    if tick >= mind.think {
        mind.guard = choose_post(w, n, rng);
        mind.think = tick + TICK_RATE * 15;
    }
    if !w.nav.reachable(mind.guard, pos) && w.nav.distance(mind.guard, pos).is_none() {
        mind.afloat += 1;
        if mind.shore.is_none() {
            mind.shore = landing(w, mind.guard, pos, (n % 8) as f32 * 5.0 - 17.0);
        }
        if let Some(shore) = mind.shore {
            if mind.afloat as f32 / TICK_RATE as f32 >= shore.sub(pos).len_xz() / BOAT_SPEED {
                (w.soldiers[i].pos, w.soldiers[i].vy) = (shore, 0.0);
                (mind.afloat, mind.shore) = (0, None);
            }
        }
        w.push_cmd(id, mind.cmd);
        return;
    }
    if (tick + n as u32) % 10 == 0 {
        let sees = |s: &&coastzero_server::sim::Soldier| s.alive && s.team != TEAM_PLAYERS && s.pos.sub(pos).len() < SIGHT;
        mind.foe = w.soldiers.iter().filter(sees).filter(|s| w.level.line_of_sight(eye(pos), s.pos.add(v3(0.0, 1.1, 0.0))))
            .min_by(|a, b| a.pos.sub(pos).len().total_cmp(&b.pos.sub(pos).len())).map(|s| s.id);
    }
    let foe = mind.foe.and_then(|f| w.index_of(f)).filter(|f| w.soldiers[*f].alive).map(|f| w.soldiers[f].pos);
    // Abwechselnd schießen und vorrücken, damit niemand beim ersten Sichtkontakt stehen bleibt.
    if let (Some(at), true) = (foe, (tick / TICK_RATE + n as u32) % 3 != 0) {
        let (yaw, pitch) = yaw_pitch_to(eye(pos), at.add(v3(0.0, 1.1, 0.0)));
        mind.cmd.yaw = yaw + rng.range(-0.035, 0.035);
        mind.cmd.pitch = pitch + rng.range(-0.025, 0.025);
        mind.cmd.buttons = BTN_FIRE;
        if tick % 15 == 0 {
            mind.cmd.shot = mind.cmd.shot.wrapping_add(1);
        }
    } else {
        let g = w.level.guards[mind.guard];
        // Wer einem Kameraden auf den Fersen ist, lässt ihm Vorsprung.
        let crowded = w.soldiers.iter().take(i).any(|s| s.human.is_some() && s.alive && s.pos.sub(pos).len() < 2.0) && (tick / 15 + n as u32) % 2 == 0;
        if tick >= mind.wait && !crowded && (g.x - pos.x).hypot(g.z - pos.z) > 3.0 {
            let to = w.nav.next_step(mind.guard, pos);
            mind.cmd.yaw = yaw_pitch_to(pos, to).0;
            mind.cmd.pitch = 0.0;
            mind.cmd.buttons = BTN_FWD | BTN_SPRINT;
        }
    }
    if w.soldiers[i].ammo[0] == 0 && tick % 30 == 0 {
        mind.cmd.reload = mind.cmd.reload.wrapping_add(1);
    }
    w.soldiers[i].reserve = [200, 60];
    w.push_cmd(id, mind.cmd);
}

/// Hält das Ziel, mit dem eine Seite gewinnen würde, kurz vor der Einnahme fest. Wahr, wenn das nötig war.
fn keep_open(w: &mut World) -> bool {
    let mut held = false;
    for (team, end) in [(TEAM_PLAYERS, 1.0), (TEAM_BOTS, 0.0)] {
        let left: Vec<usize> = (0..w.round.stages).filter(|k| !w.round.owns(team, *k)).collect();
        // Fehlt überall nur noch ein Schritt, fiele die Runde in diesem Tick.
        if left.iter().all(|k| (w.round.progress[*k] - end).abs() < 0.03) {
            if let Some(k) = left.last() {
                w.round.progress[*k] = w.round.progress[*k].clamp(0.02, 0.98);
                held = true;
            }
        }
    }
    held
}

/// Größter Pulk: so viele Bots zu Fuß stehen höchstens in einem Kreis von 8 m.
fn cluster(w: &World) -> usize {
    let on_foot: Vec<V3> = w.soldiers.iter().filter(|s| s.alive && s.human.is_none() && s.vehicle.is_none()).map(|s| s.pos).collect();
    on_foot.iter().map(|a| on_foot.iter().filter(|b| b.sub(*a).len() < 8.0).count()).max().unwrap_or(0)
}

/// Sichtbare Figuren im Blickfeld einer Spielerkamera (Bildwinkel wie im Spiel, 16:9).
fn in_view(w: &World, i: usize, yaw: f32) -> usize {
    let from = eye(w.soldiers[i].pos);
    w.soldiers.iter().enumerate().filter(|(k, s)| {
        let d = s.pos.sub(w.soldiers[i].pos);
        *k != i && s.alive && d.len() < 120.0 && {
            let off = wrap_angle(yaw_pitch_to(from, s.pos).0 - yaw);
            off.abs() < 0.9 && w.level.line_of_sight(from, s.pos.add(v3(0.0, 1.1, 0.0)))
        }
    }).count()
}

fn frame(w: &World, out: &mut String, secs: u32, won: bool) {
    let bits = |f: &dyn Fn(usize) -> bool| (0..w.round.stages).filter(|k| f(*k)).fold(0, |m, k| m | 1 << k);
    let ours = bits(&|k| w.round.owns(TEAM_PLAYERS, k));
    let open = bits(&|k| w.round.is_open(k));
    let neutral = bits(&|k| w.round.owner[k] == 255);
    writeln!(out, "frame {secs} {ours} {open} {neutral} {}", won as u8).unwrap();
    // Belebtester Blick eines lebenden Menschen; ist keiner da, der eines Bots.
    let mut best = (0, 0, 0.0);
    for humans in [true, false] {
        for (i, s) in w.soldiers.iter().enumerate().filter(|(_, s)| s.alive && s.vehicle.is_none() && s.human.is_some() == humans) {
            // Figuren haben untereinander keine Kollision: Wer in einer anderen steckt, sieht nichts.
            if w.soldiers.iter().any(|o| o.id != s.id && o.alive && o.pos.sub(s.pos).len() < 1.3) {
                continue;
            }
            for a in 0..16 {
                let yaw = a as f32 * std::f32::consts::TAU / 16.0;
                // Keine Bilder, in denen ein Rücken oder eine Wand alles verdeckt.
                let ahead = |d: f32| (-2..=2).all(|k| w.level.raycast(eye(s.pos), dir_from(yaw + k as f32 * 0.3, 0.0), d) >= d);
                if !ahead(5.0) || w.soldiers.iter().any(|o| o.id != s.id && o.alive && o.pos.sub(s.pos).len() < 3.0 && wrap_angle(yaw_pitch_to(eye(s.pos), o.pos).0 - yaw).abs() < 1.2) {
                    continue;
                }
                let n = in_view(w, i, yaw);
                if n > best.0 {
                    best = (n, s.id, yaw);
                }
            }
        }
        if best.0 > 0 {
            break;
        }
    }
    if let Some(i) = w.index_of(best.1) {
        let p = w.soldiers[i].pos;
        writeln!(out, "cam {:.2} {:.2} {:.2} {:.3} {} {}", p.x, p.y + EYE, p.z, best.2, best.0, best.1).unwrap();
    }
    for s in &w.soldiers {
        let stance = if s.prone { 2 } else { s.crouching as u8 };
        writeln!(out, "man {} {} {} {:.2} {:.2} {:.2} {:.3} {} {} {}", s.id, s.team, s.class as u8, s.pos.x, s.pos.y, s.pos.z, s.yaw, s.alive as u8, s.vehicle.is_some() as u8, stance).unwrap();
    }
    for v in w.vehicles.iter().filter(|v| v.alive) {
        writeln!(out, "car {} {:.2} {:.2} {:.2} {:.3} {:.3} {:.3}", v.kind, v.pos.x, v.pos.y, v.pos.z, v.yaw, v.pitch, v.roll).unwrap();
    }
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let dir = args.first().expect("Aufruf: crowd ORDNER [MAP …]");
    println!("map;menschen;bots;gegner_{NEAR}m;figuren_{NEAR}m;sichtbare_gegner_{SIGHT}m;alle_s_ausfall;lebende_menschen;lebende_bots;pulk_mittel;pulk_max;s_ab_15_bots;einnahmen_bots;ende_s;tick_ms_mittel;tick_ms_max;stand_duck_liegt_%;plaene");
    for (map, info) in MAPS.iter().enumerate().filter(|(_, m)| args.len() < 2 || args[1..].iter().any(|a| a.split(':').next() == Some(m.id))) {
        for (humans, bots) in CROWDS {
            if args.len() > 1 && !args[1..].iter().any(|a| *a == info.id || *a == format!("{}:{}", info.id, humans + bots)) {
                continue;
            }
            let (mut samples, mut near, mut around, mut seen, mut deaths, mut lived, mut foes, mut checks) = (0u32, 0, 0, 0, 0, 0, 0, 0u32);
            let mut ends = vec![];
            let (mut slow, mut busy, mut poses) = (0f32, 0f64, [0u32; 3]);
            let mut styles: std::collections::HashMap<(u64, u32), String> = Default::default();
            let (mut pulk, mut pulk_max, mut jam, mut taken) = (0, 0, 0, 0);
            for seed in 0..SEEDS {
                let mut w = World::new(Config {
                    bots,
                    max_players: humans,
                    tickets: 5000,
                    bot_tickets: 500,
                    seed: 1944 + seed,
                    rotation: vec![Stop { map, back: false, both: false, night: false, weather: Weather::Clear }],
                    ..Config::default()
                });
                let mut rng = Rng::new(77 + seed);
                let ids: Vec<u8> = (0..humans).map(|n| w.add_human(&format!("Mensch {}", n + 1), Class::from_u8(n as u8 % 4)).unwrap()).collect();
                let mut minds: Vec<Mind> = (0..humans).map(|n| Mind { wait: n as u32 * 18, ..Mind::default() }).collect();
                let mut won = false;
                let mut out = String::new();
                for t in 1..=SHOTS[2] * TICK_RATE {
                    for n in 0..humans {
                        let i = w.index_of(ids[n]).unwrap();
                        play(&mut w, i, n, &mut minds[n], &mut rng);
                    }
                    won |= keep_open(&mut w) && w.round.mode == Mode::Attack;
                    let before = w.round.owner;
                    let clock = std::time::Instant::now();
                    w.step();
                    let took = clock.elapsed().as_secs_f32() * 1000.0;
                    slow = slow.max(took);
                    busy += took as f64;
                    for p in &w.plans {
                        styles.insert((seed, p.squad), format!("{:?}", p.style));
                    }
                    for s in w.soldiers.iter().filter(|s| s.alive && s.human.is_none() && s.vehicle.is_none()) {
                        poses[if s.prone { 2 } else { s.crouching as usize }] += 1;
                    }
                    taken += (0..w.round.stages).filter(|k| w.round.owner[*k] == TEAM_BOTS && before[*k] != TEAM_BOTS).count();
                    let secs = t / TICK_RATE;
                    if t % TICK_RATE == 0 && w.round.playing() && !won && secs >= SHOTS[0] {
                        checks += 1;
                        let c = cluster(&w);
                        pulk += c;
                        pulk_max = pulk_max.max(c);
                        jam += (c >= 15) as u32;
                        foes += w.soldiers.iter().filter(|s| s.alive && s.human.is_none()).count();
                        for s in w.soldiers.iter().filter(|s| s.alive && s.human.is_some()) {
                            lived += 1;
                            samples += 1;
                            let close: Vec<_> = w.soldiers.iter().filter(|o| o.id != s.id && o.alive).map(|o| (o.team != s.team, o.pos.sub(s.pos).len(), o.pos)).collect();
                            around += close.iter().filter(|o| o.1 < NEAR).count();
                            near += close.iter().filter(|o| o.0 && o.1 < NEAR).count();
                            seen += close.iter().filter(|o| o.0 && o.1 < SIGHT && w.level.line_of_sight(eye(s.pos), o.2.add(v3(0.0, 1.1, 0.0)))).count();
                        }
                    }
                    if !w.round.playing() && ends.len() <= seed as usize {
                        ends.push(secs);
                        frame(&w, &mut out, secs, won);
                        break;
                    }
                    if t % TICK_RATE == 0 && SHOTS.contains(&secs) {
                        frame(&w, &mut out, secs, won);
                    }
                }
                if ends.len() <= seed as usize {
                    ends.push(0);
                }
                deaths += w.soldiers.iter().filter(|s| s.human.is_some()).map(|s| s.deaths as u32).sum::<u32>();
                if seed == 0 {
                    std::fs::write(format!("{dir}/{}-{}.txt", info.id, humans + bots), out).expect("Schreiben");
                }
            }
            let mean = |v: usize| v as f32 / samples.max(1) as f32;
            println!("{};{humans};{bots};{:.1};{:.1};{:.1};{:.0};{:.1};{:.1};{:.1};{pulk_max};{jam};{taken};{ends:?};{:.2};{slow:.1};{:?};{:?}", info.id, mean(near), mean(around), mean(seen),
                samples as f32 / deaths.max(1) as f32, lived as f32 / checks.max(1) as f32, foes as f32 / checks.max(1) as f32, pulk as f32 / checks.max(1) as f32,
                busy / (SEEDS * (SHOTS[2] * TICK_RATE) as u64) as f64, poses.map(|p| p * 100 / poses.iter().sum::<u32>().max(1)),
                ["Front", "Flank", "Rear", "Ambush"].map(|s| styles.values().filter(|v| *v == s).count()));
        }
    }
}
