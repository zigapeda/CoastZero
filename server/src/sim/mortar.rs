//! Mörser des Scharfschützen: steiler Bogenschuss über die Zielkarte, auf die der Spieler von oben sieht.
//! Gegenstück: `update_mortar` in client/scripts/naval.gd

use super::vehicles::{lob_aim, CRUISER_LOOK, CRUISER_SPREAD, NAVAL_FALL};
use super::*;

/// Kürzeste und weiteste Entfernung; die Blickhöhe wählt dazwischen wie beim Bogenschuss des Kreuzers.
pub const MORTAR_NEAR: f32 = 20.0;
pub const MORTAR_FAR: f32 = 150.0;
/// Feste Erhöhung (rad): Die Granate kommt steil herunter, auch hinter Häusern und Hügeln.
const MORTAR_LIFT: f32 = 1.1;
/// Höhe der Mündung über den Füßen.
const MORTAR_Y: f32 = 1.0;
/// Schlägt sie schon so nah ein, ist über dem Schützen kein freier Himmel.
const MORTAR_SAFE: f32 = 10.0;
pub const MORTAR_RELOAD: f32 = 2.5;
const MORTAR_RADIUS: f32 = 5.5;
const MORTAR_DAMAGE: f32 = 130.0;
/// Kein Schiff, über das die Granate hinwegginge.
const NO_SHIP: usize = usize::MAX;
pub const SHOT_MORTAR: u8 = 5;

impl World {
    /// Schießt dorthin, wo die Zielkarte hinzeigt. false, wenn es nicht geht: im Laufen, im Wasser, ohne freien Himmel
    /// oder ins gegnerische HQ.
    pub(super) fn fire_mortar(&mut self, i: usize) -> bool {
        let s = &self.soldiers[i];
        if s.buttons & (BTN_FWD | BTN_BACK | BTN_LEFT | BTN_RIGHT) != 0 || s.vy != 0.0 || self.level.swims(s.pos) {
            return false;
        }
        let (id, team, from) = (s.id, s.team, s.pos.add(v3(0.0, MORTAR_Y, 0.0)));
        let share = (s.pitch.clamp(CRUISER_LOOK.0, CRUISER_LOOK.1) - CRUISER_LOOK.0) / (CRUISER_LOOK.1 - CRUISER_LOOK.0);
        let over = from.add(dir_from(s.yaw, 0.0).scale(MORTAR_NEAR + share * (MORTAR_FAR - MORTAR_NEAR)));
        let flight = |w: &World, x: f32, z: f32| {
            let (yaw, up, speed) = lob_aim(from, v3(x, w.level.top_below(x, z), z), MORTAR_LIFT);
            let dir = dir_from(yaw, up);
            (dir, speed, w.naval_impact(NO_SHIP, (id, team), from, dir, speed))
        };
        let (mut dir, mut speed, middle) = flight(self, over.x, over.z);
        if middle.sub(from).len_xz() < MORTAR_SAFE || self.hq_closed(team, over) || self.hq_closed(team, middle) {
            return false;
        }
        let spread = middle.sub(from).len_xz() * CRUISER_SPREAD;
        let (off, around) = (spread * self.rng.range(0.0, 1.0).sqrt(), self.rng.range(0.0, std::f32::consts::TAU));
        let (d, v, at) = flight(self, over.x + around.cos() * off, over.z + around.sin() * off);
        // Trüge eine Kante sie aus dem Kreis, fliegt sie genau auf die Mitte.
        if at.sub(middle).len_xz() <= spread && !self.hq_closed(team, at) {
            (dir, speed) = (d, v);
        }
        self.event(EV_SHOT, id, SHOT_MORTAR, from, middle);
        self.spawn_device(gear::DEV_MORTAR, id, from, dir.scale(speed).sub(v3(0.0, NAVAL_FALL * DT / 2.0, 0.0)));
        (self.soldiers[i].fired_t, self.soldiers[i].fired_quiet) = (0.0, false);
        true
    }

    /// Ein Takt einer Mörsergranate. false, wenn sie einschlägt.
    pub(super) fn step_mortar(&mut self, n: usize) -> bool {
        let d = &self.devices[n];
        let (owner, team, pos, vel, power) = (d.owner, d.team, d.pos, d.vel, d.power);
        let (len, dir) = (vel.len() * DT, vel.norm());
        let shot = combat::Shot { shooter: owner, team, origin: pos, dir, range: len, damage: MORTAR_DAMAGE, rewind: 0.0, vehicle_damage: MORTAR_DAMAGE, kind: combat::Damage::Blast };
        let water = if dir.y < 0.0 && pos.y > 0.0 { pos.y / -dir.y } else { f32::INFINITY };
        let stop = self.trace_except(&shot, NO_SHIP).1.min(water);
        if stop < len || d.age > 20.0 {
            let center = pos.add(dir.scale((stop.min(len) - 0.3).max(0.0)));
            if !self.hq_closed(team, center) {
                self.explode(center, MORTAR_RADIUS, MORTAR_DAMAGE * power, team, owner, None);
            }
            return false;
        }
        let d = &mut self.devices[n];
        d.pos = pos.add(dir.scale(len));
        d.vel.y -= NAVAL_FALL * DT;
        true
    }
}
