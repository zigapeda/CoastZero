//! Hitscan, Explosionen und Schaden.

use super::*;

/// Kopftreffer richten so viel mehr Schaden an.
pub const HEAD_FACTOR: f32 = 1.6;
/// Kennzeichen für einen Kopftreffer in `Event::value`; die übrigen Bits sind der Schaden.
pub const HIT_HEAD: u8 = 0x80;

/// Schadensart gegen Fahrzeuge. Soldaten trifft immer der volle Wert `Shot::damage`.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Damage {
    /// Handwaffen und MGs
    Bullet,
    /// Splitter: Granate, Claymore und jeder Einschlag in der Nähe
    Blast,
    /// Direkttreffer von Panzerfaust, Panzerkanone und Festgeschütz
    Shell,
    Flak,
}

/// Grundwert der Handwaffen und MGs gegen Fahrzeuge, als Anteil ihres Schadens an Soldaten.
pub const BULLET_BASE: f32 = 0.25;
/// Panzerbrechende Geschosse richten an Fahrzeugen so viel mehr an.
pub const SHELL_BASE: f32 = 1.6;

/// Anteil des Schadens, der durch die Panzerung kommt.
pub fn pierce(damage: Damage, kind: u8) -> f32 {
    use vehicles::*;
    match (damage, kind) {
        (Damage::Shell, _) => 1.0,
        (Damage::Bullet, KIND_TANK) => 0.0,
        (Damage::Bullet, KIND_PLANE) => 0.25,
        (Damage::Bullet, k) if fixed_gun(k) => 0.375,
        (Damage::Bullet, _) => 1.0,
        (Damage::Blast, KIND_TANK) => 0.5,
        (Damage::Blast, _) => 0.8,
        (Damage::Flak, KIND_PLANE | KIND_HELI) => 1.0,
        (Damage::Flak, KIND_TANK) => 0.1,
        (Damage::Flak, _) => 0.4,
    }
}

/// Dieser Anteil einer Explosion erreicht Insassen von Boot, Hubschrauber und Flugzeug.
const CREW_COVER: f32 = 0.5;

pub struct Shot {
    pub shooter: u8,
    pub team: u8,
    pub origin: V3,
    pub dir: V3,
    pub range: f32,
    pub damage: f32,
    /// Lag-Kompensation in Ticks (0 = aktuelle Positionen).
    pub rewind: f32,
    /// Grundwert gegen Fahrzeuge vor der Panzerung; 0 = fliegt durch sie hindurch.
    pub vehicle_damage: f32,
    pub kind: Damage,
}

pub enum Target {
    None,
    Soldier(usize),
    Vehicle(usize),
}

impl World {
    /// Position eines Ziels vor `rewind` Ticks, zwischen zwei Historieneinträgen interpoliert.
    pub fn rewound(&self, i: usize, rewind: f32) -> V3 {
        let s = &self.soldiers[i];
        if rewind <= 0.0 {
            return s.pos;
        }
        // history[tick % N] wird am Ende eines Schritts geschrieben; während des Schritts ist tick-1 der neueste.
        let newest = self.tick.wrapping_sub(1) as usize;
        let back = (rewind - 1.0).max(0.0);
        let k = back.floor() as usize;
        let a = s.history[(newest + HISTORY - k % HISTORY) % HISTORY];
        let b = s.history[(newest + HISTORY - (k + 1) % HISTORY) % HISTORY];
        a.lerp(b, back.fract())
    }

    pub fn trace(&self, shot: &Shot) -> (Target, f32) {
        let mut best = self.level.raycast(shot.origin, shot.dir, shot.range);
        let mut target = Target::None;
        // Fahrzeuge, an deren Wand die Kugel vorbei einen Insassen trifft.
        let mut passed = 0u32;
        for (i, s) in self.soldiers.iter().enumerate() {
            if !s.alive || s.team == shot.team || self.protected_occupant(s) {
                continue;
            }
            let ride = s.vehicle.filter(|_| self.aboard(s)).map(|v| v.0);
            // Granaten und Flak zünden schon am Fahrzeug.
            if ride.is_some() && shot.kind != Damage::Bullet {
                continue;
            }
            let p = self.rewound(i, shot.rewind);
            let min = v3(p.x - BODY_HALF, p.y, p.z - BODY_HALF);
            let max = v3(p.x + BODY_HALF, p.y + BODY_HEIGHT - s.stance_drop(), p.z + BODY_HALF);
            if let Some(t) = ray_aabb(shot.origin, shot.dir, min, max) {
                if let Some(k) = ride {
                    // Die Bordwand dorthin zurückversetzen, wo der Schütze sie gesehen hat.
                    let origin = shot.origin.add(s.pos.sub(p));
                    if self.vehicles[k].hull_hit(origin, shot.dir).is_some_and(|wall| wall < t) {
                        continue;
                    }
                    passed |= 1 << k;
                }
                if t < best {
                    best = t;
                    target = Target::Soldier(i);
                }
            }
        }
        if shot.vehicle_damage > 0.0 {
            for (i, v) in self.vehicles.iter().enumerate() {
                if !v.alive || passed & 1 << i != 0 || !v.seats.iter().flatten().any(|id| {
                    self.index_of(*id).is_some_and(|s| self.soldiers[s].team != shot.team)
                }) {
                    continue;
                }
                if let Some(t) = v.ray_hit(shot.origin, shot.dir, shot.kind) {
                    if t < best {
                        best = t;
                        target = Target::Vehicle(i);
                    }
                }
            }
        }
        (target, best)
    }

    pub fn fire(&mut self, shot: Shot) {
        self.fire_as(shot, 0);
    }

    /// `style` sagt dem Client, wie der Schuss aussieht (0 Kugel, 2 Flak).
    pub fn fire_as(&mut self, shot: Shot, style: u8) {
        let (target, dist) = self.trace(&shot);
        let end = shot.origin.add(shot.dir.scale(dist));
        self.event(EV_SHOT, shot.shooter, style, shot.origin, end);
        match target {
            Target::Soldier(i) => {
                let head = end.y > self.rewound(i, shot.rewind).y + 1.5 - self.soldiers[i].stance_drop();
                let dmg = shot.damage * if head { HEAD_FACTOR } else { 1.0 };
                self.hit_soldier(i, dmg, shot.shooter, shot.origin, end, head);
            }
            Target::Vehicle(v) => self.hit_vehicle(v, shot.vehicle_damage, shot.kind, shot.shooter, end),
            Target::None => {}
        }
    }

    /// Treffer an einem Fahrzeug nach Schadensart; der menschliche Schütze bekommt den Wert gemeldet.
    pub fn hit_vehicle(&mut self, k: usize, base: f32, kind: Damage, attacker: u8, at: V3) {
        let v = &self.vehicles[k];
        if !v.alive {
            return;
        }
        let dmg = base * pierce(kind, v.kind);
        let shown = dmg.min(v.hp).ceil().clamp(0.0, 255.0) as u8;
        if self.index_of(attacker).is_some_and(|i| self.soldiers[i].human.is_some()) {
            self.event(EV_VEHICLE_HIT, k as u8, attacker, at, at);
            self.events.back_mut().unwrap().value = shown;
        }
        self.damage_vehicle(k, dmg);
    }

    pub fn damage_soldier(&mut self, i: usize, dmg: f32, attacker: u8, from: V3, at: V3) {
        self.hit_soldier(i, dmg, attacker, from, at, false);
    }

    fn hit_soldier(&mut self, i: usize, dmg: f32, attacker: u8, from: V3, at: V3, head: bool) {
        let s = &mut self.soldiers[i];
        if !s.alive || dmg <= 0.0 {
            return;
        }
        let dealt = dmg.min(s.hp).ceil().clamp(1.0, 127.0) as u8 | if head { HIT_HEAD } else { 0 };
        s.hp -= dmg;
        let id = s.id;
        let dead = s.hp <= 0.0;
        self.event(EV_HIT, id, attacker, from, at);
        self.events.back_mut().unwrap().value = dealt;
        // Auch ein tödlicher Treffer alarmiert die Nachbarn.
        if self.soldiers[i].bot.is_some() {
            self.alert_bot(i, from);
        }
        if dead {
            self.kill(i, attacker);
        }
    }

    pub fn kill(&mut self, i: usize, attacker: u8) {
        let fell = self.aboard(&self.soldiers[i]);
        self.vacate_seat(i);
        if fell {
            self.drop_body(i);
        }
        let s = &mut self.soldiers[i];
        s.hp = 0.0;
        s.alive = false;
        s.deaths = s.deaths.saturating_add(1);
        s.respawn_t = if s.bot.is_some() { BOT_DOWN_SECS } else { RESPAWN_SECS };
        s.down_t = if s.bot.is_some() { BOT_DOWN_SECS } else { DOWN_SECS };
        let (id, pos) = (s.id, s.pos);
        if let Some(a) = self.index_of(attacker) {
            if self.soldiers[a].team != self.soldiers[i].team {
                self.soldiers[a].kills = self.soldiers[a].kills.saturating_add(1);
            }
        }
        self.event(EV_DEATH, id, attacker, pos, pos);
        if self.soldiers[i].human.is_some() && self.round.tickets_left() == 0 {
            self.event(EV_MESSAGE, id, MSG_NO_TICKETS, pos, pos);
        }
    }

    /// Explosion mit Flächenschaden; Wände schirmen ab. `direct` ist ein schon voll getroffenes Fahrzeug.
    pub fn explode(&mut self, center: V3, radius: f32, damage: f32, team: u8, attacker: u8, direct: Option<usize>) {
        self.event(EV_EXPLOSION, attacker, 0, center, center);
        let probe = center.add(v3(0.0, 0.3, 0.0));
        for i in 0..self.soldiers.len() {
            let s = &self.soldiers[i];
            if !s.alive || s.team == team || self.protected_occupant(s) {
                continue;
            }
            let chest = s.chest();
            let d = chest.sub(center).len();
            if d > radius || !self.level.line_of_sight(probe, chest) {
                continue;
            }
            // Die Bordwand fängt einen Teil der Splitter ab.
            let cover = if self.aboard(s) { CREW_COVER } else { 1.0 };
            let dmg = damage * (1.0 - 0.6 * d / radius) * cover;
            self.damage_soldier(i, dmg, attacker, center, chest);
        }
        for k in 0..self.vehicles.len() {
            if direct == Some(k) || !self.vehicles[k].alive || self.vehicle_team(k).is_none_or(|t| t == team) {
                continue;
            }
            let (min, max) = self.vehicles[k].hit_box();
            let hull = v3(center.x.clamp(min.x, max.x), center.y.clamp(min.y, max.y), center.z.clamp(min.z, max.z));
            let d = hull.sub(center).len();
            if d <= radius && self.level.line_of_sight(probe, self.vehicles[k].aim_point()) {
                self.hit_vehicle(k, damage * (1.0 - 0.6 * d / radius), Damage::Blast, attacker, hull);
            }
        }
    }

    pub fn fire_personal(&mut self, i: usize, shot_edge: bool, view_tick: f32) {
        if shot_edge {
            self.soldiers[i].queued_shot = CLICK_BUFFER;
        }
        let s = &self.soldiers[i];
        let slot = s.slot as usize;
        let w = gun(s.class, s.slot);
        let held = s.buttons & BTN_FIRE != 0;
        if !(s.queued_shot > 0.0 || (w.auto && held)) || s.cooldown > 0.0 || s.reload_t > 0.0 {
            return;
        }
        if s.ammo[slot] == 0 {
            self.soldiers[i].reload_t = w.reload;
            return;
        }
        let aiming = s.buttons & BTN_UP != 0;
        let spread = if aiming { w.spread_aim } else { w.spread_hip };
        let (yaw, pitch, pos, id, team) = (s.yaw, s.pitch, s.pos, s.id, s.team);
        let origin = pos.add(v3(0.0, EYE - s.stance_drop(), 0.0));
        let yaw = yaw + self.rng.range(-spread, spread);
        let pitch = pitch + self.rng.range(-spread, spread);
        let rewind = (self.tick as f32 - view_tick).clamp(0.0, MAX_REWIND_TICKS);
        let s = &mut self.soldiers[i];
        s.ammo[slot] -= 1;
        // Restzeit mitführen, damit die Kadenz nicht auf ganze Ticks aufgerundet wird.
        s.cooldown = w.interval + s.cooldown.max(-DT);
        s.fired_t = 0.0;
        s.queued_shot = 0.0;
        if s.ammo[slot] == 0 {
            s.reload_t = w.reload;
        }
        self.fire(Shot { shooter: id, team, origin, dir: dir_from(yaw, pitch), range: w.range, damage: w.damage, rewind, vehicle_damage: w.damage * BULLET_BASE, kind: Damage::Bullet });
    }
}
