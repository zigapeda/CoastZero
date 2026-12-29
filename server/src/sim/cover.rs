//! Haltung der Bots: ducken und hinlegen, hinter Deckung verschwinden, zum Schießen wieder auftauchen.

use super::bots::Mode;
use super::goals::Goal;
use super::routes::Style;
use super::*;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Pose {
    Stand,
    Crouch,
    Prone,
}

impl Pose {
    fn eye(self) -> f32 {
        EYE - match self { Pose::Stand => 0.0, Pose::Crouch => CROUCH_DROP, Pose::Prone => PRONE_DROP }
    }

    /// Höhe der Körpermitte.
    fn chest(self) -> f32 {
        match self { Pose::Stand => 1.1, Pose::Crouch => 0.75, Pose::Prone => 0.3 }
    }
}

/// Unter dieser Gesundheit sucht ein Bot Deckung, sonst nur zum Nachladen.
const HURT: f32 = 55.0;
/// So weit läuft er dafür höchstens.
const COVER_RANGE: f32 = 7.0;
/// Pause zwischen zwei Gängen in Deckung und wie lange er dort bleibt.
const COVER_EVERY: f32 = 9.0;
const COVER_STAY: f32 = 4.0;
/// Ab diesem Abstand schießt, wer nicht vorrückt, geduckt; Scharfschützen legen sich weiter weg hin.
const DUCK_RANGE: f32 = 12.0;
const LIE_RANGE: f32 = 32.0;

impl World {
    pub fn set_pose(&mut self, i: usize, pose: Pose) {
        let wet = self.soldiers[i].pos.y <= self.level.water(self.soldiers[i].pos.x, self.soldiers[i].pos.z) + PRONE_MIN;
        let s = &mut self.soldiers[i];
        s.prone = pose == Pose::Prone && !wet;
        s.crouching = pose == Pose::Crouch || pose == Pose::Prone && wet;
    }

    /// Sieht man aus dieser Haltung den Punkt?
    fn sees_from(&self, at: V3, pose: Pose, point: V3) -> bool {
        self.level.line_of_sight(at.add(v3(0.0, pose.eye(), 0.0)), point)
    }

    /// Verdeckt diese Haltung den Bot vor jemandem, dessen Körpermitte bei `point` liegt?
    fn hidden(&self, at: V3, pose: Pose, point: V3) -> bool {
        !self.level.line_of_sight(point.add(v3(0.0, 0.4, 0.0)), at.add(v3(0.0, pose.chest(), 0.0)))
    }

    /// Haltung im Gefecht, im Takt der Wahrnehmung: Geschossen wird auf `point`, in Deckung geht er vor `threat`.
    /// `moving`: Er rückt gerade vor.
    pub fn combat_pose(&mut self, i: usize, point: V3, threat: V3, moving: bool) {
        if self.cfg.difficulty == DUMMY {
            return;
        }
        let s = &self.soldiers[i];
        let b = s.bot.as_ref().unwrap();
        let far = point.sub(s.pos).len_xz();
        let resting = s.reload_t > 0.3 || b.pause > 0.45 || b.cover.is_some() && s.hp < HURT;
        let pose = if moving {
            Pose::Stand
        } else if resting {
            // Was am wenigsten Umstände macht: ducken, notfalls hinlegen, sonst die Haltung zum Schießen.
            [Pose::Crouch, Pose::Prone].into_iter().find(|p| self.hidden(s.pos, *p, threat)).unwrap_or_else(|| self.firing_pose(i, point, far))
        } else {
            self.firing_pose(i, point, far)
        };
        self.set_pose(i, pose);
    }

    /// Die niedrigste sinnvolle Haltung, aus der er den Gegner noch trifft.
    fn firing_pose(&self, i: usize, point: V3, far: f32) -> Pose {
        let s = &self.soldiers[i];
        if s.class == Class::Sniper && far > LIE_RANGE && self.sees_from(s.pos, Pose::Prone, point) {
            Pose::Prone
        } else if far > DUCK_RANGE && self.sees_from(s.pos, Pose::Crouch, point) {
            Pose::Crouch
        } else {
            Pose::Stand
        }
    }

    /// Verwundet oder beim Nachladen ein Platz in der Nähe, an dem Ducken vor dem Gegner verbirgt.
    pub fn seek_cover(&mut self, i: usize, point: V3) {
        let s = &self.soldiers[i];
        let b = s.bot.as_ref().unwrap();
        if self.cfg.difficulty == DUMMY || b.storm || b.cover_t > 0.0 || b.cover.is_some() || !(s.hp < HURT || s.reload_t > 0.8) {
            return;
        }
        let pos = s.pos;
        let low = |at: V3| self.hidden(at, Pose::Crouch, point);
        // Schon hier geschützt: `combat_pose` genügt.
        let spot = if low(pos) { None } else {
            let ring = |r: f32| (0..8).map(move |a| a as f32 * std::f32::consts::TAU / 8.0).map(move |a| (a.sin() * r, a.cos() * r));
            [2.0, 4.0, COVER_RANGE].into_iter().flat_map(ring).map(|(dx, dz)| (pos.x + dx, pos.z + dz)).find(|(x, z)| {
                let Some(y) = self.reach_on_foot(pos, *x, *z) else { return false };
                low(v3(*x, y, *z))
            })
        };
        let b = self.soldiers[i].bot.as_mut().unwrap();
        // Ein vergeblicher Blick in die Runde kostet Zeit, also nicht gleich wieder.
        b.cover_t = if spot.is_some() { COVER_EVERY } else { 3.0 };
        b.cover = spot.map(|at| (at, COVER_STAY));
    }

    /// Höhe am Ziel, wenn es geradeaus zu Fuß dorthin geht und man von dort auch wieder wegkommt.
    fn reach_on_foot(&self, from: V3, x: f32, z: f32) -> Option<f32> {
        if !self.level.solids.boxes.is_empty() {
            return self.level.walk_clear(from, x, z).filter(|y| self.nav.has_node(v3(x, *y, z)));
        }
        let y = self.level.height(x, z);
        (self.bot_path_clear(from, x, z) && (y - from.y).abs() < 2.0 && self.nav.node(v3(x, y, z)).is_some()).then_some(y)
    }

    /// Haltung ohne Gegner: am Posten und beim Lauern geduckt oder liegend, wenn der Blick nach vorn frei bleibt.
    pub fn resting_pose(&mut self, i: usize) {
        let s = &self.soldiers[i];
        let b = s.bot.as_ref().unwrap();
        if self.cfg.difficulty == DUMMY || s.vehicle.is_some() || s.chute {
            return;
        }
        let waits = b.mode == Mode::Move && self.holds_back(i);
        let pose = if b.using.is_some() || b.job.is_some() || !(b.mode == Mode::Guard || waits) || b.goal == Goal::Muster {
            Pose::Stand
        } else if waits {
            if b.arrived && self.plan_of(i).is_some_and(|p| p.style != Style::Front) { Pose::Crouch } else { Pose::Stand }
        } else {
            let ahead = |pose: Pose| {
                let eye = s.pos.add(v3(0.0, pose.eye(), 0.0));
                self.level.raycast(eye, dir_from(self.level.guards[b.spot.0].yaw, 0.0), 14.0) >= 14.0
            };
            if s.class == Class::Sniper && ahead(Pose::Prone) {
                Pose::Prone
            } else if s.id % 2 == 0 && ahead(Pose::Crouch) {
                Pose::Crouch
            } else {
                Pose::Stand
            }
        };
        self.set_pose(i, pose);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::rotation::{Stop, Weather};

    /// Ein Bot hinter einer niedrigen Deckung und ein Gegner davor: stehend sichtbar, geduckt nicht.
    fn behind_sandbags() -> (World, V3) {
        let map = crate::level::MAPS.iter().position(|m| m.id == "flusstal").unwrap();
        let mut w = World::new(Config { players: 2, team_one: 0, difficulty: NORMAL, rotation: vec![Stop { map, back: false, both: false, night: false, weather: Weather::Clear }], ..Config::default() });
        let i = w.soldiers.iter().position(|s| s.bot.is_some()).unwrap();
        w.soldiers.swap(0, i);
        let spots: Vec<(V3, V3)> = w.level.blocks.iter().filter(|b| b.vault).flat_map(|b| {
            let mid = b.min.add(b.max).scale(0.5);
            let (hx, hz) = ((b.max.x - b.min.x) / 2.0 + 0.6, (b.max.z - b.min.z) / 2.0 + 0.6);
            [(hx, 0.0), (-hx, 0.0), (0.0, hz), (0.0, -hz)].map(|(dx, dz)| {
                let ground = |x: f32, z: f32| v3(x, w.level.height(x, z), z);
                let n = dx.hypot(dz);
                (ground(mid.x + dx, mid.z + dz), ground(mid.x - dx / n * 22.0, mid.z - dz / n * 22.0))
            })
        }).collect();
        let (at, foe) = spots.into_iter().find(|(at, foe)| {
            let chest = foe.add(v3(0.0, 1.1, 0.0));
            w.sees_from(*at, Pose::Stand, chest) && !w.hidden(*at, Pose::Stand, chest) && w.hidden(*at, Pose::Crouch, chest)
        }).expect("keine Deckung auf der Map");
        w.soldiers[0].pos = at;
        w.soldiers[0].class = Class::Rifle;
        (w, foe.add(v3(0.0, 1.1, 0.0)))
    }

    #[test]
    fn bots_duck_to_reload_and_come_up_to_shoot() {
        let (mut w, foe) = behind_sandbags();
        w.soldiers[0].reload_t = 1.5;
        w.combat_pose(0, foe, foe, false);
        assert!(w.soldiers[0].crouching || w.soldiers[0].prone, "beim Nachladen in Deckung");
        w.soldiers[0].reload_t = 0.0;
        w.soldiers[0].bot.as_mut().unwrap().pause = 0.0;
        w.combat_pose(0, foe, foe, false);
        let s = &w.soldiers[0];
        let pose = if s.prone { Pose::Prone } else if s.crouching { Pose::Crouch } else { Pose::Stand };
        assert!(w.sees_from(s.pos, pose, foe), "aus {pose:?} sieht er den Gegner nicht");
        // Dummys bleiben stehen, an ihnen wird geübt.
        w.cfg.difficulty = DUMMY;
        w.set_pose(0, Pose::Stand);
        w.soldiers[0].reload_t = 1.5;
        w.combat_pose(0, foe, foe, false);
        assert!(!w.soldiers[0].crouching && !w.soldiers[0].prone);
    }

    #[test]
    fn a_wounded_bot_walks_behind_cover() {
        let (mut w, foe) = behind_sandbags();
        let safe = w.soldiers[0].pos;
        // Drei Meter neben der Deckung, im Freien.
        let away = (0..16).map(|a| a as f32 * std::f32::consts::TAU / 16.0).map(|a| (safe.x + a.sin() * 3.0, safe.z + a.cos() * 3.0))
            .map(|(x, z)| v3(x, w.level.height(x, z), z))
            .find(|p| !w.hidden(*p, Pose::Crouch, foe) && !w.level.overlaps_block(p.x, p.z, 0.5)).expect("kein offener Platz");
        w.soldiers[0].pos = away;
        w.seek_cover(0, foe);
        assert!(w.soldiers[0].bot.as_ref().unwrap().cover.is_none(), "gesund und geladen bleibt er");
        w.soldiers[0].hp = HURT - 10.0;
        w.seek_cover(0, foe);
        let ((x, z), _) = w.soldiers[0].bot.as_ref().unwrap().cover.expect("verwundet sucht er Deckung");
        let spot = v3(x, w.level.height(x, z), z);
        assert!(w.hidden(spot, Pose::Crouch, foe) && spot.sub(away).len_xz() <= COVER_RANGE + 0.1);
    }
}
