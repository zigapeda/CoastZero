//! Gemeinsamer Rundenstatus: Ziele, Nachschub, Zeit, Sieg/Niederlage, Neustart.

use super::*;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Phase {
    Play = 0,
    Won = 1,
    Lost = 2,
}

const AUTO_RESTART: f32 = 30.0;
const RESTART_LOCK: f32 = 3.0;
const EXTRA_TICKETS_PER_PLAYER: u32 = 10;

pub struct Round {
    pub id: u16,
    pub phase: Phase,
    /// Aktives Ziel; gleich der Zielanzahl nach dem Sieg.
    pub stage: usize,
    pub progress: [f32; 3],
    pub contested: bool,
    pub used_tickets: u32,
    pub base_tickets: u32,
    pub peak_humans: u32,
    pub time_left: f32,
    pub ended_t: f32,
}

impl Round {
    pub fn new(cfg: &Config, id: u16) -> Round {
        Round {
            id,
            phase: Phase::Play,
            stage: 0,
            progress: [0.0; 3],
            contested: false,
            used_tickets: 0,
            base_tickets: cfg.tickets,
            peak_humans: 0,
            time_left: cfg.time_limit_s as f32,
            ended_t: 0.0,
        }
    }

    pub fn playing(&self) -> bool {
        self.phase == Phase::Play
    }

    pub fn tickets_left(&self) -> u32 {
        let extra = if self.base_tickets == 0 { 0 } else { self.peak_humans.saturating_sub(1) * EXTRA_TICKETS_PER_PLAYER };
        (self.base_tickets + extra).saturating_sub(self.used_tickets)
    }

    pub fn spawn_stage(&self) -> usize {
        self.stage.min(2)
    }
}

impl World {
    pub fn restart_round(&mut self) {
        let id = self.round.id.wrapping_add(1);
        self.round = round::Round::new(&self.cfg, id);
        self.round.peak_humans = self.humans() as u32;
        self.events.clear();
        for k in 0..self.vehicles.len() {
            self.reset_vehicle(k);
        }
        self.spawn_all_bots();
        for i in 0..self.soldiers.len() {
            if self.soldiers[i].human.is_some() {
                self.spawn_human(i);
                let s = &mut self.soldiers[i];
                s.kills = 0;
                s.deaths = 0;
            }
        }
    }

    pub fn request_restart(&mut self) {
        if !self.round.playing() && self.round.ended_t >= RESTART_LOCK {
            self.restart_pending = true;
        }
    }

    fn finish(&mut self, phase: Phase) {
        self.round.phase = phase;
        self.round.ended_t = 0.0;
    }

    /// Zählt für die Einnahme: zu Fuß, im Boot oder Panzer, oder dicht über dem Boden.
    fn on_objective(&self, s: &Soldier, obj: &Objective) -> bool {
        s.alive && (s.pos.x - obj.x).hypot(s.pos.z - obj.z) <= obj.radius && s.pos.y - self.level.height(s.pos.z) < 4.0
    }

    pub fn step_round(&mut self) {
        if !self.round.playing() {
            self.round.ended_t += DT;
            if self.round.ended_t >= AUTO_RESTART {
                self.restart_pending = true;
            }
            return;
        }
        if self.humans() == 0 {
            return;
        }
        self.round.time_left = (self.round.time_left - DT).max(0.0);

        let obj = &self.level.objectives[self.round.stage];
        let count = |team: u8| self.soldiers.iter().filter(|s| s.team == team && self.on_objective(s, obj)).count() as i32;
        let (a, d) = (count(TEAM_PLAYERS), count(TEAM_BOTS));
        let at = v3(obj.x, self.level.height(obj.z), obj.z);
        self.round.contested = a > 0 && a <= d;
        let p = &mut self.round.progress[self.round.stage];
        if a > d {
            *p += DT / self.cfg.capture_secs * (a - d).min(3) as f32;
        } else if a == 0 {
            *p = (*p - DT / 40.0).max(0.0);
        }
        if *p >= 1.0 {
            *p = 1.0;
            let done = self.round.stage as u8;
            self.round.stage += 1;
            self.event(EV_CAPTURE, done, 0, at, at);
            if self.round.stage >= self.level.objectives.len() {
                self.finish(Phase::Won);
                return;
            }
            self.reassign_bots();
        }

        for i in 0..self.soldiers.len() {
            let s = &mut self.soldiers[i];
            if s.human.is_none() || s.alive {
                continue;
            }
            let before = s.respawn_t;
            s.respawn_t -= DT;
            if s.respawn_t <= 0.0 {
                if self.round.tickets_left() > 0 {
                    self.round.used_tickets += 1;
                    self.spawn_human(i);
                } else if before > 0.0 {
                    let (id, pos) = (s.id, s.pos);
                    self.event(EV_MESSAGE, id, MSG_NO_TICKETS, pos, pos);
                }
            }
        }

        let anyone_alive = self.soldiers.iter().any(|s| s.human.is_some() && s.alive);
        if self.round.time_left <= 0.0 || (!anyone_alive && self.round.tickets_left() == 0) {
            self.finish(Phase::Lost);
        }
    }
}
