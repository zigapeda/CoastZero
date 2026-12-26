//! Gemeinsamer Rundenstatus: Besitz der Ziele, Abschnitte, Nachschub, Zeit, Sieg und Niederlage, Neustart.
//! Wer angreift, steht in `level::Mode`. Nur Angreifer haben begrenzten Nachschub.

use super::*;
use crate::level::Mode;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Phase {
    Play = 0,
    Won = 1,
    Lost = 2,
    Draw = 3,
}

const AUTO_RESTART: f32 = 30.0;
const RESTART_LOCK: f32 = 3.0;
const EXTRA_TICKETS_PER_PLAYER: u32 = 10;
/// So lange nach einer Einnahme schicken die Bots noch keinen Trupp zurück.
const COUNTERATTACK_DELAY: f32 = 8.0;
/// Einnahmedauer für einen einzelnen Bot, von einem Ende der Leiste zum anderen.
const RECAPTURE_SECS: f32 = 18.0;
/// So lange braucht eine verlassene Leiste für den ganzen Weg zurück zum Besitzer.
const SETTLE_SECS: f32 = 40.0;
/// Mitte der Einnahmeleiste: 0 gehört ein Ziel Rot, 1 Blau, hier niemandem.
pub const NEUTRAL: f32 = 0.5;

pub struct Round {
    pub id: u16,
    pub phase: Phase,
    pub mode: Mode,
    /// Laufender Abschnitt; frühere sind endgültig gefallen, spätere noch gesperrt.
    pub section: usize,
    /// Abschnitt je Ziel.
    pub sections: [usize; MAX_OBJECTIVES],
    /// Besitzer je Ziel (`TEAM_…`). Wer die Leiste über die Mitte drückt, nimmt es dem anderen;
    /// wem es dann gehört, entscheidet erst das Ende der Leiste.
    pub owner: [u8; MAX_OBJECTIVES],
    /// Zahl der Ziele auf dieser Map.
    pub stages: usize,
    /// 0 rot, 0,5 neutral, 1 blau
    pub progress: [f32; MAX_OBJECTIVES],
    /// Bitmaske der umkämpften Ziele.
    pub contested: u8,
    /// Restliche Schonfrist je Ziel, bevor die Bots es zurückholen wollen.
    pub grace: [f32; MAX_OBJECTIVES],
    pub used_tickets: u32,
    pub base_tickets: u32,
    pub bonus_tickets: u32,
    pub peak_humans: u32,
    /// Nachschub der Bots je Bot, verbrauchter und durch Abschnitte verdienter.
    pub bot_tickets: u32,
    pub used_bot_tickets: u32,
    pub peak_bots: u32,
    pub time_left: f32,
    time_bonus: f32,
    /// Die Zeit ist um, aber Angreifer stehen noch in einem offenen Ziel.
    pub overtime: bool,
    /// Gefecht: Sekunden, in denen Blau oder Rot mehr Ziele hielt.
    pub lead: [f32; 2],
    pub ended_t: f32,
}

impl Round {
    pub fn new(cfg: &Config, id: u16, level: &Level) -> Round {
        let (start, bar) = match level.mode {
            Mode::Attack => (TEAM_BOTS, 0.0),
            Mode::Defend => (TEAM_PLAYERS, 1.0),
            Mode::Battle => (TEAM_NONE, NEUTRAL),
        };
        let stages = level.objectives.len();
        let (mut owner, mut progress, mut sections) = ([TEAM_NONE; MAX_OBJECTIVES], [0.0; MAX_OBJECTIVES], [0; MAX_OBJECTIVES]);
        for k in 0..stages {
            (owner[k], progress[k], sections[k]) = (start, bar, level.section_of(k));
        }
        let time = cfg.time_s[level.mode as usize] as f32;
        Round {
            id,
            phase: Phase::Play,
            mode: level.mode,
            section: 0,
            sections,
            owner,
            stages,
            progress,
            contested: 0,
            grace: [0.0; MAX_OBJECTIVES],
            used_tickets: 0,
            base_tickets: cfg.tickets,
            bonus_tickets: 0,
            peak_humans: 0,
            bot_tickets: cfg.bot_tickets,
            used_bot_tickets: 0,
            peak_bots: 0,
            time_left: time,
            time_bonus: time * 0.4,
            overtime: false,
            lead: [0.0; 2],
            ended_t: 0.0,
        }
    }

    pub fn playing(&self) -> bool {
        self.phase == Phase::Play
    }

    /// Nachschub der Menschen; None = unbegrenzt.
    pub fn supply(&self) -> Option<u32> {
        let extra = if self.base_tickets == 0 { 0 } else { self.peak_humans.saturating_sub(1) * EXTRA_TICKETS_PER_PLAYER + self.bonus_tickets };
        (self.mode == Mode::Attack).then(|| (self.base_tickets + extra).saturating_sub(self.used_tickets))
    }

    pub fn tickets_left(&self) -> u32 {
        self.supply().unwrap_or(u32::MAX)
    }

    /// Nachschub der Bots; None = unbegrenzt.
    pub fn bot_supply(&self) -> Option<u32> {
        (self.mode == Mode::Defend).then(|| (self.bot_tickets * self.peak_bots + self.bonus_tickets).saturating_sub(self.used_bot_tickets))
    }

    pub fn attacker(&self) -> u8 {
        if self.mode == Mode::Defend { TEAM_BOTS } else { TEAM_PLAYERS }
    }

    /// Wird um das Ziel gerade gekämpft? Es liegt im laufenden Abschnitt.
    pub fn is_open(&self, k: usize) -> bool {
        k < self.stages && self.sections[k] == self.section
    }

    /// Die Bots gehen auf Ziele, statt nur zu halten.
    pub fn bots_attack(&self) -> bool {
        self.mode != Mode::Attack
    }

    pub fn owns(&self, team: u8, k: usize) -> bool {
        k < self.stages && self.owner[k] == team
    }

    pub fn count(&self, team: u8) -> usize {
        (0..self.stages).filter(|k| self.owner[*k] == team).count()
    }
}

impl World {
    /// Beginnt die laufende Map und Richtung von vorn.
    pub fn restart_round(&mut self) {
        let id = self.round.id.wrapping_add(1);
        self.round = round::Round::new(&self.cfg, id, &self.level);
        self.round.peak_humans = self.humans() as u32;
        self.round.peak_bots = self.target_bots() as u32;
        self.events.clear();
        self.devices.clear();
        self.level.rebuild();
        self.plans.clear();
        if self.nav.altered {
            self.nav = Nav::build(&self.level); // ohne die Löcher der letzten Runde
        }
        // Die Clients stellen bei einer neuen Rundennummer selbst alles wieder hin.
        self.fallen_at.clear();
        for k in 0..self.vehicles.len() {
            self.reset_vehicle(k);
            if k >= self.level.vehicles.len() {
                self.vehicles[k].wait_for_berth();
            }
        }
        self.raid_cd = if self.round.mode == Mode::Defend { goals::FIRST_WAVE } else { 0.0 };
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

    /// Wählbare Standorte mit Kennung (siehe `SPAWN_BASE`): die Basis, auf manchen Maps eine zweite,
    /// und je eigenem, nicht umkämpftem Ziel einer. Am Ziel dienen dessen Posten als geprüfte Plätze.
    pub fn rally_groups(&self) -> Vec<(u8, Vec<Spot>)> {
        let (second, first): (Vec<Spot>, Vec<Spot>) = self.base_spots().into_iter().partition(|p| p.second_base);
        let mut groups = vec![(SPAWN_BASE, first)];
        if !second.is_empty() {
            groups.push((SPAWN_SECOND_BASE, second));
        }
        for (k, o) in self.level.objectives.iter().enumerate().filter(|(k, _)| self.round.owns(TEAM_PLAYERS, *k) && self.round.contested & (1 << k) == 0) {
            let posts: Vec<Spot> = self.level.guards.iter().copied().filter(|g| g.stage == k).collect();
            let inside: Vec<Spot> = posts.iter().copied().filter(|g| (g.x - o.x).hypot(g.z - o.z) <= o.radius).collect();
            groups.push((self.goal_spawn(k), if inside.is_empty() { posts } else { inside }));
        }
        groups
    }

    /// Kennung von Ziel `k` als Einstiegspunkt: gleich hinter der letzten Basis.
    pub fn goal_spawn(&self, k: usize) -> u8 {
        let two = self.level.spawns.iter().any(|p| p.second_base);
        k as u8 + 1 + if two { SPAWN_SECOND_BASE } else { SPAWN_BASE }
    }

    /// Alle Plätze beider Basen in der Reihenfolge der Map.
    fn base_spots(&self) -> Vec<Spot> {
        self.level.spawns.clone()
    }

    /// Plätze für Neuzugänge und den Rundenbeginn. Angreifer beginnen möglichst weit vorn, Verteidiger verteilt
    /// auf die Ziele des laufenden Abschnitts, im Gefecht beginnen alle an der Basis. Ohne Wahl verteilt
    /// die Reihenfolge der `spawn`-Zeilen die Spieler auf beide Basen.
    pub fn rally_for(&self, i: usize) -> Vec<Spot> {
        let goals: Vec<(usize, Vec<Spot>)> = (0..self.round.stages)
            .filter_map(|k| self.rally_groups().into_iter().find(|g| g.0 == self.goal_spawn(k)).map(|g| (k, g.1))).collect();
        let front = match self.round.mode {
            Mode::Attack => goals.last().map(|g| g.1.clone()),
            Mode::Defend => {
                let open: Vec<_> = goals.into_iter().filter(|g| self.round.is_open(g.0)).collect();
                (!open.is_empty()).then(|| open[(self.soldiers[i].id as usize - 1) % open.len()].1.clone())
            }
            Mode::Battle => None,
        };
        match front {
            Some(spots) => self.facing_front(spots),
            None => self.base_spots(),
        }
    }

    /// Wer vorn einsteigt, blickt zum nächsten Ziel, das noch zu holen ist; ohne eines gilt die Richtung des Platzes.
    fn facing_front(&self, mut spots: Vec<Spot>) -> Vec<Spot> {
        if self.round.count(TEAM_PLAYERS) > 0 {
            for p in &mut spots {
                let open = (0..self.round.stages).filter(|k| self.round.is_open(*k) && !self.round.owns(TEAM_PLAYERS, *k)).map(|k| &self.level.objectives[k]);
                if let Some(o) = open.min_by(|a, b| (a.x - p.x).hypot(a.z - p.z).total_cmp(&(b.x - p.x).hypot(b.z - p.z))) {
                    p.yaw = (p.x - o.x).atan2(p.z - o.z);
                }
            }
        }
        spots
    }

    /// Zählt für die Einnahme: zu Fuß, im Boot oder Panzer, oder dicht über dem Boden.
    fn on_objective(&self, s: &Soldier, obj: &Objective) -> bool {
        s.alive && (s.pos.x - obj.x).hypot(s.pos.z - obj.z) <= obj.radius && self.level.at_goal_height(obj, s.pos)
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
        self.round.peak_bots = self.round.peak_bots.max(self.target_bots() as u32);
        self.round.contested = 0;
        let mut moved = false;
        for k in 0..self.round.stages {
            self.round.grace[k] = (self.round.grace[k] - DT).max(0.0);
            if self.round.is_open(k) {
                moved |= self.step_objective(k);
            }
        }
        if moved {
            if self.close_section() {
                return;
            }
            self.reassign_bots();
        }

        for i in 0..self.soldiers.len() {
            let s = &mut self.soldiers[i];
            if s.human.is_none() || s.alive {
                continue;
            }
            // Ohne Nachschub steht die Zeit: Es bleibt nur die Wiederbelebung.
            if self.round.tickets_left() == 0 {
                continue;
            }
            if s.down_t > 0.0 {
                s.down_t = (s.down_t - DT).max(0.0);
                continue;
            }
            s.respawn_t = (s.respawn_t - DT).max(0.0);
            let wanted = s.human.as_ref().unwrap().wanted_spawn;
            if s.respawn_t > 0.0 || wanted == 0 {
                continue;
            }
            // Erst einsteigen, wenn ein vorhandener Punkt gewählt ist.
            if let Some((_, spots)) = self.rally_groups().into_iter().find(|g| g.0 == wanted) {
                self.round.used_tickets += 1;
                let spots = self.facing_front(spots);
                self.spawn_at(i, spots);
            } else {
                self.soldiers[i].human.as_mut().unwrap().wanted_spawn = 0;
            }
        }

        self.judge_round();
    }

    /// Hat eine Seite alles, was sie braucht? True, wenn die Runde damit endet.
    fn close_section(&mut self) -> bool {
        if self.round.mode == Mode::Battle {
            for (team, phase) in [(TEAM_PLAYERS, Phase::Won), (TEAM_BOTS, Phase::Lost)] {
                if self.round.count(team) == self.round.stages {
                    self.finish(phase);
                    return true;
                }
            }
            return false;
        }
        let attacker = self.round.attacker();
        if (0..self.round.stages).any(|k| self.round.is_open(k) && !self.round.owns(attacker, k)) {
            return false;
        }
        self.round.section += 1;
        if self.round.section >= self.level.section_count() {
            self.finish(if attacker == TEAM_PLAYERS { Phase::Won } else { Phase::Lost });
            return true;
        }
        // Lohn für den Abschnitt: mehr Zeit und Nachschub.
        self.round.time_left += self.round.time_bonus;
        self.round.overtime = false;
        self.round.bonus_tickets += if attacker == TEAM_PLAYERS {
            self.round.base_tickets / 6
        } else {
            self.round.bot_tickets * self.round.peak_bots / 5
        };
        false
    }

    /// Prüft Zeit und Nachschub.
    fn judge_round(&mut self) {
        let time_up = self.round.time_left <= 0.0;
        let standing = |bots: bool| self.soldiers.iter().any(|s| s.bot.is_some() == bots && s.alive);
        if self.round.mode == Mode::Battle {
            let held = [self.round.count(TEAM_PLAYERS), self.round.count(TEAM_BOTS)];
            for (n, ahead) in [held[0] > held[1], held[1] > held[0]].into_iter().enumerate() {
                self.round.lead[n] += if ahead { DT } else { 0.0 };
            }
            if time_up {
                let lead = self.round.lead;
                // Unter einer halben Sekunde Unterschied gilt es als gleich.
                let score = held[0] as f32 - held[1] as f32;
                let score = if score != 0.0 { score } else if (lead[0] - lead[1]).abs() < 0.5 { 0.0 } else { lead[0] - lead[1] };
                self.finish(if score > 0.0 { Phase::Won } else if score < 0.0 { Phase::Lost } else { Phase::Draw });
            }
            return;
        }
        let attacker = self.round.attacker();
        let spent = if attacker == TEAM_PLAYERS {
            self.round.supply() == Some(0) && !standing(false)
        } else {
            self.round.peak_bots > 0 && self.round.bot_supply() == Some(0) && !standing(true)
        };
        self.round.overtime = time_up && (0..self.round.stages).any(|k| {
            let (players, bots, _) = self.presence(k);
            self.round.is_open(k) && !self.round.owns(attacker, k) && if attacker == TEAM_PLAYERS { players > 0 } else { bots > 0 }
        });
        if spent || time_up && !self.round.overtime {
            self.finish(if attacker == TEAM_PLAYERS { Phase::Lost } else { Phase::Won });
        }
    }

    /// Menschen und Bots im Kreis eines Ziels und dessen Mitte.
    fn presence(&self, k: usize) -> (i32, i32, V3) {
        let obj = &self.level.objectives[k];
        let count = |team: u8| self.soldiers.iter().filter(|s| s.team == team && self.on_objective(s, obj)).count() as i32;
        (count(TEAM_PLAYERS), count(TEAM_BOTS), v3(obj.x, obj.floor.unwrap_or(self.level.height(obj.x, obj.z)), obj.z))
    }

    /// Bewegt die Leiste eines offenen Ziels; true, wenn es den Besitzer gewechselt hat.
    fn step_objective(&mut self, k: usize) -> bool {
        let (players, bots, at) = self.presence(k);
        let owner = self.round.owner[k];
        let intruders = if owner == TEAM_PLAYERS { bots } else { players };
        self.round.contested |= ((intruders > 0 && (bots > 0 || owner == TEAM_PLAYERS)) as u8) << k;
        // Attrappen halten ein Ziel, erobern aber keins.
        let capable = self.cfg.difficulty > DUMMY;
        let p = self.round.progress[k];
        let p = if players > bots {
            (p + DT / self.cfg.capture_secs * (players - bots).min(3) as f32).min(1.0)
        } else if bots > players && capable {
            (p - DT / RECAPTURE_SECS * (bots - players).min(2) as f32).max(0.0)
        } else if players == 0 {
            // Verlassen läuft die Leiste zurück zu dem, dem das Ziel gehört.
            let home = match owner { TEAM_PLAYERS => 1.0, TEAM_BOTS => 0.0, _ => NEUTRAL };
            p + (home - p).clamp(-DT / SETTLE_SECS, DT / SETTLE_SECS)
        } else {
            p
        };
        self.round.progress[k] = p;
        let now = match owner {
            _ if p >= 1.0 => TEAM_PLAYERS,
            _ if p <= 0.0 => TEAM_BOTS,
            TEAM_PLAYERS if p < NEUTRAL => TEAM_NONE,
            TEAM_BOTS if p > NEUTRAL => TEAM_NONE,
            same => same,
        };
        if now == owner {
            return false;
        }
        self.round.owner[k] = now;
        if now == TEAM_PLAYERS {
            self.round.grace[k] = COUNTERATTACK_DELAY;
        }
        if now != TEAM_NONE {
            self.event(EV_CAPTURE, k as u8, now, at, at);
        }
        true
    }
}
