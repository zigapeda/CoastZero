//! Hitscan, Explosionen und Schaden.

use super::*;

/// Kopftreffer richten so viel mehr Schaden an.
pub const HEAD_FACTOR: f32 = 1.6;
/// Arme und Beine; der Oberkörper bekommt den vollen Schaden.
pub const LIMB_FACTOR: f32 = 0.6;
/// Bis hierhin reichen die Beine, im Knien bis zu den angezogenen Knien.
const HIP: f32 = 0.75;
const HIP_CROUCHING: f32 = 0.35;
/// Halbe Breite des Oberkörpers; was weiter außen liegt, sind die Arme.
const TORSO_HALF: f32 = 0.24;
/// Im Liegen schießt man ruhiger.
pub const PRONE_SPREAD: f32 = 0.6;
/// So weit liegt der Kopf vor der Position.
const PRONE_HEAD: f32 = 0.33;
/// Dahinter liegen die Beine.
const PRONE_LEGS: f32 = -0.55;
/// Schuss mit Schalldämpfer in `Event::b` von EV_SHOT, neben 1 bis 3 in vehicles.rs.
pub const SHOT_QUIET: u8 = 4;
/// So weit daneben vermuten Bots einen Schützen mit Schalldämpfer, je Achse.
const QUIET_MISS: f32 = 12.0;
/// Kennzeichen für einen Kopftreffer in `Event::value`; die übrigen Bits sind der Schaden.
pub const HIT_HEAD: u8 = 0x80;

/// Schadensart gegen Fahrzeuge. Soldaten trifft immer der volle Wert `Shot::damage`.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Damage {
    /// Handwaffen und MGs
    Bullet,
    /// Bordkanonen der Jäger: wie Kugeln, nur gegen andere Jäger stark
    Wing,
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

impl Damage {
    pub fn is_bullet(self) -> bool {
        matches!(self, Damage::Bullet | Damage::Wing)
    }
}

/// Anteil des Schadens, der durch die Panzerung kommt.
pub fn pierce(damage: Damage, kind: u8) -> f32 {
    use vehicles::*;
    match (damage, kind) {
        (_, KIND_TRANSPORT) => 0.0,
        (Damage::Shell, _) => 1.0,
        // Rund 60 Treffer: etwa fünf Sekunden genaues Feuer, ähnlich wie bei der Flak.
        (Damage::Wing, KIND_PLANE) => 3.0,
        (Damage::Bullet | Damage::Wing, KIND_TANK | KIND_CRUISER) => 0.0,
        (Damage::Bullet, KIND_PLANE) => 0.25,
        (Damage::Bullet | Damage::Wing, k) if fixed_gun(k) => 0.375,
        (Damage::Bullet | Damage::Wing, _) => 1.0,
        (Damage::Blast, KIND_TANK) => 0.5,
        (Damage::Blast, _) => 0.8,
        (Damage::Flak, KIND_PLANE | KIND_HELI) => 1.0,
        (Damage::Flak, KIND_TANK) => 0.1,
        (Damage::Flak, _) => 0.4,
    }
}

/// Fahrzeugschaden in einem Byte: bis 200 genau, darüber in Zehnern bis 750. Gegenstück: `vehicle_damage` in client/scripts/net.gd
pub fn hit_byte(damage: f32) -> u8 {
    if damage <= 200.0 { damage.max(0.0) as u8 } else { (200.0 + (damage - 200.0) / 10.0).round().min(255.0) as u8 }
}

/// Dieser Anteil einer Explosion erreicht Insassen von Boot, Hubschrauber und Flugzeug.
const CREW_COVER: f32 = 0.5;
/// Dasselbe für Kugeln auf die Besatzung eines Landungsboots: Ein einzelner Schuss vom Ufer leert keinen Platz.
pub const BULWARK: f32 = 0.5;
/// So weit reißt eine Explosion Hauswände auf, als Anteil ihres Radius.
const BREACH_SHARE: f32 = 0.27;
const BREACH_MAX: f32 = 4.0;
/// Ein einstürzendes Haus trifft Gegner tödlich; das eigene Team kommt angeschlagen davon.
const COLLAPSE_DAMAGE: f32 = 150.0;
const COLLAPSE_OWN: f32 = 50.0;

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
        self.trace_past(shot, &[])
    }

    /// Wie `trace`, aber am eigenen Fahrzeug `own` vorbei (die Kreuzertürme schießen über das eigene Deck).
    pub fn trace_except(&self, shot: &Shot, own: usize) -> (Target, f32) {
        self.trace_full(shot, &[], Some(own))
    }

    /// Wie `trace`, aber durch die Figuren in `passed` hindurch.
    fn trace_past(&self, shot: &Shot, passed: &[usize]) -> (Target, f32) {
        self.trace_full(shot, passed, None)
    }

    fn trace_full(&self, shot: &Shot, passed: &[usize], own: Option<usize>) -> (Target, f32) {
        let mut best = self.level.raycast(shot.origin, shot.dir, shot.range);
        let mut target = Target::None;
        // Fahrzeuge, an deren Wand die Kugel vorbei einen Insassen trifft.
        let mut open = 0u64;
        for (i, s) in self.soldiers.iter().enumerate() {
            if !s.alive || s.team == shot.team || self.protected_occupant(s) || passed.contains(&i) {
                continue;
            }
            let ride = s.vehicle.filter(|_| self.aboard(s)).map(|v| v.0);
            // Granaten und Flak zünden schon am Fahrzeug.
            if ride.is_some() && !shot.kind.is_bullet() {
                continue;
            }
            let p = self.rewound(i, shot.rewind);
            let hit = if s.prone {
                self.ray_prone(shot, p, s.yaw)
            } else {
                let min = v3(p.x - BODY_HALF, p.y, p.z - BODY_HALF);
                let max = v3(p.x + BODY_HALF, p.y + BODY_HEIGHT - s.stance_drop(), p.z + BODY_HALF);
                ray_aabb(shot.origin, shot.dir, min, max)
            };
            if let Some(t) = hit {
                if let Some(k) = ride {
                    // Die Bordwand dorthin zurückversetzen, wo der Schütze sie gesehen hat.
                    let origin = shot.origin.add(s.pos.sub(p));
                    if self.vehicles[k].hull_hit(origin, shot.dir).is_some_and(|wall| wall < t) {
                        continue;
                    }
                    open |= 1 << k;
                }
                if t < best {
                    best = t;
                    target = Target::Soldier(i);
                }
            }
        }
        for (i, v) in self.vehicles.iter().enumerate() {
            if !v.solid() || open & 1 << i != 0 || own == Some(i) {
                continue;
            }
            // Auch leere Fahrzeuge lassen sich zerstören; nur die der eigenen Leute nehmen keinen Schaden.
            let hostile = shot.vehicle_damage > 0.0 && !self.spared_by(i, shot.team);
            // Rumpf und Aufbauten eines Kreuzers decken immer, auch der eigene.
            // Ein Wrack deckt ebenfalls, nimmt aber keinen Schaden mehr.
            let hostile = hostile && v.alive;
            if !hostile && v.kind != vehicles::KIND_CRUISER && v.alive {
                continue;
            }
            if let Some(t) = v.ray_hit(shot.origin, shot.dir, shot.kind) {
                if t < best {
                    best = t;
                    target = if hostile { Target::Vehicle(i) } else { Target::None };
                }
            }
        }
        (target, best)
    }

    /// Wer liegt, ist flach, aber lang: Kopf, Rumpf und Beine als Quader entlang der Blickrichtung,
    /// jeder auf dem Boden unter ihm.
    fn ray_prone(&self, shot: &Shot, p: V3, yaw: f32) -> Option<f32> {
        let ahead = dir_from(yaw, 0.0);
        [(PRONE_HEAD, 0.22, 0.65), (-0.25, 0.35, 0.5), (-0.85, 0.3, 0.4)]
            .into_iter()
            .filter_map(|(along, half, height)| {
                let at = p.add(ahead.scale(along));
                let y = self.level.floor_at(at.x, at.z, p.y).clamp(p.y - 0.6, p.y + 0.6);
                ray_aabb(shot.origin, shot.dir, v3(at.x - half, y, at.z - half), v3(at.x + half, y + height, at.z + half))
            })
            .min_by(f32::total_cmp)
    }

    fn is_head(&self, i: usize, p: V3, end: V3) -> bool {
        let s = &self.soldiers[i];
        if s.prone {
            let ahead = dir_from(s.yaw, 0.0);
            return (end.x - p.x) * ahead.x + (end.z - p.z) * ahead.z > PRONE_HEAD - 0.23;
        }
        end.y > p.y + 1.5 - s.stance_drop()
    }

    /// Anteil des Schadens am getroffenen Körperteil und ob es der Kopf ist. `p` ist der Ort der Figur, `end` der Einschlag.
    fn hit_zone(&self, i: usize, p: V3, end: V3, dir: V3) -> (f32, bool) {
        let s = &self.soldiers[i];
        if self.is_head(i, p, end) {
            return (HEAD_FACTOR, true);
        }
        let limb = if s.prone {
            // Die Arme liegen vorn am Kopf, hier zählen nur die Beine.
            let ahead = dir_from(s.yaw, 0.0);
            (end.x - p.x) * ahead.x + (end.z - p.z) * ahead.z < PRONE_LEGS
        } else {
            // Der Einschlag liegt auf der Trefferbox: Wie weit außen er saß, sagt erst der Abstand der Schussbahn zur Körpermitte.
            let (x, z) = (p.x - end.x, p.z - end.z);
            let aside = (x * dir.z - z * dir.x).abs() / dir.len_xz().max(0.001);
            end.y < p.y + if s.crouching { HIP_CROUCHING } else { HIP } || aside > TORSO_HALF
        };
        (if limb { LIMB_FACTOR } else { 1.0 }, false)
    }

    pub fn fire(&mut self, shot: Shot) {
        self.fire_as(shot, 0);
    }

    /// `style` sagt dem Client, wie der Schuss aussieht (0 Kugel, 2 Flak).
    pub fn fire_as(&mut self, shot: Shot, style: u8) {
        self.fire_past(shot, style, None);
    }

    /// Wie `fire_as`, aber am eigenen Fahrzeug `own` vorbei.
    pub fn fire_past(&mut self, shot: Shot, style: u8, own: Option<usize>) {
        let (target, dist) = self.trace_full(&shot, &[], own);
        let end = shot.origin.add(shot.dir.scale(dist));
        self.event(EV_SHOT, shot.shooter, style, shot.origin, end);
        self.shoot_mines(shot.origin, shot.dir, dist);
        match target {
            Target::Soldier(i) => {
                let (zone, head) = self.hit_zone(i, self.rewound(i, shot.rewind), end, shot.dir);
                let dmg = shot.damage * self.bulwark(i) * zone;
                self.hit_soldier(i, dmg, shot.shooter, shot.origin, end, head);
            }
            Target::Vehicle(v) => self.hit_vehicle(v, shot.vehicle_damage, shot.kind, shot.shooter, end),
            Target::None => {}
        }
    }

    /// Anteil einer Kugel, der bei jemandem ankommt: Im Landungsboot fangen Bordwand und Panzerschild die Hälfte ab.
    fn bulwark(&self, i: usize) -> f32 {
        let afloat = self.soldiers[i].vehicle.is_some_and(|(k, _)| self.vehicles[k].kind == vehicles::KIND_BOAT);
        if afloat { BULWARK } else { 1.0 }
    }

    /// Schuss einer Handwaffe: Schaden nach Entfernung, Durchschlag durch bis zu zwei Personen.
    fn fire_gun(&mut self, shot: Shot, w: &Weapon, style: u8) {
        let mut passed = vec![];
        let mut hits = vec![];
        let mut left = 1.0;
        let (target, dist) = loop {
            let (target, dist) = self.trace_past(&shot, &passed);
            let Target::Soldier(i) = target else { break (target, dist) };
            let end = shot.origin.add(shot.dir.scale(dist));
            let (zone, head) = self.hit_zone(i, self.rewound(i, shot.rewind), end, shot.dir);
            hits.push((i, shot.damage * w.power_at(dist) * left * self.bulwark(i) * zone, end, head));
            // Fahrzeuge halten Kugeln auf, auch wenn sie erst einen Insassen treffen.
            if w.through == 0.0 || passed.len() == 2 || self.aboard(&self.soldiers[i]) {
                break (target, dist);
            }
            passed.push(i);
            left *= w.through;
        };
        let end = shot.origin.add(shot.dir.scale(dist));
        self.event(EV_SHOT, shot.shooter, style, shot.origin, end);
        self.shoot_mines(shot.origin, shot.dir, dist);
        for (i, dmg, at, head) in hits {
            self.hit_soldier(i, dmg, shot.shooter, shot.origin, at, head);
        }
        if let Target::Vehicle(v) = target {
            self.hit_vehicle(v, shot.vehicle_damage * left, shot.kind, shot.shooter, end);
        }
    }

    /// Treffer an einem Fahrzeug nach Schadensart; der menschliche Schütze bekommt den Wert gemeldet.
    pub fn hit_vehicle(&mut self, k: usize, base: f32, kind: Damage, attacker: u8, at: V3) {
        let v = &self.vehicles[k];
        if !v.alive {
            return;
        }
        // Fahrzeuge der eigenen Leute nehmen auch bei direkten Treffern keinen Schaden, besetzt oder verlassen.
        if self.index_of(attacker).is_some_and(|i| self.spared_by(k, self.soldiers[i].team)) {
            return;
        }
        let v_kind = v.kind;
        let dmg = base * pierce(kind, v_kind);
        let shown = hit_byte(dmg.min(v.hp).ceil());
        if self.index_of(attacker).is_some_and(|i| self.soldiers[i].human.is_some()) {
            self.event(EV_VEHICLE_HIT, k as u8, attacker, at, at);
            self.events.back_mut().unwrap().value = shown;
        }
        if dmg > 0.0 && v_kind != vehicles::KIND_TRANSPORT {
            self.note_vehicle_wound(k, attacker, dmg);
            if dmg >= self.vehicles[k].hp {
                self.credit_vehicle(k, attacker);
            }
        }
        self.damage_vehicle(k, dmg);
    }

    pub fn damage_soldier(&mut self, i: usize, dmg: f32, attacker: u8, from: V3, at: V3) {
        self.hit_soldier(i, dmg, attacker, from, at, false);
    }

    fn hit_soldier(&mut self, i: usize, dmg: f32, attacker: u8, from: V3, at: V3, head: bool) {
        let s = &self.soldiers[i];
        if !s.alive || dmg <= 0.0 {
            return;
        }
        // In Attrappen- und Übungsstufe schadet kein Bot einem Menschen, auch nicht durch Überfahren.
        let by_bot = self.index_of(attacker).is_some_and(|a| self.soldiers[a].bot.is_some());
        if self.cfg.difficulty <= PRACTICE && by_bot && self.soldiers[i].human.is_some() {
            return;
        }
        self.note_wound(i, attacker, dmg);
        let s = &mut self.soldiers[i];
        let dealt = dmg.min(s.hp).ceil().clamp(1.0, 127.0) as u8 | if head { HIT_HEAD } else { 0 };
        s.hp -= dmg;
        let id = s.id;
        let dead = s.hp <= 0.0;
        self.event(EV_HIT, id, attacker, from, at);
        self.events.back_mut().unwrap().value = dealt;
        // Auch ein tödlicher Treffer alarmiert die Nachbarn.
        if self.soldiers[i].bot.is_some() {
            // Einen Schützen mit Schalldämpfer vermutet er nur ungefähr.
            let muffled = self.index_of(attacker).is_some_and(|a| self.soldiers[a].fired_quiet && self.soldiers[a].vehicle.is_none());
            let guess = if muffled { from.add(v3(self.rng.range(-QUIET_MISS, QUIET_MISS), 0.0, self.rng.range(-QUIET_MISS, QUIET_MISS))) } else { from };
            self.alert_bot(i, guess);
        }
        if dead {
            self.kill(i, attacker);
        }
    }

    /// Nimmt einen Soldaten aus dem Einsatz; aus einem Fahrzeug fällt er heraus.
    pub(super) fn take_out(&mut self, i: usize) {
        let fell = self.aboard(&self.soldiers[i]);
        self.vacate_seat(i);
        if fell {
            self.drop_body(i);
        }
        self.soldiers[i].hp = 0.0;
        self.soldiers[i].alive = false;
    }

    pub fn kill(&mut self, i: usize, attacker: u8) {
        // Wer zu Fuß fällt, lässt seine Hauptwaffe liegen.
        let s = &self.soldiers[i];
        if s.alive && s.vehicle.is_none() && !s.chute {
            let (class, kit, rounds, pos, id) = (s.primary, s.kit, s.primary_rounds(), s.pos, s.id);
            self.drop_weapon(class, kit, rounds, pos, id);
            self.soldiers[i].dropped = true;
        }
        self.take_out(i);
        let s = &mut self.soldiers[i];
        s.deaths = s.deaths.saturating_add(1);
        s.respawn_t = if s.bot.is_some() { BOT_DOWN_SECS } else { RESPAWN_SECS };
        s.down_t = if s.bot.is_some() { BOT_DOWN_SECS } else { DOWN_SECS };
        let (id, pos) = (s.id, s.pos);
        self.credit_kill(i, attacker);
        self.event(EV_DEATH, id, attacker, pos, pos);
        if self.soldiers[i].human.is_some() && self.round.tickets_left(self.soldiers[i].team) == 0 {
            self.event(EV_MESSAGE, id, MSG_NO_TICKETS, pos, pos);
        }
    }

    /// Explosion mit Flächenschaden; Wände schirmen ab. `direct` ist ein schon voll getroffenes Fahrzeug.
    /// Das Dach fällt auf alle, die darunter stehen.
    fn bury(&mut self, roof: crate::level::Block, team: u8, attacker: u8) {
        let under = |p: V3| p.x > roof.min.x && p.x < roof.max.x && p.z > roof.min.z && p.z < roof.max.z && p.y < roof.min.y;
        let middle = roof.min.add(roof.max).scale(0.5);
        for i in 0..self.soldiers.len() {
            let s = &self.soldiers[i];
            if s.alive && s.vehicle.is_none() && under(s.pos) {
                let (own, chest) = (s.team == team, s.chest());
                self.damage_soldier(i, if own { COLLAPSE_OWN } else { COLLAPSE_DAMAGE }, if own { 0 } else { attacker }, middle, chest);
            }
        }
        for k in 0..self.vehicles.len() {
            let at = self.vehicles[k].pos;
            if self.vehicles[k].alive && under(at) {
                self.hit_vehicle(k, COLLAPSE_DAMAGE, Damage::Blast, attacker, at);
            }
        }
    }

    /// Jede Explosion mit Schaden reißt nahe Hauswände auf, Kugeln nie.
    pub fn explode(&mut self, center: V3, radius: f32, damage: f32, team: u8, attacker: u8, direct: Option<usize>) {
        self.detonate(center, radius, damage, team, attacker, direct, false);
    }

    /// `naval`: Schiffsgranate. Sie reißt Wände so weit auf wie eine Bombe und bringt Häuser mit wenigen Treffern zum Einsturz.
    #[allow(clippy::too_many_arguments)]
    pub(super) fn detonate(&mut self, center: V3, radius: f32, damage: f32, team: u8, attacker: u8, direct: Option<usize>, naval: bool) {
        // Am Kennzeichen erkennt der Client die Schiffsgranate und zeigt eine größere Wolke.
        self.event(EV_EXPLOSION, attacker, if naval { super::vehicles::SHOT_NAVAL } else { 0 }, center, center);
        // Radius in Metern, damit der Client den Feuerball passend groß zeigt.
        self.events.back_mut().unwrap().value = radius.round().clamp(0.0, 255.0) as u8;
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
            if direct == Some(k) || !self.vehicles[k].alive || self.spared_by(k, team) {
                continue;
            }
            let hull = self.vehicles[k].nearest_point(center);
            let d = hull.sub(center).len();
            if d <= radius && self.level.line_of_sight(probe, self.vehicles[k].aim_point()) {
                let force = if naval && self.vehicles[k].kind != vehicles::KIND_CRUISER { vehicles::NAVAL_BLAST } else { 1.0 };
                self.hit_vehicle(k, damage * force * (1.0 - 0.6 * d / radius), Damage::Blast, attacker, hull);
            }
        }
        // Minen und Claymores der Gegenseite gehen dabei mit hoch, eigene daneben bleiben liegen.
        if damage > 0.0 {
            for d in &mut self.devices {
                d.lit |= matches!(d.kind, gear::DEV_MINE | gear::DEV_CLAYMORE) && d.team != team && d.pos.sub(center).len() <= radius;
            }
        }
        // Erst nach dem Schaden: Diese Explosion fängt die Wand noch ab, die nächste nicht mehr.
        if damage > 0.0 {
            let trees = self.level.trees.len();
            let mut gone = vec![];
            let reach = if naval { BREACH_MAX } else { (radius * BREACH_SHARE).clamp(1.2, BREACH_MAX) };
            let mut fallen = vec![];
            for n in self.level.breach(center, reach) {
                self.mark_fallen(trees + n);
                let w = &self.level.walls[n];
                if w.panel {
                    // Was auf diesem Stück Dach lag, fällt durch das Loch; auf der Fuge hält es noch das Nachbarstück.
                    let on = |b: &crate::level::Block, p: V3| p.y > b.min.y && p.y < b.max.y + 0.5 && p.x >= b.min.x && p.x <= b.max.x && p.z >= b.min.z && p.z <= b.max.z;
                    let (b, walls) = (w.standing, &self.level.walls);
                    for d in self.devices.iter_mut().filter(|d| d.vel == V3::default() && on(&b, d.pos) && !walls.iter().any(|o| o.panel && !o.felled && on(&o.standing, d.pos))) {
                        d.pos.y = self.level.height(d.pos.x, d.pos.z);
                    }
                    continue;
                }
                gone.push(w.standing);
                fallen.extend(self.level.collapse(n));
            }
            fallen.extend(self.level.batter(center, reach));
            if naval {
                fallen.extend(self.level.bombard(center));
            }
            for (roof, parts) in fallen {
                // Was in der Kanzel eines Wachturms lag, liegt danach darunter. Was gerade darüber fliegt, fliegt weiter.
                for d in self.devices.iter_mut().filter(|d| d.vel == V3::default() && d.pos.y > roof.min.y && d.pos.x > roof.min.x && d.pos.x < roof.max.x && d.pos.z > roof.min.z && d.pos.z < roof.max.z) {
                    d.pos.y = self.level.height(d.pos.x, d.pos.z);
                }
                parts.iter().for_each(|p| self.mark_fallen(trees + p));
                gone.extend(parts.iter().map(|p| &self.level.walls[*p]).filter(|w| !w.panel).map(|w| w.standing));
                self.bury(roof, team, attacker);
            }
            self.open_ways(&gone);
        }
    }

    pub fn fire_personal(&mut self, i: usize, shot_edge: bool, view_tick: f32) {
        if shot_edge {
            self.soldiers[i].queued_shot = CLICK_BUFFER;
        }
        let s = &self.soldiers[i];
        let slot = s.slot as usize;
        let w = s.weapon_in(s.slot);
        let bipod = if s.prone && slot == 0 { s.kit.effect(s.primary).prone } else { 1.0 };
        let style = if s.quiet() { SHOT_QUIET } else { 0 };
        let held = s.buttons & BTN_FIRE != 0;
        if !(s.queued_shot > 0.0 || (w.auto && held)) || s.cooldown > 0.0 || s.reload_t > 0.0 {
            return;
        }
        if s.ammo[slot] == 0 {
            // Leer und nichts mehr zum Nachladen: tauschen, Pistole nehmen oder Munitionskiste suchen.
            if s.can_reload() {
                self.soldiers[i].reload_t = w.reload;
            }
            self.soldiers[i].queued_shot = 0.0;
            return;
        }
        let aiming = s.buttons & BTN_UP != 0;
        let spread = if aiming { w.spread_aim } else { w.spread_hip } * if s.prone { PRONE_SPREAD * bipod } else { 1.0 };
        let (yaw, pitch, pos, id, team) = (s.yaw, s.pitch, s.pos, s.id, s.team);
        let origin = pos.add(v3(0.0, EYE - s.stance_drop(), 0.0));
        let yaw = yaw + self.rng.range(-spread, spread);
        let pitch = pitch + self.rng.range(-spread, spread);
        let rewind = (self.tick as f32 - view_tick).clamp(0.0, MAX_REWIND_TICKS);
        let s = &mut self.soldiers[i];
        s.ammo[slot] -= 1;
        // Restzeit mitführen, damit die Kadenz nicht auf ganze Ticks aufgerundet wird.
        s.cooldown = w.interval + s.cooldown.max(-DT);
        (s.fired_t, s.fired_quiet) = (0.0, style == SHOT_QUIET);
        s.queued_shot = 0.0;
        if s.ammo[slot] == 0 && s.can_reload() {
            s.reload_t = w.reload;
        }
        self.fire_gun(Shot { shooter: id, team, origin, dir: dir_from(yaw, pitch), range: w.range, damage: w.damage, rewind, vehicle_damage: w.damage * BULLET_BASE, kind: Damage::Bullet }, &w, style);
    }
}
