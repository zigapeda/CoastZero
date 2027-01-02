//! Angriffstaktik auf allen Maps, auf denen eine Seite angreift und die andere hält. Die angreifenden Bots probieren vier Arten durch, messen, was Gelände und was nur Leute kostet,
//! und bleiben bei dem, was wirkt. Kommt ein Angriff nicht voran, wechselt die Taktik. Was sie gelernt haben, behalten sie
//! bis zum nächsten Mapwechsel.

use super::bots::Mode;
use super::goals::Goal;
use super::routes::Style;
use super::*;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Tactic {
    /// Jeder Trupp für sich, auf alle offenen Ziele verteilt.
    Wide,
    /// Alle auf ein Ziel, in gemeinsamen Wellen.
    Focus,
    /// Alle auf ein Ziel, von beiden Seiten und aus dem Rücken zugleich.
    Pincer,
    /// Alle auf ein Ziel, sobald eine Salve des Kreuzers eingeschlagen ist.
    Barrage,
}

pub const TACTICS: [Tactic; 4] = [Tactic::Wide, Tactic::Focus, Tactic::Pincer, Tactic::Barrage];

/// Nach dieser Zeit ohne neues Ziel wird abgerechnet.
const TRIAL_SECS: f32 = 75.0;
/// Länger wartet eine Welle nicht auf Nachzügler.
const WAVE_WAIT: f32 = 16.0;
/// So lange nach dem Startzeichen stürmt jeder mit, der noch ankommt.
const WAVE_OPEN: f32 = 6.0;
/// So lange nach einer Salve liegen die Verteidiger noch in Deckung.
const SALVO_FRESH: f32 = 4.0;
/// So viele zusammen nutzt eine Welle höchstens ab.
const WAVE_MOST: usize = 9;
/// Ein erobertes Ziel zählt so viel wie so viele Gefallene mehr beim Gegner.
const TAKEN: f32 = 1.0;
const LOSSES: f32 = 12.0;

pub struct Assault {
    pub tactic: Tactic,
    /// Gemessener Erfolg und Zahl der Versuche je Taktik.
    pub score: [f32; 4],
    pub tries: [u32; 4],
    /// Ziel, auf das alle gehen.
    pub focus: Option<usize>,
    /// Laufzeit des Versuchs und der Stand bei seinem Beginn: gehaltene Ziele, eigene Gefallene, Gefallene des Gegners.
    since: f32,
    start: (usize, u32, u32),
    /// Weitester Stand einer Einnahmeleiste in diesem Versuch.
    best: f32,
    /// Wie lange die erste am Sammelpunkt schon wartet, und wie lange das Startzeichen noch gilt.
    waited: f32,
    open: f32,
    /// Sekunden seit der letzten Salve aufs Ziel.
    pub salvo_t: f32,
}

impl Default for Assault {
    fn default() -> Assault {
        Assault { tactic: Tactic::Wide, score: [0.0; 4], tries: [0; 4], focus: None, since: 0.0, start: (0, 0, 0), best: 0.0, waited: 0.0, open: 0.0, salvo_t: f32::MAX }
    }
}

impl Assault {
    /// Neue Runde auf derselben Map: von vorn, aber mit dem Gelernten.
    pub fn restart(&mut self) {
        *self = Assault { score: self.score, tries: self.tries, tactic: self.tactic, ..Assault::default() };
    }

    /// Rechnet den Versuch ab und wählt den nächsten: das Beste bisher, mit einem Zuschlag für selten Probiertes.
    fn settle(&mut self, reward: f32, usable: impl Fn(Tactic) -> bool, dice: [f32; 4]) {
        let now = self.tactic as usize;
        self.tries[now] += 1;
        self.score[now] += (reward - self.score[now]) / (self.tries[now] as f32).min(3.0);
        let value = |n: usize| self.score[n] + 0.9 / (1 + self.tries[n]) as f32 + dice[n] * 0.1 - if n == now && reward < 0.3 { 0.5 } else { 0.0 };
        self.tactic = TACTICS.into_iter().filter(|t| usable(*t)).max_by(|a, b| value(*a as usize).total_cmp(&value(*b as usize))).unwrap_or(Tactic::Wide);
    }
}

impl World {
    /// Greift diese Seite an, während die andere nur hält? Im Gefecht wollen beide alles, da bleibt es bei einzelnen Trupps.
    fn plans_assault(&self, team: u8) -> bool {
        self.round.mode_of(team) == crate::level::Mode::Attack
    }

    pub(super) fn tactic_of(&self, team: u8) -> Tactic {
        if self.plans_assault(team) { self.assault.tactic } else { Tactic::Wide }
    }

    /// Ziel, auf das die Taktik alle schickt.
    pub(super) fn focus_of(&self, team: u8) -> Option<usize> {
        self.assault.focus.filter(|_| self.tactic_of(team) != Tactic::Wide)
    }

    /// Wie gern ein Trupp von vorn, über die Flanke, in den Rücken oder aus dem Hinterhalt geht.
    pub(super) fn style_odds(&self, team: u8) -> [(Style, f32); 4] {
        let [front, flank, rear, ambush] = match self.tactic_of(team) {
            Tactic::Wide => [0.34, 0.24, 0.24, 0.18],
            Tactic::Focus => [0.5, 0.4, 0.1, 0.0],
            Tactic::Pincer => [0.1, 0.5, 0.4, 0.0],
            Tactic::Barrage => [0.6, 0.4, 0.0, 0.0],
        };
        [(Style::Front, front), (Style::Flank, flank), (Style::Rear, rear), (Style::Ambush, ambush)]
    }

    fn standing(&self, team: u8) -> (usize, u32, u32) {
        let fallen = |t: u8| self.soldiers.iter().filter(|s| s.team == t).map(|s| s.deaths as u32).sum::<u32>();
        (self.round.count(team), fallen(team), fallen(enemy_of(team)))
    }

    /// Hat ein Kreuzer mit Besatzung das Ziel in Reichweite?
    fn shelled(&self, team: u8, k: usize) -> bool {
        (0..self.vehicles.len()).any(|n| self.vehicles[n].kind == vehicles::KIND_CRUISER && self.vehicles[n].seats[0].is_some()
            && self.vehicle_team(n) == Some(team) && self.covers(n, k))
    }

    /// Im Takt der Aufträge: Versuch abrechnen, Schwerpunkt wählen, Wellen starten.
    pub(super) fn step_assault(&mut self, team: u8) {
        if !self.plans_assault(team) {
            return;
        }
        let targets = self.raid_targets(team);
        let now = self.standing(team);
        let bar = (0..self.round.stages).filter(|k| self.round.is_open(*k) && !self.round.owns(team, *k))
            .map(|k| if team == TEAM_PLAYERS { self.round.progress[k] } else { 1.0 - self.round.progress[k] }).fold(0.0, f32::max);
        let a = &mut self.assault;
        a.since += goals::ORDER_DT;
        a.open -= goals::ORDER_DT;
        a.salvo_t += goals::ORDER_DT;
        a.best = a.best.max(bar);
        if a.since <= goals::ORDER_DT {
            a.start = now;
        }
        let taken = now.0 as f32 - a.start.0 as f32;
        if taken > 0.0 || a.since > TRIAL_SECS {
            let losses = now.1.saturating_sub(a.start.1) as f32 - now.2.saturating_sub(a.start.2) as f32;
            let reward = taken * TAKEN + a.best * 0.5 - (losses / LOSSES).clamp(-0.5, 0.5);
            let dice = [self.rng.unit(), self.rng.unit(), self.rng.unit(), self.rng.unit()];
            let shelled = targets.iter().any(|k| self.shelled(team, *k));
            self.assault.settle(reward, |t| t != Tactic::Barrage || shelled, dice);
            let a = &mut self.assault;
            (a.since, a.start, a.best, a.focus, a.waited) = (0.0, now, 0.0, None, 0.0);
        }
        if self.assault.focus.is_none_or(|k| !self.round.is_open(k) || self.round.owns(team, k)) {
            // Schwerpunkt ist, wo die wenigsten stehen und die eigenen Leute am nächsten sind.
            let worth = |k: usize| {
                let o = &self.level.objectives[k];
                let far = |s: &Soldier| (s.pos.x - o.x).hypot(s.pos.z - o.z);
                let foes = self.soldiers.iter().filter(|s| s.alive && s.team != team && far(s) < 50.0).count() as f32;
                let ours: Vec<f32> = self.soldiers.iter().filter(|s| s.alive && s.team == team && s.vehicle.is_none()).map(far).collect();
                foes * 12.0 + ours.iter().sum::<f32>() / ours.len().max(1) as f32
            };
            self.assault.focus = targets.iter().copied().min_by(|a, b| worth(*a).total_cmp(&worth(*b)));
        }
        self.start_wave(team);
    }

    fn start_wave(&mut self, team: u8) {
        let Some(k) = self.focus_of(team) else { return };
        let raiders = || self.soldiers.iter().filter(|s| s.alive && s.team == team && s.vehicle.is_none()).filter_map(|s| s.bot.as_ref())
            .filter(|b| b.goal == Goal::Capture(k) && !b.storm);
        let (all, ready) = (raiders().count(), raiders().filter(|b| !b.rally && (b.arrived || b.wait_t > 1.0 && b.mode != Mode::Combat)).count());
        let shelled = self.assault.tactic == Tactic::Barrage && self.shelled(team, k);
        let a = &mut self.assault;
        a.waited = if ready > 0 { a.waited + goals::ORDER_DT } else { 0.0 };
        let gathered = ready >= (all * 2 / 3).clamp(3, WAVE_MOST);
        // Nach einer Salve geht es sofort los, auch wenn noch nicht alle da sind.
        let signal = if shelled { ready >= 2 && a.salvo_t < SALVO_FRESH } else { gathered };
        if signal || a.waited > WAVE_WAIT {
            a.open = WAVE_OPEN;
            a.waited = 0.0;
        }
    }

    /// Darf ein Trupp am Sammelpunkt schon stürmen, oder wartet er auf die Welle?
    pub(super) fn wave_goes(&self, team: u8, k: usize) -> bool {
        self.focus_of(team) != Some(k) || self.assault.open > 0.0
    }

    /// Eine Salve ist beim Schwerpunkt eingeschlagen.
    pub(super) fn salvo_landed(&mut self, team: u8, at: V3) {
        if let Some(o) = self.focus_of(team).map(|k| &self.level.objectives[k]) {
            if (o.x - at.x).hypot(o.z - at.z) < o.radius + 25.0 {
                self.assault.salvo_t = 0.0;
            }
        }
    }
}
