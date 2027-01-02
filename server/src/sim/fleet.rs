//! Was die Bots der Landungstruppe auf See tun: einen freien Kreuzer besetzen und das Ufer beschießen, als Piloten beim
//! Träger starten, Flugzeuge mit der Bordflak abwehren oder vor der ersten Landung mit dem Scharfschützengewehr von Deck aus
//! wirken. Auf Dauer bleibt niemand an Bord. Die Boote selbst führt `ferry`.

use super::bots::{Foe, Mode};
use super::goals::Goal;
use super::vehicles::{deck_flak, fixed_gun, CRUISER_LOOK, CRUISER_RELOAD, KIND_CRUISER, KIND_HELI, KIND_PLANE, KIND_TANK, LOB_FAR, LOB_NEAR};
use super::*;

/// So weit vom Steuerstand entfernt holt sich das Schiff noch einen Kapitän.
const HELM_RANGE: f32 = 60.0;
/// Erst ab so vielen Bots fahren zwei Kreuzer mit Kapitän, sonst fehlen die Leute am Strand.
const TWO_SHIPS: usize = 12;
/// So weit um ein offenes Ziel herum lohnt sich ein Schuss.
const SHELLED: f32 = 45.0;
/// Gegner in diesem Umkreis erwischt dieselbe Salve.
const SALVO: f32 = 9.0;
/// Die eigenen Leute sollen nicht im Qualm der eigenen Granaten stürmen.
const DANGER: f32 = 11.0;
/// Wer so kurz nach einem Schuss vom Schiff aus zu sehen ist, verrät seine Stellung.
const FLASH_SECS: f32 = 2.0;
/// So lange bleibt ein Kapitän ohne Aufgabe noch am Steuer.
const IDLE_CAPTAIN: f32 = 20.0;
/// So weit sieht und schießt ein Scharfschütze von Deck.
const DECK_RANGE: f32 = 250.0;
/// Einer von so vielen Bots gibt als Scharfschütze von Deck aus Feuerschutz, bis der Strand genommen ist.
const PER_MARKSMAN: usize = 8;
/// Danach steigt auch er ins Boot.
const MARKSMAN_IDLE: f32 = 45.0;
/// Höchstens einer von so vielen Bots steigt als Pilot auf dem Träger ein, und nur solange dort eine Maschine steht.
const PER_PILOT: usize = 8;
/// So lange führt ein Bot den Kreuzer, sobald an Land etwas gehalten wird; dann rückt er nach, und ein anderer übernimmt.
const WATCH_SECS: f32 = 90.0;
/// So lange übernimmt ein Abgelöster kein Steuer mehr.
const OFF_DUTY: f32 = 120.0;
/// Fliegt ein Gegner so nah, wird die Flak besetzt.
const AIR_ALARM: f32 = 260.0;
/// So nah muss er sein, damit dafür auch der Kapitän das Steuer verlässt.
const CLOSE_RAID: f32 = 150.0;
/// So weit schießen Bots mit der Flak.
pub(super) const FLAK_REACH: f32 = 190.0;
/// So lange bleiben sie nach dem letzten Flugzeug noch am Geschütz.
pub(super) const ALL_CLEAR: f32 = 8.0;
/// Auf so viele Bots kommt ein Schütze an der Bordflak.
const PER_GUNNER: usize = 8;
/// Streuung der Bots an der Bordflak (Bogenmaß).
const DECK_FLAK_SPREAD: f32 = 0.03;

impl World {
    /// Eigene Seite des Kreuzers, der Steuerstand frei und das Schiff an seinem Liegeplatz.
    pub(super) fn helm_free(&self, team: u8, k: usize) -> bool {
        let v = &self.vehicles[k];
        v.kind == KIND_CRUISER && v.alive && v.seats[0].is_none() && self.home_of(team, k)
            && self.vehicle_team(k).is_none_or(|t| t == team) && (v.pos.x - v.home.x).hypot(v.pos.z - v.home.z) <= 3.0
    }

    /// Liegt ein Ziel, das noch zu holen ist, in Reichweite der Geschütze?
    fn in_gun_range(&self, team: u8, k: usize) -> bool {
        (0..self.round.stages).any(|g| self.round.is_open(g) && !self.round.owns(team, g) && self.covers(k, g))
    }

    /// Reichen die Geschütze dieses Kreuzers bis zu Ziel `g`?
    pub(super) fn covers(&self, k: usize, g: usize) -> bool {
        let (at, o) = (self.vehicles[k].pos, &self.level.objectives[g]);
        (o.x - at.x).hypot(o.z - at.z) < LOB_FAR - o.radius
    }

    /// Kreuzer, die gerade einen Bot am Steuer brauchen. Menschen haben Vorrang: Steigt einer ein, fliegt der Bot raus.
    fn idle_helms(&self, team: u8) -> Vec<usize> {
        if !self.seaborne(team) || self.cfg.difficulty == DUMMY || self.target_bots(team) < 3 {
            return vec![];
        }
        let ships: Vec<usize> = (0..self.vehicles.len()).filter(|k| self.vehicles[*k].kind == KIND_CRUISER && self.home_of(team, *k)).collect();
        let served = ships.iter().filter(|k| self.vehicles[**k].seats[0].is_some() || self.heading_for(team, **k)).count();
        let most = if self.target_bots(team) >= TWO_SHIPS { 2 } else { 1 };
        ships.into_iter().filter(|k| self.helm_free(team, *k) && !self.heading_for(team, *k) && self.in_gun_range(team, *k))
            .take(most - served.min(most)).collect()
    }

    fn heading_for(&self, team: u8, k: usize) -> bool {
        self.soldiers.iter().any(|s| s.alive && s.team == team && s.vehicle.is_none() && s.bot.as_ref().is_some_and(|b| b.goal == Goal::Vehicle(k)))
    }

    /// Schickt einen Bot von Deck an jedes freie Steuer.
    pub fn order_captains(&mut self, team: u8) {
        for k in self.idle_helms(team) {
            self.call_to_ship(team, k, false);
        }
        for k in self.idle_deck_guns(team) {
            self.call_to_ship(team, k, true);
        }
    }

    /// Der nächste passende Bot an Deck geht zum Steuerstand; von dort aus verteilt sich die Besatzung.
    fn call_to_ship(&mut self, team: u8, k: usize, flak: bool) {
        let helm = self.vehicles[k].pos;
        let rank = |class: Class| match class { Class::Rifle => 0.0, Class::Engineer => 10.0, Class::Medic => 20.0, Class::Sniper => 30.0 };
        let captain = (0..self.soldiers.len()).filter(|i| {
            let s = &self.soldiers[*i];
            s.team == team && s.alive && s.vehicle.is_none() && !s.chute && self.at_sea(*i) && s.pos.sub(helm).len_xz() < HELM_RANGE
                && s.bot.as_ref().is_some_and(|b| matches!(b.goal, Goal::Muster | Goal::Ferry(_) | Goal::Position) && (flak || b.vehicle_retry <= 0.0 && b.off_duty <= 0.0))
                && self.nav.to_berth(k, s.pos).is_some()
        }).min_by(|a, b| {
            let far = |i: usize| self.soldiers[i].pos.sub(helm).len_xz() + rank(self.soldiers[i].class);
            far(*a).total_cmp(&far(*b))
        });
        if let Some(i) = captain {
            let guard = self.brain(i).spot.0;
            self.give_goal(i, Goal::Vehicle(k), guard);
        }
    }

    /// Flugzeuge und Hubschrauber des Gegners, die gerade fliegen, mit ihrem Abstand zu `at`; das nächste zuerst.
    fn raiders_above(&self, team: u8, at: V3, range: f32) -> Vec<usize> {
        let mut near: Vec<(f32, usize)> = (0..self.vehicles.len()).filter(|k| {
            let v = &self.vehicles[*k];
            matches!(v.kind, KIND_HELI | KIND_PLANE) && v.alive && self.vehicle_team(*k) == Some(enemy_of(team)) && self.airborne(*k)
        }).map(|k| (self.vehicles[k].aim_point().sub(at).len(), k)).filter(|(d, _)| *d < range).collect();
        near.sort_by(|a, b| a.0.total_cmp(&b.0));
        near.into_iter().map(|n| n.1).collect()
    }

    /// Lohnt es sich, die Flak des Fahrzeugs `k` zu besetzen? Nur solange ein Gegner fliegt, nie auf Verdacht.
    pub(super) fn air_raid(&self, team: u8, k: usize) -> bool {
        !self.raiders_above(team, self.vehicles[k].pos, AIR_ALARM).is_empty()
    }

    /// Was ein Flakschütze bei `gun` treffen kann, das nächste zuerst.
    pub(super) fn flak_targets(&self, team: u8, gun: V3) -> Vec<V3> {
        self.raiders_above(team, gun, FLAK_REACH).into_iter()
            .filter(|n| self.vehicles[*n].aim_point().sub(gun).len() < self.vehicle_seen_at_night(*n, FLAK_REACH))
            .map(|n| self.vehicles[n].aim_point()).filter(|p| self.level.line_of_sight(gun, *p) && !self.smoke_between(gun, *p)).collect()
    }

    /// Ist an Bord des Kreuzers `k` ein Geschütz frei, das gerade gebraucht wird?
    pub(super) fn deck_gun_free(&self, team: u8, k: usize) -> Option<usize> {
        let v = &self.vehicles[k];
        let ours = v.kind == KIND_CRUISER && v.alive && self.home_of(team, k) && self.vehicle_team(k).is_none_or(|t| t == team)
            && (v.pos.x - v.home.x).hypot(v.pos.z - v.home.z) <= 3.0;
        let threat = self.raiders_above(team, v.pos, AIR_ALARM).first().copied().filter(|_| ours)?;
        // Zuerst die Seite, von der er kommt: Sitz 1 backbord, Sitz 2 steuerbord.
        let to = self.vehicles[threat].pos;
        let port = wrap_angle(yaw_pitch_to(v.pos, to).0 - v.yaw) > 0.0;
        (if port { [1, 2] } else { [2, 1] }).into_iter().find(|n| v.seats[*n].is_none())
    }

    fn idle_deck_guns(&self, team: u8) -> Vec<usize> {
        if !self.seaborne(team) || self.cfg.difficulty == DUMMY || self.target_bots(team) < 3 {
            return vec![];
        }
        let most = (self.target_bots(team) / PER_GUNNER).max(1);
        let manned: usize = self.vehicles.iter().filter(|v| v.kind == KIND_CRUISER).map(|v| v.seats[1..].iter().flatten().count()).sum();
        let coming = (0..self.vehicles.len()).filter(|k| self.vehicles[*k].kind == KIND_CRUISER && self.heading_for(team, *k)).count();
        (0..self.vehicles.len()).filter(|k| self.deck_gun_free(team, *k).is_some() && !self.heading_for(team, *k))
            .take(most.saturating_sub(manned + coming)).collect()
    }

    /// Holt dieser Bot gerade eine Flak? Dann bleibt er nicht stehen, um mit dem Gewehr auf das Flugzeug zu schießen.
    pub(super) fn runs_to_flak(&self, i: usize) -> bool {
        matches!(self.brain(i).goal, Goal::Vehicle(k) if self.soldiers[i].vehicle.is_none() && matches!(self.vehicles[k].kind, KIND_CRUISER | vehicles::KIND_AA))
    }

    /// Ein Bot an der Bordflak: schießt auf Flugzeuge und verlässt das Geschütz, sobald keines mehr fliegt.
    pub(super) fn bot_deck_flak(&mut self, i: usize, k: usize, seat: usize) {
        let Some(n) = deck_flak(KIND_CRUISER, seat) else { return };
        let team = self.soldiers[i].team;
        let v = &self.vehicles[k];
        let gun = v.flat_world(vehicles::CRUISER_AA[n].add(v3(0.0, vehicles::CRUISER_AA_GUN_Y, 0.0)));
        let abeam = v.yaw + std::f32::consts::FRAC_PI_2 * if n == 0 { 1.0 } else { -1.0 };
        let (helm_open, other) = (v.seats[0].is_none(), 3 - seat);
        let other_open = v.seats[other].is_none();
        let targets = self.flak_targets(team, gun);
        let aims: Vec<(f32, f32)> = targets.iter().map(|p| yaw_pitch_to(gun, *p)).collect();
        let aim = aims.iter().copied().find(|(yaw, _)| wrap_angle(yaw - abeam).abs() < vehicles::CRUISER_AA_ARC);
        if aim.is_none() && !aims.is_empty() && other_open {
            return self.change_seat(i, other); // Er fliegt auf der anderen Seite.
        }
        let raid = self.air_raid(team, k);
        let reaction = tactics::skill(self.cfg.difficulty).reaction;
        let b = self.soldiers[i].bot.as_mut().unwrap();
        b.hold = if raid { 0.0 } else { b.hold + DT };
        b.reaction = if aim.is_none() { reaction } else { b.reaction - DT };
        let (ready, over) = (b.reaction <= 0.0, b.hold > ALL_CLEAR);
        if over {
            if helm_open && self.in_gun_range(team, k) && !self.heading_for(team, k) {
                let b = self.soldiers[i].bot.as_mut().unwrap();
                (b.hold, b.goal_t) = (0.0, 0.0);
                return self.change_seat(i, 0);
            }
            return self.leave_ship(i);
        }
        let (yaw, pitch) = aim.unwrap_or((abeam, 0.4));
        let fire = aim.is_some() && ready;
        (self.soldiers[i].yaw, self.soldiers[i].pitch) = (yaw, pitch);
        let shake = |w: &mut World| w.rng.range(-DECK_FLAK_SPREAD, DECK_FLAK_SPREAD);
        let (yaw, pitch) = (yaw + shake(self), pitch + shake(self));
        // Über den Anschlag hinaus schießt das Geschütz nicht.
        let yaw = abeam + wrap_angle(yaw - abeam).clamp(-vehicles::CRUISER_AA_ARC, vehicles::CRUISER_AA_ARC);
        self.crew_input(k, seat, if fire { BTN_FIRE } else { 0 }, yaw, pitch, false);
    }

    /// Der Dienst an Bord ist vorbei: gleich nach vorn, und sonst mit dem nächsten Boot an Land.
    fn leave_ship(&mut self, i: usize) {
        self.leave_helm(i, 0.0);
        if self.soldiers[i].vehicle.is_none() {
            self.soldiers[i].bot.as_mut().unwrap().off_duty = OFF_DUTY;
            self.join_the_front(i);
        }
    }

    /// Flugzeuge und Hubschrauber, die an der Basis auf einen Piloten warten.
    fn idle_aircraft(&self, team: u8) -> Vec<usize> {
        (0..self.level.vehicles.len()).filter(|k| {
            let v = &self.vehicles[*k];
            matches!(v.kind, KIND_HELI | KIND_PLANE) && self.vehicle_free(team, *k) && !self.heading_for(team, *k)
                && self.level.base(team).iter().any(|p| (p.x - v.pos.x).hypot(p.z - v.pos.z) < goals::BASE_VEHICLE_RANGE)
        }).collect()
    }

    fn may_fly(s: &Soldier) -> bool {
        !matches!(s.class, Class::Medic | Class::Sniper)
    }

    /// Hat die Seite eigene Leute an Land, steigt trotzdem einer auf See ein, wenn dort ein Steuer oder ein Cockpit frei ist.
    pub(super) fn duty_at_sea(&self, i: usize) -> Option<Vec<Spot>> {
        let team = self.soldiers[i].team;
        let decks = self.deck_spots(team);
        let nearest = |k: usize| {
            let at = self.vehicles[k].pos;
            decks.iter().copied().min_by(|a, b| (a.x - at.x).hypot(a.z - at.z).total_cmp(&(b.x - at.x).hypot(b.z - at.z))).map(|s| vec![s])
        };
        let waiting = |fit: &dyn Fn(&Soldier) -> bool| (0..self.soldiers.len()).filter(|n| {
            let s = &self.soldiers[*n];
            *n != i && s.team == team && s.alive && s.bot.is_some() && fit(s) && self.at_sea(*n) && !self.level.swims(s.pos)
        }).count();
        if let Some(k) = self.idle_helms(team).first() {
            if waiting(&|s| s.pos.sub(self.vehicles[*k].pos).len_xz() < HELM_RANGE) == 0 {
                return nearest(*k);
            }
        }
        if World::may_fly(&self.soldiers[i]) {
            let pilots = self.soldiers.iter().filter(|s| s.alive && s.team == team && s.bot.is_some())
                .filter(|s| s.vehicle.is_some_and(|(k, _)| matches!(self.vehicles[k].kind, KIND_HELI | KIND_PLANE))).count() + waiting(&World::may_fly);
            if let Some(k) = self.idle_aircraft(team).first().filter(|_| pilots < (self.target_bots(team) / PER_PILOT).max(1)) {
                return nearest(*k);
            }
        }
        None
    }

    /// Eroberte Ziele ohne Gegner in der Nähe, das vorderste zuerst: Von dort geht es weiter, nicht wieder vom Schiff.
    pub(super) fn bridgeheads(&self, team: u8, target: Option<usize>) -> Vec<Spot> {
        let near = |x: f32, z: f32, r: f32| self.soldiers.iter().any(|s| s.team != team && s.alive && (s.pos.x - x).hypot(s.pos.z - z) < r);
        let far = |k: usize| target.map_or(0.0, |t| {
            let (a, b) = (&self.level.objectives[k], &self.level.objectives[t]);
            (a.x - b.x).hypot(a.z - b.z)
        });
        self.rally_groups(team).into_iter().filter_map(|(id, spots)| {
            let k = (0..self.round.stages).find(|k| self.goal_spawn_of(team, *k) == id)?;
            // Auf dem eigenen Posten gehört der Platz schon jemandem; einer ohne Gegner vor der Nase genügt.
            let quiet: Vec<Spot> = spots.into_iter().filter(|p| !near(p.x, p.z, 20.0)).collect();
            (!quiet.is_empty()).then_some((far(k), quiet))
        }).min_by(|a, b| a.0.total_cmp(&b.0)).map(|g| g.1).unwrap_or_default()
    }

    /// Ein Mensch will auf einen Platz des Kreuzers, auf dem ein Bot sitzt: Der Bot macht Platz und wartet an Deck auf ein Boot.
    pub(super) fn relieve_bot(&mut self, k: usize, seat: usize) {
        if self.vehicles[k].kind != KIND_CRUISER {
            return;
        }
        let Some(i) = self.vehicles[k].seats.get(seat).copied().flatten().and_then(|id| self.index_of(id)).filter(|i| self.soldiers[*i].bot.is_some()) else { return };
        self.leave_helm(i, 45.0);
    }

    fn leave_helm(&mut self, i: usize, pause: f32) {
        if self.exit_vehicle(i) {
            self.soldiers[i].bot.as_mut().unwrap().vehicle_retry = pause;
            self.go_home(i);
        }
    }

    /// Gegner, von denen der Kapitän weiß: gemeldet, im Gefecht mit eigenen Leuten oder am Mündungsfeuer vom Schiff aus zu sehen.
    fn shelling_targets(&self, team: u8, k: usize) -> Vec<(V3, f32)> {
        let bridge = self.vehicles[k].pos.add(v3(0.0, vehicles::CRUISER_EYE, 0.0));
        let fought: Vec<Foe> = self.soldiers.iter().filter(|s| s.alive && s.team == team).filter_map(|s| s.bot.as_ref())
            .filter(|b| b.mode == Mode::Combat && b.unseen_t < 1.0).filter_map(|b| b.foe).collect();
        let open: Vec<&Objective> = (0..self.round.stages).filter(|g| self.round.is_open(*g) && !self.round.owns(team, *g)).map(|g| &self.level.objectives[g]).collect();
        let close = |p: V3| open.iter().any(|o| (o.x - p.x).hypot(o.z - p.z) < o.radius + SHELLED);
        let mut found = vec![];
        for s in self.soldiers.iter().filter(|s| s.alive && s.team != team && !self.sheltered(s) && close(s.pos)) {
            let ride = s.vehicle.map(|(v, _)| (v, self.vehicles[v].kind));
            if ride.is_some_and(|(_, kind)| matches!(kind, KIND_HELI | KIND_PLANE | vehicles::KIND_TRANSPORT)) {
                continue;
            }
            let known = s.spotted || fought.contains(&Foe::Soldier(s.id)) || ride.is_some_and(|(v, _)| fought.contains(&Foe::Vehicle(v)))
                || s.fired_t < FLASH_SECS && !s.fired_quiet && self.level.line_of_sight(bridge, s.chest());
            if known {
                found.push((s.pos, match ride { Some((_, KIND_TANK)) => 3.0, Some((_, kind)) if fixed_gun(kind) => 2.0, _ => 1.0 }));
            }
        }
        found
    }

    /// Worauf die nächste Salve geht: dorthin, wo sie die meisten erwischt; kennt er keinen, auf einen Posten am Ziel.
    fn pick_salvo(&mut self, team: u8, k: usize) -> Option<V3> {
        let ship = self.vehicles[k].pos;
        let reach = |p: V3| (LOB_NEAR + 5.0..LOB_FAR - 5.0).contains(&p.sub(ship).len_xz());
        let friends: Vec<V3> = self.soldiers.iter().filter(|s| s.alive && s.team == team).map(|s| s.pos).collect();
        let clear = |p: V3| friends.iter().all(|f| f.sub(p).len_xz() > DANGER);
        let known = self.shelling_targets(team, k);
        let worth = |at: V3| known.iter().filter(|(p, _)| p.sub(at).len_xz() < SALVO).map(|(_, w)| w).sum::<f32>();
        let best = known.iter().map(|(p, _)| *p).filter(|p| reach(*p) && clear(*p)).max_by(|a, b| worth(*a).total_cmp(&worth(*b)));
        if best.is_some() {
            return best;
        }
        let posts: Vec<V3> = self.level.guards.iter().filter(|g| self.round.is_open(g.stage) && !self.round.owns(team, g.stage) && !self.level.underground(g.x, g.z))
            .map(|g| v3(g.x, g.y, g.z)).filter(|p| reach(*p) && clear(*p)).collect();
        (!posts.is_empty()).then(|| posts[self.rng.next_u64() as usize % posts.len()])
    }

    /// Ein Bot am Steuer: bleibt am Liegeplatz und schießt im Bogen auf das Ufer.
    pub(super) fn bot_command(&mut self, i: usize, k: usize) {
        let team = self.soldiers[i].team;
        let (at, loaded) = (self.vehicles[k].pos, self.vehicles[k].cooldown);
        // Greift ein Flugzeug das Schiff an und ist kein anderer da, geht er selbst an die Flak.
        let alone = self.vehicles[k].seats[1..].iter().all(|s| s.is_none()) && !self.heading_for(team, k);
        if alone && !self.raiders_above(team, at, CLOSE_RAID).is_empty() {
            if let Some(seat) = self.deck_gun_free(team, k) {
                self.soldiers[i].bot.as_mut().unwrap().hold = 0.0;
                return self.change_seat(i, seat);
            }
        }
        if self.brain(i).goal_t > WATCH_SECS && self.round.count(team) > 0 {
            return self.leave_ship(i);
        }
        if !self.in_gun_range(team, k) {
            let b = self.soldiers[i].bot.as_mut().unwrap();
            b.salvo = None;
            b.hold += DT;
            if b.hold > IDLE_CAPTAIN {
                self.leave_ship(i);
            }
            return;
        }
        let (aim_error, pause) = tactics::gunnery(self.cfg.difficulty);
        let b = self.soldiers[i].bot.as_mut().unwrap();
        b.hold = 0.0;
        b.pause -= DT;
        if loaded > CRUISER_RELOAD - 2.0 * DT {
            // Eben gefeuert.
            b.salvo = None;
            b.pause = CRUISER_RELOAD - 2.0 + pause;
        }
        if b.salvo.is_none() && b.pause <= 0.0 {
            b.pause = 1.0;
            if let Some(p) = self.pick_salvo(team, k) {
                let (off, around) = (aim_error * self.rng.unit().sqrt(), self.rng.range(0.0, std::f32::consts::TAU));
                let b = self.soldiers[i].bot.as_mut().unwrap();
                b.salvo = Some(p.add(v3(around.cos() * off, 0.0, around.sin() * off)));
                b.pause = 6.0; // So lange dürfen die Türme drehen, dann sucht er ein neues Ziel.
            }
        } else if self.brain(i).pause <= 0.0 {
            self.soldiers[i].bot.as_mut().unwrap().salvo = None;
        }
        let Some(p) = self.brain(i).salvo else {
            let (aim, pitch) = (self.vehicles[k].aim_yaw, self.soldiers[i].pitch);
            return self.drive_input(k, BTN_UP, aim, pitch, false);
        };
        let far = p.sub(at).len_xz().clamp(LOB_NEAR, LOB_FAR);
        let pitch = CRUISER_LOOK.0 + (far - LOB_NEAR) / (LOB_FAR - LOB_NEAR) * (CRUISER_LOOK.1 - CRUISER_LOOK.0);
        let aim = yaw_pitch_to(at, v3(p.x, at.y, p.z)).0;
        self.drive_input(k, BTN_UP, aim, pitch, loaded <= 0.0);
        let s = &mut self.soldiers[i];
        (s.yaw, s.pitch) = (aim, pitch);
    }

    /// Scharfschütze der Landungstruppe, der an Deck steht und von dort ein offenes Ziel erreicht.
    pub(super) fn deck_marksman(&self, i: usize) -> bool {
        let s = &self.soldiers[i];
        if s.class != Class::Sniper || s.bot.is_none() || s.vehicle.is_some() || self.cfg.difficulty == DUMMY || !self.at_sea(i) || self.level.swims(s.pos) {
            return false;
        }
        (0..self.round.stages).any(|g| {
            let o = &self.level.objectives[g];
            self.round.is_open(g) && !self.round.owns(s.team, g) && (o.x - s.pos.x).hypot(o.z - s.pos.z) < DECK_RANGE
        })
    }

    /// Bleibt dieser Bot an Deck, statt ins Boot zu steigen? Nur wenige, nur kurz und nur, bis der Strand genommen ist.
    pub(super) fn stays_on_deck(&self, i: usize) -> bool {
        self.deck_marksman(i) && self.round.count(self.soldiers[i].team) == 0 && self.brain(i).goal_t < MARKSMAN_IDLE && {
            let team = self.soldiers[i].team;
            (0..i).filter(|n| self.soldiers[*n].team == team && self.soldiers[*n].alive && self.deck_marksman(*n)).count() < (self.target_bots(team) / PER_MARKSMAN).max(1)
        }
    }

    /// Sicht und Schussweite eines Bots mit Gewehr: von Deck aus mit Zielfernrohr bis zum Ufer.
    pub(super) fn long_sight(&self, i: usize) -> f32 {
        if self.deck_marksman(i) { DECK_RANGE } else { senses::LONG_RANGE }
    }

    /// Bringt einen, der an Deck nichts mehr zu tun hat, zum vordersten eigenen Ziel. Nicht, solange ihn jemand dabei sähe.
    pub(super) fn join_the_front(&mut self, i: usize) -> bool {
        let (team, chest) = (self.soldiers[i].team, self.soldiers[i].chest());
        if self.cfg.difficulty == DUMMY || !self.at_sea(i) || self.stays_on_deck(i) {
            return false;
        }
        let spots = self.bridgeheads(team, self.raid_targets(team).first().copied());
        let Some(spot) = spots.get(i % spots.len().max(1)).copied() else { return false };
        let (x, z) = self.room_at(spot);
        let at = v3(x, self.level.floor_at(x, z, spot.y), z);
        let seen = self.soldiers.iter().filter(|s| s.human.is_some() && s.alive)
            .any(|s| [chest, at.add(v3(0.0, 1.2, 0.0))].iter().any(|p| p.sub(s.pos).len() < 250.0 && self.level.line_of_sight(s.head(), *p)));
        if seen {
            return false;
        }
        self.put_down(i, at, false);
        self.muster(i);
        true
    }
}
