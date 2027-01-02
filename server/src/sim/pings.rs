//! Zielmarken: Wer Unterstützung braucht, markiert einen Ort; sehen können ihn der Rufer und die Verbündeten am
//! passenden Steuer (Flieger, Panzer oder Kreuzer). Diese Marken beachten Bots nicht.
//!
//! Dazu kommen Rufe nach Munition und Heilung: Genau ein Bot in der Nähe macht sich auf den Weg, der mit dem kürzesten.
//! Fällt er aus, schickt der Ruf den nächsten.

use super::*;
use crate::proto::Writer;

/// Wer die Marke sieht; Gegenstück: PING_* in client/scripts/pings.gd
pub const PING_AIR: u8 = 1;
pub const PING_TANK: u8 = 2;
pub const PING_CRUISER: u8 = 3;
pub const PING_AMMO: u8 = 4;
pub const PING_HEAL: u8 = 5;
/// So lange steht eine Marke, wenn ihr Rufer sie nicht versetzt.
pub const PING_SECS: f32 = 40.0;
/// So lange gilt ein Ruf nach Munition oder Heilung.
pub const CALL_SECS: f32 = 30.0;
/// Bots hören einen Ruf bis hierhin (Luftlinie), gehen aber höchstens `CALL_WAY` Meter dafür. Gegenstück: CALL_RANGE in client/scripts/pings.gd
pub const CALL_RANGE: f32 = 60.0;
const CALL_WAY: f32 = 95.0;
/// Im Gefecht kommt ein Bot nur, wenn kein anderer bis zu so viel weiter weg ist.
const BUSY: f32 = 30.0;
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
    /// Ruf: der Bot, der gerade kommt, und wann wieder gesucht oder der Weg erneuert wird.
    pub helper: Option<u8>,
    look_t: f32,
}

impl Ping {
    fn is_call(&self) -> bool {
        self.kind >= PING_AMMO
    }

    fn left(&self) -> f32 {
        (if self.is_call() { CALL_SECS } else { PING_SECS }) - self.age
    }

    fn job(&self) -> tactics::Job {
        if self.kind == PING_AMMO { tactics::Job::Ammo(self.owner) } else { tactics::Job::Heal(self.owner) }
    }
}

impl World {
    /// Setzt eine Marke; die vorige desselben Spielers mit derselben Art verschwindet.
    pub(super) fn place_ping(&mut self, i: usize, kind: u8, pos: V3) {
        let (owner, team) = (self.soldiers[i].id, self.soldiers[i].team);
        // Um Hilfe ruft man für sich selbst, und nur zu Fuß.
        let s = &self.soldiers[i];
        let call = kind >= PING_AMMO;
        if call && (s.vehicle.is_some() || kind == PING_HEAL && s.hp >= 100.0 || kind == PING_AMMO && !s.needs_ammo()) {
            return;
        }
        let pos = if call { s.pos } else { pos };
        let l = &self.level;
        if !(PING_AIR..=PING_HEAL).contains(&kind)
            || pos.x < l.xmin || pos.x > l.xmax || pos.z < l.zmin || pos.z > l.zmax
            || self.pings.iter().any(|p| p.owner == owner && p.age < PING_PAUSE)
        {
            return;
        }
        self.pings.retain(|p| p.owner != owner || p.kind != kind);
        self.next_ping = self.next_ping.wrapping_add(1);
        self.pings.push(Ping { id: self.next_ping, kind, owner, team, pos, age: 0.0, helper: None, look_t: 0.0 });
    }

    pub(super) fn step_pings(&mut self) {
        for p in &mut self.pings {
            p.age += DT;
        }
        self.pings.retain(|p| p.left() > 0.0);
        for n in (0..self.pings.len()).rev() {
            if self.pings[n].is_call() && !self.step_call(n) {
                self.pings.remove(n);
            }
        }
    }

    /// false, wenn sich der Ruf erledigt hat.
    fn step_call(&mut self, n: usize) -> bool {
        let p = self.pings[n];
        let Some(caller) = self.index_of(p.owner).filter(|i| self.soldiers[*i].alive && self.soldiers[*i].vehicle.is_none()) else { return false };
        let at = self.soldiers[caller].pos;
        let (job, kind) = (p.job(), p.kind);
        if kind == PING_AMMO && !self.soldiers[caller].needs_ammo() {
            return false; // inzwischen anders versorgt
        }
        // Auch wer nach einem früheren Ruf oder von sich aus schon kommt, zählt: Mehr als einer wird es nie.
        let coming = |called: bool| self.soldiers.iter().position(|s| s.alive && s.bot.as_ref().is_some_and(|b| b.job == Some(job) && b.called == called));
        let (helper, willing) = (coming(true), coming(false));
        let id = helper.map(|i| self.soldiers[i].id);
        let p = &mut self.pings[n];
        p.look_t -= DT;
        p.helper = id;
        if p.look_t > 0.0 || helper.is_some() && at.sub(p.pos).len() < 3.0 {
            return true;
        }
        p.look_t = 1.0;
        p.pos = at;
        let candidates = helper.or(willing).map_or_else(|| self.helpers(caller, kind), |i| vec![(0.0, i)]);
        let Some(goal) = self.nav.node(at) else { return true };
        let starts: Vec<(f32, usize, usize)> = candidates.iter().filter_map(|(extra, i)| self.nav.node(self.soldiers[*i].pos).map(|c| (*extra, *i, c))).collect();
        if starts.is_empty() {
            return true;
        }
        let nodes: Vec<usize> = starts.iter().map(|s| s.2).collect();
        let route = self.nav.route(goal, &vec![crate::nav::PLAIN; self.nav.nodes()], &nodes);
        let best = starts.iter()
            .filter_map(|(extra, i, _)| self.nav.route_left(&route, self.soldiers[*i].pos).filter(|way| *way < CALL_WAY).map(|way| (way + extra, *i)))
            .min_by(|a, b| a.0.total_cmp(&b.0));
        let Some((_, i)) = best else { return true };
        self.pings[n].helper = Some(self.soldiers[i].id);
        self.send_helper(i, job, route);
        true
    }

    /// Bots, die jetzt helfen könnten, die nächsten drei; im Gefecht mit Aufschlag auf den Weg.
    fn helpers(&self, caller: usize, kind: u8) -> Vec<(f32, usize)> {
        let (team, at) = (self.soldiers[caller].team, self.soldiers[caller].pos);
        let mut out: Vec<(f32, f32, usize)> = (0..self.soldiers.len()).filter_map(|i| {
            let s = &self.soldiers[i];
            let b = s.bot.as_ref()?;
            let ready = match kind {
                PING_AMMO => s.class == Class::Rifle && s.charges[1] > 0,
                _ => s.class == Class::Medic && s.ability_cd <= 0.0,
            };
            let free = !b.called && b.using.is_none() && !matches!(b.job, Some(tactics::Job::Revive(_)));
            let gap = s.pos.sub(at).len();
            let extra = if b.mode == bots::Mode::Combat { BUSY } else { 0.0 };
            (ready && free && s.alive && s.team == team && s.vehicle.is_none() && gap < CALL_RANGE && !self.at_sea(i) && !self.level.swims(s.pos)).then_some((gap + extra, extra, i))
        }).collect();
        out.sort_by(|a, b| a.0.total_cmp(&b.0));
        out.into_iter().take(3).map(|(_, extra, i)| (extra, i)).collect()
    }

    /// Der Ruf ist erfüllt.
    pub(super) fn answer_call(&mut self, owner: u8, kind: u8) {
        self.pings.retain(|p| p.owner != owner || p.kind != kind);
    }

    pub(super) fn forget_pings(&mut self, owner: u8) {
        self.pings.retain(|p| p.owner != owner);
    }

    /// Welche Marken jemanden angehen: am Steuer die für sein Fahrzeug, zu Fuß die Rufe, denen seine Klasse helfen kann.
    fn answers(&self, s: &Soldier) -> u8 {
        match s.vehicle.filter(|_| s.alive) {
            Some((v, 0)) => match self.vehicles[v].kind {
                vehicles::KIND_HELI | vehicles::KIND_PLANE => PING_AIR,
                vehicles::KIND_TANK => PING_TANK,
                vehicles::KIND_CRUISER => PING_CRUISER,
                _ => 0,
            },
            None if s.alive && s.class == Class::Rifle => PING_AMMO,
            None if s.alive && s.class == Class::Medic => PING_HEAL,
            _ => 0,
        }
    }

    pub(super) fn write_pings(&self, i: usize, w: &mut Writer) {
        let me = &self.soldiers[i];
        let duty = self.answers(me);
        let seen: Vec<&Ping> = self.pings.iter().rev().filter(|p| p.team == me.team && (if p.owner == me.id { !p.is_call() || p.helper.is_some() } else { p.kind == duty })).take(MOST).collect();
        w.u8(seen.len() as u8);
        for p in seen {
            w.u8(p.id);
            w.u8(p.kind);
            w.u8(p.owner);
            w.u8(p.left().ceil() as u8);
            // Dem Rufer zeigt die Marke, wo sein Helfer gerade ist.
            let who = if p.owner == me.id { p.helper } else { Some(p.owner).filter(|_| p.is_call()) };
            w.pos(who.and_then(|id| self.index_of(id)).map_or(p.pos, |k| self.soldiers[k].pos));
        }
    }
}
