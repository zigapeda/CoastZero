//! Verteidiger-Bots: Wache → Alarm/Gefecht → Suche → Rückkehr.

use super::combat::Shot;
use super::*;

const VIEW_RANGE: f32 = 65.0;
const VEHICLE_VIEW_RANGE: f32 = 90.0;
const LEASH: f32 = 28.0;
const BOT_SPEED: f32 = 3.6;
/// Wahrnehmung jedes Bots alle 6 Ticks (5 Hz), über die Ticks verteilt.
const SENSE_EVERY: u32 = 6;
/// Um die Sammelpunkte werden Menschen erst beachtet, wenn sie selbst schießen.
const SPAWN_SHELTER: f32 = 10.0;
const POST_OFFSETS: [(f32, f32); 9] = [(0.0, 0.0), (1.5, 0.0), (-1.5, 0.0), (0.0, 1.5), (0.0, -1.5), (1.5, 1.5), (-1.5, -1.5), (1.5, -1.5), (-1.5, 1.5)];

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Mode {
    Guard,
    Combat,
    Search,
    Return,
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Foe {
    Soldier(u8),
    Vehicle(usize),
}

pub struct Bot {
    pub stage: usize,
    /// Index in `level.guards` und damit auch des Distanzfelds.
    pub guard: usize,
    /// Eigener Stehplatz am Posten, damit Bots nicht ineinander stehen.
    pub post: (f32, f32),
    pub mode: Mode,
    pub foe: Option<Foe>,
    pub reaction: f32,
    pub unseen_t: f32,
    pub burst: u8,
    pub pause: f32,
    pub last_known: V3,
    pub mode_t: f32,
    pub stuck_t: f32,
    pub stuck_pos: V3,
    pub rocket: bool,
    pub rocket_cd: f32,
}

impl World {
    fn guard_for(&self, stage: usize, nth: usize) -> usize {
        let list: Vec<usize> = (0..self.level.guards.len()).filter(|g| self.level.guards[*g].stage == stage).collect();
        list[nth % list.len()]
    }

    /// Verteilt die Bots: 70 % auf das aktuelle Ziel, 30 % auf das folgende.
    pub fn bot_assignment(&self, k: usize) -> (usize, usize) {
        let last = self.level.objectives.len() - 1;
        let cur = self.round.stage.min(last);
        let ahead = k % 10 >= 7 && cur < last;
        let stage = if ahead { cur + 1 } else { cur };
        let nth = if ahead { (k / 10) * 3 + (k % 10 - 7) } else if cur < last { (k / 10) * 7 + k % 10 } else { k };
        (stage, self.guard_for(stage, nth))
    }

    /// Freie Reihenfolge: das offene Ziel mit den wenigsten Verteidigern, dort der leerste Posten.
    fn assign_free(&self, skip: u8) -> (usize, usize, (f32, f32)) {
        let others: Vec<&Bot> = self.soldiers.iter().filter(|s| s.id != skip).filter_map(|s| s.bot.as_ref()).collect();
        let stage = (0..self.round.stages)
            .filter(|k| self.round.is_open(*k))
            .min_by_key(|k| others.iter().filter(|b| b.stage == *k).count())
            .unwrap_or(self.round.stages - 1);
        let guard = (0..self.level.guards.len())
            .filter(|g| self.level.guards[*g].stage == stage)
            .min_by_key(|g| others.iter().filter(|b| b.guard == *g).count())
            .unwrap_or(0);
        let taken = others.iter().filter(|b| b.guard == guard).count();
        (stage, guard, self.nth_post(guard, taken))
    }

    fn placement(&self, k: usize) -> (usize, usize, (f32, f32)) {
        if self.round.free_order {
            return self.assign_free(FIRST_BOT_ID + k as u8);
        }
        let (stage, guard) = self.bot_assignment(k);
        (stage, guard, self.post_for(k, guard))
    }

    fn post_for(&self, k: usize, guard: usize) -> (f32, f32) {
        self.nth_post(guard, (0..k).filter(|j| self.bot_assignment(*j).1 == guard).count())
    }

    fn nth_post(&self, guard: usize, taken: usize) -> (f32, f32) {
        let spot = self.level.guards[guard];
        let floors = !self.level.solids.boxes.is_empty();
        let at = v3(spot.x, spot.y, spot.z);
        let free: Vec<(f32, f32)> = POST_OFFSETS
            .iter()
            .map(|(dx, dz)| (spot.x + dx, spot.z + dz))
            .filter(|(x, z)| !self.level.overlaps_at(*x, *z, spot.y, BODY_HALF) && !self.level.too_deep(*x, *z))
            // Mit Etagen darf zwischen Posten und Platz weder Wand noch Abgrund liegen.
            .filter(|(x, z)| !floors || self.level.walk_clear(at, *x, *z).is_some())
            .collect();
        free.get(taken % free.len().max(1)).copied().unwrap_or((spot.x, spot.z))
    }

    /// So viele Verteidiger soll die Runde gerade haben.
    pub fn target_bots(&self) -> usize {
        if self.cfg.auto_bots {
            let base = 8 + 3 * self.humans().saturating_sub(1);
            // Bei freier Reihenfolge verteilen sie sich, also braucht jedes offene Ziel genug.
            let spread = if self.round.free_order {
                (0..self.round.stages).filter(|k| self.round.is_open(*k)).count() * (3 + self.humans().max(1))
            } else {
                0
            };
            base.max(spread).min(self.cfg.bots)
        } else {
            self.cfg.bots
        }
    }

    fn new_bot(&self, k: usize) -> Soldier {
        let (stage, guard, post) = self.placement(k);
        let id = FIRST_BOT_ID + k as u8;
        let mut s = World::blank_soldier(id, TEAM_BOTS, Class::Rifle, format!("Garde {}", k + 1));
        s.pos = v3(post.0, self.level.floor_at(post.0, post.1, self.level.guards[guard].y), post.1);
        s.history = [s.pos; HISTORY];
        s.yaw = self.level.guards[guard].yaw;
        s.alive = true;
        s.bot = Some(Bot {
            stage,
            guard,
            post,
            mode: Mode::Guard,
            foe: None,
            reaction: 0.0,
            unseen_t: 0.0,
            burst: 0,
            pause: 0.0,
            last_known: s.pos,
            mode_t: 0.0,
            stuck_t: 0.0,
            stuck_pos: s.pos,
            rocket: k % 5 == 4,
            rocket_cd: 4.0,
        });
        s
    }

    pub fn spawn_all_bots(&mut self) {
        self.soldiers.retain(|s| s.bot.is_none());
        self.reinforce_cd = [0.0; MAX_OBJECTIVES];
        for k in 0..self.target_bots() {
            let bot = self.new_bot(k);
            self.soldiers.push(bot);
        }
    }

    /// Gleicht die Bot-Zahl an die Spielerzahl an: neue rücken als Nachschub an,
    /// überzählige verschwinden erst, wenn sie gefallen sind.
    pub fn sync_bots(&mut self) {
        let target = self.target_bots();
        self.soldiers.retain(|s| s.bot.is_none() || s.alive || ((s.id - FIRST_BOT_ID) as usize) < target);
        for k in 0..target {
            if self.index_of(FIRST_BOT_ID + k as u8).is_none() {
                let mut bot = self.new_bot(k);
                bot.alive = false;
                bot.hp = 0.0;
                self.soldiers.push(bot);
            }
        }
    }

    /// Nach einem Stufenwechsel neue Wachposten zuweisen.
    pub fn reassign_bots(&mut self) {
        for i in 0..self.soldiers.len() {
            if self.soldiers[i].bot.is_none() {
                continue;
            }
            let stage = self.soldiers[i].bot.as_ref().unwrap().stage;
            if self.round.free_order && self.round.is_open(stage) {
                continue; // nur die Verteidiger gefallener Ziele ziehen um
            }
            let k = (self.soldiers[i].id - FIRST_BOT_ID) as usize;
            let (stage, guard, post) = self.placement(k);
            let b = self.soldiers[i].bot.as_mut().unwrap();
            b.stage = stage;
            b.guard = guard;
            b.post = post;
            if b.mode == Mode::Guard {
                b.mode = Mode::Return;
            }
        }
    }

    /// Nachschub nur, solange niemand in der Nähe des zugewiesenen Ziels oder des Spawns ist,
    /// und höchstens ein Bot pro Wartezeit und Ziel.
    fn try_respawn_bot(&mut self, i: usize) {
        let stage = self.soldiers[i].bot.as_ref().unwrap().stage;
        if self.reinforce_cd[stage] > 0.0 {
            return;
        }
        let obj = &self.level.objectives[stage];
        let near = |x: f32, z: f32, r: f32| {
            self.soldiers.iter().any(|s| s.team == TEAM_PLAYERS && s.alive && (s.pos.x - x).hypot(s.pos.z - z) < r)
        };
        if near(obj.x, obj.z, 32.0) {
            return;
        }
        let spots: Vec<Spot> = self.level.bot_spawns.iter().copied().filter(|p| p.stage == stage && !near(p.x, p.z, 25.0)).collect();
        if spots.is_empty() {
            return;
        }
        let spot = spots[self.rng.next_u64() as usize % spots.len()];
        // Mit mehr Menschen kommt der Nachschub schneller.
        self.reinforce_cd[stage] = 3.0 / (1.0 + self.humans().saturating_sub(1) as f32 / 3.0);
        let mut x = spot.x + self.rng.range(-1.5, 1.5);
        if self.level.overlaps_block(x, spot.z, BODY_HALF) || self.level.too_deep(x, spot.z) {
            x = spot.x;
        }
        let y = self.level.height(x, spot.z);
        let s = &mut self.soldiers[i];
        s.pos = v3(x, y, spot.z);
        s.history = [s.pos; HISTORY];
        s.alive = true;
        s.hp = 100.0;
        let b = s.bot.as_mut().unwrap();
        b.mode = Mode::Return;
        b.foe = None;
    }

    /// Treffer: zum Schützen drehen, ihn suchen und Nachbarn warnen.
    pub fn alert_bot(&mut self, i: usize, from: V3) {
        let pos = self.soldiers[i].pos;
        for k in 0..self.soldiers.len() {
            let s = &mut self.soldiers[k];
            if !s.alive || s.pos.sub(pos).len_xz() > 14.0 {
                continue;
            }
            let Some(b) = s.bot.as_mut() else { continue };
            if b.mode != Mode::Combat {
                b.mode = Mode::Search;
                b.mode_t = 0.0;
                b.last_known = from;
                s.yaw = yaw_pitch_to(s.pos, from).0;
            }
        }
    }

    fn foe_point(&self, foe: Foe) -> Option<V3> {
        match foe {
            Foe::Soldier(id) => {
                let s = &self.soldiers[self.index_of(id)?];
                (s.alive && s.vehicle.is_none()).then(|| s.chest())
            }
            Foe::Vehicle(v) => {
                let v = &self.vehicles[v];
                (v.alive && v.occupied()).then(|| v.aim_point())
            }
        }
    }

    /// Nächstes sichtbares Ziel; außerhalb des Gefechts nur im Sichtfeld oder ganz nah.
    fn sense(&self, i: usize) -> Option<Foe> {
        let s = &self.soldiers[i];
        let eye = s.pos.add(v3(0.0, EYE, 0.0));
        let b = s.bot.as_ref().unwrap();
        let alert = b.mode != Mode::Guard;
        let mut found: Vec<(f32, Foe, V3)> = vec![];
        let sheltered = |o: &Soldier| o.fired_t > 3.0 && self.near_rally(o.pos, SPAWN_SHELTER);
        for o in &self.soldiers {
            if o.team != TEAM_PLAYERS || !o.alive || o.vehicle.is_some() || sheltered(o) {
                continue;
            }
            let p = o.chest();
            let d = p.sub(eye).len();
            if d > VIEW_RANGE {
                continue;
            }
            let off = wrap_angle(yaw_pitch_to(eye, p).0 - s.yaw).abs();
            if !alert && d > 12.0 && off > 1.75 {
                continue;
            }
            found.push((d, Foe::Soldier(o.id), p));
        }
        for (k, v) in self.vehicles.iter().enumerate() {
            if !v.alive || !v.occupied() {
                continue;
            }
            let p = v.aim_point();
            let d = p.sub(eye).len();
            if d <= VEHICLE_VIEW_RANGE {
                // Raketenschützen bevorzugen Fahrzeuge; ohne geladene Granate
                // lohnt ein Panzer für die anderen kaum.
                let weight = if b.rocket {
                    0.3
                } else if v.kind == vehicles::KIND_TANK && b.rocket_cd > 0.0 {
                    3.0
                } else {
                    1.2
                };
                found.push((d * weight, Foe::Vehicle(k), p));
            }
        }
        found.sort_by(|a, b| a.0.total_cmp(&b.0));
        found.into_iter().find(|(_, _, p)| self.level.line_of_sight(eye, *p) && !self.smoke_between(eye, *p)).map(|f| f.1)
    }

    pub fn run_bot(&mut self, i: usize) {
        if !self.round.playing() {
            return;
        }
        if !self.soldiers[i].alive {
            self.soldiers[i].respawn_t -= DT;
            if self.soldiers[i].respawn_t <= 0.0 {
                self.try_respawn_bot(i);
            }
            return;
        }
        let id = self.soldiers[i].id;
        self.soldiers[i].bot.as_mut().unwrap().rocket_cd -= DT;
        if (self.tick + id as u32) % SENSE_EVERY == 0 {
            let seen = self.sense(i);
            let diff = self.cfg.difficulty;
            let reaction = if diff >= 2 { 0.4 } else { 0.8 } + self.rng.range(0.0, 0.3);
            let point = seen.and_then(|f| self.foe_point(f));
            let b = self.soldiers[i].bot.as_mut().unwrap();
            if let (Some(f), Some(p)) = (seen, point) {
                if b.mode != Mode::Combat {
                    b.mode = Mode::Combat;
                    b.reaction = reaction;
                    b.burst = 0;
                    b.pause = 0.0;
                }
                b.foe = Some(f);
                b.last_known = p;
                b.unseen_t = 0.0;
            } else if b.mode == Mode::Combat {
                b.unseen_t += SENSE_EVERY as f32 * DT;
            }
        }
        match self.soldiers[i].bot.as_ref().unwrap().mode {
            Mode::Guard => {
                let phase = self.tick as f32 * DT * 0.5 + id as f32;
                let facing = self.level.guards[self.soldiers[i].bot.as_ref().unwrap().guard].yaw;
                let s = &mut self.soldiers[i];
                s.yaw = turn_towards(s.yaw, facing + phase.sin() * 0.9, 1.5 * DT);
                s.pitch = 0.0;
            }
            Mode::Combat => self.bot_combat(i),
            Mode::Search => self.bot_search(i),
            Mode::Return => self.bot_return(i),
        }
    }

    fn bot_combat(&mut self, i: usize) {
        let s = &self.soldiers[i];
        let (pos, id, yaw) = (s.pos, s.id, s.yaw);
        let b = s.bot.as_ref().unwrap();
        let point = b.foe.and_then(|f| self.foe_point(f));
        let (foe, unseen) = (b.foe, b.unseen_t);
        let (Some(point), Some(foe)) = (point, foe) else {
            let b = self.soldiers[i].bot.as_mut().unwrap();
            b.mode = Mode::Search;
            b.mode_t = 0.0;
            return;
        };
        if unseen > 1.2 {
            let b = self.soldiers[i].bot.as_mut().unwrap();
            b.mode = Mode::Search;
            b.mode_t = 0.0;
            return;
        }
        let eye = pos.add(v3(0.0, EYE, 0.0));
        let (ty, tp) = yaw_pitch_to(eye, point);
        let yaw = turn_towards(yaw, ty, 5.0 * DT);
        let s = &mut self.soldiers[i];
        s.yaw = yaw;
        s.pitch = tp;
        let b = s.bot.as_mut().unwrap();
        b.reaction -= DT;
        b.pause -= DT;
        if b.reaction > 0.0 || b.pause > 0.0 || unseen > 0.0 || wrap_angle(ty - yaw).abs() > 0.2 {
            return;
        }
        let diff = self.cfg.difficulty;
        // Raketenschützen feuern auf jedes Fahrzeug; alle anderen haben gegen den Panzer
        // eine schwächere Granate mit langer Ladezeit, damit er nie unverwundbar ist.
        let tank = matches!(foe, Foe::Vehicle(v) if self.vehicles[v].kind == vehicles::KIND_TANK);
        if matches!(foe, Foe::Vehicle(_)) && (b.rocket || tank) && b.rocket_cd <= 0.0 {
            let (cooldown, damage) = if b.rocket { (6.0, 90.0) } else { (14.0, 45.0) };
            b.rocket_cd = cooldown;
            b.pause = 1.0;
            self.bot_rocket(i, eye, point, damage);
            return;
        }
        if b.burst == 0 {
            b.burst = 3 + (self.rng.next_u64() % 3) as u8;
        }
        b.burst -= 1;
        b.pause = if b.burst == 0 { self.rng.range(0.7, 1.4) } else { 0.18 };
        s.fired_t = 0.0;
        let spread = if diff >= 2 { 0.025 } else { 0.04 };
        let damage = match diff {
            0 => 0.0,
            1 => 7.0,
            _ => 11.0,
        };
        let vehicle_damage = match foe {
            Foe::Vehicle(v) if diff > 0 => vehicles::rifle_damage(self.vehicles[v].kind),
            Foe::Vehicle(_) => 0.001,
            _ => 0.0,
        };
        let dir = dir_from(ty + self.rng.range(-spread, spread), tp + self.rng.range(-spread, spread));
        self.fire(Shot { shooter: id, team: TEAM_BOTS, origin: eye, dir, range: 90.0, damage, rewind: 0.0, vehicle_damage });
    }

    fn bot_rocket(&mut self, i: usize, eye: V3, point: V3, damage: f32) {
        let id = self.soldiers[i].id;
        let jitter = v3(self.rng.range(-1.2, 1.2), self.rng.range(-0.6, 0.6), self.rng.range(-1.2, 1.2));
        let aim = point.add(jitter);
        let dir = aim.sub(eye).norm();
        let shot = Shot { shooter: id, team: TEAM_BOTS, origin: eye, dir, range: 100.0, damage: 0.0, rewind: 0.0, vehicle_damage: 1.0 };
        let (target, dist) = self.trace(&shot);
        let end = eye.add(dir.scale(dist));
        self.event(EV_SHOT, id, 1, eye, end);
        if self.cfg.difficulty == 0 {
            self.event(EV_EXPLOSION, id, 0, end, end);
            return;
        }
        if let combat::Target::Vehicle(v) = target {
            self.damage_vehicle(v, damage);
        }
        self.explode(end, 3.0, 45.0, TEAM_BOTS, id);
    }

    /// Schritt in Richtung eines Punktes mit Kollision; liefert true bei Ankunft (näher als `reach`).
    fn bot_walk(&mut self, i: usize, x: f32, z: f32, reach: f32) -> bool {
        let s = &self.soldiers[i];
        let (dx, dz) = (x - s.pos.x, z - s.pos.z);
        let d = dx.hypot(dz);
        if d < reach {
            return true;
        }
        let step = (BOT_SPEED * DT).min(d);
        let feet = s.pos.y;
        let (mut nx, mut nz) = self.level.slide(s.pos.x, s.pos.z, feet, dx / d * step, dz / d * step, BODY_HALF);
        let mut y = self.level.floor_at(nx, nz, feet);
        // Bots springen nicht von Kanten und stoßen sich nicht den Kopf.
        if !self.level.solids.boxes.is_empty() && (feet - y > STEP_UP || self.level.blocked(nx, nz, y, BODY_HALF)) {
            (nx, nz, y) = (s.pos.x, s.pos.z, feet);
        }
        let want = (-dx).atan2(-dz);
        let s = &mut self.soldiers[i];
        s.pos = v3(nx, y, nz);
        s.yaw = turn_towards(s.yaw, want, 6.0 * DT);
        s.pitch = 0.0;
        false
    }

    fn bot_search(&mut self, i: usize) {
        let s = &self.soldiers[i];
        let b = s.bot.as_ref().unwrap();
        let spot = self.level.guards[b.guard];
        let (target, t) = (b.last_known, b.mode_t);
        let leashed = (s.pos.x - spot.x).hypot(s.pos.z - spot.z) > LEASH;
        // Flakschützen bleiben am Geschütz, statt einem Flugzeug nachzulaufen.
        let gunner = matches!(b.foe, Some(Foe::Vehicle(_))) && self.mans_flak(spot);
        let arrived = if leashed || gunner || t > 7.0 {
            true
        } else if t > 0.8 {
            self.bot_walk(i, target.x, target.z, 0.6)
        } else {
            false
        };
        let b = self.soldiers[i].bot.as_mut().unwrap();
        b.mode_t += DT;
        if arrived {
            b.mode = Mode::Return;
            b.mode_t = 0.0;
        }
    }

    fn bot_return(&mut self, i: usize) {
        let s = &self.soldiers[i];
        let guard = s.bot.as_ref().unwrap().guard;
        let spot = self.level.guards[guard];
        let post = s.bot.as_ref().unwrap().post;
        let pos = s.pos;
        let floors = !self.level.solids.boxes.is_empty();
        let direct = (spot.x - pos.x).hypot(spot.z - pos.z) < 2.5 && (!floors || self.level.walk_clear(pos, post.0, post.1).is_some_and(|y| (y - spot.y).abs() < STEP_UP));
        let (x, z) = if direct {
            post
        } else {
            let p = self.nav.next_step(guard, pos);
            (p.x, p.z)
        };
        let arrived = self.bot_walk(i, x, z, if floors && !direct { 0.1 } else { 0.6 }) && direct;
        let s = &mut self.soldiers[i];
        let pos = s.pos;
        let b = s.bot.as_mut().unwrap();
        if arrived {
            b.mode = Mode::Guard;
            return;
        }
        b.stuck_t += DT;
        if b.stuck_t > 2.0 {
            if pos.sub(b.stuck_pos).len_xz() < 0.5 {
                // Festhänger: auf die Mitte der nächsten Gitterzelle setzen.
                let p = self.nav.next_step(guard, pos);
                s.pos = v3(p.x, if floors { p.y } else { self.level.height(p.x, p.z) }, p.z);
            }
            let b = s.bot.as_mut().unwrap();
            b.stuck_t = 0.0;
            b.stuck_pos = s.pos;
        }
    }
}
