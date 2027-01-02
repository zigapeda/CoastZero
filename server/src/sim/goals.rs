//! Aufträge der Bots: Position beziehen, Fahrzeug holen, Ziel verteidigen, Ziel erobern. Dieselben Trupps
//! holen als Verteidiger verlorene Ziele zurück und stürmen als Angreifer und im Gefecht.
//! Zweimal pro Sekunde wird zentral verteilt: Erledigtes weicht dem nächsten Auftrag, Wichtigeres
//! unterbricht Unwichtigeres. Wie ein Bot dorthin kommt und kämpft, steht in `bots`.

use super::bots::{Bot, Mode};
use super::vehicles::{fixed_gun, KIND_HELI, KIND_PLANE, KIND_TANK};
use super::*;

const ORDER_EVERY: u32 = TICK_RATE / 2;
pub const ORDER_DT: f32 = ORDER_EVERY as f32 * DT;
/// Größe eines Trupps, für Rückeroberung und Patrouille.
const TEAM: usize = 3;
/// Bis auf diesen Fußweg rückt ein Trupp heran, dann wartet er auf die anderen und stürmt gemeinsam.
const ASSEMBLE: f32 = 38.0;
/// So lange wartet der Erste am Sammelpunkt höchstens.
const ASSEMBLE_WAIT: f32 = 12.0;
/// So weit dürfen Bots für einen gemeinsamen Trupp höchstens auseinander sein (Fußweg).
const SQUAD_RANGE: f32 = 80.0;
/// Erst wenn alle so nah beieinander sind, rückt der Trupp ab, spätestens nach `RALLY_WAIT`.
const CLOSE: f32 = 14.0;
const RALLY_WAIT: f32 = 25.0;
/// Ab diesem Vorsprung wartet unterwegs der Vordere auf die Nachzügler seines Trupps.
const MARCH_GAP: f32 = 6.0;
/// Auf so viele Bots kommt ein Sturmtrupp, höchstens `MAX_SQUADS` zugleich.
const BOTS_PER_SQUAD: usize = 6;
const MAX_SQUADS: usize = 6;
/// Danach gilt ein Angriff als festgefahren, und der nächste Trupp darf los.
const RAID_TIME: f32 = 75.0;
/// Wer einen Gegner näher als das vor sich hat, wird für keinen Trupp abgezogen.
const FIGHT_RANGE: f32 = 40.0;
/// Fußweg zwischen Orten ohne Verbindung.
const FAR: f32 = 1000.0;
/// Pause, nachdem ein Sturmtrupp gefallen ist.
const WAVE_PAUSE: f32 = 8.0;
/// So lange haben Verteidiger zu Beginn Zeit, bis die ersten Trupps kommen.
pub const FIRST_WAVE: f32 = 10.0;
/// So lange warten Angreifer auf Kameraden, bevor sie auch zu zweit oder allein losgehen.
const LONELY: f32 = 20.0;
/// So kurz vor Ablauf der Schonfrist nach einer Einnahme bricht der Sturmtrupp auf.
const RAID_LEAD: f32 = 4.0;
/// So weit entfernte Verteidiger anderer Ziele kommen zu Hilfe.
const RELIEF_RANGE: f32 = 90.0;
/// Darunter macht jeder Bot alles.
const FEW_BOTS: usize = 4;
const VEHICLE_RANGE: f32 = 56.0;
/// Angreifer beginnen an der Basis, und dort steht der Hubschrauber weiter weg.
pub(super) const BASE_VEHICLE_RANGE: f32 = 100.0;
const GUN_RANGE: f32 = 24.0;
/// So weit läuft ein Bot bei Fliegeralarm zur Flak.
const FLAK_RUN: f32 = 50.0;
/// Weiter vom Ziel entfernt lohnt ein festes Geschütz nicht.
pub const GUN_USEFUL: f32 = 37.0;
/// Danach gilt ein Weg als gescheitert und der Bot sucht sich etwas anderes.
const GIVE_UP: f32 = 60.0;

/// Aufträge, nach Wichtigkeit aufsteigend.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Goal {
    /// Als Angreifer ohne eigenes Ziel an Ort und Stelle auf einen Trupp warten.
    Muster,
    /// Zu einem Posten des eigenen Ziels gehen und ihn eine Weile halten.
    Position,
    /// Fahrzeug oder Geschütz holen; gilt weiter, solange der Bot darin sitzt.
    Vehicle(usize),
    /// An Deck zu einem Landungsboot; gilt weiter bis zum Strand.
    Ferry(usize),
    /// Mit dem Trupp ein Ziel erobern.
    Capture(usize),
    /// In den Kreis eines angegriffenen Ziels.
    Defend(usize),
}

impl Goal {
    /// Dafür wird gerannt, im Gefecht vorgerückt und niemandem nachgelaufen.
    pub fn urgent(self) -> bool {
        matches!(self, Goal::Capture(_) | Goal::Defend(_))
    }
}

impl World {
    pub(super) fn brain(&self, i: usize) -> &Bot {
        self.soldiers[i].bot.as_ref().unwrap()
    }

    /// Gegner von `team` im Kreis eines offenen Ziels oder kurz davor.
    fn attackers(&self, team: u8, k: usize) -> usize {
        let o = &self.level.objectives[k];
        self.soldiers.iter().filter(|s| {
            s.team != team && s.alive && (s.pos.x - o.x).hypot(s.pos.z - o.z) < o.radius + 5.0
                && self.level.at_goal_height(o, s.pos)
        }).count()
    }

    /// Bedroht bleibt ein eigenes Ziel, bis auch die Einnahmeleiste wieder leer ist. Für Verteidiger zählt dazu
    /// auch ein neutrales, für Angreifer ist das ein Ziel zum Erobern.
    pub fn threatened(&self, team: u8, k: usize) -> bool {
        let r = &self.round;
        r.is_open(k) && (r.owns(team, k) || r.owns(TEAM_NONE, k) && !r.attacks(team)) && (r.pressed(team, k) || self.attackers(team, k) > 0)
    }

    /// Offene Ziele, die der Seite nicht gehören. Attrappen sind sie gleich.
    fn contested_goals(&self, team: u8) -> Vec<usize> {
        let r = &self.round;
        (0..r.stages).filter(|k| self.cfg.difficulty > DUMMY && r.is_open(*k) && !r.owns(team, *k)).collect()
    }

    /// Ziele, auf die die Bots einer Seite jetzt neue Trupps schicken.
    pub fn raid_targets(&self, team: u8) -> Vec<usize> {
        let r = &self.round;
        self.contested_goals(team).into_iter().filter(|k| !self.threatened(team, *k))
            .filter(|k| r.attacks(team) || r.owns(enemy_of(team), *k) && r.grace[*k] <= RAID_LEAD).collect()
    }

    /// Wohin eine Fahrzeugbesatzung fährt: das eigene Ziel, ein bedrohtes in der Nähe oder mit dem Sturmtrupp.
    pub fn crew_stage(&self, i: usize) -> usize {
        let (own, pos, team) = (self.brain(i).stage, self.soldiers[i].pos, self.soldiers[i].team);
        if self.cfg.difficulty == DUMMY || self.threatened(team, own) {
            return own;
        }
        let far = |k: usize| (self.level.objectives[k].x - pos.x).hypot(self.level.objectives[k].z - pos.z);
        let alarm = (0..self.round.stages).filter(|k| self.threatened(team, *k) && far(*k) < RELIEF_RANGE * 2.0)
            .min_by(|a, b| far(*a).total_cmp(&far(*b)));
        let raid = self.raid_targets(team).into_iter().min_by(|a, b| far(*a).total_cmp(&far(*b)));
        // Hält die Seite schon etwas, bleibt die Hälfte der Besatzungen dort.
        alarm.or_else(|| raid.filter(|_| self.soldiers[i].id % 2 == 0 || !self.round.owns(team, own))).unwrap_or(own)
    }

    /// Posten, an denen ein Bot für das Ziel zählt; notfalls der nächstgelegene.
    pub(super) fn circle_posts(&self, k: usize) -> Vec<usize> {
        let o = &self.level.objectives[k];
        let far = |g: &usize| (self.level.guards[*g].x - o.x).hypot(self.level.guards[*g].z - o.z);
        let all: Vec<usize> = (0..self.level.guards.len()).filter(|g| self.level.guards[*g].stage == k).collect();
        let inside: Vec<usize> = all.iter().copied().filter(|g| {
            let p = &self.level.guards[*g];
            far(g) < o.radius - 1.0 && self.level.at_goal_height(o, v3(p.x, p.y, p.z))
        }).collect();
        if inside.is_empty() {
            return all.into_iter().min_by(|a, b| far(a).total_cmp(&far(b))).into_iter().collect();
        }
        inside
    }

    /// Fußweg in Metern zu einem Posten, ohne Weg die Luftlinie.
    fn path_to(&self, i: usize, guard: usize) -> f32 {
        let (pos, g) = (self.soldiers[i].pos, &self.level.guards[guard]);
        self.nav.distance(guard, pos).unwrap_or_else(|| (g.x - pos.x).hypot(g.z - pos.z))
    }

    fn path_to_goal(&self, i: usize) -> f32 {
        self.path_to(i, self.brain(i).spot.0)
    }

    /// Hält ein Trupp noch am Sammelpunkt, statt zu stürmen, oder wartet der Vordere auf Nachzügler?
    pub fn holds_back(&self, i: usize) -> bool {
        let b = self.brain(i);
        if !matches!(b.goal, Goal::Capture(_)) || b.storm || b.rally {
            return false;
        }
        if self.plan_of(i).is_some() {
            // Am Sammelpunkt, oder der Weg steht noch nicht fest. Unterwegs wartet der Vordere, aber nicht ewig.
            let Some(left) = self.way_left(i) else { return b.arrived || b.raid_t < 1.0 };
            return b.arrived || b.wait_t < ASSEMBLE_WAIT && (0..self.soldiers.len()).any(|n| {
                n != i && self.on_call(n) && self.brain(n).squad == b.squad && self.way_left(n).is_some_and(|l| l > left + MARCH_GAP)
            });
        }
        let left = self.path_to_goal(i);
        left < ASSEMBLE || (0..self.soldiers.len()).any(|n| {
            n != i && self.on_call(n) && self.brain(n).goal == b.goal && self.brain(n).squad == b.squad && self.path_to_goal(n) > left + MARCH_GAP
        })
    }

    /// Wie viele andere Bots der Seite diesen Posten schon als Aufenthalt haben.
    fn claims(&self, i: usize, guard: usize) -> usize {
        let team = self.soldiers[i].team;
        self.soldiers.iter().enumerate().filter(|(n, s)| *n != i && s.team == team && s.bot.as_ref().is_some_and(|b| b.spot.0 == guard)).count()
    }

    /// Einer der am wenigsten belegten Posten; `rank` entscheidet unter ihnen, der kleinste gewinnt.
    fn emptiest(&self, i: usize, posts: &[usize], rank: impl Fn(usize) -> f32) -> Option<usize> {
        posts.iter().copied().map(|g| (self.claims(i, g), rank(g), g))
            .min_by(|a, b| a.0.cmp(&b.0).then(a.1.total_cmp(&b.1))).map(|c| c.2)
    }

    pub(super) fn give_goal(&mut self, i: usize, goal: Goal, guard: usize) {
        let post = self.free_post(i, guard);
        // Ein Scharfschütze bleibt länger liegen.
        let hold = if self.soldiers[i].class == Class::Sniper { self.rng.range(18.0, 30.0) } else { self.rng.range(4.0, 10.0) };
        let pos = self.soldiers[i].pos;
        let b = self.soldiers[i].bot.as_mut().unwrap();
        if b.goal != goal {
            b.storm = false;
            b.wait_t = 0.0;
        }
        b.goal = goal;
        b.goal_t = 0.0;
        b.spot = (guard, post);
        b.hold = hold;
        b.stuck_t = 0.0;
        b.way.1 = 0.0;
        b.stuck_pos = pos;
        if b.mode != Mode::Combat {
            b.mode = Mode::Move;
            b.mode_t = 0.0;
        }
    }

    /// In den Kreis eines Ziels; dort hält jeder einen anderen Posten.
    fn send_to_circle(&mut self, i: usize, goal: Goal, k: usize) {
        let posts = self.circle_posts(k);
        let now = self.brain(i).spot.0;
        let shuffle: Vec<f32> = self.level.guards.iter().map(|_| self.rng.unit()).collect();
        let guard = self.emptiest(i, &posts, |g| shuffle[g] + (g == now) as u8 as f32);
        if let Some(guard) = guard {
            self.give_goal(i, goal, guard);
        }
    }

    /// Neuer Posten am eigenen Ziel, möglichst ein Stück entfernt.
    pub fn pick_position(&mut self, i: usize) {
        let (pos, stage, now) = (self.soldiers[i].pos, self.brain(i).stage, self.brain(i).spot.0);
        let posts: Vec<usize> = (0..self.level.guards.len()).filter(|g| self.level.guards[*g].stage == stage && *g != now).collect();
        let shuffle: Vec<f32> = self.level.guards.iter().map(|_| self.rng.unit()).collect();
        let near = |g: usize| (self.level.guards[g].x - pos.x).hypot(self.level.guards[g].z - pos.z) < 8.0;
        let guard = self.emptiest(i, &posts, |g| shuffle[g] + near(g) as u8 as f32).unwrap_or(now);
        self.give_goal(i, Goal::Position, guard);
    }

    /// An Ort und Stelle warten, bis ein Trupp zustande kommt; der Blick geht zum nächsten Ziel.
    pub fn muster(&mut self, i: usize) {
        let pos = self.soldiers[i].pos;
        let far = |k: usize| (self.level.objectives[k].x - pos.x).hypot(self.level.objectives[k].z - pos.z);
        let stage = self.raid_targets(self.soldiers[i].team).into_iter().min_by(|a, b| far(*a).total_cmp(&far(*b))).unwrap_or(self.brain(i).stage);
        let guard = self.circle_posts(stage).first().copied().unwrap_or(0);
        self.give_goal(i, Goal::Muster, guard);
        let b = self.soldiers[i].bot.as_mut().unwrap();
        b.stage = stage;
        b.guard = guard;
        b.spot.1 = (pos.x, pos.z);
        b.rally = false;
    }

    /// Hat dieser Angreifer nichts zu halten? In einem gefallenen Abschnitt gibt es nichts mehr zu tun.
    pub fn unstationed(&self, i: usize) -> bool {
        let (stage, team) = (self.brain(i).stage, self.soldiers[i].team);
        self.round.attacks(team) && !(self.round.is_open(stage) && self.round.owns(team, stage))
    }

    /// Nächster Posten, oder sammeln, wenn es am eigenen Ziel nichts zu halten gibt.
    fn settle_down(&mut self, i: usize) {
        if self.unstationed(i) || self.at_sea(i) {
            self.muster(i);
        } else {
            self.pick_position(i);
        }
    }

    /// Zurück an den zugewiesenen Posten.
    pub fn go_home(&mut self, i: usize) {
        if self.unstationed(i) || self.at_sea(i) {
            return self.muster(i);
        }
        let guard = self.brain(i).guard;
        self.give_goal(i, Goal::Position, guard);
    }

    fn on_call(&self, i: usize) -> bool {
        let s = &self.soldiers[i];
        s.bot.is_some() && s.alive && s.vehicle.is_none() && !s.chute
    }

    /// Einsatzbereite Bots einer Seite.
    fn crew(&self, team: u8) -> Vec<usize> {
        (0..self.soldiers.len()).filter(|i| self.soldiers[*i].team == team && self.on_call(*i)).collect()
    }

    /// So wenige Bots, dass jeder alles machen muss: Niemand ist fest an ein Geschütz oder Fahrzeug gebunden.
    pub fn short_handed(&self, team: u8) -> bool {
        self.target_bots(team) < FEW_BOTS
    }

    /// Flakschützen bleiben in Reichweite ihres Geschützes, solange genug andere da sind.
    pub(super) fn flak_crew(&self, i: usize) -> bool {
        !self.short_handed(self.soldiers[i].team) && self.mans_flak(self.level.guards[self.brain(i).guard])
    }

    pub(super) fn vehicle_free(&self, team: u8, k: usize) -> bool {
        if self.vehicles[k].kind == super::vehicles::KIND_CRUISER {
            return self.helm_free(team, k) || self.deck_gun_free(team, k).is_some();
        }
        if self.vehicles[k].kind == super::vehicles::KIND_AA && !self.air_raid(team, k) {
            return false; // die Flak erst, wenn ein Flugzeug kommt
        }
        let v = &self.vehicles[k];
        k < self.level.vehicles.len() && v.alive && !v.occupied() && self.home_of(team, k)
            && (v.pos.x - v.home.x).hypot(v.pos.z - v.home.z) <= 3.0
    }

    /// Verteilt die Aufträge. Attrappen bleiben auf ihren Posten.
    pub fn step_orders(&mut self) {
        if self.cfg.difficulty == DUMMY || !self.round.playing() || self.tick % ORDER_EVERY != 0 {
            return;
        }
        self.finish_goals();
        for team in [TEAM_PLAYERS, TEAM_BOTS] {
            if self.target_bots(team) == 0 {
                continue;
            }
            self.order_defense(team);
            self.order_captains(team);
            if self.round.attacks(team) {
                // Sonst wären alle schon in Trupps vergeben, bevor jemand den Panzer holt.
                self.order_vehicles(team);
            }
            self.order_ferries(team);
            self.step_assault(team);
            self.order_raid(team);
            self.order_vehicles(team);
        }
        self.order_positions();
    }

    /// Erfüllte und hinfällige Aufträge enden mit einem neuen Posten; danach darf alles andere folgen.
    fn finish_goals(&mut self) {
        let targets = [TEAM_PLAYERS, TEAM_BOTS].map(|team| self.contested_goals(team));
        for i in 0..self.soldiers.len() {
            if !self.on_call(i) {
                continue;
            }
            let (b, team) = (self.brain(i), self.soldiers[i].team);
            let over = match b.goal {
                Goal::Position | Goal::Muster => false,
                Goal::Vehicle(k) => !self.vehicle_free(team, k) || b.goal_t > GIVE_UP,
                Goal::Ferry(k) => !self.boardable(team, k) || b.goal_t > GIVE_UP,
                Goal::Capture(k) => !targets[team as usize].contains(&k),
                Goal::Defend(k) => !self.threatened(team, k),
            };
            if over {
                self.settle_down(i);
            }
        }
    }

    /// Ein angegriffenes Ziel ruft die Nächsten zu Hilfe: mehr als Angreifer da sind, aber nicht alle.
    fn order_defense(&mut self, team: u8) {
        for k in 0..self.round.stages {
            if !self.threatened(team, k) {
                continue;
            }
            // Auf einen ungedeckten Vorposten läuft niemand hinaus.
            let exposed = !self.round.attacks(team) && self.level.outposts.contains(&k);
            let wanted = (2 + 2 * self.attackers(team, k)).min(10);
            let have = self.soldiers.iter().filter(|s| s.team == team && s.alive && s.bot.as_ref().is_some_and(|b| b.goal == Goal::Defend(k))).count();
            let Some(&gate) = self.circle_posts(k).first() else { continue };
            let mut near: Vec<(f32, usize)> = self.crew(team).into_iter().filter(|i| !self.at_sea(*i)).filter_map(|i| {
                let b = self.brain(i);
                let far = self.path_to(i, gate);
                let local = b.stage == k;
                if matches!(b.goal, Goal::Defend(_)) || b.storm || (!local && (exposed || far > RELIEF_RANGE || self.threatened(team, b.stage))) {
                    return None;
                }
                let busy = if b.job.is_some() { 15.0 } else { 0.0 } + if self.flak_crew(i) { 40.0 } else { 0.0 }
                    + if matches!(b.goal, Goal::Capture(_)) { 60.0 } else { 0.0 };
                Some((far + busy, i))
            }).collect();
            near.sort_by(|a, b| a.0.total_cmp(&b.0));
            for (_, i) in near.into_iter().take(wanted.saturating_sub(have)) {
                self.send_to_circle(i, Goal::Defend(k), k);
            }
        }
    }

    /// Angriff in Trupps zu dritt, je nach Botzahl mehrere zugleich und auf die Ziele verteilt. Jeder Trupp
    /// sammelt sich und stürmt für sich; für einen gefallenen rückt nach einer Pause der nächste nach.
    fn order_raid(&mut self, team: u8) {
        let t = team as usize;
        self.raid_cd[t] -= ORDER_DT;
        let mut targets = self.raid_targets(team);
        if let Some(k) = self.focus_of(team).filter(|k| targets.contains(k)) {
            targets = vec![k];
        }
        let attack = self.round.attacks(team);
        let total = self.target_bots(team);
        // Beim Zurückerobern bleibt bei ganz wenigen Bots die Hälfte vorne.
        let size = if attack { TEAM.min(total) } else { TEAM.min(total.div_ceil(2)) }.max(1);
        let mut active = [0; MAX_OBJECTIVES];
        let mut raiders = 0;
        // Auch wo die Leiste schon kippt, führt der Trupp zu Ende, was er begonnen hat.
        for k in self.contested_goals(team) {
            (active[k], raiders) = { let (a, n) = self.lead_squads(team, k, size); (a, raiders + n) };
        }
        if targets.is_empty() {
            if !attack {
                self.raid_cd[t] = 0.0;
            }
            return;
        }
        let wanted = if attack { total.div_ceil(TEAM) } else { (total / BOTS_PER_SQUAD).clamp(1, MAX_SQUADS) };
        let running: usize = active.iter().sum();
        if running >= wanted {
            self.raid_cd[t] = self.raid_cd[t].max(WAVE_PAUSE);
            return;
        }
        if self.raid_cd[t] > 0.0 {
            return;
        }
        // Ein Teil bleibt am eigenen Ziel; Angreifer ohne eines schicken alle.
        let holding = (0..self.round.stages).any(|k| self.round.is_open(k) && self.round.owns(team, k));
        let stay = match self.round.mode_of(team) {
            _ if total < BOTS_PER_SQUAD => 0,
            crate::level::Mode::Defend => total - total * 3 / 4,
            _ if !holding => 0,
            crate::level::Mode::Battle => total / 4,
            crate::level::Mode::Attack => total / 6,
        };
        let mut left = (total - stay).saturating_sub(raiders);
        let mut free = self.free_raiders(team);
        let walks = self.walks_between(&free);
        for _ in running..wanted {
            // Wer lange vergeblich auf Kameraden wartet, weil zu wenige da oder alle zu weit weg sind,
            // geht in einem kleineren Trupp. Verteidiger versuchen es dann zu zweit.
            let lonely = attack && free.iter().any(|i| self.brain(*i).goal_t > LONELY);
            let smallest = if lonely { 1 } else if !attack && self.raid_cd[t] < -LONELY { size.min(2) } else { size };
            // Zuerst das Ziel, auf das noch die wenigsten gehen, sonst das nächstgelegene.
            let least = targets.iter().map(|k| active[*k]).min().unwrap_or(0);
            let best = (smallest..=size.min(free.len()).min(left)).rev().find_map(|size| {
                targets.iter().copied().filter(|k| active[*k] == least)
                    .filter_map(|k| self.best_squad(k, size, &free, &walks).map(|(score, squad)| (score, k, squad)))
                    .min_by(|a, b| a.0.total_cmp(&b.0))
            });
            let Some((_, k, squad)) = best else { break };
            free.retain(|i| !squad.contains(i));
            left -= squad.len();
            active[k] += 1;
            self.send_squad(&squad, k);
        }
    }

    /// Führt die Trupps, die schon auf Ziel `k` gehen; liefert, wie viele davon zählen und wie viele Bots es sind.
    fn lead_squads(&mut self, team: u8, k: usize, size: usize) -> (usize, usize) {
        let raiders: Vec<usize> = self.crew(team).into_iter().filter(|i| self.brain(*i).goal == Goal::Capture(k)).collect();
        let mut squads: std::collections::BTreeMap<u32, Vec<usize>> = Default::default();
        for i in &raiders {
            squads.entry(self.brain(*i).squad).or_default().push(*i);
        }
        let mut active = 0;
        for squad in squads.values() {
            if squad.iter().any(|i| self.brain(*i).rally) {
                active += 1;
                if self.is_close(squad) || self.brain(squad[0]).raid_t > RALLY_WAIT {
                    self.march(squad, k);
                }
                continue;
            }
            if let Some(limit) = self.plan_of(squad[0]).map(|p| p.limit) {
                active += (squad.len() >= size.min(2)) as usize;
                self.count_fight(squad);
                let ready = squad.iter().all(|i| self.brain(*i).arrived) || squad.iter().any(|i| self.brain(*i).arrived && self.brain(*i).wait_t > ASSEMBLE_WAIT);
                if ready && !self.lurks(squad, k) && self.wave_goes(team, k) || self.brain(squad[0]).raid_t > limit {
                    for i in squad {
                        let b = self.soldiers[*i].bot.as_mut().unwrap();
                        b.storm = true;
                        b.raid_t = 0.0; // die Zeit für den Sturm zählt ohne den Umweg
                    }
                }
                continue;
            }
            self.count_fight(squad);
            let gathered = squad.iter().all(|i| self.path_to_goal(*i) < ASSEMBLE + 4.0);
            if (gathered || squad.iter().any(|i| self.brain(*i).wait_t > ASSEMBLE_WAIT)) && self.wave_goes(team, k) {
                for i in squad {
                    self.soldiers[*i].bot.as_mut().unwrap().storm = true;
                }
            }
            // Ein Versprengter oder ein festgefahrener Angriff hält den nächsten Trupp nicht auf.
            active += (squad.len() >= size.min(2) && self.brain(squad[0]).raid_t < RAID_TIME) as usize;
            if let ([i], true, false) = (squad.as_slice(), size > 1, self.round.attacks(team)) {
                let (at, o) = (self.soldiers[*i].pos, &self.level.objectives[k]);
                if self.brain(*i).mode != Mode::Combat && (at.x - o.x).hypot(at.z - o.z) > o.radius {
                    self.pick_position(*i); // zurück, um sich dem nächsten Trupp anzuschließen
                }
            }
        }
        (active, raiders.len())
    }

    /// Auch wer unterwegs in ein Gefecht gerät, rückt nach einer Weile vor: Kämpfen zählt als Warten.
    fn count_fight(&mut self, squad: &[usize]) {
        for i in squad {
            let b = self.soldiers[*i].bot.as_mut().unwrap();
            b.wait_t += if b.mode == Mode::Combat { ORDER_DT } else { 0.0 };
        }
    }

    /// Schickt einen neuen Trupp los.
    fn send_squad(&mut self, squad: &[usize], k: usize) {
        self.last_squad += 1;
        self.raid_cd[self.soldiers[squad[0]].team as usize] = WAVE_PAUSE;
        // Treffpunkt ist der Posten beim Truppführer, dem Letzten der Liste.
        let at = self.soldiers[squad[squad.len() - 1]].pos;
        let far = |g: &usize| self.nav.distance(*g, at).unwrap_or(FAR);
        let Some(meet) = (0..self.level.guards.len()).min_by(|a, b| far(a).total_cmp(&far(b))) else { return };
        for i in squad {
            self.give_goal(*i, Goal::Capture(k), meet);
            let b = self.soldiers[*i].bot.as_mut().unwrap();
            b.squad = self.last_squad;
            b.raid_t = 0.0;
            b.rally = true;
        }
        if self.is_close(squad) {
            self.march(squad, k);
        }
    }

    fn is_close(&self, squad: &[usize]) -> bool {
        self.walks_between(squad).values().all(|d| *d < CLOSE)
    }

    /// Der Trupp ist beisammen und bricht zum Ziel auf.
    fn march(&mut self, squad: &[usize], k: usize) {
        for i in squad {
            self.send_to_circle(*i, Goal::Capture(k), k);
            let b = self.soldiers[*i].bot.as_mut().unwrap();
            b.rally = false;
            b.raid_t = 0.0;
            b.wait_t = 0.0;
            b.arrived = false;
        }
        self.plan_attack(squad, k);
    }

    /// Bots, die gerade für einen Trupp in Frage kommen.
    fn free_raiders(&self, team: u8) -> Vec<usize> {
        self.crew(team).into_iter()
            .filter(|i| !self.flak_crew(*i) && !self.at_sea(*i))
            .filter(|i| {
                // Ein Schusswechsel über große Entfernung hält niemanden ab.
                let b = self.brain(*i);
                let busy = b.mode == Mode::Combat && b.last_known.sub(self.soldiers[*i].pos).len_xz() < FIGHT_RANGE;
                // Ein einzelner Verteidiger soll keinen ganzen Angriff binden.
                let pinned = self.round.attacks(team) && b.goal == Goal::Muster && b.goal_t > LONELY;
                (!busy || pinned) && !b.goal.urgent() && !(self.round.attacks(team) && matches!(b.goal, Goal::Vehicle(_)))
            })
            .collect()
    }

    /// Der günstigste Trupp aus freien Bots, die nahe beieinander sind; unter gleich engen zählt der kürzere Weg zum Ziel.
    fn best_squad(&self, k: usize, size: usize, free: &[usize], walks: &std::collections::HashMap<(usize, usize), f32>) -> Option<(f32, Vec<usize>)> {
        let gate = *self.circle_posts(k).first()?;
        let apart = |a: usize, b: usize| walks[&(a.min(b), a.max(b))];
        // Scharfschützen bleiben eher zurück.
        let way: std::collections::HashMap<usize, f32> = free.iter()
            .map(|i| (*i, self.path_to(*i, gate) + if self.soldiers[*i].class == Class::Sniper { 40.0 } else { 0.0 })).collect();
        free.iter().filter_map(|lead| {
            let mut mates: Vec<usize> = free.iter().copied().filter(|m| m != lead).collect();
            mates.sort_by(|a, b| apart(*lead, *a).total_cmp(&apart(*lead, *b)));
            mates.truncate(size - 1);
            if mates.iter().any(|m| apart(*lead, *m) > SQUAD_RANGE) {
                return None;
            }
            let spread: f32 = mates.iter().map(|m| apart(*lead, *m)).sum();
            mates.push(*lead);
            Some((spread * 2.0 + mates.iter().map(|m| way[m]).sum::<f32>() / size as f32, mates))
        }).min_by(|a, b| a.0.total_cmp(&b.0))
    }

    /// Fußwege zwischen je zwei Bots (kleinerer Index zuerst). Wer im selben Raum steht, ist so weit weg,
    /// wie man sieht; sonst zählt der Weg über den günstigsten Posten, also auch der Umweg über die Treppe.
    pub fn walks_between(&self, bots: &[usize]) -> std::collections::HashMap<(usize, usize), f32> {
        let to_posts: Vec<Vec<f32>> = bots.iter()
            .map(|i| (0..self.level.guards.len()).map(|g| self.nav.distance(g, self.soldiers[*i].pos).unwrap_or(FAR)).collect()).collect();
        let mut walks = std::collections::HashMap::new();
        for (n, a) in bots.iter().enumerate() {
            for (m, b) in bots.iter().enumerate().skip(n + 1) {
                let (p, q) = (&self.soldiers[*a], &self.soldiers[*b]);
                let level = (p.pos.y - q.pos.y).abs() < 1.5 || self.level.solids.boxes.is_empty();
                let walk = if level && self.level.line_of_sight(p.chest(), q.chest()) {
                    p.pos.sub(q.pos).len()
                } else {
                    to_posts[n].iter().zip(&to_posts[m]).map(|(x, y)| x + y).fold(FAR, f32::min)
                };
                walks.insert((*a.min(b), *a.max(b)), walk);
            }
        }
        walks
    }

    /// Zu jedem freien Fahrzeug läuft der nächste passende Bot, Panzer und Flugzeuge zuerst.
    fn order_vehicles(&mut self, team: u8) {
        let total = self.target_bots(team);
        let mut room = [(total / 4).max(1), total / 5];
        let mut taken = vec![];
        for s in self.soldiers.iter().filter(|s| s.alive && s.team == team) {
            // Der Kapitän eines Kreuzers zählt nicht mit, sonst bliebe der Panzer am Strand stehen.
            if let Some(Goal::Vehicle(k)) = s.bot.as_ref().map(|b| b.goal).filter(|g| !matches!(g, Goal::Vehicle(k) if self.vehicles[*k].kind == super::vehicles::KIND_CRUISER)) {
                let gun = fixed_gun(self.vehicles[k].kind) as usize;
                room[gun] = room[gun].saturating_sub(1);
                taken.push(k);
            }
        }
        for gun in [false, true] {
            for k in 0..self.level.vehicles.len() {
                let kind = self.vehicles[k].kind;
                let wanted = if gun { fixed_gun(kind) } else { kind == KIND_TANK || matches!(kind, KIND_HELI | KIND_PLANE) && total >= TEAM };
                if room[gun as usize] == 0 || !wanted || taken.contains(&k) || !self.vehicle_free(team, k) {
                    continue;
                }
                let at = self.vehicles[k].pos;
                let flak = kind == super::vehicles::KIND_AA;
                let range = if flak { FLAK_RUN } else if gun { GUN_RANGE } else if self.round.attacks(team) { BASE_VEHICLE_RANGE } else { VEHICLE_RANGE };
                let driver = self.crew(team).into_iter().filter_map(|i| {
                    let (s, b) = (&self.soldiers[i], self.brain(i));
                    let far = s.pos.sub(at).len_xz();
                    let o = &self.level.objectives[b.stage];
                    // Um ein Ziel tief im Bunker kreist kein Hubschrauber.
                    let useful = kind != KIND_HELI || !self.level.underground(o.x, o.z);
                    let fits = useful && s.class != Class::Medic && (gun || s.class != Class::Sniper)
                        && (!gun || flak || (at.x - o.x).hypot(at.z - o.z) <= GUN_USEFUL);
                    (fits && far < range && matches!(b.goal, Goal::Position | Goal::Muster) && (matches!(b.mode, Mode::Guard | Mode::Move) || flak && matches!(b.foe, Some(super::bots::Foe::Vehicle(_))))
                        && b.vehicle_retry <= 0.0 && !self.flak_crew(i) && self.nav.to_berth(k, s.pos).is_some()).then_some((far, i))
                }).min_by(|a, b| a.0.total_cmp(&b.0));
                if let Some((_, i)) = driver {
                    let guard = self.brain(i).spot.0;
                    self.give_goal(i, Goal::Vehicle(k), guard);
                    taken.push(k);
                    room[gun as usize] -= 1;
                }
            }
        }
    }

    /// Wer seinen Posten lange genug gehalten hat, zieht weiter und nimmt bis zu zwei Nachbarn mit.
    fn order_positions(&mut self) {
        for i in 0..self.soldiers.len() {
            if !self.on_call(i) {
                continue;
            }
            let b = self.brain(i);
            let rested = b.mode == Mode::Guard && b.hold <= 0.0 && b.job.is_none() && b.using.is_none();
            let lost = b.mode == Mode::Move && b.goal_t > GIVE_UP;
            if !rested && !lost {
                continue;
            }
            match b.goal {
                // Im Kreis den Platz wechseln, statt auf einen Versteckten zu warten.
                Goal::Capture(_) if b.rally => {}
                Goal::Defend(k) | Goal::Capture(k) => self.send_to_circle(i, b.goal, k),
                Goal::Vehicle(_) | Goal::Ferry(_) | Goal::Muster => {}
                Goal::Position if self.flak_crew(i) => {}
                Goal::Position => {
                    self.pick_position(i);
                    self.bring_mates(i);
                }
            }
        }
    }

    fn bring_mates(&mut self, i: usize) {
        let (pos, stage, lead) = (self.soldiers[i].pos, self.brain(i).stage, self.brain(i).spot.0);
        let target = self.level.guards[lead];
        let mates: Vec<usize> = self.crew(self.soldiers[i].team).into_iter().filter(|n| *n != i).filter(|n| {
            let (s, b) = (&self.soldiers[*n], self.brain(*n));
            s.class != Class::Sniper && s.pos.sub(pos).len_xz() < 15.0 && b.stage == stage && b.goal == Goal::Position
                && b.mode == Mode::Guard && b.hold < 5.0 && b.job.is_none() && b.using.is_none() && !self.flak_crew(*n)
        }).take(TEAM - 1).collect();
        let posts: Vec<usize> = (0..self.level.guards.len()).filter(|g| self.level.guards[*g].stage == stage).collect();
        for n in mates {
            let guard = self.emptiest(n, &posts, |g| {
                let p = &self.level.guards[g];
                (p.x - target.x).hypot(p.z - target.z) + (p.y - target.y).abs() * 3.0
            });
            if let Some(guard) = guard {
                self.give_goal(n, Goal::Position, guard);
            }
        }
    }
}
