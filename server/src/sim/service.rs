//! Versorgung auf dem eigenen Flugplatz oder Träger: Wer dort steht, wird von selbst repariert und bekommt neue
//! Bomben. Dazu die Bots, die dafür zurückfliegen, landen, warten und wieder starten.
use super::bots::PLANE_CRUISE;
use super::vehicles::{spec, BOMBS, HELI_HALF, KIND_HELI, KIND_PLANE, PLANE_SINK, PLANE_STALL, PLANE_TAKEOFF};
use super::*;
use crate::airfield::{blocks_landing, blocks_start, Owner, GATE, GLIDE, GLIDE_TOP};

/// So lange dauert es von fast zerstört und ohne Bomben bis voll.
pub const SERVICE_SECS: f32 = 10.0;
/// So lange ruht die Versorgung nach jedem Treffer.
pub const SERVICE_PAUSE: f32 = 4.0;
/// Bots fliegen zurück, sobald die Bomben alle sind oder höchstens dieser Anteil der Trefferpunkte übrig ist.
const WORN: f32 = 0.4;
/// So lange wartet ein Bot höchstens am Boden, und so lange versucht er danach oder nach einem Abbruch keine neue Landung.
const STAND_SECS: f32 = 30.0;
const SERVICE_RETRY: f32 = 45.0;
/// Spätestens dann gibt er einen Anflug auf.
const GIVE_UP: f32 = 90.0;
/// Tempo im Endanflug.
const FINAL_SPEED: f32 = 21.0;
/// So hoch über dem Landeplatz fliegt der Hubschrauber an.
const PAD_APPROACH: f32 = 24.0;

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Phase {
    /// Zum Beginn des Anflugs
    Inbound,
    /// Auf dem Gleitpfad
    Final,
    /// Ausrollen und versorgen lassen
    Stand,
    /// Zur Startrichtung drehen und abheben, auf der Bahn mit dieser Nummer
    Leave(usize),
}

/// Landung eines Bots mit dem Jäger.
#[derive(Clone, Copy, Debug)]
pub struct Landing {
    pub vehicle: usize,
    /// Nummer in `Level::runways`
    pub runway: usize,
    /// Aufsetzpunkt in Metern hinter der Schwelle
    pub touch: f32,
    pub phase: Phase,
    /// Sekunden in dieser Phase
    pub t: f32,
}

/// Landung eines Bots mit dem Hubschrauber: Fahrzeug, Platz, Sekunden seit Beginn und davon am Boden.
#[derive(Clone, Copy, Debug)]
pub struct Pad {
    pub vehicle: usize,
    pub at: V3,
    pub t: f32,
    pub stand_t: f32,
}

impl World {
    /// Versorgt dieser Flugplatz das Team gerade? Wie ein Schrank: nur an einem eigenen Ziel, in dem kein Gegner steht.
    fn field_serves(&self, team: u8, field: usize) -> bool {
        match self.level.airfields[field].owner {
            Owner::Team(t) => t == team,
            Owner::Goal(k) => self.round.owns(team, k) && !self.round.is_contested(team, k),
        }
    }

    /// Steht es auf einer Fläche, die seine Seite versorgt? Verlassen zählt es weiter für seine letzte Besatzung.
    pub fn at_service(&self, k: usize) -> bool {
        let v = &self.vehicles[k];
        if !v.alive || !matches!(v.kind, KIND_PLANE | KIND_HELI) {
            return false;
        }
        let ground = if v.kind == KIND_HELI { self.level.surface(v.pos.x, v.pos.z, HELI_HALF) } else { self.level.height(v.pos.x, v.pos.z) };
        let still = v.speed.abs() < 0.1 && v.vel.len() < 0.1 && (v.pos.y - ground).abs() < 0.1;
        let Some(team) = self.vehicle_team(k).or(v.crew_side) else { return false };
        still && (0..self.level.airfields.len()).any(|n| self.level.airfields[n].contains(v.pos.x, v.pos.z) && self.field_serves(team, n))
    }

    fn fully_served(&self, k: usize) -> bool {
        let v = &self.vehicles[k];
        v.hp >= spec(v.kind).hp && (v.kind != KIND_PLANE || v.bombs >= BOMBS)
    }

    /// Ein Takt Versorgung: Trefferpunkte laufend, Bomben einzeln.
    pub(super) fn step_service(&mut self, k: usize) {
        let served = self.vehicles[k].hit_t <= 0.0 && self.at_service(k) && !self.fully_served(k);
        let v = &mut self.vehicles[k];
        v.hit_t = (v.hit_t - DT).max(0.0);
        if !served {
            v.bomb_t = 0.0;
            return;
        }
        let full = spec(v.kind).hp;
        v.hp = (v.hp + full / SERVICE_SECS * DT).min(full);
        if v.kind == KIND_PLANE && v.bombs < BOMBS {
            v.bomb_t += DT;
            if v.bomb_t >= SERVICE_SECS / BOMBS as f32 {
                v.bomb_t = 0.0;
                v.bombs += 1;
            }
        }
    }

    /// Lohnt sich für einen Bot der Weg zurück?
    fn worn(&self, k: usize) -> bool {
        let v = &self.vehicles[k];
        v.hp <= spec(v.kind).hp * WORN || v.kind == KIND_PLANE && v.bombs == 0
    }

    /// Alles andere, was im Weg stehen kann: Ort, Höhe und halbe Breite.
    fn obstacles(&self, k: usize) -> impl Iterator<Item = (V3, f32, f32)> + '_ {
        self.vehicles.iter().enumerate().filter(move |(n, v)| *n != k && v.solid())
            .map(|(_, v)| (v.pos, spec(v.kind).height, if v.kind == KIND_PLANE { 5.2 } else { spec(v.kind).radius + 0.5 }))
    }

    /// Landet oder steht ein anderer Bot gerade auf dieser Bahn?
    fn runway_taken(&self, i: usize, runway: usize) -> bool {
        self.soldiers.iter().enumerate().any(|(n, s)| n != i && s.alive && s.bot.as_ref().and_then(|b| b.landing).is_some_and(|l| {
            l.runway / 2 == runway / 2 && s.vehicle == Some((l.vehicle, 0))
        }))
    }

    /// Nächste freie Bahn und der beste Aufsetzpunkt darauf.
    fn pick_runway(&self, i: usize, k: usize) -> Option<(usize, f32)> {
        let (team, pos) = (self.soldiers[i].team, self.vehicles[k].pos);
        self.level.runways.iter().enumerate()
            .filter(|(n, r)| self.field_serves(team, r.field) && !self.runway_taken(i, *n))
            .filter_map(|(n, r)| {
                let touch = r.touches.iter().copied().find(|t| !self.obstacles(k).any(|(p, height, half)| blocks_landing(r, *t, p, height, half)))?;
                Some((r.at(touch - GATE).sub(pos).len_xz(), n, touch))
            })
            .min_by(|a, b| a.0.total_cmp(&b.0)).map(|(_, n, touch)| (n, touch))
    }

    /// Fliegt dieser Bot sein Flugzeug gerade zu einer Landung? Dann darf er dafür über den Kartenrand.
    pub(super) fn lands_plane(&self, i: usize, k: usize) -> bool {
        self.soldiers[i].bot.as_ref().and_then(|b| b.landing).is_some_and(|l| l.vehicle == k)
    }

    /// Landung, Versorgung und neuer Start eines Bots im Jäger. true, solange er damit beschäftigt ist.
    pub(super) fn bot_serve_plane(&mut self, i: usize, k: usize) -> bool {
        let b = self.soldiers[i].bot.as_mut().unwrap();
        b.service_cd = (b.service_cd - DT).max(0.0);
        let (landing, ready) = (b.landing.filter(|l| l.vehicle == k), b.service_cd <= 0.0);
        let v = &self.vehicles[k];
        let (pos, yaw, speed) = (v.pos, v.yaw, v.speed);
        let floor = |p: V3| self.level.height(p.x, p.z).max(0.0);
        let height = pos.y - floor(pos);
        let Some(mut land) = landing else {
            b.landing = None;
            if height <= 0.4 {
                // Steht er vor dem Start schon richtig, lässt er sich erst versorgen.
                let waits = ready && speed == 0.0 && v.hit_t <= 0.0 && !self.fully_served(k) && self.at_service(k);
                if waits {
                    self.steer(i, k, 0, yaw, 0.0);
                }
                return waits;
            }
            if !ready || height < 20.0 || !self.worn(k) {
                return false;
            }
            let found = self.pick_runway(i, k);
            let b = self.soldiers[i].bot.as_mut().unwrap();
            match found {
                Some((runway, touch)) => b.landing = Some(Landing { vehicle: k, runway, touch, phase: Phase::Inbound, t: 0.0 }),
                None => b.service_cd = 3.0, // gleich noch einmal nachsehen
            }
            return false;
        };
        land.t += DT;
        let r = self.level.runways[land.runway].clone();
        let (s, w) = r.local(pos);
        let before = land.phase;
        let (mut buttons, mut aim, mut pitch) = (BTN_FWD, r.yaw, 0.0);
        let mut over = false;
        // Kurs auf die Mittellinie zu: je weiter daneben, desto schräger.
        let line = |rate: f32, most: f32| r.yaw + (w * rate).clamp(-most, most);
        // Höhe über dem Gelände halten und rechtzeitig hochziehen.
        let ahead = pos.add(dir_from(yaw, 0.0).scale(speed * 2.0));
        let low = height < 15.0 || pos.y - floor(ahead) < 14.0;
        match land.phase {
            Phase::Inbound => {
                let gate = r.at(land.touch - GATE);
                aim = yaw_pitch_to(pos, gate).0;
                pitch = if low { 0.45 } else { ((PLANE_CRUISE - height) * 0.03).clamp(-0.3, 0.4) };
                if gate.sub(pos).len_xz() < 35.0 {
                    land.phase = Phase::Final;
                }
                over = land.t > GIVE_UP || !self.field_serves(self.soldiers[i].team, r.field);
            }
            Phase::Final if height <= 0.05 && speed < PLANE_TAKEOFF => {
                buttons = BTN_BACK;
                land.phase = Phase::Stand;
            }
            Phase::Final => {
                let d = land.touch - s;
                aim = line(0.05, 0.9);
                let touch = r.at(land.touch);
                let base = floor(touch);
                let high = pos.y - base - (d * GLIDE).clamp(0.0, GLIDE_TOP);
                // Sinkrate des Gleitpfads, dazu die Abweichung; was der Flügel von selbst sinkt, geht ab.
                let slope = if d * GLIDE < GLIDE_TOP { GLIDE * speed } else { 0.0 };
                let slow = ((PLANE_TAKEOFF - speed) / (PLANE_TAKEOFF - PLANE_STALL)).clamp(0.0, 1.0);
                let climb = (-slope - high * 1.2).clamp(-12.0, 8.0) + PLANE_SINK * slow * slow;
                pitch = (climb / speed.max(1.0)).clamp(-0.6, 0.5).asin();
                let want = if d > 100.0 { 30.0 } else { FINAL_SPEED };
                buttons = if speed > want + 1.0 { BTN_BACK } else if speed < want && height > 1.5 { BTN_FWD } else { 0 };
                if low && d > 90.0 {
                    (pitch, buttons) = (0.45, BTN_FWD);
                }
                let astray = d < 50.0 && (w.abs() > 3.0 || wrap_angle(yaw - r.yaw).abs() > 0.25 || high.abs() > 6.0)
                    || d < 20.0 && w.abs() > 1.2 || d < -12.0;
                let jammed = d < 100.0 && self.obstacles(k).any(|(p, height, half)| blocks_landing(&r, land.touch, p, height, half));
                if astray || jammed || !self.field_serves(self.soldiers[i].team, r.field) {
                    // Durchstarten; gleich darauf sucht er sich einen neuen Anflug.
                    (buttons, pitch, over) = (BTN_FWD, 0.45, true);
                }
            }
            Phase::Stand => {
                buttons = if speed > 0.0 { BTN_BACK | self.rudder(k, line(0.05, 0.2)) } else { 0 };
                if speed == 0.0 && (self.fully_served(k) || land.t > STAND_SECS || land.t > SERVICE_PAUSE && !self.at_service(k)) {
                    land.phase = Phase::Leave(land.runway);
                }
            }
            Phase::Leave(out) => {
                let out = if speed == 0.0 && height <= 0.4 { self.way_out(k, land.runway, out) } else { Some(out) };
                buttons = 0;
                match out {
                    Some(n) => {
                        let r = &self.level.runways[n];
                        land.phase = Phase::Leave(n);
                        aim = r.yaw;
                        pitch = if height > 0.4 { 0.45 } else { 0.3 };
                        let (s, w) = r.local(pos);
                        let course = r.yaw + (w * 0.03).clamp(-0.15, 0.15);
                        let off = wrap_angle(r.yaw - yaw).abs();
                        buttons = if height > 0.4 || speed > 0.0 {
                            BTN_FWD | self.rudder(k, course)
                        } else if off > 0.04 {
                            self.rudder(k, r.yaw)
                        } else if s > r.leave && speed <= 0.0 {
                            BTN_BACK // zurücksetzen, bis der Anlauf reicht
                        } else {
                            BTN_FWD
                        };
                    }
                    None if land.t > GIVE_UP => over = true,
                    None => {}
                }
                over |= height > 22.0;
            }
        }
        if land.phase != before && !matches!((before, land.phase), (Phase::Leave(_), Phase::Leave(_))) {
            land.t = 0.0;
        }
        let short = self.worn(k);
        let b = self.soldiers[i].bot.as_mut().unwrap();
        b.landing = (!over).then_some(land);
        if over {
            b.service_cd = if matches!(land.phase, Phase::Final) { 8.0 } else if short { SERVICE_RETRY } else { 0.0 };
        }
        self.steer(i, k, buttons, aim, pitch);
        true
    }

    /// Startrichtung nach dem Versorgen: geradeaus oder nach dem Wenden, wo der Anlauf reicht und nichts im Weg steht.
    /// Fehlt nur wenig, setzt er dafür zurück.
    fn way_out(&self, k: usize, runway: usize, now: usize) -> Option<usize> {
        let pos = self.vehicles[k].pos;
        [now, runway, runway ^ 1].into_iter().filter_map(|n| {
            let r = &self.level.runways[n];
            let s = r.local(pos).0;
            let back = (s - r.leave).max(0.0);
            let from = if back > 0.0 { r.leave - 8.0 } else { s };
            let free = r.leave > 0.0 && back < 30.0 && from > -2.0 && !self.obstacles(k).any(|(p, height, half)| blocks_start(r, from, p, height, half));
            free.then_some((back, n))
        }).min_by(|a, b| a.0.total_cmp(&b.0)).map(|(_, n)| n)
    }

    /// Seitenruder am Boden: dreht das Flugzeug zu dieser Richtung.
    fn rudder(&self, k: usize, yaw: f32) -> u8 {
        let off = wrap_angle(yaw - self.vehicles[k].yaw);
        if off > 0.03 { BTN_LEFT } else if off < -0.03 { BTN_RIGHT } else { 0 }
    }

    fn steer(&mut self, i: usize, k: usize, buttons: u8, aim: f32, pitch: f32) {
        self.drive_input(k, buttons, aim, pitch, false);
        let at = self.vehicles[k].pos;
        let s = &mut self.soldiers[i];
        (s.yaw, s.pitch) = (aim, pitch);
        let b = s.bot.as_mut().unwrap();
        (b.stuck_t, b.stuck_pos) = (0.0, at);
    }

    /// Nächster freier Platz für einen Hubschrauber, möglichst neben den Landebahnen.
    fn pick_pad(&self, i: usize, k: usize) -> Option<V3> {
        let (team, pos, l) = (self.soldiers[i].team, self.vehicles[k].pos, &self.level);
        let mut best: Option<(f32, V3)> = None;
        for (n, field) in l.airfields.iter().enumerate().filter(|(n, _)| self.field_serves(team, *n)) {
            for (x, z) in field.pads() {
                let at = v3(x, l.height(x, z), z);
                let on_lane = l.runways.iter().step_by(2).any(|r| {
                    let (s, w) = r.local(at);
                    r.field == n && w.abs() < 8.0 && s > 0.0 && s < r.length
                });
                let cost = at.sub(pos).len_xz() + if on_lane { 60.0 } else { 0.0 };
                if best.is_none_or(|b| cost < b.0) && self.pad_free(k, at) {
                    best = Some((cost, at));
                }
            }
        }
        best.map(|b| b.1)
    }

    fn pad_free(&self, k: usize, at: V3) -> bool {
        let l = &self.level;
        let level = [(-2.5, -2.5), (2.5, -2.5), (-2.5, 2.5), (2.5, 2.5)].into_iter().all(|(x, z)| (l.surface(at.x + x, at.z + z, BODY_HALF) - at.y).abs() < 0.6);
        // Startplätze bleiben frei, sonst käme dort kein Nachschub.
        at.y > 0.3 && level
            && !l.blocks.iter().any(|b| b.max.y > at.y + 0.2 && at.x > b.min.x - 3.5 && at.x < b.max.x + 3.5 && at.z > b.min.z - 3.5 && at.z < b.max.z + 3.5)
            && !l.vehicles.iter().any(|v| (v.x - at.x).hypot(v.z - at.z) < 8.0)
            && !self.obstacles(k).any(|(p, _, half)| p.sub(at).len_xz() < half + 4.0)
    }

    /// Landung und Versorgung eines Bots im Hubschrauber. true, solange er damit beschäftigt ist.
    pub(super) fn bot_serve_heli(&mut self, i: usize, k: usize) -> bool {
        let b = self.soldiers[i].bot.as_mut().unwrap();
        b.service_cd = (b.service_cd - DT).max(0.0);
        let (pad, ready) = (b.pad.filter(|p| p.vehicle == k), b.service_cd <= 0.0);
        let v = &self.vehicles[k];
        let (pos, yaw, pace) = (v.pos, v.yaw, v.vel.len_xz());
        let Some(mut pad) = pad else {
            b.pad = None;
            if !ready || !self.worn(k) {
                return false;
            }
            let found = self.pick_pad(i, k);
            let b = self.soldiers[i].bot.as_mut().unwrap();
            match found {
                Some(at) => b.pad = Some(Pad { vehicle: k, at, t: 0.0, stand_t: 0.0 }),
                None => b.service_cd = 3.0,
            }
            return false;
        };
        pad.t += DT;
        let gap = pad.at.sub(pos).len_xz();
        let floor = |p: V3| self.level.surface(p.x, p.z, HELI_HALF).max(0.0);
        let (mut buttons, mut aim) = (0, yaw);
        if gap < 4.0 && pos.y <= floor(pos) + 0.3 {
            pad.stand_t += DT;
        } else if gap < 2.5 {
            buttons = BTN_DOWN;
        } else {
            aim = yaw_pitch_to(pos, v3(pad.at.x, pos.y, pad.at.z)).0;
            let aligned = wrap_angle(aim - yaw).abs() < 0.3;
            let base = floor(pos).max(floor(pos.add(dir_from(aim, 0.0).scale(15.0)))).max(pad.at.y);
            let high = pos.y - base - PAD_APPROACH;
            let blocked = aligned && pace < 1.0 && high > -10.0 && gap > 8.0;
            buttons = if high < -2.0 || blocked { BTN_UP } else if high > 3.0 { BTN_DOWN } else { 0 };
            // Losgelassen rollt er mit 10 m/s² aus.
            if aligned && high > -14.0 && gap > pace * pace / 20.0 + 1.0 {
                buttons |= BTN_FWD;
            }
        }
        let (full, mine) = (self.fully_served(k), self.at_service(k));
        let over = pad.stand_t > 0.0 && full || pad.stand_t > STAND_SECS || pad.stand_t > SERVICE_PAUSE && !mine || pad.t > GIVE_UP
            || pad.stand_t == 0.0 && !self.level.airfields.iter().enumerate().any(|(n, f)| f.contains(pad.at.x, pad.at.z) && self.field_serves(self.soldiers[i].team, n));
        let b = self.soldiers[i].bot.as_mut().unwrap();
        b.pad = (!over).then_some(pad);
        if over && !full {
            b.service_cd = SERVICE_RETRY;
        }
        self.steer(i, k, buttons, aim, 0.0);
        true
    }
}
