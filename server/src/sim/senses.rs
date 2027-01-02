//! Wahrnehmung der Bots: Sichtfeld, Entdecken nach sichtbarer Fläche und Hören.
//!
//! Ein Bot sieht nur, was in seinem Sichtfeld liegt, und auch das nicht sofort: Die Aufmerksamkeit für einen
//! Gegner füllt sich, solange er sichtbar ist, und sinkt danach wieder. Nach Geräuschen dreht er sich nur um.

use super::bots::{Bot, Foe, Mode};
use super::vehicles::{fixed_gun, KIND_HELI, KIND_PLANE, KIND_TANK};
use super::*;

/// Halbes Sichtfeld waagerecht: 110°, so viel wie 78° senkrecht auf einem Bildschirm im Format 16:9.
const HALF_VIEW: f32 = 55.0 * std::f32::consts::PI / 180.0;
const VIEW_RANGE: f32 = 100.0;
/// Sicht von Scharfschützen und von einem Ausguck (`lookout` in der Map).
pub const LONG_RANGE: f32 = 135.0;
/// Sekunden, bis jemand auffällt, der auf `NOTICE_RANGE` Meter ganz zu sehen ist. Näher geht es schneller,
/// mit weniger sichtbarer Fläche langsamer.
const NOTICE_SECS: f32 = 1.0;
const NOTICE_RANGE: f32 = 80.0;
/// Ein Fahrzeug ist so viel größer als ein Mensch.
const VEHICLE_SIZE: f32 = 4.0;
/// So lange dauert es, bis eine volle Aufmerksamkeit wieder verflogen ist.
const FORGET_SECS: f32 = 4.0;

/// So weit hört man Schritte beim Rennen, Gehen und geduckt, auch durch Wände.
const HEAR_RUN: f32 = 8.0;
const HEAR_WALK: f32 = 5.0;
const HEAR_SNEAK: f32 = 1.5;
/// Schüsse hört man weit, aber nur ungefähr woher; unterwegs achtet man nur auf nähere.
const HEAR_SHOT: f32 = 90.0;
const HEAR_SHOT_WALKING: f32 = 45.0;
/// Mit Schalldämpfer hört man den Schuss nur in der Nähe.
const HEAR_QUIET: f32 = 20.0;
const SHOT_BLUR: f32 = 0.26;
/// So nahen Schüssen geht ein Bot auf Posten nach.
const CHECK_SHOT: f32 = 25.0;
const HEAR_AIRCRAFT: f32 = 100.0;
const HEAR_ENGINE: f32 = 45.0;
/// So lange blickt er zu einem Geräusch und achtet danach nicht auf das nächste Schießen.
const LOOK_SECS: f32 = 2.0;
const NOISE_PAUSE: f32 = 6.0;
/// So schnell dreht sich ein Bot zu einem Gegner oder Geräusch (Bogenmaß je Sekunde).
pub const TURN: f32 = 5.0;

/// Ein Gegner im Blick: wie viel Aufmerksamkeit er je Sekunde weckt und sein Rang als Ziel (klein zuerst).
pub struct Sight {
    pub foe: Foe,
    pub rate: f32,
    pub rank: f32,
}

/// Was ein Bot gerade mitbekommt.
#[derive(Default)]
pub struct Senses {
    /// Aufmerksamkeit je Gegner, ab 1 hat er ihn entdeckt.
    aware: Vec<(Foe, f32)>,
    /// Woher das letzte Geräusch kam und wie lange er noch hinsieht.
    noise: Option<(V3, f32)>,
    deaf_t: f32,
}

impl Senses {
    /// Dreht sich zu `at` um, auch wenn dort nichts zu sehen ist.
    pub fn look_at(&mut self, at: V3) {
        self.noise = Some((at, LOOK_SECS));
    }

    pub fn noise(&self) -> Option<V3> {
        self.noise.map(|n| n.0)
    }

    pub fn tick(&mut self) {
        self.deaf_t -= DT;
        self.noise = self.noise.map(|(at, left)| (at, left - DT)).filter(|n| n.1 > 0.0);
    }

    fn level_of(&self, foe: Foe) -> f32 {
        self.aware.iter().find(|a| a.0 == foe).map_or(0.0, |a| a.1)
    }
}

/// Anteil der Aufmerksamkeit je Sekunde für jemanden, von dem in `d` Metern der Anteil `area` zu sehen ist.
fn notice_rate(d: f32, area: f32) -> f32 {
    area.powf(0.7) * (NOTICE_RANGE / d.max(1.0)).powf(1.1) / NOTICE_SECS
}

impl World {
    /// Waagerechtes Tempo eines Soldaten in den letzten Schritten.
    fn pace_of(&self, s: &Soldier) -> f32 {
        const BACK: u32 = 3;
        let before = s.history[self.tick.wrapping_sub(BACK) as usize % HISTORY];
        s.pos.sub(before).len_xz() / (BACK as f32 * DT)
    }

    /// Wie viel von jemandem aus `eye` zu sehen ist, von 0 bis 1; geduckt und liegend ist er insgesamt kleiner.
    pub(super) fn visible_area(&self, eye: V3, o: &Soldier) -> f32 {
        let (size, shoulders, hips, knees) = if o.prone { (0.35, 0.3, 0.2, 0.15) } else if o.crouching { (0.65, 0.95, 0.5, 0.25) } else { (1.0, 1.35, 0.85, 0.45) };
        let to = o.pos.sub(eye);
        let len = to.len_xz().max(0.01);
        let (sx, sz) = (-to.z / len * 0.25, to.x / len * 0.25);
        let at = |x: f32, y: f32, z: f32| o.pos.add(v3(x, y, z));
        let parts = [
            (o.head(), 0.12), (o.chest(), 0.28), (at(sx, shoulders, sz), 0.12), (at(-sx, shoulders, -sz), 0.12),
            (at(0.0, hips, 0.0), 0.2), (at(0.0, knees, 0.0), 0.16),
        ];
        size * parts.iter().filter(|(p, _)| self.level.line_of_sight(eye, *p) && !self.smoke_between(eye, *p)).map(|p| p.1).sum::<f32>()
    }

    /// Alle Gegner, die gerade im Sichtfeld und in Reichweite zu sehen sind.
    pub(super) fn sense(&self, i: usize) -> Vec<Sight> {
        let s = &self.soldiers[i];
        let eye = s.pos.add(v3(0.0, EYE, 0.0));
        let b = s.bot.as_ref().unwrap();
        let fighting = b.foe.filter(|_| b.mode == Mode::Combat);
        let rocket = s.class == Class::Engineer && s.charges[1] > 0;
        let sneaks = self.sneaks(i);
        let far = if self.on_lookout(i) || s.class == Class::Sniper { self.long_sight(i) } else { VIEW_RANGE };
        let far = sneaks.map_or(far, |v| far.min(v));
        // Wer schon Verdacht hat, sieht genauer hin; und nicht jeder ist gleich aufmerksam.
        let keen = if b.mode != Mode::Guard && b.mode != Mode::Move || b.startled > 0.0 { 1.5 } else { 1.0 } * (0.85 + (s.id % 7) as f32 * 0.05);
        // Am Rand des Sichtfelds fällt weniger auf. Wen er bekämpft, verliert er nicht durch eine Drehung.
        let focus = |foe: Foe, p: V3| {
            let off = wrap_angle(yaw_pitch_to(eye, p).0 - s.yaw).abs() / HALF_VIEW;
            if fighting == Some(foe) { Some(1.0) } else { (off <= 1.0).then(|| 1.0 - 0.6 * off * off) }
        };
        // Ans Flugzeug kommen nur Kugeln durch die offenen Türen.
        let bullets = s.vehicle.is_none_or(|(k, _)| matches!(self.vehicles[k].kind, vehicles::KIND_MG | KIND_HELI | KIND_PLANE));
        let mut found = vec![];
        for o in &self.soldiers {
            if o.team == s.team || !o.alive || self.aboard(o) && !(bullets && self.door_gunner(o)) || self.sheltered(o) {
                continue;
            }
            let (foe, p) = (Foe::Soldier(o.id), o.chest());
            let d = p.sub(eye).len();
            if d > self.seen_at_night(far, p, self.lamp_on(o), if o.fired_quiet { f32::MAX } else { o.fired_t }) {
                continue;
            }
            let Some(focus) = focus(foe, p) else { continue };
            // Entdeckt bleibt entdeckt, solange Brust oder Kopf zu sehen sind.
            let rate = if fighting == Some(foe) {
                f32::INFINITY
            } else {
                let area = self.visible_area(eye, o);
                if area <= 0.0 {
                    continue;
                }
                let pace = self.pace_of(o);
                let stir = if o.fired_t < 0.5 && !o.fired_quiet { 3.0 } else if o.spotted { 2.5 } else if pace > 6.0 { 1.5 } else if pace < 0.5 { 0.8 } else { 1.0 };
                notice_rate(d, area) * focus * stir * keen
            };
            found.push(Sight { foe, rate, rank: d });
        }
        for (k, v) in self.vehicles.iter().enumerate() {
            if !v.alive || !v.occupied() || v.kind == vehicles::KIND_TRANSPORT || self.vehicle_team(k) != Some(enemy_of(s.team)) {
                continue;
            }
            let (foe, p) = (Foe::Vehicle(k), v.aim_point());
            let d = p.sub(eye).len();
            if d > self.vehicle_seen_at_night(k, far) {
                continue;
            }
            // Am Geschütz und im Panzer hört und sieht die Besatzung andere Fahrzeuge rundum.
            let Some(focus) = focus(foe, p).or(s.vehicle.map(|_| 1.0)) else { continue };
            if self.foe_in_sight(s.team, eye, foe).is_none() {
                continue;
            }
            // Raketenschützen bevorzugen Fahrzeuge; ohne geladene Granate
            // lohnt ein Panzer für die anderen kaum.
            let weight = if rocket {
                0.3
            } else if v.kind == KIND_TANK && b.rocket_cd > 0.0 {
                3.0
            } else {
                1.2
            };
            found.push(Sight { foe, rate: notice_rate(d, VEHICLE_SIZE) * focus * keen, rank: d * weight });
        }
        found
    }

    /// Ein Blick nach `secs` Sekunden: füllt und leert die Aufmerksamkeit und liefert das beste entdeckte Ziel.
    pub(super) fn notice(&mut self, i: usize, secs: f32) -> Option<Foe> {
        let mut seen = self.sense(i);
        let senses = &mut self.soldiers[i].bot.as_mut().unwrap().senses;
        for a in &mut senses.aware {
            if !seen.iter().any(|s| s.foe == a.0) {
                a.1 -= secs / FORGET_SECS;
            }
        }
        senses.aware.retain(|a| a.1 > 0.0);
        for s in &seen {
            let now = (senses.level_of(s.foe) + s.rate * secs).min(1.0);
            senses.aware.retain(|a| a.0 != s.foe);
            senses.aware.push((s.foe, now));
        }
        seen.retain(|s| self.brain(i).senses.level_of(s.foe) >= 1.0);
        seen.sort_by(|a, b| a.rank.total_cmp(&b.rank));
        let (team, eye) = (self.soldiers[i].team, self.soldiers[i].pos.add(v3(0.0, EYE, 0.0)));
        // Nur ein Bein zu sehen genügt nicht zum Zielen.
        seen.into_iter().map(|s| s.foe).find(|f| self.foe_in_sight(team, eye, *f).is_some())
    }

    /// Schritte, Schüsse und Motoren von Gegnern: Der Bot blickt hin, nahen Schüssen geht er nach.
    pub(super) fn listen(&mut self, i: usize) {
        let s = &self.soldiers[i];
        let b = s.bot.as_ref().unwrap();
        if b.mode == Mode::Combat {
            return;
        }
        let near = |a: &(f32, V3), b: &(f32, V3)| a.0.total_cmp(&b.0);
        let foes = || self.soldiers.iter().filter(|o| o.team != s.team && o.alive && !self.sheltered(o));
        let steps = foes().filter(|o| o.vehicle.is_none() && !o.chute).filter_map(|o| {
            let pace = self.pace_of(o);
            let range = if pace < 0.5 { return None } else if o.crouching || o.prone { HEAR_SNEAK } else if pace > 6.0 { HEAR_RUN } else { HEAR_WALK };
            let d = o.pos.sub(s.pos).len();
            (d <= range).then_some((d, o.pos))
        }).min_by(near);
        if let Some((_, at)) = steps {
            self.soldiers[i].bot.as_mut().unwrap().senses.look_at(at);
            return;
        }
        if b.senses.deaf_t > 0.0 {
            return;
        }
        let loud = if b.mode == Mode::Move { HEAR_SHOT_WALKING } else { HEAR_SHOT };
        let shot = foes().filter(|o| o.fired_t < 0.25).map(|o| (o.pos.sub(s.pos).len(), o.pos, if o.fired_quiet { HEAR_QUIET } else { loud }))
            .filter(|(d, _, range)| d <= range).map(|(d, at, _)| (d, at)).min_by(near);
        let engine = || self.vehicles.iter().enumerate()
            .filter(|(k, v)| v.alive && !fixed_gun(v.kind) && v.kind != vehicles::KIND_TRANSPORT && self.vehicle_team(*k) == Some(enemy_of(s.team)))
            .map(|(_, v)| (v.pos.sub(s.pos).len(), v.pos, if matches!(v.kind, KIND_HELI | KIND_PLANE) { HEAR_AIRCRAFT } else { HEAR_ENGINE }))
            .filter(|(d, _, range)| d <= range).map(|(d, at, _)| (d, at)).min_by(near);
        let Some((d, at)) = shot.or_else(engine) else { return };
        let checks = shot.is_some() && d < CHECK_SHOT && b.mode == Mode::Guard && !b.goal.urgent() && b.job.is_none() && b.using.is_none()
            && s.class != Class::Sniper && s.vehicle.is_none() && self.cfg.difficulty > DUMMY && !self.flak_crew(i);
        let pos = s.pos;
        let blur = if shot.is_some() { self.rng.range(-SHOT_BLUR, SHOT_BLUR) } else { 0.0 };
        let yaw = yaw_pitch_to(pos, at).0 + blur;
        let far = at.sub(pos).len_xz();
        let guess = v3(pos.x - yaw.sin() * far, at.y, pos.z - yaw.cos() * far);
        let b = self.soldiers[i].bot.as_mut().unwrap();
        b.senses.look_at(guess);
        b.senses.deaf_t = NOISE_PAUSE;
        if checks {
            b.mode = Mode::Search;
            b.mode_t = 0.0;
            b.last_known = guess;
        }
    }

    /// Dreht einen Bot, der vor diesem Schritt nach `before` sah, zum letzten Geräusch.
    pub(super) fn face_noise(&mut self, i: usize, before: f32) {
        let s = &mut self.soldiers[i];
        let b: &Bot = s.bot.as_ref().unwrap();
        if let Some(at) = b.senses.noise().filter(|_| b.mode != Mode::Combat) {
            s.yaw = turn_towards(before, yaw_pitch_to(s.pos, at).0, TURN * DT);
        }
    }
}
