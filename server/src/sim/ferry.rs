//! Landung der Bots: Wo die Angreifer auf Schiffen beginnen, sammeln sie sich an Deck in Landungsbooten,
//! setzen gemeinsam über und gehen am Strand von Bord. Wer ins Wasser fällt, schwimmt an Land.

use std::cmp::Reverse;
use std::collections::BinaryHeap;
use std::sync::Arc;

use super::bots::{Foe, Mode};
use super::goals::{Goal, ORDER_DT};
use super::vehicles::{KIND_BOAT, KIND_CRUISER};
use super::*;
use crate::level::Mode as Play;

/// Seitenlänge einer Zelle der Seekarte.
const CELL: f32 = 4.0;
/// So viel Wasser braucht ein Boot rundum, damit die Seekarte dort einen Weg sieht.
const BERTH: f32 = 3.0;
/// Ein Platz bleibt immer für einen Spieler frei.
const FREE_SEATS: usize = 1;
/// Bis kurz vor dem Ablegen kommen noch Nachzügler dazu.
const LAST_CALL: f32 = 2.0;
/// Legt ein Spieler am Steuer so lange nicht ab, suchen sich die Bots ein anderes Boot.
const IDLE_DRIVER: f32 = 40.0;
/// So nah am Ufer geht es an Land.
const ASHORE: f32 = 6.0;
const ASHORE_STUCK: f32 = 16.0;
/// Kommt ein Boot so lange nicht näher, genügt auch ein anderes Ufer gleich daneben.
const AGROUND: f32 = 4.0;
/// Leere Boote am Strand kommen so schnell zurück an den Liegeplatz.
pub const BOAT_BACK: f32 = 10.0;
/// Danach steigt um, wer auf einem fahrenden Kreuzer steht.
const STRANDED: f32 = 30.0;
/// Länger schwimmt niemand.
/// Wer so lange an Deck steht, obwohl die anderen längst an Land sind, kommt dort dazu.
const LEFT_BEHIND: f32 = 40.0;
const DROWN: f32 = 120.0;

const UNREACHED: f32 = f32::INFINITY;

/// Überfahrt eines Boots.
#[derive(Clone, Default)]
pub struct Ferry {
    /// Sekunden seit der erste Bot an Bord ist.
    pub wait_t: f32,
    pub trip: Option<Trip>,
    /// Angekommen: Alle gehen von Bord.
    pub landed: bool,
}

#[derive(Clone)]
pub struct Trip {
    /// Ziel, zu dem es an Land weitergeht.
    pub stage: usize,
    pub land: V3,
    field: Arc<Vec<f32>>,
    /// Beste bisherige Entfernung und wie lange es nicht näher kam.
    best: f32,
    stuck_t: f32,
    controls: u8,
}

/// Seekarte: wo Boote fahren können und wo man an Land kommt.
pub struct Sea {
    w: usize,
    h: usize,
    x0: f32,
    z0: f32,
    open: Vec<bool>,
    /// Zelle im Wasser und der Platz an Land davor.
    pub shores: Vec<(usize, V3)>,
    /// Weg zum nächsten Ufer.
    ashore: Vec<f32>,
}

impl Sea {
    /// None, wenn auf dieser Map niemand von Schiffen aus angreift.
    pub fn chart(l: &Level, nav: &Nav) -> Option<Sea> {
        let ships = l.decks.iter().any(|d| d.hull) && l.mode != Play::Battle && l.vehicles.iter().any(|v| v.kind == KIND_BOAT);
        if !ships {
            return None;
        }
        let (w, h) = (((l.xmax - l.xmin) / CELL) as usize, ((l.zmax - l.zmin) / CELL) as usize);
        let mut sea = Sea { w, h, x0: l.xmin, z0: l.zmin, open: vec![], shores: vec![], ashore: vec![] };
        let wet = |x: f32, z: f32| l.ground(x, z) < 0.0 && !l.overlaps_block(x, z, 2.0);
        sea.open = (0..w * h).map(|c| {
            let (x, z) = sea.center(c);
            z >= l.boatmin && x > l.xmin + 4.0 && x < l.xmax - 4.0 && z < l.zmax - 4.0 && wet(x, z)
                && (0..8).all(|k| {
                    let a = k as f32 * std::f32::consts::TAU / 8.0;
                    wet(x + a.cos() * BERTH, z + a.sin() * BERTH)
                })
        }).collect();
        for c in 0..w * h {
            let (cx, cz) = (c % w, c / w);
            let edge = |r: isize| (-r..=r).any(|dz| (-r..=r).any(|dx| {
                let (x, z) = (cx as isize + dx, cz as isize + dz);
                x < 0 || z < 0 || x >= w as isize || z >= h as isize || !sea.open[z as usize * w + x as usize]
            }));
            if sea.open[c] && edge(1) {
                let (x, z) = sea.center(c);
                if let Some(land) = landfall(l, nav, v3(x, 0.0, z), ASHORE_STUCK - 2.0) {
                    sea.shores.push((c, land));
                }
            }
        }
        let starts: Vec<usize> = sea.shores.iter().map(|s| s.0).collect();
        sea.ashore = sea.spread(&starts, &sea.open);
        Some(sea)
    }

    fn center(&self, c: usize) -> (f32, f32) {
        (self.x0 + ((c % self.w) as f32 + 0.5) * CELL, self.z0 + ((c / self.w) as f32 + 0.5) * CELL)
    }

    /// Entfernung jeder Zelle zur nächsten der `starts`.
    fn spread(&self, starts: &[usize], open: &[bool]) -> Vec<f32> {
        let mut dist = vec![UNREACHED; self.w * self.h];
        let mut heap = BinaryHeap::new();
        for c in starts {
            dist[*c] = 0.0;
            heap.push(Reverse((0u32, *c)));
        }
        while let Some(Reverse((d, c))) = heap.pop() {
            if d as f32 / 100.0 > dist[c] + 0.02 {
                continue;
            }
            let (cx, cz) = ((c % self.w) as isize, (c / self.w) as isize);
            for (dx, dz) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)] {
                let (x, z) = (cx + dx, cz + dz);
                if x < 0 || z < 0 || x >= self.w as isize || z >= self.h as isize {
                    continue;
                }
                let n = z as usize * self.w + x as usize;
                let next = dist[c] + CELL * (dx as f32).hypot(dz as f32);
                if open[n] && next < dist[n] - 0.02 {
                    dist[n] = next;
                    heap.push(Reverse(((next * 100.0) as u32, n)));
                }
            }
        }
        dist
    }

    /// Weg von hier: über die günstigste erreichbare Zelle ringsum.
    fn left(&self, field: &[f32], x: f32, z: f32) -> f32 {
        let (cx, cz) = (((x - self.x0) / CELL).floor() as isize, ((z - self.z0) / CELL).floor() as isize);
        let mut best = UNREACHED;
        for r in [1isize, 3, 6] {
            for dz in -r..=r {
                for dx in -r..=r {
                    let (a, b) = (cx + dx, cz + dz);
                    if a >= 0 && b >= 0 && a < self.w as isize && b < self.h as isize {
                        let c = b as usize * self.w + a as usize;
                        let (mx, mz) = self.center(c);
                        best = best.min(field[c] + (mx - x).hypot(mz - z));
                    }
                }
            }
            if best < UNREACHED {
                break;
            }
        }
        best
    }
}



/// Nächster Platz an Land im Umkreis von `r` Metern, von dem aus man zu Fuß zu den Zielen kommt.
fn landfall(l: &Level, nav: &Nav, at: V3, r: f32) -> Option<V3> {
    let dry = |p: &V3| l.ground(p.x, p.z) > -0.9 && (p.y - l.ground(p.x, p.z)).abs() < 0.5 && !l.too_deep(p.x, p.z);
    nav.around(at, r).into_iter().map(|n| nav.place(n))
        .filter(|p| dry(p) && (0..l.guards.len()).any(|g| nav.distance(g, *p).is_some()))
        .min_by(|a, b| a.sub(at).len_xz().total_cmp(&b.sub(at).len_xz()))
}

impl World {
    /// Greift diese Seite von Schiffen aus an?
    pub fn seaborne(&self, team: u8) -> bool {
        self.sea.is_some() && self.round.attacks(team)
    }

    /// Ein Bot der Landungstruppe, der noch an Deck steht oder schwimmt. Zu Fuß kommt er nirgends hin.
    pub fn at_sea(&self, i: usize) -> bool {
        let s = &self.soldiers[i];
        self.seaborne(s.team) && s.vehicle.is_none()
            && (self.level.swims(s.pos) || self.level.decks.iter().any(|d| d.hull && d.contains(s.pos.x, s.pos.z, 0.5) && s.pos.y > d.y - 1.0))
    }

    /// Startplätze an Deck. Von einem Kreuzer, der abgelegt hat oder versenkt ist, kommt man an kein Boot.
    pub fn deck_spots(&self, team: u8) -> Vec<Spot> {
        // Passen alle in ein Boot, beginnen sie auch auf demselben Schiff.
        let together = self.target_bots(team) < vehicles::spec(KIND_BOAT).seats;
        self.level.base(team).iter().copied()
            .filter(|p| !(together && p.second_base) && self.ship_spot(*p).is_some_and(|at| (at.x - p.x).hypot(at.z - p.z) < 1.0)).collect()
    }

    /// Weg zum Liegeplatz; Ersatzboote liegen an dem ihres Vorgängers.
    pub fn berth_of(&self, k: usize) -> usize {
        let n = self.level.vehicles.len();
        if k < n {
            return k;
        }
        self.level.vehicles.iter().enumerate().filter(|(_, v)| v.restock_secs > 0.0).nth(k - n).map_or(k, |(at, _)| at)
    }

    /// Liegt dieses Boot für die Seite bereit?
    pub(super) fn docked(&self, team: u8, k: usize) -> bool {
        let v = &self.vehicles[k];
        v.kind == KIND_BOAT && v.alive && self.home_of(team, k) && self.vehicle_team(k).is_none_or(|t| t == team)
            && v.ferry.trip.is_none() && !v.ferry.landed && (self.hangs(k) || self.davit(k).is_none() && self.at_berth(k))
    }

    fn at_berth(&self, k: usize) -> bool {
        let v = &self.vehicles[k];
        (v.pos.x - v.home.x).hypot(v.pos.z - v.home.z) <= 3.0
    }

    /// Können Bots zu diesem Boot gehen? Ihre Wege führen nur zum Liegeplatz, nicht über das Deck eines fahrenden Kreuzers.
    pub(super) fn boardable(&self, team: u8, k: usize) -> bool {
        self.docked(team, k) && self.at_berth(k)
    }

    fn bots_aboard(&self, k: usize) -> Vec<usize> {
        self.vehicles[k].seats.iter().flatten().filter_map(|id| self.index_of(*id)).filter(|i| self.soldiers[*i].bot.is_some()).collect()
    }

    /// Bots, die zu diesem Boot unterwegs sind.
    fn boarding(&self, k: usize) -> Vec<usize> {
        (0..self.soldiers.len()).filter(|i| {
            let s = &self.soldiers[*i];
            s.alive && s.vehicle.is_none() && s.bot.as_ref().is_some_and(|b| b.goal == Goal::Ferry(k))
        }).collect()
    }

    /// Kurz vor dem Ablegen geht niemand mehr los.
    fn takes_more(&self, k: usize) -> bool {
        self.vehicles[k].seats[0].is_none() || self.human_drives(k) || self.vehicles[k].board_t > LAST_CALL
    }

    fn human_drives(&self, k: usize) -> bool {
        self.vehicles[k].seats[0].and_then(|id| self.index_of(id)).is_some_and(|i| self.soldiers[i].human.is_some())
    }

    /// Verteilt alle an Deck auf die Boote, eins nach dem anderen, und lässt volle ablegen.
    pub fn order_ferries(&mut self, team: u8) {
        if !self.seaborne(team) {
            return;
        }
        for i in 0..self.soldiers.len() {
            let s = &self.soldiers[i];
            if s.team != team || !s.alive || s.chute || !self.at_sea(i) || self.level.swims(s.pos) {
                continue;
            }
            let Some(b) = s.bot.as_ref() else { continue };
            if b.goal == Goal::Muster && b.goal_t > STRANDED && self.stranded_on_deck(i) {
                let spots = self.deck_spots(team);
                if let Some(spot) = spots.get(i % spots.len().max(1)).copied() {
                    let (x, z) = self.room_at(spot);
                    self.put_down(i, v3(x, spot.y, z), false);
                    self.muster(i);
                }
                continue;
            }
            let (pos, forgotten) = (s.pos, b.goal == Goal::Muster && b.goal_t > LEFT_BEHIND);
            if matches!(b.goal, Goal::Vehicle(_) | Goal::Ferry(_)) || b.vehicle_retry > 0.0 || self.stays_on_deck(i) {
                continue;
            }
            if forgotten && self.join_the_front(i) {
                continue;
            }
            let boat = (0..self.vehicles.len()).filter(|k| self.boardable(team, *k) && self.takes_more(*k))
                .filter_map(|k| {
                    let v = &self.vehicles[k];
                    let (aboard, coming) = (v.seats.iter().flatten().count(), self.boarding(k).len());
                    let bots = self.bots_aboard(k).len() + coming;
                    if bots + FREE_SEATS >= v.seats.len() || aboard + coming >= v.seats.len() || self.nav.to_berth(self.berth_of(k), pos).is_none() {
                        return None;
                    }
                    // Erst ein Boot füllen, dann das nächste.
                    Some((v.pos.sub(pos).len_xz() - if bots > 0 { 100.0 } else { 0.0 }, k))
                }).min_by(|a, b| a.0.total_cmp(&b.0)).map(|b| b.1);
            if let Some(k) = boat {
                let guard = self.brain(i).spot.0;
                self.give_goal(i, Goal::Ferry(k), guard);
            }
        }
        for k in 0..self.vehicles.len() {
            if self.docked(team, k) {
                self.await_crew(k);
            }
        }
    }

    fn await_crew(&mut self, k: usize) {
        let (crew, coming) = (self.bots_aboard(k), self.boarding(k));
        if crew.is_empty() {
            self.vehicles[k].ferry = Ferry::default();
            return;
        }
        let human = self.human_drives(k);
        let f = &mut self.vehicles[k].ferry;
        f.wait_t += ORDER_DT;
        if human {
            // Wann es losgeht, entscheidet der Spieler am Steuer.
            if f.wait_t > IDLE_DRIVER {
                f.wait_t = 0.0;
                for i in crew {
                    self.go_ashore(i, None);
                    self.soldiers[i].bot.as_mut().unwrap().vehicle_retry = 30.0;
                }
            }
            return;
        }
        // Wie lange der Bot am Steuer wartet, zählt `awaits_crew`; ein volles Boot legt sofort ab.
        if self.vehicles[k].seats[0].is_some() && self.vehicles[k].board_t <= 0.0 && self.cast_off(k) {
            for i in coming {
                self.go_home(i);
            }
        }
    }

    /// Sucht einen Landeplatz: kurze Überfahrt, kurzer Fußweg, möglichst nicht vor den Rohren des Gegners.
    fn cast_off(&mut self, k: usize) -> bool {
        let Some(sea) = self.sea.as_ref() else { return false };
        let v = &self.vehicles[k];
        let Some(team) = self.vehicle_team(k) else { return false };
        let mut goals = self.raid_targets(team);
        if goals.is_empty() {
            goals = (0..self.round.stages).filter(|g| self.round.is_open(*g)).collect();
        }
        // Die Boote verteilen sich auf die Ziele.
        let bound = |g: usize| self.vehicles.iter().filter(|o| o.alive && o.ferry.trip.as_ref().is_some_and(|t| t.stage == g)).count();
        let dice: Vec<f32> = sea.shores.iter().map(|_| self.rng.unit()).collect();
        let pick = self.rng.next_u64() as usize % goals.len().max(1);
        goals.rotate_left(pick);
        let Some(stage) = goals.into_iter().min_by_key(|g| bound(*g)) else { return false };
        let Some(gate) = self.circle_posts(stage).first().copied() else { return false };
        // Wo gerade Schiffe liegen, geht es nicht durch.
        let open: Vec<bool> = (0..sea.open.len()).map(|c| {
            let (x, z) = sea.center(c);
            sea.open[c] && !self.level.decks.iter().any(|d| d.hull && d.contains(x, z, BERTH))
        }).collect();
        let near: Vec<usize> = {
            let mut cells: Vec<(f32, usize)> = (0..open.len()).filter(|c| open[*c]).map(|c| {
                let (x, z) = sea.center(c);
                ((x - v.pos.x).hypot(z - v.pos.z), c)
            }).filter(|c| c.0 < 14.0).collect();
            cells.sort_by(|a, b| a.0.total_cmp(&b.0));
            cells.into_iter().take(1).map(|c| c.1).collect()
        };
        let out = sea.spread(&near, &open);
        let foes: Vec<V3> = self.soldiers.iter().filter(|s| s.alive && s.team != team).map(|s| s.pos).collect();
        let best = sea.shores.iter().enumerate().filter(|(_, (c, _))| out[*c] < UNREACHED).filter_map(|(n, (c, land))| {
            let walk = self.nav.distance(gate, *land)?;
            let (x, z) = sea.center(*c);
            let watched = foes.iter().filter(|p| p.sub(*land).len_xz() < 40.0).count().min(5) as f32;
            Some((out[*c] / 11.0 + walk / 4.5 + (land.x - x).hypot(land.z - z) + watched * 2.0 + dice[n] * 8.0, *c, *land))
        }).min_by(|a, b| a.0.total_cmp(&b.0));
        let Some((_, cell, land)) = best else { return false };
        let field = Arc::new(sea.spread(&[cell], &open));
        self.vehicles[k].ferry.trip = Some(Trip { stage, land, field, best: UNREACHED, stuck_t: 0.0, controls: 0 });
        true
    }

    /// Ein Bot im Landungsboot: steuert, schießt am Buggeschütz oder fährt mit.
    pub fn bot_aboard(&mut self, i: usize, k: usize, seat: usize) {
        let b = self.soldiers[i].bot.as_mut().unwrap();
        b.reaction -= DT;
        if b.mode == Mode::Combat && b.unseen_t > 2.0 || b.mode == Mode::Search {
            b.mode = Mode::Move;
            b.foe = None;
        }
        if self.vehicles[k].seats[0].is_none() && seat != 0 {
            self.change_seat(i, 0);
            return;
        }
        if seat == 0 {
            self.awaits_crew(k);
        }
        let v = &self.vehicles[k];
        let (heading, id) = (v.yaw, self.soldiers[i].id);
        let away = !self.hangs(k) && (v.pos.x - v.home.x).hypot(v.pos.z - v.home.z) > 20.0;
        if self.human_drives(k) && away && v.speed.abs() < 1.5 && landfall(&self.level, &self.nav, v.pos, 9.0).is_some() {
            self.vehicles[k].ferry.landed = true;
        }
        if self.vehicles[k].ferry.landed {
            if seat == 0 {
                self.crew_input(k, 0, 0, heading, 0.0, false);
            }
            // Einer nach dem anderen.
            let first = self.bots_aboard(k).first() == Some(&i);
            if first && self.tick % 6 == 0 {
                let stage = self.vehicles[k].ferry.trip.as_ref().map(|t| t.stage);
                self.go_ashore(i, stage);
            }
            return;
        }
        self.soldiers[i].pitch = 0.0;
        self.soldiers[i].yaw = heading;
        if seat == 0 {
            self.bot_sail(k);
        } else if seat == vehicles::gunner_seat(KIND_BOAT) {
            self.man_bow_gun(i, k, id);
        }
    }

    fn man_bow_gun(&mut self, i: usize, k: usize, id: u8) {
        let muzzle = self.vehicles[k].muzzle();
        let (b, team) = (self.brain(i), self.soldiers[i].team);
        let target = b.foe.filter(|_| b.mode == Mode::Combat && b.unseen_t == 0.0).and_then(|f| match f {
            Foe::Vehicle(v) if self.vehicles[v].kind == vehicles::KIND_TANK => None,
            f => self.foe_in_sight(team, muzzle, f),
        });
        let Some(p) = target else {
            let yaw = self.vehicles[k].yaw;
            return self.crew_input(k, 1, 0, yaw, 0.0, false);
        };
        let shoot = self.brain(i).reaction <= 0.0 && (self.tick + id as u32) % 45 < 15;
        let shake = tactics::skill(self.cfg.difficulty).spread;
        let (yaw, pitch) = yaw_pitch_to(muzzle, p);
        let (yaw, pitch) = (yaw + self.rng.range(-shake, shake), pitch + self.rng.range(-shake, shake));
        self.crew_input(k, 1, if shoot { BTN_FIRE } else { 0 }, yaw, pitch, false);
        let s = &mut self.soldiers[i];
        (s.yaw, s.pitch) = (yaw, pitch);
    }

    /// Steuert zum Landeplatz: probiert alle Ruderlagen ein Stück voraus und nimmt die beste, die nirgends anstößt.
    fn bot_sail(&mut self, k: usize) {
        let v = &self.vehicles[k];
        let (Some(trip), Some(sea)) = (v.ferry.trip.as_ref(), self.sea.as_ref()) else {
            return self.crew_input(k, 0, 0, v.yaw, 0.0, false);
        };
        let to_land = trip.land.sub(v.pos).len_xz();
        let left = |x: f32, z: f32| {
            let direct = (trip.land.x - x).hypot(trip.land.z - z);
            if direct < 24.0 { direct } else { 24.0 + sea.left(&trip.field, x, z) }
        };
        let now = left(v.pos.x, v.pos.z);
        let mut controls = trip.controls;
        if self.tick % 3 == 0 {
            let others = self.boats(Some(k));
            let aground = self.level.boat_draft(&crate::level::Boat { pos: v.pos, yaw: v.yaw });
            // Wie in `step_boat`: Rümpfe anderer Schiffe sind dort etwas breiter als ihr Deck.
            let room = self.room_for(k);
            let mut best = f32::INFINITY;
            for gas in [BTN_FWD, BTN_BACK] {
                for steer in [0, BTN_LEFT, BTN_RIGHT] {
                    let (mut x, mut z, mut yaw, mut speed) = (v.pos.x, v.pos.z, v.yaw, v.speed);
                    let mut toll = if gas == BTN_BACK { 2.0 } else { 0.0 };
                    // Zuerst ein einzelner Takt, dann kurze Schritte: Gröbere springen über eine Berührung hinweg,
                    // an der das Boot in `step_boat` hängen bliebe.
                    for dt in std::iter::once(DT).chain([0.1; 25]) {
                        let (nx, nz, nyaw, nspeed) = vehicles::boat_ahead(x, z, yaw, speed, gas | steer, dt);
                        if !self.boat_clear(nx, nz, nyaw, aground, &others) || nz < self.level.boatmin || !room(v3(nx, self.level.boat_height(nx, nz), nz), nyaw) {
                            toll += 3.0;
                            break;
                        }
                        (x, z, yaw, speed) = (nx, nz, nyaw, nspeed);
                    }
                    let score = left(x, z) + toll;
                    if score < best {
                        (best, controls) = (score, gas | steer);
                    }
                }
            }
        }
        let (slow, yaw) = (v.speed.abs() < 1.0, v.yaw);
        let trip = self.vehicles[k].ferry.trip.as_mut().unwrap();
        trip.controls = controls;
        if now < trip.best - 1.0 {
            trip.best = now;
            trip.stuck_t = 0.0;
        } else {
            trip.stuck_t += DT;
        }
        let stuck = trip.stuck_t;
        // Kommt es nirgends mehr weiter, geht es dort von Bord, notfalls schwimmend.
        let beached = || slow && stuck > AGROUND && landfall(&self.level, &self.nav, self.vehicles[k].pos, 9.0).is_some();
        if to_land < ASHORE || slow && stuck > 1.0 && to_land < ASHORE_STUCK || stuck > 25.0 || beached() {
            self.vehicles[k].ferry.landed = true;
            controls = 0;
        }
        self.crew_input(k, 0, controls, yaw, 0.0, false);
    }

    /// Geht von Bord, möglichst nah und nicht auf einen Kameraden, und bekommt einen neuen Auftrag.
    fn go_ashore(&mut self, i: usize, stage: Option<usize>) {
        let Some((k, _)) = self.soldiers[i].vehicle else { return };
        let land = landfall(&self.level, &self.nav, self.vehicles[k].pos, ASHORE_STUCK);
        if let Some(at) = land {
            let (x, z) = self.room_at(Spot { stage: 0, x: at.x, y: at.y, z: at.z, yaw: 0.0, second_base: false, lookout: false });
            self.vacate_seat(i);
            self.put_down(i, v3(x, self.level.height(x, z), z), false);
        } else if !self.exit_vehicle(i) {
            return;
        }
        let pos = self.soldiers[i].pos;
        let b = self.soldiers[i].bot.as_mut().unwrap();
        b.stage = stage.unwrap_or(b.stage);
        b.stuck_pos = pos;
        b.stuck_t = 0.0;
        self.go_home(i);
    }

    /// Schwimmt zum nächsten Ufer; true, solange der Bot im tiefen Wasser ist.
    pub fn bot_swim(&mut self, i: usize) -> bool {
        let Some(sea) = self.sea.as_ref() else { return false };
        let s = &self.soldiers[i];
        if s.vehicle.is_some() || s.chute || !self.level.swims(s.pos) {
            return false;
        }
        let pos = s.pos;
        let b = s.bot.as_ref().unwrap();
        let (secs, was) = (b.swim_t + DT, b.swim_t);
        let ships = self.footprints(None);
        // Kurz vor dem Ufer geradeaus an Land, sonst der Seekarte nach.
        let shore = sea.shores.iter().map(|s| s.1).min_by(|a, b| a.sub(pos).len_xz().total_cmp(&b.sub(pos).len_xz()));
        let yaw = match shore {
            Some(at) if at.sub(pos).len_xz() < 20.0 => yaw_pitch_to(pos, at).0,
            _ => (0..16).map(|n| n as f32 * std::f32::consts::TAU / 16.0).min_by(|a, b| {
                let ahead = |yaw: f32| {
                    let p = pos.add(dir_from(yaw, 0.0).scale(8.0));
                    // Die ganze Strecke zählt: Hinter einem spitzen Bug ist schon wieder Wasser.
                    let hull = [0.5, 2.0, 4.0, 6.0, 8.0].map(|far| pos.add(dir_from(yaw, 0.0).scale(far))).iter().any(|p| {
                        self.level.decks.iter().any(|d| d.hull && d.contains(p.x, p.z, 0.6)) || ships.iter().any(|f| f.push(p.x, p.z, pos.y, BODY_HALF).is_some())
                    });
                    sea.left(&sea.ashore, p.x, p.z) + if hull { 60.0 } else { 0.0 }
                };
                ahead(*a).total_cmp(&ahead(*b))
            }).unwrap(),
        };
        let (at, vy) = self.level.step_foot(pos, s.vy, yaw, BTN_FWD | BTN_SPRINT, DT, 1.0, false);
        let at = self.level.push_from_vehicles(&ships, at);
        let s = &mut self.soldiers[i];
        (s.pos, s.vy, s.yaw, s.pitch) = (at, vy, turn_towards(s.yaw, yaw, 3.0 * DT), 0.0);
        (s.crouching, s.prone) = (false, false);
        let b = s.bot.as_mut().unwrap();
        b.swim_t = secs;
        b.using = None;
        b.job = None;
        if was == 0.0 {
            b.mode = Mode::Move;
            b.foe = None;
        }
        if secs > DROWN {
            let id = s.id;
            self.kill(i, id);
        } else if !self.level.swims(at) {
            self.soldiers[i].bot.as_mut().unwrap().swim_t = 0.0;
            self.go_home(i);
        }
        true
    }

    /// Wer an Bord eines Kreuzers mitgefahren ist und kein Boot mehr erreicht, steigt an der Basis neu ein.
    pub fn stranded_on_deck(&self, i: usize) -> bool {
        let pos = self.soldiers[i].pos;
        self.at_sea(i) && !self.level.swims(pos) && self.vehicles.iter().any(|v| {
            v.kind == KIND_CRUISER && v.alive && (v.pos.x - v.home.x).hypot(v.pos.z - v.home.z) > 3.0
                && v.deck.is_some_and(|d| self.level.decks[d].contains(pos.x, pos.z, 0.5))
        })
    }
}
