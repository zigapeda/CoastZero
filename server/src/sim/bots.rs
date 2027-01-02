//! Bots: unterwegs → Wache → Alarm/Gefecht → Suche → weiter zum Auftrag.
//! Die Aufträge vergibt `goals`, Klassenrollen stehen in `tactics`.

use super::combat::Shot;
use super::goals::{Goal, GUN_USEFUL};
use super::senses::{Senses, TURN};
use super::tactics::{burst, skill, Job, Use};
use super::vehicles::{fixed_gun, muzzle_height, KIND_HELI, KIND_PLANE, KIND_TANK};
use super::*;

/// Seitlicher Abstand der Mitten, mit dem ein Bot an einem anderen Panzer vorbeifährt.
const TANK_ROOM: f32 = 6.0;
/// Dasselbe an einem Flugzeug vorbei, dessen Tragflächen weiter ausladen.
const PLANE_ROOM: f32 = 8.5;
/// So lange versucht ein Bot, an einem anderen Panzer vorbeizukommen; danach steigt er aus.
const JAM_SECS: f32 = 6.0;
const LEASH: f32 = 28.0;
const BOT_SPEED: f32 = 3.6;
/// Laufschritt zu Verteidigung, Sturm und Fahrzeug.
const BOT_RUN: f32 = 4.8;
/// So lange bleibt ein Bot ohne Gegner an einem festen Geschütz.
const GUN_STINT: f32 = 35.0;
/// So lange bleibt ein Bot ohne Gegner im Panzer, wenn es nur wenige Bots gibt.
const TANK_STINT: f32 = 30.0;
/// Näher an den Gegner rückt niemand vor.
const ADVANCE_MIN: f32 = 9.0;
/// So lange nach dem Aufbruch hält ein naher Gegner Stürmende noch auf; danach ziehen sie schießend an ihm vorbei.
const BREAK_THROUGH: f32 = 30.0;
/// Auf dem Weg zum Sammelpunkt lassen sie sich nur kurz aufhalten.
const SLIP_BY: f32 = 8.0;
/// Jäger der Bots: Reisehöhe über Grund und Suchradius für Ziele.
pub(super) const PLANE_CRUISE: f32 = 45.0;
const PLANE_SEARCH: f32 = 450.0;
const PLANE_EXTEND: f32 = 4.0;
/// Wahrnehmung jedes Bots alle 6 Ticks (5 Hz), über die Ticks verteilt.
const SENSE_EVERY: u32 = 6;
/// Einer von so vielen Verteidigern steht auf einem Vorposten, solange der umkämpft ist.
const OUTPOST_SHARE: usize = 4;
/// In dieser Zeit ersetzt die Garnison bei einer Landung (Küste, Inseln, Bunker) ihre ganze Mannschaft an einem Ziel. Das
/// ist der Regler für das Gleichgewicht, höher hilft den Angreifern; gemessen mit `cargo run --example landung`: Mit 120
/// gewinnen sie je nach Map ein gutes Drittel bis zwei Drittel der Runden, mit 170 auf der Küste fast alle.
const GARRISON_SECS: f32 = 120.0;
/// Um die Sammelpunkte werden Menschen erst beachtet, wenn sie selbst schießen.
const SPAWN_SHELTER: f32 = 10.0;
const POST_OFFSETS: [(f32, f32); 9] = [(0.0, 0.0), (1.5, 0.0), (-1.5, 0.0), (0.0, 1.5), (0.0, -1.5), (1.5, 1.5), (-1.5, -1.5), (1.5, -1.5), (-1.5, 1.5)];

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Mode {
    Guard,
    Combat,
    Search,
    /// Unterwegs zum Auftrag.
    Move,
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Foe {
    Soldier(u8),
    Vehicle(usize),
}

pub struct Bot {
    pub goal: Goal,
    /// Sekunden seit Beginn des Auftrags
    pub goal_t: f32,
    /// Aufenthalt für den Auftrag: Posten und Stehplatz.
    pub spot: (usize, (f32, f32)),
    /// So lange wird der Aufenthalt nach der Ankunft noch gehalten.
    pub hold: f32,
    /// Der Trupp ist gesammelt und stürmt.
    pub storm: bool,
    pub wait_t: f32,
    /// Sturmtrupp, dem der Bot zuletzt angehörte, und Sekunden seit dessen Aufbruch.
    pub squad: u32,
    pub raid_t: f32,
    /// Der Trupp trifft sich noch, `spot` ist der Treffpunkt.
    pub rally: bool,
    /// Am Sammelpunkt des Angriffsplans angekommen.
    pub arrived: bool,
    /// So lange nach einem Treffer schleicht er nicht mehr.
    pub startled: f32,
    /// Platz in Deckung und Restzeit dort; danach die Zeit, bis er wieder einen sucht.
    pub cover: Option<((f32, f32), f32)>,
    pub cover_t: f32,
    /// Angepeilter Wegpunkt und wie lange er noch gilt.
    pub way: (V3, f32),
    /// Um ein Fahrzeug herum: Seite und Restzeit, in der sie beibehalten wird.
    pub detour: (f32, f32),
    /// Hat er am selben Fahrzeug schon die Seite gewechselt?
    pub turned: bool,
    /// Zugewiesenes Ziel; `guard` und `post` sind der Posten dort.
    pub stage: usize,
    /// Index in `level.guards` und damit auch des Distanzfelds.
    pub guard: usize,
    /// Eigener Stehplatz am Posten, damit Bots nicht ineinander stehen.
    pub post: (f32, f32),
    pub mode: Mode,
    pub foe: Option<Foe>,
    pub senses: Senses,
    pub reaction: f32,
    pub unseen_t: f32,
    pub burst: u8,
    pub pause: f32,
    pub last_known: V3,
    pub mode_t: f32,
    pub stuck_t: f32,
    /// Wie lange ein anderer Panzer den Fahrer schon aufhält.
    pub jam_t: f32,
    pub stuck_pos: V3,
    pub rocket_cd: f32,
    pub job: Option<Job>,
    pub job_t: f32,
    /// Ein Mitspieler hat um Hilfe gerufen: Davon hält den Bot auch ein Gefecht nicht ab. `lead` ist der Weg dorthin.
    pub called: bool,
    pub lead: Option<crate::nav::Route>,
    pub job_cd: f32,
    /// Gezogene Ausrüstung: Slot und Einsatz.
    pub using: Option<(u8, Use)>,
    pub gadget_cd: f32,
    pub vehicle_retry: f32,
    /// Sekunden im tiefen Wasser
    pub swim_t: f32,
    /// Jäger: Restzeit, in der er nach Abwurf oder Überflug geradeaus wegfliegt, um neu anzufliegen.
    extend_t: f32,
    /// Auf dem Weg zur Versorgung oder gerade dort (`service`), und wie lange er danach keine neue versucht.
    pub landing: Option<service::Landing>,
    pub pad: Option<service::Pad>,
    pub service_cd: f32,
    /// Kapitän eines Kreuzers: wohin die nächste Salve geht.
    pub salvo: Option<V3>,
    /// War eben an Bord im Dienst: So lange übernimmt er kein Steuer mehr, sondern geht an Land.
    pub off_duty: f32,
}

impl Bot {
    /// Nach Wiedereinstieg oder Wiederbelebung: alles Angefangene vergessen und zum Posten.
    pub fn stand_up(&mut self, pos: V3) {
        self.goal = Goal::Position;
        self.goal_t = 0.0;
        self.storm = false;
        self.rally = false;
        self.arrived = false;
        self.startled = 0.0;
        self.cover = None;
        self.spot = (self.guard, self.post);
        self.mode = Mode::Move;
        self.foe = None;
        self.senses = Senses::default();
        self.job = None;
        self.called = false;
        self.lead = None;
        self.using = None;
        self.stuck_t = 0.0;
        self.stuck_pos = pos;
        self.vehicle_retry = 0.0;
        self.swim_t = 0.0;
        self.landing = None;
        self.pad = None;
        self.salvo = None;
    }
}

impl World {
    fn guard_for(&self, stage: usize, nth: usize) -> usize {
        let list: Vec<usize> = (0..self.level.guards.len()).filter(|g| self.level.guards[*g].stage == stage).collect();
        list[nth % list.len()]
    }

    /// Ziele, an denen Bots gerade stationiert sein können. Verteidiger halten alles, was der Gegner noch nicht hat,
    /// dazu den nächsten Abschnitt; Angreifer nur, was sie im laufenden Abschnitt erobert haben.
    fn homes(&self, team: u8, k: usize) -> Vec<usize> {
        let r = &self.round;
        if r.attacks(team) {
            return (0..r.stages).filter(|g| r.is_open(*g) && r.owns(team, *g)).collect();
        }
        // Ein Vorposten bekommt nur wenige, und wer dort fällt, rückt am nächsten Ziel nach statt vor den Schiffsgeschützen.
        let outpost = (0..r.stages).any(|g| r.is_open(g) && self.level.outposts.contains(&g));
        if outpost && k % OUTPOST_SHARE != 0 {
            let next: Vec<usize> = (0..r.stages).filter(|g| r.sections[*g] == r.section + 1).collect();
            if !next.is_empty() {
                return next;
            }
        }
        let section = |n: usize| (0..r.stages).filter(|g| r.sections[*g] == n && !r.owns(enemy_of(team), *g)).collect::<Vec<_>>();
        let last = self.level.section_count() - 1;
        let ahead = if self.level.defend_all_stages {
            // Je ein Bot an jeder hinteren Stellung, danach liegt der Schwerpunkt vorne. Wenige Bots halten
            // geschlossen das umkämpfte Ziel, statt sich einzeln zu verlieren.
            let left = last + 1 - r.section.min(last);
            let lane = k % (left * 2 - 1);
            if lane < left && self.target_bots(team) >= left * 2 - 1 { lane } else { 0 }
        } else {
            (k % 10 >= 7) as usize
        };
        let ahead = if outpost { 0 } else { ahead };
        let there = section((r.section + ahead).min(last));
        if there.is_empty() { section(r.section) } else { there }
    }

    /// Zuteilung für Bot `k`: unter seinen möglichen Zielen das mit den wenigsten Bots, dort der leerste Posten.
    /// None: Die Bots halten nichts und sammeln sich für den Angriff.
    fn placement(&self, team: u8, k: usize) -> Option<(usize, usize, (f32, f32))> {
        let id = first_bot(team) + k as u8;
        let others: Vec<&Bot> = self.soldiers.iter().filter(|s| s.team == team && s.id != id).filter_map(|s| s.bot.as_ref()).collect();
        let stage = self.homes(team, k).into_iter().min_by_key(|g| others.iter().filter(|b| b.stage == *g).count())?;
        let guard = (0..self.level.guards.len())
            .filter(|g| self.level.guards[*g].stage == stage)
            .min_by_key(|g| others.iter().filter(|b| b.guard == *g).count())?;
        let taken = others.iter().filter(|b| b.guard == guard).count();
        Some((stage, guard, self.nth_post(guard, taken)))
    }

    /// Wo angreifende Bots ins Spiel kommen: im Gefecht an ihrer Basis oder einem ruhigen eigenen Ziel, beim
    /// Angriff erst an ihrer Basis, ab dem zweiten Abschnitt vor einem seiner Ziele; auf Küste und Insel an Deck der Schiffe, bis ein eigenes Ziel an Land ruhig ist. Möglichst nicht vor den Füßen eines Gegners.
    fn attack_spots(&self, team: u8, pick: usize) -> Vec<Spot> {
        if self.seaborne(team) {
            // Zur ersten Welle und solange an Land nichts gehalten wird, kommt die Landungstruppe vom Schiff.
            let held = if self.cfg.difficulty == DUMMY { vec![] } else {
                let targets = self.raid_targets(team);
                self.bridgeheads(team, targets.get(pick % targets.len().max(1)).copied())
            };
            return if held.is_empty() { self.deck_spots(team) } else { held };
        }
        let near = |x: f32, z: f32, r: f32| {
            self.soldiers.iter().any(|s| s.team != team && s.alive && (s.pos.x - x).hypot(s.pos.z - z) < r)
        };
        let targets = self.raid_targets(team);
        let target = targets.get(pick % targets.len().max(1)).copied();
        // Der Platz im Transportflugzeug liegt nicht am Boden; wer fliegt, entscheidet `bot_by_air`.
        let flies = self.transport().is_some();
        let base: Vec<Spot> = self.level.base(team).iter().copied().filter(|p| !(flies && p.second_base)).collect();
        let groups: Vec<Vec<Spot>> = if self.round.mode == crate::level::Mode::Battle {
            let quiet = |g: &usize| self.round.owns(team, *g) && !self.round.is_contested(team, *g)
                && !near(self.level.objectives[*g].x, self.level.objectives[*g].z, 32.0);
            let goals = (0..self.round.stages).filter(quiet)
                .map(|g| self.level.guards.iter().copied().filter(|p| p.stage == g).collect());
            std::iter::once(base).chain(goals).collect()
        } else if self.round.section == 0 {
            // Bis zum ersten Durchbruch aus der geschützten Basis wie die Menschen.
            vec![base]
        } else {
            (0..self.round.stages).filter(|g| self.round.is_open(*g))
                .map(|g| self.level.reinforcements(team).iter().copied().filter(|p| p.stage == g).collect()).collect()
        };
        let far = |g: &Vec<Spot>| target.map_or(0.0, |t| (g[0].x - self.level.objectives[t].x).hypot(g[0].z - self.level.objectives[t].z));
        let safe: Vec<Vec<Spot>> = groups.iter().map(|g| g.iter().copied().filter(|p| !near(p.x, p.z, 25.0)).collect::<Vec<Spot>>())
            .filter(|g| !g.is_empty()).collect();
        let groups = if safe.is_empty() { groups } else { safe };
        groups.into_iter().min_by(|a, b| far(a).total_cmp(&far(b))).unwrap_or_default()
    }

    fn nth_post(&self, guard: usize, taken: usize) -> (f32, f32) {
        let free = self.standing_room(guard);
        free.get(taken % free.len().max(1)).copied().unwrap_or((self.level.guards[guard].x, self.level.guards[guard].z))
    }

    /// Stehplatz am Posten, den kein anderer Bot beansprucht.
    pub fn free_post(&self, i: usize, guard: usize) -> (f32, f32) {
        let team = self.soldiers[i].team;
        let others: Vec<(f32, f32)> = self.soldiers.iter().enumerate().filter(|(n, s)| *n != i && s.team == team)
            .filter_map(|(_, s)| s.bot.as_ref()).map(|b| b.spot.1).collect();
        self.standing_room(guard).into_iter()
            .find(|(x, z)| others.iter().all(|o| (o.0 - x).hypot(o.1 - z) > 0.9))
            .unwrap_or_else(|| self.nth_post(guard, i))
    }

    fn standing_room(&self, guard: usize) -> Vec<(f32, f32)> {
        let spot = self.level.guards[guard];
        let floors = !self.level.solids.boxes.is_empty();
        let at = v3(spot.x, spot.y, spot.z);
        POST_OFFSETS
            .iter()
            .map(|(dx, dz)| (spot.x + dx, spot.z + dz))
            .filter(|(x, z)| !self.level.overlaps_at(*x, *z, spot.y, BODY_HALF) && !self.level.too_deep_at(*x, *z, spot.y))
            // Mit Etagen darf zwischen Posten und Platz weder Wand noch Abgrund liegen.
            .filter(|(x, z)| !floors || self.level.walk_clear(at, *x, *z).is_some())
            .collect()
    }

    /// Begehbare Stellen um einen Startpunkt, in bis zu `rings` wachsenden Ringen.
    pub(super) fn rooms(&self, spot: Spot, rings: i32) -> impl Iterator<Item = (f32, f32)> + '_ {
        let at = v3(spot.x, spot.y, spot.z);
        let floors = !self.level.solids.boxes.is_empty();
        (0..=rings).flat_map(|ring: i32| (-ring..=ring).flat_map(move |a| (-ring..=ring).map(move |b| (ring, a, b))))
            .filter(|(ring, a, b)| a.abs().max(b.abs()) == *ring)
            .map(move |(_, a, b)| (spot.x + a as f32 * 1.5, spot.z + b as f32 * 1.5))
            .filter(move |(x, z)| !self.level.overlaps_at(*x, *z, spot.y, BODY_HALF) && !self.level.too_deep_at(*x, *z, spot.y))
            .filter(move |(x, z)| if floors { self.level.walk_clear(at, *x, *z).is_some() } else { (self.level.height(*x, *z) - spot.y).abs() < 2.0 })
    }

    /// Freier Platz um einen Startpunkt, damit auch viele Angreifer nebeneinander passen.
    pub(super) fn room_at(&self, spot: Spot) -> (f32, f32) {
        self.rooms(spot, 6)
            .find(|(x, z)| self.soldiers.iter().all(|s| (s.pos.x - x).hypot(s.pos.z - z) > 0.9))
            .unwrap_or((spot.x, spot.z))
    }

    /// So viele Bots soll eine Seite gerade haben.
    pub fn target_bots(&self, team: u8) -> usize {
        if !self.cfg.bots {
            return 0;
        }
        // Drängen sich in einem Team mehr Menschen als vorgesehen, bleibt dem anderen nur, was insgesamt noch frei ist.
        self.share(team).saturating_sub(self.humans_in(team)).min(self.cfg.players.saturating_sub(self.humans()))
    }

    /// Wie schnell eine Seite nachrückt: Das Tempo wächst mit ihrer Größe.
    fn pace(&self, team: u8) -> f32 {
        (self.share(team) / 3).max(1) as f32
    }

    fn new_bot(&self, team: u8, k: usize) -> Soldier {
        let id = first_bot(team) + k as u8;
        let mut s = World::blank_soldier(id, team, World::role(k), format!("Garde {}", k + 1));
        let home = self.placement(team, k);
        // Angreifer stehen zu Beginn an ihrer Basis, um die Plätze herum verteilt.
        let start = if home.is_none() { self.attack_spots(team, k) } else { vec![] };
        let (stage, guard, post) = home.unwrap_or_else(|| {
            let stage = self.raid_targets(team).get(k % self.raid_targets(team).len().max(1)).copied().unwrap_or(0);
            (stage, self.guard_for(stage, k), self.room_at(start[k % start.len()]))
        });
        let feet = if home.is_some() { self.level.guards[guard].y } else { start[k % start.len()].y };
        s.pos = v3(post.0, self.level.floor_at(post.0, post.1, feet), post.1);
        s.history = [s.pos; HISTORY];
        s.yaw = self.level.guards[guard].yaw;
        s.alive = true;
        s.equip();
        s.bot = Some(Bot {
            goal: if home.is_some() { Goal::Position } else { Goal::Muster },
            goal_t: 0.0,
            spot: (guard, post),
            // Versetzt, damit nicht alle zugleich aufbrechen.
            hold: 5.0 + (k * 7 % 10) as f32,
            storm: false,
            wait_t: 0.0,
            squad: 0,
            raid_t: 0.0,
            rally: false,
            arrived: false,
            startled: 0.0,
            cover: None,
            cover_t: 0.0,
            detour: (1.0, 0.0),
            turned: false,
            way: (s.pos, 0.0),
            stage,
            guard,
            post,
            mode: Mode::Guard,
            foe: None,
            senses: Senses::default(),
            reaction: 0.0,
            unseen_t: 0.0,
            burst: 0,
            pause: 0.0,
            last_known: s.pos,
            mode_t: 0.0,
            stuck_t: 0.0,
            jam_t: 0.0,
            stuck_pos: s.pos,
            rocket_cd: 4.0,
            job: None,
            job_t: 0.0,
            called: false,
            lead: None,
            job_cd: 0.0,
            using: None,
            // Versetzt, damit nicht alle zugleich werfen und legen.
            gadget_cd: 2.0 + (k % 5) as f32,
            vehicle_retry: 0.0,
            swim_t: 0.0,
            extend_t: 0.0,
            landing: None,
            pad: None,
            service_cd: 0.0,
            salvo: None,
            off_duty: 0.0,
        });
        s
    }

    pub fn spawn_all_bots(&mut self) {
        self.soldiers.retain(|s| s.bot.is_none());
        self.reinforce_cd = [[0.0; MAX_OBJECTIVES]; 2];
        for team in [TEAM_PLAYERS, TEAM_BOTS] {
            for k in 0..self.target_bots(team) {
                let bot = self.new_bot(team, k);
                self.soldiers.push(bot);
            }
        }
    }

    fn bots_in(&self, team: u8) -> usize {
        self.soldiers.iter().filter(|s| s.bot.is_some() && s.team == team).count()
    }

    /// Gleicht die Bot-Zahl jeder Seite an: neue rücken als Nachschub an,
    /// überzählige verschwinden erst, wenn sie gefallen sind.
    pub fn sync_bots(&mut self) {
        for team in [TEAM_PLAYERS, TEAM_BOTS] {
            let target = self.target_bots(team);
            while self.bots_in(team) > target {
                let fallen = |s: &&Soldier| s.bot.is_some() && s.team == team && !s.alive;
                let Some(id) = self.soldiers.iter().filter(fallen).map(|s| s.id).max() else { break };
                self.soldiers.retain(|s| s.id != id);
            }
        }
        for team in [TEAM_PLAYERS, TEAM_BOTS] {
            for _ in self.bots_in(team)..self.target_bots(team) {
                let free = (0..MAX_SOLDIERS).find(|k| self.index_of(first_bot(team) + *k as u8).is_none());
                // Schrumpft die andere Seite noch, ist erst später Platz.
                let Some(k) = free.filter(|_| self.soldiers.len() < MAX_SOLDIERS) else { break };
                let mut bot = self.new_bot(team, k);
                bot.alive = false;
                bot.hp = 0.0;
                self.soldiers.push(bot);
            }
        }
    }

    /// Ein Mensch kam auf eine volle Seite: Damit der Snapshot reicht, weicht sofort ein Bot. Am liebsten ein
    /// gefallener, sonst einer zu Fuß, den kein Mensch sieht und der weit weg ist.
    pub fn make_room(&mut self, team: u8) {
        while self.soldiers.len() > MAX_SOLDIERS {
            let eyes: Vec<V3> = self.soldiers.iter().filter(|s| s.human.is_some() && s.alive).map(|s| s.head()).collect();
            let rank = |s: &Soldier| {
                let seen = s.alive && eyes.iter().any(|e| self.level.line_of_sight(*e, s.chest()));
                let near = eyes.iter().map(|e| e.sub(s.pos).len()).fold(f32::MAX, f32::min);
                (s.team != team, s.alive, seen, s.vehicle.is_some(), std::cmp::Reverse(near as u32))
            };
            let Some(i) = (0..self.soldiers.len()).filter(|i| self.soldiers[*i].bot.is_some()).min_by_key(|i| rank(&self.soldiers[*i])) else { return };
            self.vacate_seat(i);
            self.soldiers.remove(i);
        }
    }

    /// Nach einem Besitzwechsel: Wessen Ziel nicht mehr in Frage kommt, der zieht um.
    pub fn reassign_bots(&mut self) {
        for i in 0..self.soldiers.len() {
            let Some(b) = self.soldiers[i].bot.as_ref() else { continue };
            let team = self.soldiers[i].team;
            let k = (self.soldiers[i].id - first_bot(team)) as usize;
            let waiting = self.at_sea(i);
            let homes = self.homes(team, k);
            let mustering = b.goal == Goal::Muster;
            if homes.contains(&b.stage) && !mustering {
                continue;
            }
            let on_goal = homes.iter().copied().find(|g| {
                let o = &self.level.objectives[*g];
                self.soldiers[i].alive && (o.x - self.soldiers[i].pos.x).hypot(o.z - self.soldiers[i].pos.z) < o.radius
            });
            let Some((stage, guard, post)) = self.placement(team, k) else {
                if self.round.attacks(team) && matches!(b.goal, Goal::Position | Goal::Defend(_)) {
                    self.muster(i);
                }
                continue;
            };
            // Wer ein Ziel gerade erobert hat, bleibt dort.
            let (stage, guard, post) = on_goal.map_or((stage, guard, post), |g| {
                let guard = self.guard_for(g, k);
                (g, guard, self.nth_post(guard, 0))
            });
            let b = self.soldiers[i].bot.as_mut().unwrap();
            b.stage = stage;
            b.guard = guard;
            b.post = post;
            if matches!(b.goal, Goal::Position | Goal::Muster) && !waiting {
                b.goal = Goal::Position;
                b.goal_t = 0.0;
                b.spot = (guard, post);
                if b.mode == Mode::Guard {
                    b.mode = Mode::Move;
                }
            }
        }
    }

    /// Wer auf einem Vorposten fiel, steigt nicht wieder dort ein, sondern hält das nächste Ziel dahinter.
    fn withdraw(&mut self, i: usize) {
        let (stage, team) = (self.brain(i).stage, self.soldiers[i].team);
        if !self.level.outposts.contains(&stage) {
            return;
        }
        let held = |g: usize| self.soldiers.iter().filter(|s| s.team == team).filter_map(|s| s.bot.as_ref()).filter(|b| b.stage == g).count();
        let next = (0..self.round.stages).filter(|g| self.round.sections[*g] == self.round.sections[stage] + 1).min_by_key(|g| held(*g));
        let Some(next) = next else { return };
        let guard = self.guard_for(next, self.soldiers[i].id as usize);
        let post = self.free_post(i, guard);
        let b = self.soldiers[i].bot.as_mut().unwrap();
        (b.stage, b.guard, b.post) = (next, guard, post);
    }

    /// Bringt einen Bot zurück, höchstens einen pro Wartezeit und Ziel. Verteidiger kommen nur, solange
    /// kein Gegner in der Nähe des Spawns ist. Angreifer kostet es Nachschub, wenn der begrenzt ist.
    fn try_respawn_bot(&mut self, i: usize) {
        let team = self.soldiers[i].team;
        let attack = self.round.attacks(team);
        if !attack {
            self.withdraw(i);
        }
        let stage = if attack { 0 } else { self.soldiers[i].bot.as_ref().unwrap().stage };
        if self.reinforce_cd[team as usize][stage] > 0.0 || self.round.supply_of(team) == Some(0) {
            return;
        }
        // Dummys stehen gleich wieder auf ihrem Posten, statt über die Karte dorthin zu laufen.
        let home = (self.cfg.difficulty == DUMMY && !self.unstationed(i) && !self.seaborne(team)).then(|| {
            let b = self.brain(i);
            (self.level.guards[b.guard], b.post)
        });
        let spots = if let Some((guard, _)) = home {
            let near = self.soldiers.iter().any(|s| s.team != team && s.alive && (s.pos.x - guard.x).hypot(s.pos.z - guard.z) < 25.0);
            if near { vec![] } else { vec![guard] }
        } else if attack {
            let pick = self.rng.next_u64() as usize;
            self.duty_at_sea(i).filter(|_| self.seaborne(team)).unwrap_or_else(|| self.attack_spots(team, pick))
        } else {
            let near = |x: f32, z: f32, r: f32| {
                self.soldiers.iter().any(|s| s.team != team && s.alive && (s.pos.x - x).hypot(s.pos.z - z) < r)
            };
            self.level.reinforcements(team).iter().copied().filter(|p| p.stage == stage && !near(p.x, p.z, 25.0)).collect()
        };
        if spots.is_empty() {
            return;
        }
        let spot = spots[self.rng.next_u64() as usize % spots.len()];
        let mut wait = 3.0 / self.pace(team);
        if attack {
            // Verteidiger warten je Ziel, Angreifer alle gemeinsam: viele kommen dafür schneller.
            wait /= (self.target_bots(team) / 12).max(1) as f32;
        } else if (self.seaborne(enemy_of(team)) || self.transport().is_some()) && self.cfg.difficulty > DUMMY {
            // Gegen eine Landung, auch aus der Luft, tröpfelt der Nachschub: Eine gelungene Welle soll eine Lücke reißen, bevor alle zurück sind.
            wait = GARRISON_SECS / self.share(team).max(1) as f32;
        }
        self.reinforce_cd[team as usize][stage] = wait;
        self.round.spend(team);
        let mut x = spot.x + self.rng.range(-1.5, 1.5);
        if self.level.overlaps_at(x, spot.z, spot.y, BODY_HALF) || self.level.too_deep_at(x, spot.z, spot.y)
            || !self.level.solids.boxes.is_empty() && self.level.walk_clear(v3(spot.x, spot.y, spot.z), x, spot.z).is_none()
        {
            x = spot.x;
        }
        // Viele Angreifer kommen kurz nacheinander: jeder an eine eigene Stelle.
        let (x, z) = home.map_or_else(|| if attack { self.room_at(spot) } else { (x, spot.z) }, |(_, post)| post);
        let y = if self.level.solids.boxes.is_empty() { self.level.height(x, z) } else { self.level.floor_at(x, z, spot.y) };
        let s = &mut self.soldiers[i];
        s.pos = v3(x, y, z);
        if home.is_some() {
            s.yaw = spot.yaw;
        }
        s.history = [s.pos; HISTORY];
        s.alive = true;
        s.chute = false;
        s.crouching = false;
        s.prone = false;
        s.hp = 100.0;
        s.down_t = 0.0;
        s.equip();
        s.bot.as_mut().unwrap().stand_up(s.pos);
        if self.cfg.difficulty > DUMMY || self.unstationed(i) || self.at_sea(i) {
            self.go_home(i); // inzwischen kann dort ein anderer stehen
        }
        if let Some(k) = self.bot_by_air(i) {
            self.ride_transport(i, k);
        }
    }

    /// Treffer: zum Schützen drehen, ihn suchen und Nachbarn warnen.
    pub fn alert_bot(&mut self, i: usize, from: V3) {
        let (pos, team) = (self.soldiers[i].pos, self.soldiers[i].team);
        for k in 0..self.soldiers.len() {
            let s = &mut self.soldiers[k];
            if !s.alive || s.team != team || s.pos.sub(pos).len_xz() > 14.0 {
                continue;
            }
            let Some(b) = s.bot.as_mut() else { continue };
            b.startled = 6.0;
            if b.mode != Mode::Combat {
                b.mode = Mode::Search;
                b.mode_t = 0.0;
                b.last_known = from;
                b.senses.look_at(from);
            }
        }
    }

    /// Wohin eine Seite auf diesen Gegner zielt; None, wenn er keiner mehr ist.
    pub fn foe_point(&self, team: u8, foe: Foe) -> Option<V3> {
        match foe {
            Foe::Soldier(id) => {
                let s = &self.soldiers[self.index_of(id)?];
                (s.alive && (!self.aboard(s) || self.door_gunner(s))).then(|| s.chest())
            }
            Foe::Vehicle(v) => {
                let vehicle = &self.vehicles[v];
                (vehicle.alive && self.vehicle_team(v) == Some(enemy_of(team))).then(|| vehicle.aim_point())
            }
        }
    }

    /// Was ein Bot mit dem Auge bei `eye` vom Gegner sieht: die Brust, hinter niedriger Deckung nur den Kopf.
    /// Sonst wäre unsichtbar, wer geduckt über Sandsäcke hinweg schießt.
    pub(super) fn foe_in_sight(&self, team: u8, eye: V3, foe: Foe) -> Option<V3> {
        let body = self.foe_point(team, foe)?;
        let head = match foe {
            Foe::Soldier(id) => self.index_of(id).map(|k| self.soldiers[k].head()),
            Foe::Vehicle(_) => None,
        };
        [Some(body), head].into_iter().flatten().find(|p| self.level.line_of_sight(eye, *p) && !self.smoke_between(eye, *p))
    }

    /// Jeder dritte Bot zielt bei offenen Fahrzeugen auf die Insassen statt auf den Rumpf,
    /// knapp über die Bordwand und reihum auf einen anderen.
    fn crew_point(&self, team: u8, bot: u8, foe: Foe) -> Option<V3> {
        let Foe::Vehicle(k) = foe else { return None };
        let v = &self.vehicles[k];
        if bot % 3 != 0 || !v.alive || !vehicles::open_crew(v.kind) || self.vehicle_team(k) != Some(enemy_of(team)) {
            return None;
        }
        let crew: Vec<u8> = v.seats.iter().flatten().copied().collect();
        let turn = bot as usize / 3 + self.tick as usize / 90;
        let s = &self.soldiers[self.index_of(crew[turn % crew.len()])?];
        Some(s.pos.add(v3(0.0, if s.crouching { 1.1 } else { 1.25 }, 0.0)))
    }

    /// An der eigenen Basis unbehelligt, solange er nicht schießt.
    pub(super) fn sheltered(&self, o: &Soldier) -> bool {
        // Mit Etagen zählt nur die der Basis, und der Platz im Transportflugzeug liegt nicht am Boden.
        let floors = !self.level.solids.boxes.is_empty();
        o.fired_t > 3.0 && self.level.base(o.team).iter().any(|p| {
            (p.x - o.pos.x).hypot(p.z - o.pos.z) < SPAWN_SHELTER && !(floors && ((p.y - o.pos.y).abs() > 4.0 || p.second_base && self.transport().is_some()))
        })
    }

    /// Von einem Sensor der eigenen Seite gemeldeter Gegner in der Nähe des Bots.
    fn sensed(&self, i: usize) -> Option<V3> {
        let (pos, team) = (self.soldiers[i].pos, self.soldiers[i].team);
        self.soldiers.iter()
            .filter(|o| o.spotted && o.alive && o.team != team && !self.aboard(o) && !self.sheltered(o))
            .map(|o| (o.pos.sub(pos).len(), o.chest()))
            .filter(|(d, _)| *d < LEASH)
            .min_by(|a, b| a.0.total_cmp(&b.0)).map(|f| f.1)
    }

    /// Steht der Bot auf seinem Posten und ist das ein Ausguck?
    pub(super) fn on_lookout(&self, i: usize) -> bool {
        let s = &self.soldiers[i];
        s.bot.as_ref().is_some_and(|b| {
            let post = &self.level.guards[b.spot.0];
            post.lookout && post.stage == b.stage && s.pos.sub(v3(post.x, post.y, post.z)).len() < 4.0
        })
    }

    pub fn run_bot(&mut self, i: usize) {
        if !self.round.playing() {
            return;
        }
        if !self.soldiers[i].alive {
            self.soldiers[i].respawn_t -= DT;
            self.soldiers[i].down_t = (self.soldiers[i].down_t - DT).max(0.0);
            if self.soldiers[i].respawn_t <= 0.0 {
                self.try_respawn_bot(i);
            }
            return;
        }
        let (id, team) = (self.soldiers[i].id, self.soldiers[i].team);
        let b = self.soldiers[i].bot.as_mut().unwrap();
        b.rocket_cd -= DT;
        b.vehicle_retry -= DT;
        b.off_duty -= DT;
        b.job_cd -= DT;
        b.gadget_cd -= DT;
        b.startled -= DT;
        b.senses.tick();
        b.cover_t -= DT;
        b.goal_t += DT;
        b.raid_t += DT;
        if (self.tick + id as u32) % SENSE_EVERY == 0 {
            let seen = self.notice(i, SENSE_EVERY as f32 * DT).filter(|f| !(matches!(f, Foe::Vehicle(_)) && self.runs_to_flak(i)));
            self.listen(i);
            // Ein Scharfschütze zielt länger.
            let steady = if self.soldiers[i].class == Class::Sniper { 0.5 } else { 0.0 };
            let reaction = skill(self.cfg.difficulty).reaction + steady + self.rng.range(0.0, 0.3);
            // Die Hälfte geht Sensormeldungen nach, die anderen halten den Posten.
            let hint = if seen.is_none() && id % 2 == 0 && self.cfg.difficulty > DUMMY { self.sensed(i) } else { None };
            let point = seen.and_then(|f| self.foe_point(team, f));
            let wrecked = matches!(self.soldiers[i].bot.as_ref().unwrap().foe, Some(Foe::Vehicle(v)) if !self.vehicles[v].alive);
            let b = self.soldiers[i].bot.as_mut().unwrap();
            if wrecked {
                // Am Wrack gibt es nichts zu suchen: zurück auf den Posten.
                b.foe = None;
                if matches!(b.mode, Mode::Combat | Mode::Search) {
                    b.mode = Mode::Move;
                    b.mode_t = 0.0;
                }
            }
            if let (Some(f), Some(p)) = (seen, point) {
                if b.mode != Mode::Combat {
                    b.mode = Mode::Combat;
                    b.reaction = reaction;
                    b.burst = 0;
                    b.pause = 0.0;
                }
                b.foe = Some(f);
                b.last_known = p;
                b.unseen_t = 0.0;
            } else if b.mode == Mode::Combat {
                b.unseen_t += SENSE_EVERY as f32 * DT;
            } else if let Some(p) = hint.filter(|_| b.mode == Mode::Guard && b.job.is_none()) {
                b.mode = Mode::Search;
                b.mode_t = 0.0;
                b.last_known = p;
            }
            if self.soldiers[i].vehicle.is_none() {
                self.bot_think(i);
                if self.soldiers[i].bot.as_ref().unwrap().mode != Mode::Combat {
                    self.soldiers[i].bot.as_mut().unwrap().cover = None;
                    self.resting_pose(i);
                }
            }
        }
        if let Some((vehicle, seat)) = self.soldiers[i].vehicle.filter(|v| self.vehicles[v.0].kind == vehicles::KIND_TRANSPORT) {
            return self.bot_in_transport(i, vehicle, seat);
        }
        if let Some((vehicle, seat)) = self.soldiers[i].vehicle.filter(|v| self.vehicles[v.0].kind == vehicles::KIND_BOAT) {
            return self.bot_aboard(i, vehicle, seat);
        }
        if self.bot_swim(i) {
            return;
        }
        if let Some((vehicle, seat)) = self.soldiers[i].vehicle.filter(|v| v.1 > 0 && self.vehicles[v.0].kind == vehicles::KIND_CRUISER) {
            return self.bot_deck_flak(i, vehicle, seat);
        }
        if let Some((vehicle, 0)) = self.soldiers[i].vehicle {
            if self.vehicles[vehicle].kind == vehicles::KIND_CRUISER {
                self.bot_command(i, vehicle);
            } else if self.vehicles[vehicle].kind != vehicles::KIND_FLAK {
                self.bot_drive(i, vehicle);
            }
            return;
        }
        if self.bot_use(i) || self.bot_work(i) {
            return;
        }
        let mode = self.soldiers[i].bot.as_ref().unwrap().mode;
        if mode != Mode::Combat {
            self.bot_tidy(i);
        }
        let before = self.soldiers[i].yaw;
        match mode {
            Mode::Guard => {
                let b = self.soldiers[i].bot.as_mut().unwrap();
                b.hold -= DT;
                let guard = b.spot.0;
                let phase = self.tick as f32 * DT * 0.5 + id as f32;
                // Von Deck aus geht der Blick zum Ziel, nicht dorthin, wohin dessen Posten sehen.
                let at = self.level.guards[guard];
                let facing = if self.at_sea(i) { yaw_pitch_to(self.soldiers[i].pos, v3(at.x, at.y, at.z)).0 } else { at.yaw };
                let s = &mut self.soldiers[i];
                s.yaw = turn_towards(s.yaw, facing + phase.sin() * 0.9, 1.5 * DT);
                s.pitch = 0.0;
            }
            Mode::Combat => self.bot_combat(i),
            Mode::Search => self.bot_search(i),
            Mode::Move => self.bot_move(i),
        }
        self.face_noise(i, before);
    }

    fn bot_drive(&mut self, i: usize, k: usize) {
        if self.vehicles[k].kind == KIND_PLANE {
            if !self.bot_serve_plane(i, k) {
                self.bot_fly_plane(i, k);
            }
            return;
        }
        if self.vehicles[k].kind == KIND_HELI && self.bot_serve_heli(i, k) {
            return;
        }
        // Zielen und schießen darf er beim Warten; in der Luft wartet niemand.
        let waits = self.awaits_crew(k) && !self.airborne(k);
        let s = &self.soldiers[i];
        let b = s.bot.as_ref().unwrap();
        let v = &self.vehicles[k];
        let (pos, kind, yaw) = (v.pos, v.kind, v.yaw);
        let stage = if fixed_gun(kind) { b.stage } else { self.crew_stage(i) };
        let obj = &self.level.objectives[stage];
        // Der Hubschrauber kreist über dem Ziel, statt auf der Stelle zu schweben.
        let (goal_x, goal_z) = if kind == KIND_HELI {
            let turn = (self.tick / (8 * TICK_RATE)) as f32 * 2.1 + s.id as f32;
            let (l, r) = (&self.level, obj.radius + 14.0);
            ((obj.x + turn.sin() * r).clamp(l.xmin + 15.0, l.xmax - 15.0), (obj.z + turn.cos() * r).clamp(l.zmin + 15.0, l.zmax - 15.0))
        } else {
            (obj.x, obj.z)
        };
        let distance = (pos.x - goal_x).hypot(pos.z - goal_z);
        let origin = pos.add(v3(0.0, muzzle_height(kind), 0.0));
        let flak = kind == vehicles::KIND_AA;
        let raid = flak && self.air_raid(s.team, k);
        let plane = if raid { self.flak_targets(s.team, origin).first().copied() } else { None };
        let target = plane.or_else(|| b.foe.filter(|_| b.unseen_t == 0.0).and_then(|f| self.foe_in_sight(s.team, origin, f)));
        let flight_heading = yaw_pitch_to(pos, v3(goal_x, pos.y, goal_z)).0;
        // Ohne Ziel dreht sich das Rohr zum letzten Geräusch.
        let heading = if kind == KIND_HELI { flight_heading } else { b.senses.noise().map_or(v.turret_yaw, |at| yaw_pitch_to(pos, at).0) };
        let (aim, pitch) = target.map_or((heading, 0.0), |p| yaw_pitch_to(origin, p));
        let turret = if kind == KIND_HELI { yaw } else { v.turret_yaw };
        let aligned = wrap_angle(aim - turret).abs() < 0.13;
        let in_arc = match kind {
            vehicles::KIND_CANNON => (-0.45..=0.35).contains(&pitch),
            vehicles::KIND_AA => (-0.15..=1.3).contains(&pitch),
            vehicles::KIND_MG => (vehicles::MG_ARC.0..=vehicles::MG_ARC.1).contains(&pitch),
            KIND_TANK => (-0.2..=0.45).contains(&pitch),
            _ => true,
        };
        let armed = v.cooldown <= 0.0 && !(kind == vehicles::KIND_MG && v.overheated) && target.is_some() && aligned && in_arc && b.reaction <= 0.0 && b.pause <= 0.0;
        let advancing = kind == KIND_TANK && !waits && distance > obj.radius * 0.6
            && target.is_none_or(|p| p.sub(pos).len_xz() > 22.0)
            && !self.nav.drive_done(stage, pos.x, pos.z)
            // Steht am Ziel schon ein Panzer, genügt der Platz daneben.
            && !(distance < obj.radius + 3.0 && self.vehicles.iter().enumerate().any(|(n, o)| {
                n != k && o.kind == KIND_TANK && o.solid() && o.pos.sub(pos).len_xz() < 11.0 && (o.pos.x - goal_x).hypot(o.pos.z - goal_z) < distance
            }));
        let route = if advancing { self.nav.drive_to(stage, pos.x, pos.z) } else { None };
        let route = route.map(|to| self.around_tanks(k, to));
        // Hält ihn ein Panzer in einer Gasse auf, in der niemand ausweichen kann, geht es nach JAM_SECS zu Fuß weiter.
        let jammed = route.is_some() && v.speed.abs() < 6.0 && self.vehicles.iter().enumerate()
            .any(|(n, o)| n != k && vehicles::may_block(o.kind) && o.alive && (o.pos.y - pos.y).abs() < 3.0 && o.pos.sub(pos).len_xz() < 11.0);
        // Bug an Bug mit einem anderen Panzer hilft nur zurücksetzen.
        let back_off = kind == KIND_TANK && (1.0..3.0).contains(&b.stuck_t) && self.tank_ahead(k, dir_from(yaw, 0.0), 9.5).is_some();
        let controls = if kind == KIND_HELI && waits {
            0
        } else if kind == KIND_HELI {
            let direction = dir_from(aim, 0.0);
            let ahead = pos.add(direction.scale(15.0));
            let floor = self.level.surface(pos.x, pos.z, 2.0).max(self.level.surface(ahead.x, ahead.z, 2.0)).max(0.0);
            let height = pos.y - floor;
            let lift = if height < 11.0 { BTN_UP } else if height > 15.0 { BTN_DOWN } else { 0 };
            let approach = target.map_or(distance > 15.0, |p| p.sub(pos).len_xz() > 25.0);
            lift | if approach && height > 7.0 && wrap_angle(aim - yaw).abs() < 0.36 { BTN_FWD } else { 0 }
        } else {
            // Turm-MG in kurzen Stößen gegen Fußtruppen, auch während die Kanone lädt.
            let infantry = matches!(b.foe, Some(Foe::Soldier(_)));
            let mg = kind == KIND_TANK && infantry && target.is_some() && aligned && in_arc && b.reaction <= 0.0 && self.tick % 45 < 10;
            (if mg { BTN_UP } else { 0 }) | route.map_or(0, |(x, z)| {
                let turn = wrap_angle(yaw_pitch_to(pos, v3(x, pos.y, z)).0 - yaw);
                let steer = if turn > 0.09 { BTN_LEFT } else if turn < -0.09 { BTN_RIGHT } else { 0 };
                if back_off { steer | BTN_BACK } else { steer | if turn.abs() < 0.72 { BTN_FWD } else { 0 } }
            })
        };

        let b = self.soldiers[i].bot.as_mut().unwrap();
        b.reaction -= DT;
        b.pause -= DT;
        b.jam_t = if jammed { b.jam_t + DT } else { (b.jam_t - DT).max(0.0) };
        if armed {
            if kind == vehicles::KIND_MG {
                // Feuerstöße statt Einzelschüssen
                if b.burst == 0 {
                    b.burst = 8 + (self.rng.next_u64() % 6) as u8;
                }
                b.burst -= 1;
                b.pause = if b.burst == 0 { self.rng.range(0.9, 1.8) } else { 0.0 };
            } else {
                b.pause = if flak { 0.25 } else { 0.7 };
            }
        }
        if !advancing || pos.sub(b.stuck_pos).len_xz() > 2.0 {
            b.stuck_t = 0.0;
            b.stuck_pos = pos;
        } else {
            b.stuck_t += DT;
        }
        // Am Geschütz wird abgelöst: Wer lange niemanden sieht, zieht weiter.
        let relieved = b.goal_t > GUN_STINT && matches!(b.goal, Goal::Vehicle(_));
        if flak {
            b.hold = if raid { 0.0 } else { b.hold.max(0.0) + DT };
        }
        // An der Flak zählt nur, ob noch einer fliegt.
        let abandon = b.stuck_t > 5.0 || b.jam_t > JAM_SECS || flak && b.hold > fleet::ALL_CLEAR || (fixed_gun(kind) && !flak && target.is_none() && (distance > GUN_USEFUL || relieved));
        // Sind nur wenige da, geht es nach einer ruhigen Zeit im Panzer wieder zu Fuß weiter.
        let stroll = kind == KIND_TANK && target.is_none() && b.goal_t > TANK_STINT && self.short_handed(self.soldiers[i].team)
            && !self.threatened(self.soldiers[i].team, stage) && self.raid_targets(self.soldiers[i].team).is_empty();
        if (abandon || stroll) && self.exit_vehicle(i) {
            let b = self.soldiers[i].bot.as_mut().unwrap();
            b.jam_t = 0.0;
            b.vehicle_retry = if stroll { 60.0 } else if flak { 3.0 } else if fixed_gun(kind) { 40.0 } else { 18.0 };
            b.mode = Mode::Move;
            self.go_home(i);
            return;
        }
        let (aim, pitch) = if kind == vehicles::KIND_MG {
            let turret = self.vehicles[k].turret_yaw;
            let shake = if armed { 0.03 } else { 0.0 };
            (turn_towards(turret, aim, 2.5 * DT) + self.rng.range(-shake, shake), pitch + self.rng.range(-shake, shake))
        } else {
            (aim, pitch)
        };
        self.drive_input(k, controls, aim, pitch, armed);
        let s = &mut self.soldiers[i];
        s.yaw = aim;
        s.pitch = pitch;
    }

    /// Nächstes Ziel eines Jägers: zuerst Fahrzeuge des Gegners am Boden oder im Wasser, sonst Fußtruppen.
    fn plane_target(&self, team: u8, pos: V3) -> Option<(V3, bool)> {
        let ground = self.vehicles.iter().enumerate()
            .filter(|(n, v)| v.alive && matches!(v.kind, vehicles::KIND_BOAT | KIND_TANK | vehicles::KIND_CRUISER) && self.vehicle_side(*n) == enemy_of(team))
            .map(|(_, v)| (v.pos, true));
        let troops = self.soldiers.iter()
            .filter(|s| s.alive && s.team != team && s.vehicle.is_none())
            .map(|s| (s.pos, false));
        let near = |list: Vec<(V3, bool)>| list.into_iter().map(|t| (t.0.sub(pos).len_xz(), t)).filter(|(d, _)| *d < PLANE_SEARCH)
            .min_by(|a, b| a.0.total_cmp(&b.0)).map(|(_, t)| t);
        near(ground.collect()).or_else(|| near(troops.collect()))
    }

    /// Bot als Pilot: Startlauf geradeaus, Steigflug auf Angriffshöhe, Bomben mit Vorhalt auf Fahrzeuge,
    /// im flachen Sturz mit den Bordwaffen auf alles andere; nie zu dicht über dem Gelände.
    fn bot_fly_plane(&mut self, i: usize, k: usize) {
        let v = &self.vehicles[k];
        let (pos, yaw, speed) = (v.pos, v.yaw, v.speed);
        let floor = |x: f32, z: f32| self.level.height(x, z).max(0.0);
        let height = pos.y - floor(pos.x, pos.z);
        let mut buttons = BTN_FWD;
        let mut armed = false;
        let mut extend = self.soldiers[i].bot.as_ref().unwrap().extend_t;
        let (aim, pitch) = if height <= 0.4 {
            (yaw, 0.3) // Startlauf: geradeaus, bis die Maschine abhebt
        } else {
            let goal = &self.level.objectives[self.crew_stage(i)];
            let target = self.plane_target(self.soldiers[i].team, pos);
            let point = target.map_or(v3(goal.x, 0.0, goal.z), |t| t.0);
            let (mut want, dive) = yaw_pitch_to(pos, point);
            let off = wrap_angle(want - yaw).abs();
            let distance = point.sub(pos).len_xz();
            // Höhe halten: Fehler zur Reisehöhe in sanfte Neigung umsetzen.
            let mut pitch = ((PLANE_CRUISE - height) * 0.03).clamp(-0.3, 0.4);
            // Mindestabstand für einen geraden Anflug; näher dran und schief: erst wegfliegen, dann neu anfliegen.
            let mut run_in = 60.0;
            match target {
                Some((p, true)) if v.bombs > 0 => {
                    // Fallzeit aus Höhe über dem Ziel, Startgeschwindigkeit 2 m/s nach unten (drop_bomb).
                    let drop = (pos.y - p.y).max(1.0);
                    let fall = (-2.0 + (4.0 + 2.0 * GRAVITY * drop).sqrt()) / GRAVITY;
                    let release = speed * v.pitch.cos() * fall;
                    run_in = release;
                    if extend <= 0.0 && off < 0.08 && (distance - release).abs() < 5.0 {
                        buttons |= BTN_UP;
                        extend = PLANE_EXTEND;
                    }
                }
                Some((_, _)) if extend <= 0.0 && distance < 150.0 && off < 0.5 && height > 18.0 => {
                    pitch = dive.clamp(-0.5, 0.1);
                    armed = off < 0.06 && (dive - v.pitch).abs() < 0.08;
                    if distance < 30.0 {
                        extend = PLANE_EXTEND;
                    }
                }
                _ => {}
            }
            if extend <= 0.0 && target.is_some() && distance < run_in * 0.8 && off > 0.3 {
                extend = PLANE_EXTEND;
            }
            if extend > 0.0 {
                want = yaw; // geradeaus weg vom Ziel, Abstand für den nächsten Anflug gewinnen
            }
            // Gelände voraus: rechtzeitig hochziehen.
            let ahead = pos.add(dir_from(yaw, 0.0).scale(speed * 2.0));
            if height < 15.0 || pos.y - floor(ahead.x, ahead.z) < 14.0 {
                pitch = 0.45;
                armed = false;
            }
            (want, pitch)
        };
        let b = self.soldiers[i].bot.as_mut().unwrap();
        b.stuck_t = 0.0;
        b.stuck_pos = pos;
        b.extend_t = extend - DT;
        let armed = armed && b.pause <= 0.0;
        b.pause -= DT;
        if armed {
            b.pause = 0.05;
        }
        self.drive_input(k, buttons, aim, pitch, armed);
        let s = &mut self.soldiers[i];
        s.yaw = aim;
        s.pitch = pitch;
    }

    fn bot_combat(&mut self, i: usize) {
        let s = &self.soldiers[i];
        let (pos, id, yaw, team) = (s.pos, s.id, s.yaw, s.team);
        let b = s.bot.as_ref().unwrap();
        let eye = pos.add(v3(0.0, EYE, 0.0));
        let point = b.foe.and_then(|f| self.crew_point(team, id, f).or_else(|| self.foe_in_sight(team, eye, f)).or_else(|| self.foe_point(team, f)));
        let (foe, unseen) = (b.foe, b.unseen_t);
        let (Some(point), Some(foe)) = (point, foe) else {
            let b = self.soldiers[i].bot.as_mut().unwrap();
            b.mode = Mode::Search;
            b.mode_t = 0.0;
            return;
        };
        if unseen > 1.2 {
            let b = self.soldiers[i].bot.as_mut().unwrap();
            b.mode = Mode::Search;
            b.mode_t = 0.0;
            return;
        }
        let cycle = self.tick + id as u32 * 7;
        // Unter Zeitdruck wird zwischen den Feuerstößen vorgerückt, sonst nur seitlich ausgewichen.
        let post = b.spot.1;
        let advance = b.goal.urgent() && (self.soldiers[i].class != Class::Sniper || matches!(b.goal, Goal::Capture(_))) && (point.sub(pos).len_xz() > ADVANCE_MIN || b.storm && b.raid_t > BREAK_THROUGH || self.plan_of(i).is_some() && b.raid_t > SLIP_BY)
            && (post.0 - pos.x).hypot(post.1 - pos.z) > 3.0 && !self.holds_back(i);
        let free = self.cfg.difficulty > DUMMY && b.reaction <= 0.0 && b.pause > 0.24;
        let cover = b.cover;
        if (self.tick + id as u32) % SENSE_EVERY == 0 {
            // Gezielt wird womöglich auf den Kopf, versteckt wird sich vor dem ganzen Gegner.
            let threat = self.foe_point(team, foe).unwrap_or(point);
            self.seek_cover(i, threat);
            self.combat_pose(i, point, threat, advance || cover.is_some_and(|((x, z), _)| (x - pos.x).hypot(z - pos.z) > 0.6));
        }
        let low = self.soldiers[i].crouching || self.soldiers[i].prone;
        let eye = pos.add(v3(0.0, EYE - self.soldiers[i].stance_drop(), 0.0));
        let (ty, tp) = yaw_pitch_to(eye, point);
        let yaw = turn_towards(yaw, ty, TURN * DT);
        if let Some(((x, z), left)) = cover {
            self.bot_walk_straight(i, x, z, 0.5);
            self.soldiers[i].bot.as_mut().unwrap().cover = Some(((x, z), left - DT)).filter(|c| c.1 > 0.0);
        } else if free && advance {
            let p = self.way_on(i);
            self.bot_walk(i, p.x, p.z, 0.1);
        } else if free && !low && cycle % 54 < 13 {
            let side = if (cycle / 54) % 2 == 0 { 1.0 } else { -1.0 };
            let step = BOT_SPEED * DT * side;
            let (x, z) = self.level.slide(pos.x, pos.z, pos.y, ty.cos() * step, -ty.sin() * step, BODY_HALF);
            // Auf Etagen bleibt der Bot auf seinem Boden und tritt nicht über Kanten.
            let floor = if self.level.solids.boxes.is_empty() {
                (!self.level.too_deep(x, z)).then(|| self.level.height(x, z))
            } else {
                self.level.walk_clear(pos, x, z).filter(|y| self.nav.has_node(v3(x, *y, z)))
            };
            if let Some(y) = floor {
                self.soldiers[i].pos = v3(x, y, z);
            }
        }
        self.bot_pick_gun(i, point.sub(eye).len());
        let s = &mut self.soldiers[i];
        s.yaw = yaw;
        s.pitch = tp;
        let b = s.bot.as_mut().unwrap();
        b.reaction -= DT;
        b.pause -= DT;
        if b.reaction > 0.0 || b.pause > 0.0 || unseen > 0.0 || s.cooldown > 0.0 || s.reload_t > 0.0 || s.work.is_some() || wrap_angle(ty - yaw).abs() > 0.2 {
            return;
        }
        // Aus der Deckung heraus nur, wenn die Kugel auch über den Rand kommt.
        if low && !self.level.line_of_sight(eye, point) {
            return;
        }
        let s = &mut self.soldiers[i];
        let b = s.bot.as_mut().unwrap();
        // Mechaniker haben die Panzerfaust (siehe `tactics`); alle anderen haben gegen den Panzer
        // eine schwächere Granate mit langer Ladezeit, damit er nie unverwundbar ist.
        let tank = matches!(foe, Foe::Vehicle(v) if self.vehicles[v].kind == vehicles::KIND_TANK);
        if tank && s.class != Class::Engineer && b.rocket_cd <= 0.0 {
            b.rocket_cd = 14.0;
            b.pause = 1.0;
            self.bot_rocket(i, eye, point, 45.0);
            return;
        }
        let how = burst(s.class, s.slot);
        if b.burst == 0 {
            b.burst = how.shots + (self.rng.next_u64() % (how.extra as u64 + 1)) as u8;
        }
        b.burst -= 1;
        b.pause = if b.burst == 0 { self.rng.range(how.pause.0, how.pause.1) } else { how.interval };
        (s.fired_t, s.fired_quiet) = (0.0, false);
        s.ammo[s.slot as usize] -= 1;
        let set = skill(self.cfg.difficulty);
        // Vom Schiff aus liegt er mit dem Zweibein auf: Sonst träfe er auf diese Entfernung nie.
        let rest = if self.deck_marksman(i) { 0.35 } else { 1.0 };
        if rest < 1.0 {
            self.soldiers[i].bot.as_mut().unwrap().goal_t = 0.0; // solange er trifft, lohnt sich der Platz an Deck
        }
        let (spread, damage) = (set.spread * how.spread * rest, set.bullet * how.damage);
        let vehicle_damage = match foe {
            Foe::Vehicle(_) if damage > 0.0 => 4.0,
            Foe::Vehicle(_) => 0.001,
            _ => 0.0,
        };
        let dir = dir_from(ty + self.rng.range(-spread, spread), tp + self.rng.range(-spread, spread));
        let range = if self.on_lookout(i) || self.soldiers[i].class == Class::Sniper { self.long_sight(i) } else { 100.0 };
        self.fire(Shot { shooter: id, team, origin: eye, dir, range, damage, rewind: 0.0, vehicle_damage, kind: combat::Damage::Bullet });
    }

    fn bot_rocket(&mut self, i: usize, eye: V3, point: V3, damage: f32) {
        let (id, team) = (self.soldiers[i].id, self.soldiers[i].team);
        let jitter = v3(self.rng.range(-1.2, 1.2), self.rng.range(-0.6, 0.6), self.rng.range(-1.2, 1.2));
        let aim = point.add(jitter);
        let dir = aim.sub(eye).norm();
        let shot = Shot { shooter: id, team, origin: eye, dir, range: 100.0, damage: 0.0, rewind: 0.0, vehicle_damage: damage, kind: combat::Damage::Shell };
        let (target, dist) = self.trace(&shot);
        let end = eye.add(dir.scale(dist));
        self.event(EV_SHOT, id, 1, eye, end);
        if self.cfg.difficulty <= PRACTICE {
            self.event(EV_EXPLOSION, id, 0, end, end);
            return;
        }
        let direct = if let combat::Target::Vehicle(v) = target { Some(v) } else { None };
        if let Some(v) = direct {
            self.hit_vehicle(v, damage, shot.kind, id, end);
        }
        self.explode(end, 3.0, 45.0, team, id, direct);
    }

    /// Von dort käme der Bot zu Fuß nicht mehr zurück.
    fn leaves_net(&self, from: V3, to: V3) -> bool {
        self.nav.on_net(from) && !self.nav.on_net(to)
    }

    fn bot_pace(&self, i: usize) -> f32 {
        let s = &self.soldiers[i];
        let b = s.bot.as_ref().unwrap();
        if self.cfg.difficulty == DUMMY {
            return BOT_SPEED;
        }
        let pace = match (b.mode, b.goal) {
            (Mode::Move, Goal::Defend(_) | Goal::Capture(_) | Goal::Vehicle(_)) => BOT_RUN,
            _ => BOT_SPEED,
        };
        // Auf demselben Weg lässt der Hintere Abstand, statt im anderen zu laufen.
        let crowded = b.mode == Mode::Move && self.soldiers.iter().any(|o| {
            o.id < s.id && o.alive && o.vehicle.is_none() && o.bot.as_ref().is_some_and(|b| b.mode == Mode::Move) && o.pos.sub(s.pos).len() < 1.3
        });
        if crowded { pace * 0.5 } else { pace }
    }

    /// Schritt in Richtung eines Punktes mit Kollision; liefert true bei Ankunft (näher als `reach`).
    pub fn bot_walk(&mut self, i: usize, x: f32, z: f32, reach: f32) -> bool {
        // Das Wegenetz ist mit Gehschritten geprüft: Ein größerer Schritt bliebe an Treppenstufen hängen.
        let length = self.bot_pace(i) * DT;
        let parts = (length / (BOT_SPEED * DT) - 0.01).ceil().max(1.0);
        let (x, z) = self.around_vehicles(i, x, z);
        (0..parts as usize).any(|_| self.bot_step(i, x, z, reach, length / parts))
    }

    /// Nächstes Fahrzeug (auch als Wrack), das dem Panzer `k` in Richtung `dir` im Weg steht: Ort und nötiger Abstand daran vorbei.
    fn tank_ahead(&self, k: usize, dir: V3, reach: f32) -> Option<(V3, f32)> {
        let pos = self.vehicles[k].pos;
        self.vehicles.iter().enumerate()
            .filter(|(n, v)| *n != k && vehicles::may_block(v.kind) && v.solid() && (v.pos.y - pos.y).abs() < 3.0)
            .map(|(_, v)| (v.pos.sub(pos), if v.kind == KIND_PLANE { PLANE_ROOM } else { TANK_ROOM }))
            .filter(|(to, room)| to.x * dir.x + to.z * dir.z > 0.0 && to.len_xz() < reach && (to.x * dir.z - to.z * dir.x).abs() < room - 0.5)
            .min_by(|a, b| a.0.len_xz().total_cmp(&b.0.len_xz()))
            .map(|(to, room)| (pos.add(to), room))
    }

    /// Fahrziel eines Panzers: Steht ein anderer im Weg, geht es an der freien Seite vorbei.
    fn around_tanks(&self, k: usize, (x, z): (f32, f32)) -> (f32, f32) {
        let pos = self.vehicles[k].pos;
        let to = v3(x - pos.x, 0.0, z - pos.z);
        let far = to.len_xz();
        if self.vehicles[k].kind != KIND_TANK || far < 0.1 {
            return (x, z);
        }
        let dir = to.scale(1.0 / far);
        let Some((other, room)) = self.tank_ahead(k, dir, 14.0) else { return (x, z) };
        let right = v3(-dir.z, 0.0, dir.x);
        let l = &self.level;
        let free = |side: f32| {
            let at = other.add(right.scale(side * room));
            let y = l.height(at.x, at.z);
            let open = !l.overlaps_at(at.x, at.z, y, 2.0) && !l.footprint_deep(at.x, at.z, 2.0) && (y - other.y).abs() < 3.0;
            open.then_some((at.x, at.z))
        };
        // Zuerst die Seite, auf der man ohnehin schon ist; frontal weichen beide nach rechts aus.
        let off = (pos.x - other.x) * right.x + (pos.z - other.z) * right.z;
        let side = if off < -0.5 { -1.0 } else { 1.0 };
        free(side).or_else(|| free(-side)).unwrap_or((x, z))
    }

    /// Steht ein Fahrzeug im Weg, geht es an dessen Seite entlang, sonst unverändert zum Punkt.
    fn around_vehicles(&mut self, i: usize, x: f32, z: f32) -> (f32, f32) {
        let s = &self.soldiers[i];
        let (pos, b) = (s.pos, s.bot.as_ref().unwrap());
        let to = v3(x - pos.x, 0.0, z - pos.z);
        let d = to.len_xz();
        let own = match (b.job, b.goal) {
            (Some(Job::Repair(k)), _) | (None, Goal::Vehicle(k)) => Some(k),
            _ => None,
        };
        if d < 0.01 {
            return (x, z);
        }
        let ahead = pos.add(to.scale(d.min(0.5) / d));
        let push = self.vehicles.iter().enumerate()
            .filter(|(k, v)| Some(*k) != own && v.kind != vehicles::KIND_CRUISER && v.solid() && v.pos.sub(pos).len_xz() < 9.0)
            .find_map(|(_, v)| v.footprint().push(ahead.x, ahead.z, pos.y, BODY_HALF + 0.1));
        let Some((px, pz)) = push else {
            let b = self.soldiers[i].bot.as_mut().unwrap();
            b.detour.1 -= DT;
            return (x, z);
        };
        let n = px.hypot(pz);
        let along = v3(-pz / n, 0.0, px / n);
        let b = self.soldiers[i].bot.as_mut().unwrap();
        if b.detour.1 <= 0.0 {
            b.detour.0 = if along.x * to.x + along.z * to.z >= 0.0 { 1.0 } else { -1.0 };
        }
        b.detour.1 = b.detour.1.max(2.0);
        // Etwas nach außen, damit niemand an der Bordwand klebt.
        let side = along.scale(b.detour.0).add(v3(px / n, 0.0, pz / n).scale(0.3));
        (pos.x + side.x * 2.0, pos.z + side.z * 2.0)
    }

    fn bot_step(&mut self, i: usize, x: f32, z: f32, reach: f32, length: f32) -> bool {
        let s = &self.soldiers[i];
        let (dx, dz) = (x - s.pos.x, z - s.pos.z);
        let d = dx.hypot(dz);
        if d < reach {
            return true;
        }
        let step = length.min(d);
        let feet = s.pos.y;
        let (mut nx, mut nz) = self.level.slide(s.pos.x, s.pos.z, feet, dx / d * step, dz / d * step, BODY_HALF);
        let mut y = if self.level.solids.boxes.is_empty() { self.level.height(nx, nz) } else { self.level.floor_at(nx, nz, feet) };
        // Bots springen nicht von Kanten und stoßen sich nicht den Kopf.
        if !self.level.solids.boxes.is_empty() && (feet - y > STEP_UP || self.level.blocked(nx, nz, y, BODY_HALF) || self.leaves_net(s.pos, v3(nx, y, nz))) {
            (nx, nz, y) = (s.pos.x, s.pos.z, feet);
        }
        let want = (-dx).atan2(-dz);
        self.set_pose(i, super::cover::Pose::Stand);
        let s = &mut self.soldiers[i];
        s.pos = v3(nx, y, nz);
        s.yaw = turn_towards(s.yaw, want, 6.0 * DT);
        s.pitch = 0.0;
        false
    }

    /// Wie `bot_walk`, aber abseits des Wegenetzes geplant: Geradeaus ginge es auch in
    /// Fensteröffnungen, aus denen kein Weg zurückführt.
    pub fn bot_walk_straight(&mut self, i: usize, x: f32, z: f32, reach: f32) -> bool {
        let from = self.soldiers[i].pos;
        let there = self.bot_walk(i, x, z, reach);
        if self.nav.has_node(from) && !self.nav.has_node(self.soldiers[i].pos) {
            self.soldiers[i].pos = from;
        }
        there
    }

    fn bot_search(&mut self, i: usize) {
        let s = &self.soldiers[i];
        let b = s.bot.as_ref().unwrap();
        let spot = self.level.guards[b.spot.0];
        let (target, t) = (b.last_known, b.mode_t);
        let leashed = (s.pos.x - spot.x).hypot(s.pos.z - spot.z) > LEASH;
        // Flakschützen bleiben am Geschütz, statt einem Flugzeug nachzulaufen.
        let gunner = matches!(b.foe, Some(Foe::Vehicle(_))) && self.mans_flak(spot);
        let arrived = if leashed || gunner || b.goal.urgent() || t > 7.0 {
            true
        } else if t > 0.8 && self.cfg.difficulty > DUMMY {
            self.bot_walk_straight(i, target.x, target.z, 0.6)
        } else {
            false
        };
        let b = self.soldiers[i].bot.as_mut().unwrap();
        b.mode_t += DT;
        if arrived {
            b.mode = Mode::Move;
            b.mode_t = 0.0;
        }
    }

    /// Auf Etagen erst den begonnenen Wegpunkt erreichen: Auf Treppen wechselt der nächste Standplatz
    /// mitten im Schritt, und der Bot liefe hin und her.
    pub(super) fn keep_way(&mut self, i: usize, next: V3) -> V3 {
        if self.level.solids.boxes.is_empty() {
            return next;
        }
        let pos = self.soldiers[i].pos;
        let b = self.soldiers[i].bot.as_mut().unwrap();
        b.way.1 -= DT;
        let gap = b.way.0.sub(pos).len_xz();
        if b.way.1 <= 0.0 || !(0.12..1.6).contains(&gap) {
            b.way = (next, 1.0);
        }
        b.way.0
    }

    /// Zum Fahrzeug, bis es besetzt ist oder der Auftrag endet.
    fn bot_fetch(&mut self, i: usize, k: usize) {
        if self.board_vehicle(i, k) {
            let pos = self.vehicles[k].pos;
            let b = self.soldiers[i].bot.as_mut().unwrap();
            b.goal_t = 0.0;
            b.stuck_t = 0.0;
            b.stuck_pos = pos;
        } else if let Some(p) = self.nav.to_berth(self.berth_of(k), self.soldiers[i].pos) {
            let p = self.keep_way(i, p);
            self.bot_walk(i, p.x, p.z, if self.level.solids.boxes.is_empty() { 0.6 } else { 0.1 });
            self.unstick(i, p);
        } else {
            self.soldiers[i].bot.as_mut().unwrap().vehicle_retry = 18.0;
            self.go_home(i);
        }
    }

    /// Weiter zum Auftrag; am Aufenthalt angekommen beginnt die Wache.
    fn bot_move(&mut self, i: usize) {
        match self.soldiers[i].bot.as_ref().unwrap().goal {
            Goal::Vehicle(k) | Goal::Ferry(k) => return self.bot_fetch(i, k),
            // Gewartet wird, wo man gerade steht.
            Goal::Muster => {
                self.soldiers[i].bot.as_mut().unwrap().mode = Mode::Guard;
                return;
            }
            _ => {}
        }
        let (guard, post) = self.soldiers[i].bot.as_ref().unwrap().spot;
        self.check_arrival(i);
        if self.holds_back(i) {
            // Am Sammelpunkt auf den Trupp warten, Blick zum Ziel.
            let at = self.level.guards[guard];
            let s = &mut self.soldiers[i];
            s.yaw = turn_towards(s.yaw, yaw_pitch_to(s.pos, v3(at.x, s.pos.y, at.z)).0, 3.0 * DT);
            s.pitch = 0.0;
            let b = s.bot.as_mut().unwrap();
            b.wait_t += DT;
            b.stuck_t = 0.0;
            return;
        }
        let s = &self.soldiers[i];
        let spot = self.level.guards[guard];
        let pos = s.pos;
        let floors = !self.level.solids.boxes.is_empty();
        let direct = self.plan_of(i).is_none() && (spot.x - pos.x).hypot(spot.z - pos.z) < 2.5 && (!floors || self.level.walk_clear(pos, post.0, post.1).is_some_and(|y| (y - spot.y).abs() < STEP_UP));
        let (x, z) = if direct {
            post
        } else {
            let p = self.way_on(i);
            let p = self.keep_way(i, p);
            (p.x, p.z)
        };
        // Parkt ein Fahrzeug auf dem Posten, genügt der Platz daneben.
        let parked = self.plan_of(i).is_none() && (post.0 - pos.x).hypot(post.1 - pos.z) < 5.0 && (pos.y - spot.y).abs() < 1.5
            && self.vehicles.iter().any(|v| v.solid() && v.footprint().push(post.0, post.1, spot.y, BODY_HALF + 0.3).is_some());
        let arrived = parked || self.bot_walk(i, x, z, if floors && !direct { 0.1 } else { 0.6 }) && direct;
        if arrived {
            self.soldiers[i].bot.as_mut().unwrap().mode = Mode::Guard;
            return;
        }
        let p = self.way_on(i);
        self.unstick(i, p);
    }

    /// Festhänger: nach zwei Sekunden ohne Fortschritt auf den nächsten Wegpunkt setzen, aber nie ins tiefe Wasser.
    pub(super) fn unstick(&mut self, i: usize, next: V3) {
        let y = if self.level.solids.boxes.is_empty() { self.level.height(next.x, next.z) } else { next.y };
        let dry = !self.level.too_deep_at(next.x, next.z, y);
        let s = &mut self.soldiers[i];
        let b = s.bot.as_mut().unwrap();
        b.stuck_t += DT;
        let around = b.detour.1 > 0.0;
        if b.stuck_t > if around { 1.5 } else { 2.0 } {
            let stuck = s.pos.sub(b.stuck_pos).len_xz() < 0.5;
            if !stuck {
                b.turned = false;
            } else if around && !b.turned {
                b.detour = (-b.detour.0, 4.0); // andere Seite des Fahrzeugs versuchen
                b.turned = true;
            } else {
                // Auch wo ein Fahrzeug den Weg auf beiden Seiten versperrt, etwa ein Panzer neben einer Mauer.
                b.turned = false;
                if dry {
                    s.pos = v3(next.x, y, next.z);
                }
            }
            b.stuck_t = 0.0;
            b.stuck_pos = s.pos;
        }
    }
}
