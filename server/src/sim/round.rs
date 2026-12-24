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
const COUNTERATTACK_DELAY: f32 = 8.0;
const RECAPTURE_SECS: f32 = 18.0;
/// Mitte der Einnahmeleiste: darunter gehört ein Ziel noch Rot, darüber füllt es sich blau.
pub const NEUTRAL: f32 = 0.5;

pub struct Round {
    pub id: u16,
    pub phase: Phase,
    /// Zahl der eroberten Ziele; bei fester Reihenfolge zugleich das aktive Ziel.
    pub stage: usize,
    pub done: [bool; MAX_OBJECTIVES],
    pub free_order: bool,
    /// Zahl der Ziele auf dieser Map.
    pub stages: usize,
    pub progress: [f32; MAX_OBJECTIVES],
    /// Bitmaske der umkämpften Ziele.
    pub contested: u8,
    pub counter_target: Option<usize>,
    pub counter_delay: f32,
    pub used_tickets: u32,
    pub base_tickets: u32,
    pub peak_humans: u32,
    pub time_left: f32,
    pub ended_t: f32,
}

impl Round {
    pub fn new(cfg: &Config, id: u16, stages: usize) -> Round {
        Round {
            id,
            phase: Phase::Play,
            stage: 0,
            stages,
            progress: [0.0; MAX_OBJECTIVES],
            done: [false; MAX_OBJECTIVES],
            free_order: cfg.free_order,
            contested: 0,
            counter_target: None,
            counter_delay: 0.0,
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

    /// Kann das Ziel gerade eingenommen werden?
    pub fn is_open(&self, k: usize) -> bool {
        k < self.stages && !self.done[k] && (self.free_order || k == self.stage)
    }
}

impl World {
    /// Beginnt die laufende Map und Richtung von vorn.
    pub fn restart_round(&mut self) {
        let id = self.round.id.wrapping_add(1);
        self.round = round::Round::new(&self.cfg, id, self.level.objectives.len());
        self.round.peak_humans = self.humans() as u32;
        self.events.clear();
        self.devices.clear();
        self.level.raise_trees();
        self.felled.clear();
        for k in 0..self.vehicles.len() {
            self.reset_vehicle(k);
            if k >= self.level.vehicles.len() {
                self.vehicles[k].wait_for_berth();
            }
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

    /// Wählbare Standorte mit Kennung (siehe `SPAWN_BASE`): die Basis, auf manchen Maps eine zweite,
    /// und je erobertem Ziel einer.
    /// Am Ziel dienen dessen Posten als geprüfte Plätze; `spawn`-Zeilen der Map gelten nur für Stufe 0.
    pub fn rally_groups(&self) -> Vec<(u8, Vec<Spot>)> {
        let (second, first): (Vec<Spot>, Vec<Spot>) = self.base_spots().into_iter().partition(|p| p.second_base);
        let mut groups = vec![(SPAWN_BASE, first)];
        if !second.is_empty() {
            groups.push((SPAWN_SECOND_BASE, second));
        }
        for (k, o) in self.level.objectives.iter().enumerate().filter(|(k, _)| self.round.done[*k]) {
            let posts: Vec<Spot> = self.level.guards.iter().copied().filter(|g| g.stage == k).collect();
            let inside: Vec<Spot> = posts.iter().copied().filter(|g| (g.x - o.x).hypot(g.z - o.z) <= o.radius).collect();
            groups.push((self.goal_spawn(k), if inside.is_empty() { posts } else { inside }));
        }
        groups
    }

    /// Kennung von Ziel `k` als Einstiegspunkt: gleich hinter der letzten Basis.
    pub fn goal_spawn(&self, k: usize) -> u8 {
        let two = self.level.spawns.iter().any(|p| p.stage == 0 && p.second_base);
        k as u8 + 1 + if two { SPAWN_SECOND_BASE } else { SPAWN_BASE }
    }

    /// Alle Plätze beider Basen in der Reihenfolge der Map.
    fn base_spots(&self) -> Vec<Spot> {
        self.level.spawns.iter().copied().filter(|p| p.stage == 0).collect()
    }

    pub fn near_rally(&self, pos: V3, r: f32) -> bool {
        self.rally_groups().iter().flat_map(|g| &g.1).any(|p| (p.x - pos.x).hypot(p.z - pos.z) < r)
    }

    /// Plätze für Neuzugänge und den Rundenbeginn: möglichst weit vorn. Ohne Wahl verteilt
    /// die Reihenfolge der `spawn`-Zeilen die Spieler auf beide Basen.
    pub fn rally_for(&self, i: usize) -> Vec<Spot> {
        // Beide Basen zählen als eine; die Reihenfolge der Plätze verteilt dann auf sie. Ohne zweite Basis
        // trägt das erste eroberte Ziel die Nummer SPAWN_SECOND_BASE und bleibt.
        let second_base = self.goal_spawn(0) > SPAWN_SECOND_BASE;
        let mut groups: Vec<Vec<Spot>> =
            self.rally_groups().into_iter().filter(|g| !second_base || g.0 != SPAWN_SECOND_BASE).map(|g| g.1).collect();
        groups[0] = self.base_spots();
        if !self.round.free_order {
            return self.facing_front(groups.pop().unwrap());
        }
        let s = &self.soldiers[i];
        // Wer neu dazukommt, hat noch keinen Ort und startet beim ersten offenen Ziel.
        let first_open = (0..self.round.stages).find(|k| self.round.is_open(*k)).unwrap_or(0);
        let o = &self.level.objectives[first_open];
        let (x, z) = if s.pos == V3::default() { (o.x, o.z) } else { (s.pos.x, s.pos.z) };
        let dist = |g: &Vec<Spot>| (g[0].x - x).hypot(g[0].z - z);
        let best = (0..groups.len()).min_by(|a, b| dist(&groups[*a]).total_cmp(&dist(&groups[*b]))).unwrap_or(0);
        self.facing_front(groups.swap_remove(best))
    }

    /// Sobald ein Ziel erobert ist, blicken alle zum nächsten offenen; vorher gilt die Richtung der Basis.
    fn facing_front(&self, mut spots: Vec<Spot>) -> Vec<Spot> {
        if self.round.stage > 0 {
            for p in &mut spots {
                let open = (0..self.round.stages).filter(|k| self.round.is_open(*k)).map(|k| &self.level.objectives[k]);
                if let Some(o) = open.min_by(|a, b| (a.x - p.x).hypot(a.z - p.z).total_cmp(&(b.x - p.x).hypot(b.z - p.z))) {
                    p.yaw = (p.x - o.x).atan2(p.z - o.z);
                }
            }
        }
        spots
    }

    /// Zählt für die Einnahme: zu Fuß, im Boot oder Panzer, oder dicht über dem Boden.
    fn on_objective(&self, s: &Soldier, obj: &Objective) -> bool {
        s.alive && (s.pos.x - obj.x).hypot(s.pos.z - obj.z) <= obj.radius && s.pos.y - self.level.height(s.pos.x, s.pos.z) < 4.0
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

        let mut captured = false;
        self.round.contested = 0;
        if self.cfg.difficulty > PRACTICE && self.level.counterattacks {
            self.step_counterattack();
        }
        for k in 0..self.level.objectives.len() {
            if self.round.is_open(k) && self.step_objective(k) {
                captured = true;
                // Bei fester Reihenfolge erst im nächsten Schritt weiter.
                if !self.round.free_order {
                    break;
                }
            }
        }
        if captured {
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

        let anyone_alive = self.soldiers.iter().any(|s| s.human.is_some() && s.alive);
        if self.round.time_left <= 0.0 || (!anyone_alive && self.round.tickets_left() == 0) {
            self.finish(Phase::Lost);
        }
    }

    /// Menschen und Bots im Kreis eines Ziels und dessen Mitte.
    fn presence(&self, k: usize) -> (i32, i32, V3) {
        let obj = &self.level.objectives[k];
        let count = |team: u8| self.soldiers.iter().filter(|s| s.team == team && self.on_objective(s, obj)).count() as i32;
        (count(TEAM_PLAYERS), count(TEAM_BOTS), v3(obj.x, self.level.height(obj.x, obj.z), obj.z))
    }

    /// Fortschritt eines offenen Ziels; true, wenn es gerade gefallen ist.
    fn step_objective(&mut self, k: usize) -> bool {
        let (a, d, at) = self.presence(k);
        self.round.contested |= ((a > 0 && a <= d) as u8) << k;
        let p = &mut self.round.progress[k];
        if a > d {
            *p += DT / self.cfg.capture_secs * (a - d).min(3) as f32;
        } else if a == 0 {
            // Bis zur Mitte (NEUTRAL) leert sich Rot, danach füllt sich Blau. Ohne Angreifer fällt ein halb
            // eingenommenes Ziel auf neutral zurück; nur wo Verteidiger stehen oder es noch rot ist, wird es wieder rot.
            let floor = if *p >= NEUTRAL && d == 0 { NEUTRAL } else { 0.0 };
            *p = (*p - DT / 40.0).max(floor);
        }
        if *p < 1.0 {
            return false;
        }
        *p = 1.0;
        self.round.done[k] = true;
        self.round.stage += 1;
        if let Some(old) = self.round.counter_target {
            self.round.progress[old] = 1.0;
        }
        self.round.counter_target = Some(k);
        self.round.counter_delay = COUNTERATTACK_DELAY;
        self.event(EV_CAPTURE, k as u8, TEAM_PLAYERS, at, at);
        true
    }

    fn step_counterattack(&mut self) {
        self.round.counter_delay = (self.round.counter_delay - DT).max(0.0);
        let Some(k) = self.round.counter_target else { return };
        if self.round.counter_delay > 0.0 {
            return;
        }
        let obj = &self.level.objectives[k];
        let count = |team| self.soldiers.iter().filter(|s| s.team == team && self.on_objective(s, obj)).count() as i32;
        let (players, defenders) = (count(TEAM_PLAYERS), count(TEAM_BOTS));
        if defenders > 0 {
            self.round.contested |= 1 << k;
        }
        let progress = &mut self.round.progress[k];
        if defenders > players {
            *progress = (*progress - DT * (defenders - players).min(2) as f32 / RECAPTURE_SECS).max(0.0);
        } else if players > defenders || (defenders == 0 && *progress > NEUTRAL) {
            // Verlassen wird ein noch blaues Ziel wieder ganz blau.
            *progress = (*progress + DT / RECAPTURE_SECS).min(1.0);
        } else if defenders == 0 && players == 0 {
            // Verlassen, nachdem Rot schon über die Mitte war: läuft zurück auf neutral, wie beim Angriff.
            *progress = (*progress + DT / 40.0).min(NEUTRAL);
        }
        if *progress > 0.0 {
            return;
        }
        let at = v3(obj.x, self.level.height(obj.x, obj.z), obj.z);
        self.round.done[k] = false;
        self.round.stage -= 1;
        self.round.counter_target = self.round.done.iter().rposition(|done| *done);
        self.round.counter_delay = COUNTERATTACK_DELAY;
        self.event(EV_CAPTURE, k as u8, TEAM_BOTS, at, at);
        self.reassign_bots();
    }
}
