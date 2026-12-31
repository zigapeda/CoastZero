//! Zielmarken: Wer Unterstützung braucht, markiert einen Ort; sehen können ihn der Rufer und die Verbündeten am
//! passenden Steuer (Flieger, Panzer oder Kreuzer). Bots beachten Marken nicht.

use super::*;
use crate::proto::Writer;

/// Wer die Marke sieht; Gegenstück: PING_* in client/scripts/pings.gd
pub const PING_AIR: u8 = 1;
pub const PING_TANK: u8 = 2;
pub const PING_CRUISER: u8 = 3;
/// So lange steht eine Marke, wenn ihr Rufer sie nicht versetzt.
pub const PING_SECS: f32 = 40.0;
/// Mindestabstand zwischen zwei Marken desselben Spielers.
const PING_PAUSE: f32 = 1.0;
/// Mehr Marken bekommt niemand auf einmal; die neuesten gehen vor.
const MOST: usize = 8;

#[derive(Clone, Copy, Debug)]
pub struct Ping {
    pub id: u8,
    pub kind: u8,
    pub owner: u8,
    pub team: u8,
    pub pos: V3,
    pub age: f32,
}

impl World {
    /// Setzt eine Marke; die vorige desselben Spielers mit derselben Art verschwindet.
    pub(super) fn place_ping(&mut self, i: usize, kind: u8, pos: V3) {
        let (owner, team) = (self.soldiers[i].id, self.soldiers[i].team);
        let l = &self.level;
        if !(PING_AIR..=PING_CRUISER).contains(&kind)
            || pos.x < l.xmin || pos.x > l.xmax || pos.z < l.zmin || pos.z > l.zmax
            || self.pings.iter().any(|p| p.owner == owner && p.age < PING_PAUSE)
        {
            return;
        }
        self.pings.retain(|p| p.owner != owner || p.kind != kind);
        self.next_ping = self.next_ping.wrapping_add(1);
        self.pings.push(Ping { id: self.next_ping, kind, owner, team, pos, age: 0.0 });
    }

    pub(super) fn step_pings(&mut self) {
        for p in &mut self.pings {
            p.age += DT;
        }
        self.pings.retain(|p| p.age < PING_SECS);
    }

    pub(super) fn forget_pings(&mut self, owner: u8) {
        self.pings.retain(|p| p.owner != owner);
    }

    /// Welche Marken jemanden angehen, solange er am Steuer sitzt.
    fn answers(&self, s: &Soldier) -> u8 {
        match s.vehicle.filter(|_| s.alive) {
            Some((v, 0)) => match self.vehicles[v].kind {
                vehicles::KIND_HELI | vehicles::KIND_PLANE => PING_AIR,
                vehicles::KIND_TANK => PING_TANK,
                vehicles::KIND_CRUISER => PING_CRUISER,
                _ => 0,
            },
            _ => 0,
        }
    }

    pub(super) fn write_pings(&self, i: usize, w: &mut Writer) {
        let me = &self.soldiers[i];
        let duty = self.answers(me);
        let seen: Vec<&Ping> = self.pings.iter().rev().filter(|p| p.team == me.team && (p.owner == me.id || p.kind == duty)).take(MOST).collect();
        w.u8(seen.len() as u8);
        for p in seen {
            w.u8(p.id);
            w.u8(p.kind);
            w.u8(p.owner);
            w.u8((PING_SECS - p.age).ceil() as u8);
            w.pos(p.pos);
        }
    }
}
