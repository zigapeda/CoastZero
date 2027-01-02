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
/// Kleine Runden bekommen Nachschub, als kämpften so viele: Allein wären es sonst nur eine Handvoll Einstiege.
pub const MIN_FIGHTERS: u32 = 12;
/// So lange nach einer Einnahme schicken die Bots noch keinen Trupp zurück.
const COUNTERATTACK_DELAY: f32 = 8.0;
/// Mehr als so viele Köpfe Überzahl nehmen ein Ziel nicht schneller ein.
const MOST_CAPTURERS: i32 = 3;
/// So lange muss eine Seite im Gefecht alle Ziele halten.
pub const SWEEP_SECS: f32 = 30.0;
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
    /// Bitmaske der umkämpften Ziele aus Sicht jeder Seite: das eigene, sobald ein Gegner darin steht,
    /// jedes andere, wenn beide Seiten darin stehen.
    pub contested: [u8; 2],
    /// Restliche Schonfrist je Ziel, bevor Bots der anderen Seite es zurückholen wollen.
    pub grace: [f32; MAX_OBJECTIVES],
    /// So lange hält eine Seite im Gefecht schon alle Ziele.
    pub swept: f32,
    /// Größte Kopfzahl beider Seiten in dieser Runde, Menschen und Bots.
    pub heads: [u32; 2],
    /// Größte Kopfzahl beider Seiten zusammen.
    pub fighters: u32,
    /// Nachschub je Kopf und der durch Abschnitte verdiente der Angreifer.
    pub per_head: u32,
    pub bonus: u32,
    /// Verbrauchter Nachschub je Seite.
    pub used: [u32; 2],
    pub time_left: f32,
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
        Round {
            id,
            phase: Phase::Play,
            mode: level.mode,
            section: 0,
            sections,
            owner,
            stages,
            progress,
            contested: [0; 2],
            grace: [0.0; MAX_OBJECTIVES],
            swept: 0.0,
            heads: [0; 2],
            fighters: 0,
            per_head: cfg.supply,
            bonus: 0,
            used: [0; 2],
            time_left: cfg.time_s as f32,
            overtime: false,
            lead: [0.0; 2],
            ended_t: 0.0,
        }
    }

    pub fn playing(&self) -> bool {
        self.phase == Phase::Play
    }

    /// Nachschub, mit dem die Angreifer in die Runde gehen: für die Hälfte aller Kämpfer, egal wie sie verteilt sind.
    /// So hat eine Unterzahl genug, und eine Übermacht lässt sich noch aufreiben.
    fn issue(&self) -> u32 {
        self.per_head * self.fighters.max(MIN_FIGHTERS) / 2
    }

    /// Restlicher Nachschub; None = unbegrenzt, das gilt für alle außer den Angreifern.
    pub fn supply_of(&self, team: u8) -> Option<u32> {
        (self.mode_of(team) == Mode::Attack).then(|| (self.issue() + self.bonus).saturating_sub(self.used[team as usize]))
    }

    pub fn tickets_left(&self, team: u8) -> u32 {
        self.supply_of(team).unwrap_or(u32::MAX)
    }

    /// Ein Wiedereinstieg kostet die Seite einen Nachschub.
    pub fn spend(&mut self, team: u8) {
        self.used[team as usize] += 1;
    }

    pub fn attacker(&self) -> u8 {
        if self.mode == Mode::Defend { TEAM_BOTS } else { TEAM_PLAYERS }
    }

    /// Wird um das Ziel gerade gekämpft? Es liegt im laufenden Abschnitt.
    pub fn is_open(&self, k: usize) -> bool {
        k < self.stages && self.sections[k] == self.section
    }

    /// Der Modus aus Sicht einer Seite; `mode` ist der von Team 1.
    pub fn mode_of(&self, team: u8) -> Mode {
        match self.mode {
            Mode::Attack if team == TEAM_BOTS => Mode::Defend,
            Mode::Defend if team == TEAM_BOTS => Mode::Attack,
            mode => mode,
        }
    }

    /// Diese Seite geht auf Ziele, statt nur zu halten.
    pub fn attacks(&self, team: u8) -> bool {
        self.mode_of(team) != Mode::Defend
    }

    /// Steht die Leiste eines Ziels nicht ganz auf der Seite von `team`?
    pub fn pressed(&self, team: u8, k: usize) -> bool {
        if team == TEAM_BOTS { self.progress[k] > 0.0 } else { self.progress[k] < 1.0 }
    }

    pub fn is_contested(&self, team: u8, k: usize) -> bool {
        self.contested[team as usize] & (1 << k) != 0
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
        self.parked.clear();
        let id = self.round.id.wrapping_add(1);
        self.round = round::Round::new(&self.cfg, id, &self.level);
        self.count_heads();
        self.events.clear();
        self.devices.clear();
        self.pings.clear();
        self.level.rebuild();
        self.plans.clear();
        self.assault.restart();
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
        self.raid_cd = [TEAM_PLAYERS, TEAM_BOTS].map(|team| if self.round.mode_of(team) == Mode::Attack { goals::FIRST_WAVE } else { 0.0 });
        self.spawn_all_bots();
        for i in 0..self.soldiers.len() {
            if let Some(h) = &self.soldiers[i].human {
                // Wer noch auf der Karte wählt, tut das weiter.
                if !h.fresh {
                    self.spawn_human(i);
                }
                let s = &mut self.soldiers[i];
                s.kills = 0;
                s.deaths = 0;
                s.score = score::Score::default();
                s.wounds.clear();
            }
        }
    }

    /// Der Nachschub richtet sich nach der größten Kopfzahl der Runde: Wer geht, nimmt ihn nicht mit.
    pub fn count_heads(&mut self) {
        let now = [TEAM_PLAYERS, TEAM_BOTS].map(|team| (self.humans_in(team) + self.target_bots(team)) as u32);
        for (most, n) in self.round.heads.iter_mut().zip(now) {
            *most = (*most).max(n);
        }
        self.round.fighters = self.round.fighters.max(now[0] + now[1]);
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
    pub fn rally_groups(&self, team: u8) -> Vec<(u8, Vec<Spot>)> {
        let (second, first): (Vec<Spot>, Vec<Spot>) = self.level.base(team).iter().copied().partition(|p| p.second_base);
        let mut groups = vec![(SPAWN_BASE, first)];
        if !second.is_empty() {
            groups.push((SPAWN_SECOND_BASE, second));
        }
        for (k, o) in self.level.objectives.iter().enumerate().filter(|(k, _)| self.round.owns(team, *k) && !self.round.is_contested(team, *k)) {
            let posts: Vec<Spot> = self.level.guards.iter().copied().filter(|g| g.stage == k).collect();
            let inside: Vec<Spot> = posts.iter().copied().filter(|g| (g.x - o.x).hypot(g.z - o.z) <= o.radius).collect();
            groups.push((self.goal_spawn_of(team, k), if inside.is_empty() { posts } else { inside }));
        }
        groups
    }

    /// Kennung von Ziel `k` als Einstiegspunkt: gleich hinter der letzten Basis.
    pub fn goal_spawn_of(&self, team: u8, k: usize) -> u8 {
        let two = self.level.base(team).iter().any(|p| p.second_base);
        k as u8 + 1 + if two { SPAWN_SECOND_BASE } else { SPAWN_BASE }
    }

    /// Plätze für Neuzugänge und den Rundenbeginn. Angreifer beginnen möglichst weit vorn, Verteidiger verteilt
    /// auf die Ziele des laufenden Abschnitts, im Gefecht beginnen alle an der Basis. Ohne Wahl verteilt
    /// die Reihenfolge der `spawn`-Zeilen die Spieler auf beide Basen.
    pub fn rally_for(&self, i: usize) -> Vec<Spot> {
        let team = self.soldiers[i].team;
        let goals: Vec<(usize, Vec<Spot>)> = (0..self.round.stages)
            .filter_map(|k| self.rally_groups(team).into_iter().find(|g| g.0 == self.goal_spawn_of(team, k)).map(|g| (k, g.1))).collect();
        let front = match self.round.mode_of(team) {
            Mode::Attack => {
                // Im jüngsten Abschnitt, dort das nächste am Ziel, das noch fehlt.
                let gap = |k: usize| {
                    let at = &self.level.objectives[k];
                    self.level.objectives.iter().enumerate().filter(|(g, _)| self.round.is_open(*g) && !self.round.owns(team, *g))
                        .map(|(_, o)| (o.x - at.x).hypot(o.z - at.z)).fold(f32::MAX, f32::min)
                };
                goals.iter().max_by(|a, b| self.round.sections[a.0].cmp(&self.round.sections[b.0]).then(gap(b.0).total_cmp(&gap(a.0)))).map(|g| g.1.clone())
            }
            Mode::Defend => {
                // Auf einen ungedeckten Vorposten schickt das Spiel niemanden ungefragt, sondern an das nächste Ziel dahinter.
                let exposed = (0..self.round.stages).any(|k| self.round.is_open(k) && self.level.outposts.contains(&k));
                let section = self.round.section + exposed as usize;
                let open: Vec<_> = goals.into_iter().filter(|g| self.round.sections[g.0] == section).collect();
                (!open.is_empty()).then(|| open[(self.soldiers[i].id as usize - 1) % open.len()].1.clone())
            }
            Mode::Battle => None,
        };
        match front {
            Some(spots) => self.facing_front(team, spots),
            None => self.level.base(team).to_vec(),
        }
    }

    /// Wer vorn einsteigt, blickt zum nächsten Ziel, das noch zu holen ist; ohne eines gilt die Richtung des Platzes.
    fn facing_front(&self, team: u8, mut spots: Vec<Spot>) -> Vec<Spot> {
        if self.round.count(team) > 0 {
            for p in &mut spots {
                let open = (0..self.round.stages).filter(|k| self.round.is_open(*k) && !self.round.owns(team, *k)).map(|k| &self.level.objectives[k]);
                if let Some(o) = open.min_by(|a, b| (a.x - p.x).hypot(a.z - p.z).total_cmp(&(b.x - p.x).hypot(b.z - p.z))) {
                    p.yaw = (p.x - o.x).atan2(p.z - o.z);
                }
            }
        }
        spots
    }

    /// Zählt für die Einnahme: zu Fuß, im Boot oder Panzer, oder dicht über dem Boden.
    pub(super) fn on_objective(&self, s: &Soldier, obj: &Objective) -> bool {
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
        self.round.time_left = (self.round.time_left - DT).max(0.0);
        self.count_heads();
        self.round.contested = [0; 2];
        let mut moved = false;
        for k in 0..self.round.stages {
            self.round.grace[k] = (self.round.grace[k] - DT).max(0.0);
            if self.round.is_open(k) {
                moved |= self.step_objective(k);
            }
        }
        if self.step_sweep() {
            return;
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
            let team = s.team;
            let fresh = s.human.as_ref().unwrap().fresh;
            // Ohne Nachschub steht die Zeit: Es bleibt nur die Wiederbelebung.
            if self.round.tickets_left(team) == 0 && !fresh {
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
            let spots = if wanted == SPAWN_ANY {
                Some(self.rally_for(i))
            } else {
                self.rally_groups(team).into_iter().find(|g| g.0 == wanted).map(|g| self.facing_front(team, g.1))
            };
            if let Some(spots) = spots {
                if !fresh {
                    self.round.spend(team);
                }
                self.spawn_at(i, spots);
            } else {
                self.soldiers[i].human.as_mut().unwrap().wanted_spawn = 0;
            }
        }

        self.judge_round();
    }

    /// Hält eine Seite im Gefecht alle Ziele, gewinnt sie nach `SWEEP_SECS`.
    fn step_sweep(&mut self) -> bool {
        let sweeper = [TEAM_PLAYERS, TEAM_BOTS].into_iter().find(|t| self.round.count(*t) == self.round.stages);
        let Some(team) = sweeper.filter(|_| self.round.mode == Mode::Battle) else {
            self.round.swept = 0.0;
            return false;
        };
        self.round.swept += DT;
        let won = self.round.swept >= SWEEP_SECS;
        if won {
            self.finish(if team == TEAM_PLAYERS { Phase::Won } else { Phase::Lost });
        }
        won
    }

    /// Hat der Angreifer den Abschnitt? True, wenn die Runde damit endet.
    fn close_section(&mut self) -> bool {
        if self.round.mode == Mode::Battle {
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
        // Lohn für den Abschnitt ist nur Nachschub, das Zeitlimit gilt für die ganze Runde.
        self.round.overtime = false;
        self.round.bonus += self.round.issue() / 5;
        false
    }

    /// Prüft Zeit und Nachschub.
    fn judge_round(&mut self) {
        let time_up = self.round.time_left <= 0.0;
        // Wer noch seinen ersten Einstieg wählt, zählt mit, sonst wäre die Runde ohne Nachschub vorher verloren.
        let standing = |team: u8| self.soldiers.iter().any(|s| s.team == team && (s.alive || s.human.as_ref().is_some_and(|h| h.fresh)));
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
        // Ein leeres Team hat nichts verloren, dann entscheidet die Zeit.
        let spent = self.round.heads[attacker as usize] > 0 && self.round.supply_of(attacker) == Some(0) && !standing(attacker);
        self.round.overtime = time_up && (0..self.round.stages).any(|k| {
            let (players, bots, _) = self.presence(k);
            self.round.is_open(k) && !self.round.owns(attacker, k) && if attacker == TEAM_PLAYERS { players > 0 } else { bots > 0 }
        });
        if spent || time_up && !self.round.overtime {
            self.finish(if attacker == TEAM_PLAYERS { Phase::Lost } else { Phase::Won });
        }
    }

    /// Figuren beider Seiten im Kreis eines Ziels und dessen Mitte.
    fn presence(&self, k: usize) -> (i32, i32, V3) {
        let obj = &self.level.objectives[k];
        let count = |team: u8| self.soldiers.iter().filter(|s| s.team == team && self.on_objective(s, obj)).count() as i32;
        (count(TEAM_PLAYERS), count(TEAM_BOTS), v3(obj.x, obj.floor.unwrap_or(self.level.height(obj.x, obj.z)), obj.z))
    }

    /// Bewegt die Leiste eines offenen Ziels; true, wenn es den Besitzer gewechselt hat.
    fn step_objective(&mut self, k: usize) -> bool {
        let (players, bots, at) = self.presence(k);
        let owner = self.round.owner[k];
        for (team, foes) in [(TEAM_PLAYERS, bots), (TEAM_BOTS, players)] {
            let fought = if owner == team { foes > 0 } else { players > 0 && bots > 0 };
            self.round.contested[team as usize] |= (fought as u8) << k;
        }
        // Attrappen halten ein Ziel, erobern aber keins.
        let obj = &self.level.objectives[k];
        let capable = |team: u8| self.cfg.difficulty > DUMMY || self.soldiers.iter().any(|s| s.team == team && s.human.is_some() && self.on_objective(s, obj));
        let push = DT / self.cfg.capture_secs * (players - bots).clamp(-MOST_CAPTURERS, MOST_CAPTURERS) as f32;
        let before = self.round.progress[k];
        let mut pusher = None;
        let p = before;
        let p = if players > bots && capable(TEAM_PLAYERS) {
            pusher = Some(TEAM_PLAYERS);
            (p + push).min(1.0)
        } else if bots > players && capable(TEAM_BOTS) {
            pusher = Some(TEAM_BOTS);
            (p + push).max(0.0)
        } else if players == 0 || bots == 0 {
            // Verlassen läuft die Leiste zurück zu dem, dem das Ziel gehört.
            let home = match owner { TEAM_PLAYERS => 1.0, TEAM_BOTS => 0.0, _ => NEUTRAL };
            p + (home - p).clamp(-DT / SETTLE_SECS, DT / SETTLE_SECS)
        } else {
            p
        };
        self.round.progress[k] = p;
        if let Some(team) = pusher.filter(|_| p != before) {
            self.credit_push(k, team, (p - before).abs());
        }
        let now = match owner {
            _ if p >= 1.0 => TEAM_PLAYERS,
            _ if p <= 0.0 => TEAM_BOTS,
            TEAM_PLAYERS if p < NEUTRAL => TEAM_NONE,
            TEAM_BOTS if p > NEUTRAL => TEAM_NONE,
            same => same,
        };
        if now != owner && now != TEAM_NONE {
            self.credit_capture(k, now);
        }
        // Am Ende der Leiste, oder verlassen und zurückgelaufen: Dieser Anlauf ist vorbei.
        let rest = if now == TEAM_NONE { NEUTRAL } else { p.round() };
        if p != before && (p <= 0.0 || p >= 1.0 || pusher.is_none() && (p - rest).abs() < 1e-4) {
            self.settle_pushes(k);
        }
        if now == owner {
            return false;
        }
        self.round.owner[k] = now;
        if now != TEAM_NONE {
            self.round.grace[k] = COUNTERATTACK_DELAY;
        }
        if now != TEAM_NONE {
            self.event(EV_CAPTURE, k as u8, now, at, at);
        }
        true
    }
}
