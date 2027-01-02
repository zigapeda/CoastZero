//! Klassenrollen der Bots: Ausrüstung einsetzen, heilen, wiederbeleben, reparieren.
//! Alles läuft über dieselben Geräte, Vorräte und Reichweiten wie bei den Menschen.

use super::bots::{Foe, Mode};
use super::gear::*;
use super::vehicles::{fixed_gun, spec, KIND_FLAK, KIND_HELI, KIND_TANK};
use super::*;

/// Mischung der Klassen; schon die ersten drei Bots decken Angriff, Heilung und Reparatur ab.
const ROLES: [Class; 8] = [Class::Rifle, Class::Medic, Class::Engineer, Class::Sniper, Class::Rifle, Class::Engineer, Class::Rifle, Class::Medic];
/// So weit weicht ein Bot für Hilfe von seinem Weg ab.
const HELP_RANGE: f32 = 16.0;
const ROCKET_SPEED: f32 = 48.0;

/// So viele Geräte haben alle Bots zusammen höchstens gleichzeitig im Einsatz; stehen auf beiden Seiten welche,
/// gilt je Seite die Hälfte.
/// `total` liegt über der Summe der übrigen, damit Raketen auch bei gelegten Minen möglich bleiben,
/// und höchstens bei der Hälfte von `MAX_DEVICES`, damit den Menschen immer Platz bleibt.
pub struct Limits {
    pub total: usize,
    pub frag: usize,
    pub smoke: usize,
    pub claymore: usize,
    pub sensor: usize,
    pub ammo: usize,
}

pub fn limits(difficulty: u8) -> Limits {
    match difficulty {
        DUMMY | PRACTICE | EASY => Limits { total: 6, frag: 1, smoke: 1, claymore: 2, sensor: 1, ammo: 1 },
        NORMAL => Limits { total: 9, frag: 2, smoke: 2, claymore: 2, sensor: 2, ammo: 1 },
        HARD => Limits { total: 13, frag: 2, smoke: 2, claymore: 3, sensor: 2, ammo: 2 },
        _ => Limits { total: 16, frag: 3, smoke: 3, claymore: 4, sensor: 3, ammo: 2 },
    }
}

/// Stellschrauben des Schwierigkeitsgrads.
pub struct Skill {
    /// Sekunden vom Entdecken bis zum ersten Schuss
    pub reaction: f32,
    pub spread: f32,
    /// Schaden einer Gewehrkugel an Soldaten
    pub bullet: f32,
    /// Anteil des vollen Schadens von Fahrzeugwaffen
    pub vehicle: f32,
    /// Anteil des vollen Schadens von Granate, Claymore und Panzerfaust
    pub gadget: f32,
    pub flak: f32,
    /// Sekunden zwischen zwei Einsätzen von Ausrüstung
    pub gadget_pause: f32,
    /// Sekunden zwischen zwei Teamheilungen
    pub heal_pause: f32,
}

pub fn skill(difficulty: u8) -> Skill {
    match difficulty {
        DUMMY | PRACTICE => Skill { reaction: 0.8, spread: 0.04, bullet: 0.0, vehicle: 0.0, gadget: 0.0, flak: 0.001, gadget_pause: 12.0, heal_pause: 16.0 },
        EASY => Skill { reaction: 1.1, spread: 0.055, bullet: 4.0, vehicle: 0.16, gadget: 0.25, flak: 12.0, gadget_pause: 16.0, heal_pause: 20.0 },
        NORMAL => Skill { reaction: 0.8, spread: 0.04, bullet: 7.0, vehicle: 0.28, gadget: 0.45, flak: 22.0, gadget_pause: 12.0, heal_pause: 16.0 },
        HARD => Skill { reaction: 0.4, spread: 0.025, bullet: 11.0, vehicle: 0.45, gadget: 0.65, flak: 35.0, gadget_pause: 8.0, heal_pause: 11.0 },
        _ => Skill { reaction: 0.25, spread: 0.018, bullet: 15.0, vehicle: 0.6, gadget: 0.85, flak: 45.0, gadget_pause: 5.0, heal_pause: HEAL_COOLDOWN },
    }
}

/// Wie gut ein Bot am Steuer eines Kreuzers schießt: so viele Meter liegt er höchstens daneben, und so lange braucht er
/// nach dem Laden noch bis zur nächsten Salve.
pub fn gunnery(difficulty: u8) -> (f32, f32) {
    match difficulty {
        DUMMY | PRACTICE | EASY => (15.0, 10.0),
        NORMAL => (9.0, 5.0),
        HARD => (5.0, 2.0),
        _ => (3.0, 0.0),
    }
}

/// Mensch mit höchstens noch einem Ersatzmagazin. Bots haben immer genug.
fn low_ammo(o: &Soldier) -> bool {
    o.human.is_some() && o.reserve[0] <= o.weapon_in(0).magazine
}

/// Feuerverhalten eines Bots je Waffe.
pub struct Burst {
    pub shots: u8,
    /// Bis zu so viele Schüsse zusätzlich
    pub extra: u8,
    pub interval: f32,
    pub pause: (f32, f32),
    pub damage: f32,
    pub spread: f32,
}

pub fn burst(class: Class, slot: u8) -> Burst {
    match (slot, class) {
        (1, _) => Burst { shots: 2, extra: 1, interval: 0.32, pause: (0.6, 1.0), damage: 0.9, spread: 1.2 },
        (_, Class::Rifle) => Burst { shots: 3, extra: 2, interval: 0.18, pause: (0.7, 1.4), damage: 1.0, spread: 1.0 },
        (_, Class::Sniper) => Burst { shots: 1, extra: 0, interval: 1.2, pause: (2.2, 3.2), damage: 4.5, spread: 0.4 },
        (_, Class::Medic) => Burst { shots: 5, extra: 3, interval: 0.12, pause: (0.8, 1.5), damage: 0.7, spread: 1.4 },
        (_, Class::Engineer) => Burst { shots: 3, extra: 2, interval: 0.16, pause: (0.7, 1.3), damage: 0.9, spread: 1.1 },
    }
}

/// Hilfe, zu der ein Bot gerade unterwegs ist.
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Job {
    Revive(u8),
    Heal(u8),
    /// Munitionskiste hinbringen
    Ammo(u8),
    Repair(usize),
}

/// Wie die gezogene Ausrüstung eingesetzt wird.
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Use {
    Place,
    /// Wurf mit fester Richtung (yaw, pitch)
    Lob(f32, f32),
    Rocket,
}

impl World {
    pub fn role(k: usize) -> Class {
        ROLES[k % ROLES.len()]
    }

    fn bot(&mut self, i: usize) -> &mut bots::Bot {
        self.soldiers[i].bot.as_mut().unwrap()
    }

    fn bot_devices(&self, team: u8, kinds: &[u8]) -> usize {
        self.devices.iter().filter(|d| d.by_bot && d.team == team && kinds.contains(&d.kind)).count()
    }

    /// Entscheidungen der Klasse, im Takt der Wahrnehmung.
    pub fn bot_think(&mut self, i: usize) {
        self.bot_heal(i);
        let b = self.soldiers[i].bot.as_ref().unwrap();
        let (mode, job, busy, called) = (b.mode, b.job, b.using.is_some(), b.called);
        if mode == Mode::Combat {
            if job.is_some() && !called {
                self.end_job(i, Mode::Combat);
            }
        } else if job.is_none() && b.job_cd <= 0.0 {
            let job = self.find_job(i);
            let b = self.bot(i);
            b.job = job;
            b.job_t = 0.0;
        }
        let b = self.soldiers[i].bot.as_ref().unwrap();
        if busy || b.gadget_cd > 0.0 || b.job.is_some() || self.bot_devices(self.soldiers[i].team, &[DEV_FRAG, DEV_SMOKE, DEV_CLOUD, DEV_ROCKET, DEV_AMMO, DEV_CLAYMORE, DEV_SENSOR]) >= limits(self.cfg.difficulty).total {
            return;
        }
        let plan = match mode {
            Mode::Combat => self.plan_combat(i),
            Mode::Guard if !self.at_sea(i) => self.plan_guard(i),
            _ => None,
        };
        if plan.is_some() {
            self.bot(i).using = plan;
        }
    }

    /// Teamheilung, sobald jemand in Reichweite sie braucht, auch im Gefecht.
    fn bot_heal(&mut self, i: usize) {
        let s = &self.soldiers[i];
        if s.class != Class::Medic || s.ability_cd > 0.0 {
            return;
        }
        let hurt = self.soldiers.iter().any(|o| {
            o.alive && o.team == s.team && o.hp <= 60.0 && o.pos.sub(s.pos).len_xz() <= HEAL_RADIUS && (o.pos.y - s.pos.y).abs() < 4.0
        });
        if hurt {
            self.start_heal(i);
        }
    }

    fn plan_combat(&mut self, i: usize) -> Option<(u8, Use)> {
        let max = limits(self.cfg.difficulty);
        let s = &self.soldiers[i];
        let b = s.bot.as_ref().unwrap();
        let (class, charges, pos, hp, team) = (s.class, s.charges, s.pos, s.hp, s.team);
        let (seen, target, foe) = (b.unseen_t == 0.0, b.last_known, b.foe?);
        let distance = target.sub(pos).len_xz();
        if b.reaction > 0.0 {
            return None;
        }
        match class {
            Class::Rifle => {
                let ground = match foe {
                    Foe::Soldier(_) => true,
                    Foe::Vehicle(v) => self.vehicles[v].kind == KIND_TANK || fixed_gun(self.vehicles[v].kind),
                };
                if charges[0] == 0 || !ground || !(7.0..27.0).contains(&distance) || self.bot_devices(team, &[DEV_FRAG]) >= max.frag {
                    return None;
                }
                // Wer in Deckung verschwindet, bekommt fast sicher eine Granate, sonst nur ab und zu.
                if self.rng.unit() > if seen { 0.08 } else { 0.7 } {
                    return None;
                }
                self.plan_lob(i, target.sub(v3(0.0, 1.0, 0.0)), 72, 4.5)
            }
            Class::Medic => {
                let fallen = self.soldiers.iter().any(|o| {
                    o.team == team && !o.alive && o.down_t > 3.0 && o.pos.sub(pos).len() < HELP_RANGE
                });
                if charges[1] == 0 || distance < 9.0 || !(fallen || hp < 55.0) || self.bot_devices(team, &[DEV_SMOKE, DEV_CLOUD]) >= max.smoke {
                    return None;
                }
                let cover = pos.lerp(target, (11.0 / distance).min(0.5));
                let ground = v3(cover.x, self.level.floor_at(cover.x, cover.z, cover.y), cover.z);
                self.plan_lob(i, ground, 48, 5.0).map(|(_, how)| (3, how))
            }
            Class::Engineer => {
                let ready = seen && b.rocket_cd <= 0.0 && charges[1] > 0 && matches!(foe, Foe::Vehicle(_));
                ready.then_some((3, Use::Rocket))
            }
            Class::Sniper => {
                let close = seen && matches!(foe, Foe::Soldier(_)) && distance < 12.0;
                (close && charges[0] > 0 && self.bot_devices(team, &[DEV_CLAYMORE]) < max.claymore).then_some((2, Use::Place))
            }
        }
    }

    /// Am Posten: Sensor und Claymore legen, Munitionskiste für Kameraden hinstellen.
    fn plan_guard(&self, i: usize) -> Option<(u8, Use)> {
        let max = limits(self.cfg.difficulty);
        let s = &self.soldiers[i];
        match s.class {
            Class::Sniper if s.charges[1] > 0 && self.bot_devices(s.team, &[DEV_SENSOR]) < max.sensor => Some((3, Use::Place)),
            Class::Sniper => {
                let own = self.devices.iter().filter(|d| d.kind == DEV_CLAYMORE && d.owner == s.id).count();
                (s.charges[0] > 0 && own == 0 && self.bot_devices(s.team, &[DEV_CLAYMORE]) < max.claymore).then_some((2, Use::Place))
            }
            Class::Rifle if s.charges[1] > 0 && self.bot_devices(s.team, &[DEV_AMMO]) < max.ammo => {
                let needy = |o: &Soldier| {
                    let used = (0..GADGETS).any(|k| {
                        let g = gadget(o.class, k as u8 + 2);
                        g != Gadget::AmmoBox && o.charges[k] < supply(g).0
                    });
                    o.alive && o.team == s.team && o.vehicle.is_none() && (used || low_ammo(o)) && o.pos.sub(s.pos).len() < 3.0
                };
                self.soldiers.iter().any(needy).then_some((3, Use::Place))
            }
            _ => None,
        }
    }

    /// Sucht den Wurfwinkel, der nach `ticks` am nächsten am Ziel endet, mit der echten Flugbahn.
    fn plan_lob(&mut self, i: usize, target: V3, ticks: usize, tolerance: f32) -> Option<(u8, Use)> {
        let eye = self.soldiers[i].pos.add(v3(0.0, EYE, 0.0));
        let yaw = yaw_pitch_to(eye, target).0;
        let best = (0..7)
            .map(|n| -0.3 + n as f32 * 0.2)
            .map(|pitch| {
                let (mut pos, mut vel) = self.throw_from(eye, dir_from(yaw, pitch), THROW_BOT);
                for _ in 0..ticks {
                    roll(&self.level, &mut pos, &mut vel);
                    if vel == V3::default() {
                        break;
                    }
                }
                (pos.sub(target).len(), pitch)
            })
            .min_by(|a, b| a.0.total_cmp(&b.0))
            .filter(|(miss, _)| *miss < tolerance);
        let Some((_, pitch)) = best else {
            // Kein freier Wurf: nicht in jedem Takt neu rechnen.
            self.bot(i).gadget_cd = 1.5;
            return None;
        };
        let wobble = skill(self.cfg.difficulty).spread;
        Some((2, Use::Lob(yaw + self.rng.range(-wobble, wobble), pitch)))
    }

    /// Vorhalt und Fall der Rakete auf das aktuelle Fahrzeugziel.
    fn rocket_aim(&self, i: usize) -> Option<(f32, f32)> {
        let s = &self.soldiers[i];
        let b = s.bot.as_ref()?;
        let Some(Foe::Vehicle(k)) = b.foe else { return None };
        let point = self.foe_point(s.team, Foe::Vehicle(k)).filter(|_| b.unseen_t < 0.5)?;
        let eye = s.pos.add(v3(0.0, EYE, 0.0));
        let v = &self.vehicles[k];
        let vel = if v.kind == KIND_HELI { v.vel } else { dir_from(v.yaw, v.pitch).scale(v.speed) };
        let t = point.sub(eye).len() / ROCKET_SPEED;
        let aim = point.add(vel.scale(t)).add(v3(0.0, 1.5 * t * t, 0.0));
        Some(yaw_pitch_to(eye, aim))
    }

    /// Zieht die geplante Ausrüstung, richtet sie aus und benutzt sie; true, solange das dauert.
    pub fn bot_use(&mut self, i: usize) -> bool {
        let Some((slot, how)) = self.soldiers[i].bot.as_ref().unwrap().using else { return false };
        let aim = match how {
            Use::Place => Some((self.soldiers[i].yaw, 0.0)),
            Use::Lob(yaw, pitch) => Some((yaw, pitch)),
            Use::Rocket => self.rocket_aim(i),
        };
        let Some((yaw, pitch)) = aim else {
            self.bot(i).using = None;
            self.soldiers[i].select_slot(0);
            return false;
        };
        self.set_pose(i, super::cover::Pose::Stand);
        let s = &mut self.soldiers[i];
        s.select_slot(slot);
        s.yaw = turn_towards(s.yaw, yaw, 7.0 * DT);
        s.pitch = pitch;
        if s.cooldown > 0.0 || wrap_angle(s.yaw - yaw).abs() > 0.02 {
            return true;
        }
        let set = skill(self.cfg.difficulty);
        if how == Use::Rocket {
            let wobble = set.spread * 0.6;
            self.soldiers[i].yaw += self.rng.range(-wobble, wobble);
            self.soldiers[i].pitch += self.rng.range(-wobble, wobble);
        }
        self.use_gadget(i, true);
        self.soldiers[i].select_slot(0);
        let b = self.bot(i);
        b.using = None;
        b.gadget_cd = set.gadget_pause;
        if how == Use::Rocket {
            b.rocket_cd = 6.0;
            b.gadget_cd = 1.0;
        }
        b.pause = b.pause.max(0.5);
        true
    }

    /// Gerader Fußweg ohne Hindernis oder tiefes Wasser.
    pub fn bot_path_clear(&self, from: V3, x: f32, z: f32) -> bool {
        if !self.level.solids.boxes.is_empty() {
            return self.level.walk_clear(from, x, z).is_some();
        }
        let (dx, dz) = (x - from.x, z - from.z);
        let n = dx.hypot(dz).ceil().max(1.0);
        (1..=n as usize).all(|k| {
            let t = k as f32 / n;
            let (px, pz) = (from.x + dx * t, from.z + dz * t);
            !self.level.overlaps_block(px, pz, BODY_HALF) && !self.level.too_deep(px, pz)
        })
    }

    fn repairable(&self, team: u8, k: usize) -> bool {
        let v = &self.vehicles[k];
        let ours = match self.vehicle_team(k) {
            Some(crew) => crew == team,
            None => self.home_of(team, k) || v.kind == KIND_FLAK,
        };
        ours && v.alive && v.hp < spec(v.kind).hp
    }

    fn find_job(&self, i: usize) -> Option<Job> {
        let s = &self.soldiers[i];
        let taken = |job: Job| self.soldiers.iter().any(|o| o.id != s.id && o.alive && o.bot.as_ref().is_some_and(|b| b.job == Some(job)));
        let nearest = |list: Vec<(f32, Job)>| list.into_iter().filter(|(_, job)| !taken(*job)).min_by(|a, b| a.0.total_cmp(&b.0)).map(|f| f.1);
        let mates = || self.soldiers.iter().filter(|o| o.id != s.id && o.team == s.team && o.vehicle.is_none())
            .map(|o| (o.pos.sub(s.pos).len(), o))
            .filter(|(d, o)| *d < HELP_RANGE && self.bot_path_clear(s.pos, o.pos.x, o.pos.z));
        match s.class {
            Class::Medic => {
                // Nur losgehen, wenn die Liegezeit für den Weg reicht.
                let fallen = mates().filter(|(d, o)| !o.alive && o.down_t > 1.5 + d / 3.0).map(|(d, o)| (d, Job::Revive(o.id))).collect();
                nearest(fallen).or_else(|| {
                    let hurt = mates().filter(|(_, o)| s.ability_cd <= 0.0 && o.alive && o.hp <= 70.0).map(|(d, o)| (d, Job::Heal(o.id))).collect();
                    nearest(hurt)
                })
            }
            Class::Engineer => {
                let broken = (0..self.vehicles.len()).filter(|k| self.repairable(s.team, *k)).filter_map(|k| {
                    let v = &self.vehicles[k];
                    let gap = v.pos.sub(s.pos).len_xz() - spec(v.kind).radius;
                    let edge = v.pos.lerp(s.pos, ((spec(v.kind).radius + 1.0) / (gap + spec(v.kind).radius).max(0.1)).min(1.0));
                    let near = gap < HELP_RANGE && (v.pos.y - s.pos.y).abs() < 3.0 && v.speed.abs() < 1.0;
                    (near && v.hp < spec(v.kind).hp * 0.85 && self.bot_path_clear(s.pos, edge.x, edge.z)).then_some((gap, Job::Repair(k)))
                }).collect();
                nearest(broken)
            }
            // Wem die Patronen ausgehen, dem bringt ein Schütze in der Nähe ungefragt eine Kiste.
            Class::Rifle if s.charges[1] > 0 && self.bot_devices(s.team, &[DEV_AMMO]) < limits(self.cfg.difficulty).ammo => {
                let served = |o: &Soldier| self.devices.iter().any(|d| d.kind == DEV_AMMO && d.team == s.team && d.pos.sub(o.pos).len() < 6.0);
                nearest(mates().filter(|(_, o)| o.alive && low_ammo(o) && !served(o)).map(|(d, o)| (d, Job::Ammo(o.id))).collect())
            }
            _ => None,
        }
    }

    pub fn end_job(&mut self, i: usize, mode: Mode) {
        self.soldiers[i].select_slot(0);
        let b = self.bot(i);
        b.job = None;
        b.called = false;
        b.lead = None;
        b.job_cd = 3.0;
        b.mode = mode;
    }

    /// Ein Ruf schickt diesen Bot los, oder der Rufer ist weitergelaufen und der Weg ändert sich.
    pub(super) fn send_helper(&mut self, i: usize, job: Job, lead: crate::nav::Route) {
        let b = self.bot(i);
        if b.job != Some(job) || !b.called {
            b.job_t = 0.0;
        }
        (b.job, b.called, b.lead) = (Some(job), true, Some(lead));
    }

    /// Ein Schritt auf dem Weg zum Rufer; das letzte Stück geht es geradeaus.
    fn bot_follow(&mut self, i: usize, at: V3, reach: f32) {
        let pos = self.soldiers[i].pos;
        let lead = self.bot(i).lead.take().filter(|_| at.sub(pos).len() > 8.0 || !self.bot_path_clear(pos, at.x, at.z));
        let Some(mut lead) = lead else {
            self.bot_walk_straight(i, at.x, at.z, reach);
            return;
        };
        self.nav.fit(&mut lead);
        let next = self.nav.route_step(&lead, pos);
        self.bot(i).lead = Some(lead);
        let next = self.keep_way(i, next);
        self.bot_walk(i, next.x, next.z, if self.level.solids.boxes.is_empty() { 0.6 } else { 0.1 });
        self.unstick(i, next);
    }

    /// Hingehen und helfen; true, solange der Bot damit beschäftigt ist.
    pub fn bot_work(&mut self, i: usize) -> bool {
        let b = self.bot(i);
        b.job_t += DT;
        let (job, t, called) = (b.job, b.job_t, b.called);
        let Some(job) = job else { return false };
        let pos = self.soldiers[i].pos;
        let limit = if called { super::pings::CALL_SECS + WORK_SECS } else if matches!(job, Job::Repair(_)) { 30.0 } else { 10.0 + WORK_SECS };
        // (Ziel, Abstand zum Arbeiten); None, wenn nichts mehr zu tun ist
        let place = match job {
            Job::Revive(id) => self.index_of(id).map(|k| &self.soldiers[k]).filter(|o| !o.alive && o.down_t > 0.0).map(|o| (o.pos, 1.8)),
            Job::Heal(id) => self.index_of(id).map(|k| &self.soldiers[k])
                .filter(|o| o.alive && !(called && o.vehicle.is_some()) && o.hp <= if called { 99.5 } else { 70.0 } && self.soldiers[i].ability_cd <= 0.0).map(|o| (o.pos, if called { 4.0 } else { HEAL_RADIUS - 2.0 })),
            Job::Ammo(id) => self.index_of(id).map(|k| &self.soldiers[k])
                .filter(|o| o.alive && o.vehicle.is_none() && (if called { o.needs_ammo() } else { low_ammo(o) }) && self.soldiers[i].charges[1] > 0).map(|o| (o.pos, 2.5)),
            Job::Repair(k) => self.repairable(self.soldiers[i].team, k).then(|| (self.vehicles[k].pos, spec(self.vehicles[k].kind).radius + 1.5)),
        };
        let Some((at, reach)) = place.filter(|_| t < limit) else {
            self.end_job(i, Mode::Move);
            return false;
        };
        if called && (at.sub(pos).len_xz() > reach || (at.y - pos.y).abs() > 2.5) {
            self.bot_follow(i, at, reach);
            return true;
        }
        if at.sub(pos).len_xz() > reach {
            self.bot_walk_straight(i, at.x, at.z, reach);
            return true;
        }
        if let Job::Ammo(id) = job {
            let s = &mut self.soldiers[i];
            s.select_slot(3);
            s.yaw = turn_towards(s.yaw, yaw_pitch_to(pos, at).0, 6.0 * DT);
            if s.cooldown <= 0.0 {
                self.use_gadget(i, true);
                self.answer_call(id, super::pings::PING_AMMO);
                self.end_job(i, Mode::Move);
            }
            return true;
        }
        if called && matches!(job, Job::Heal(_)) {
            // Er bleibt, bis die Heilung wirkt; danach ist die Abklingzeit das Ende des Auftrags.
            if self.soldiers[i].work.is_none() {
                self.start_heal(i);
            }
            return true;
        }
        if matches!(job, Job::Heal(_)) {
            self.start_heal(i);
            self.end_job(i, Mode::Move);
            return true;
        }
        let s = &mut self.soldiers[i];
        s.select_slot(2);
        s.yaw = turn_towards(s.yaw, yaw_pitch_to(pos, at).0, 6.0 * DT);
        s.pitch = -0.3;
        // Läuft die Wiederbelebung, bleibt er dabei, bis der Gefallene steht.
        if s.cooldown > 0.0 || s.work.is_some() {
            return true;
        }
        if matches!(job, Job::Repair(_)) {
            self.weld(i);
        } else {
            self.use_gadget(i, true);
            if self.soldiers[i].work.is_none() {
                self.end_job(i, Mode::Move);
            }
        }
        true
    }

    /// Waffe für das Gefecht: Pistole, wenn das Magazin leer ist oder der Scharfschütze bedrängt wird.
    pub fn bot_pick_gun(&mut self, i: usize, distance: f32) {
        let s = &mut self.soldiers[i];
        let crowded = s.class == Class::Sniper && distance < if s.slot == 1 { 13.0 } else { 9.0 };
        let pistol = s.ammo[1] > 0 && (crowded || (s.ammo[0] == 0 && distance < 18.0));
        s.select_slot(pistol as u8);
        if s.ammo[s.slot as usize] == 0 && s.reload_t <= 0.0 {
            s.reload_t = s.weapon_in(s.slot).reload;
        }
    }

    /// Außerhalb des Gefechts beide Waffen nachladen und die Hauptwaffe wieder in die Hand nehmen.
    pub fn bot_tidy(&mut self, i: usize) {
        let s = &mut self.soldiers[i];
        if s.reload_t > 0.0 {
            return;
        }
        let empty = (0..2).find(|k| s.ammo[*k as usize] < s.weapon_in(*k).magazine);
        s.select_slot(empty.unwrap_or(0));
        if empty.is_some() {
            s.reload_t = s.weapon_in(s.slot).reload;
        }
    }
}
