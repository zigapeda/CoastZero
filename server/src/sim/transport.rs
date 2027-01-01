//! Transportflugzeug der Angreifer (Map Bunker): Es kreist unverwundbar über dem Ziel und ist ein Einstiegspunkt, der sich
//! bewegt. Zwei Bordschützen stehen an den Türen auf der Innenseite der Kurve, die übrigen Plätze sind Springer.
//! Gegenstücke im Client: TRANSPORT_* in client/scripts/game.gd und client/scripts/transport.gd.

use super::vehicles::{self, DeckFlak, KIND_TRANSPORT};
use super::*;

/// Flugbahn: liegende Ellipse gegen den Uhrzeigersinn (von oben gesehen), Halbachsen in x und z. Der Startplatz der Map
/// ist ihr nördlichster Punkt.
pub const ROUTE: (f32, f32) = (150.0, 120.0);
pub const ALTITUDE: f32 = 96.0;
pub const CRUISE: f32 = 25.0;
/// In der Kurve liegt es leicht auf der Innenseite, so sehen beide Schützen nach unten.
const LEAN: f32 = 0.16;
/// Plätze ab hier sind Springer, davor die Bordschützen.
pub const CABIN: usize = 2;
/// Türgeschütze links, in Fahrzeugkoordinaten: Hier steht das Geschütz auf dem Kabinenboden.
pub const DOORS: [V3; 2] = [v3(-1.45, 0.5, -3.5), v3(-1.45, 0.5, 4.0)];
pub const DOOR_GUN_Y: f32 = 1.1;
pub const DOOR_BACK: f32 = 0.8;
pub const DOOR_ARC: f32 = 1.15;
pub const DOOR_PITCH: (f32, f32) = (-1.3, 0.3);
/// Bots springen, wenn das Flugzeug ihrem Ziel so nah ist, sonst am nächsten Punkt der Bahn oder spätestens nach einer Runde.
const JUMP_NEAR: f32 = 45.0;
const JUMP_FAR: f32 = 150.0;
const JUMP_LAST: f32 = 40.0;
/// Jeder wievielte nachrückende Bot aus dem Flugzeug kommt, und wie lange einer am Geschütz bleibt.
const BY_AIR: u64 = 3;
const GUN_SHIFT: f32 = 75.0;

/// Ort und Flugrichtung an der Stelle `lap` (Bogenmaß ab dem nördlichsten Punkt) der Bahn um `centre`.
fn on_route(centre: (f32, f32), lap: f32) -> (V3, f32, f32) {
    let (s, c) = lap.sin_cos();
    let (dx, dz) = (-ROUTE.0 * c, ROUTE.1 * s);
    (v3(centre.0 - ROUTE.0 * s, ALTITUDE, centre.1 - ROUTE.1 * c), (-dx).atan2(-dz), dx.hypot(dz))
}

impl World {
    /// Das Transportflugzeug, sofern die Map eins hat.
    pub fn transport(&self) -> Option<usize> {
        self.vehicles.iter().position(|v| v.kind == KIND_TRANSPORT)
    }

    /// Steht jemand an einem Türgeschütz? Er ist treffbar, obwohl das Flugzeug selbst nichts abbekommt.
    pub(super) fn door_gunner(&self, s: &Soldier) -> bool {
        s.vehicle.is_some_and(|(k, seat)| seat < CABIN && self.vehicles[k].kind == KIND_TRANSPORT)
    }

    pub(super) fn step_transport(&mut self, k: usize) {
        let v = &mut self.vehicles[k];
        let centre = (v.home.x, v.home.z + ROUTE.1);
        let pace = on_route(centre, v.lap).2;
        v.lap = (v.lap + CRUISE / pace * DT) % std::f32::consts::TAU;
        let (pos, yaw, _) = on_route(centre, v.lap);
        v.vel = pos.sub(v.pos).scale(1.0 / DT);
        (v.pos, v.yaw, v.roll, v.speed) = (pos, yaw, LEAN, CRUISE);
        for n in 0..DOORS.len() {
            self.fire_deck_flak(k, n);
        }
        self.carry_crew(k);
    }

    /// Setzt einen Eingestiegenen in die Kabine. Ist sie voll, springt er gleich unter dem Flugzeug ab.
    pub(super) fn ride_transport(&mut self, i: usize, k: usize) {
        let (id, team, yaw) = (self.soldiers[i].id, self.soldiers[i].team, self.vehicles[k].yaw);
        self.soldiers[i].yaw = yaw;
        let seats = &self.vehicles[k].seats;
        match (CABIN..seats.len()).find(|n| seats[*n].is_none()) {
            Some(seat) => {
                self.vehicles[k].seats[seat] = Some(id);
                self.vehicles[k].crew_side = Some(team);
                self.settle(i, k, seat);
                self.carry_crew(k);
                self.soldiers[i].history = [self.soldiers[i].pos; HISTORY];
            }
            None => {
                let at = self.jump_spot(k, self.soldiers[i].bot.is_some()).unwrap_or(self.vehicles[k].pos);
                self.put_down(i, at, true);
            }
        }
    }

    /// Soll dieser nachrückende Bot im Flugzeug beginnen?
    pub(super) fn bot_by_air(&mut self, i: usize) -> Option<usize> {
        let team = self.soldiers[i].team;
        let k = self.transport().filter(|k| self.round.attacks(team) && self.home_of(team, *k))?;
        let room = self.vehicles[k].seats[CABIN..].iter().any(|s| s.is_none());
        (room && self.rng.next_u64() % BY_AIR == 0).then_some(k)
    }

    /// Ein Bot im Flugzeug: Springer warten auf ihr Ziel, ein freies Geschütz übernimmt, wer als Zweiter in der Kabine sitzt.
    pub(super) fn bot_in_transport(&mut self, i: usize, k: usize, seat: usize) {
        if let Some(n) = vehicles::deck_flak(KIND_TRANSPORT, seat) {
            return self.man_door_gun(i, k, n);
        }
        let (id, team) = (self.soldiers[i].id, self.soldiers[i].team);
        let waited = self.brain(i).goal_t;
        let free = (0..CABIN).find(|n| self.vehicles[k].seats[*n].is_none());
        if let Some(gun) = free.filter(|_| id % 4 == 0 && waited < 1.0) {
            return self.change_seat(i, gun);
        }
        let v = &self.vehicles[k];
        let (pos, vel, heading) = (v.pos, v.vel, v.yaw);
        self.soldiers[i].yaw = heading;
        self.soldiers[i].pitch = 0.0;
        let targets = self.raid_targets(team);
        let stage = targets.get(id as usize % targets.len().max(1)).copied().unwrap_or(self.brain(i).stage);
        let o = &self.level.objectives[stage];
        let (dx, dz) = (o.x - pos.x, o.z - pos.z);
        let d = dx.hypot(dz);
        let passing = dx * vel.x + dz * vel.z <= 0.0;
        // Einer nach dem anderen, sonst fielen alle auf denselben Fleck.
        let turn = (self.tick + id as u32) % 8 == 0;
        if turn && (d < JUMP_NEAR || passing && d < JUMP_FAR || waited > JUMP_LAST) {
            self.exit_vehicle(i);
        }
    }

    fn man_door_gun(&mut self, i: usize, k: usize, n: usize) {
        let b = self.soldiers[i].bot.as_mut().unwrap();
        b.reaction -= DT;
        b.pause -= DT;
        if b.goal_t > GUN_SHIFT {
            self.vehicles[k].flak[n] = DeckFlak::default();
            self.exit_vehicle(i);
            return;
        }
        let origin = self.vehicles[k].door_pivot(n);
        let (b, team) = (self.brain(i), self.soldiers[i].team);
        let target = b.foe.filter(|_| b.unseen_t == 0.0).and_then(|f| self.foe_in_sight(team, origin, f));
        let ready = b.reaction <= 0.0 && b.pause <= 0.0;
        let abeam = self.vehicles[k].yaw + std::f32::consts::FRAC_PI_2;
        let (yaw, pitch) = target.map_or((abeam, -0.7), |p| yaw_pitch_to(origin, p));
        // Aus der Luft und in der Kurve streut ein Bot deutlich mehr als am Boden.
        let (yaw, pitch) = (yaw + self.rng.range(-0.03, 0.03), pitch + self.rng.range(-0.03, 0.03));
        let fire = target.is_some() && ready && wrap_angle(yaw - abeam).abs() < DOOR_ARC && (DOOR_PITCH.0..DOOR_PITCH.1).contains(&pitch);
        if fire {
            let pause = self.rng.range(0.8, 1.6);
            let b = self.soldiers[i].bot.as_mut().unwrap();
            if b.burst == 0 {
                b.burst = 30;
            }
            b.burst -= 1;
            b.pause = if b.burst == 0 { pause } else { 0.0 };
        }
        (self.soldiers[i].yaw, self.soldiers[i].pitch) = (yaw, pitch);
        self.crew_input(k, n, if fire { BTN_FIRE } else { 0 }, yaw, pitch, false);
    }
}
