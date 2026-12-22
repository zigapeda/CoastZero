//! Zustand als Pakete: Snapshot je Client, Teilnehmerliste.

use super::*;
use crate::proto::{Writer, MAX_PACKET, ROSTER, SNAPSHOT};

const EVENT_BYTES: usize = 18;

impl World {
    pub fn snapshot_for(&self, id: u8) -> Option<Vec<u8>> {
        let me = &self.soldiers[self.index_of(id)?];
        let h = me.human.as_ref()?;
        let mut w = Writer::packet(SNAPSHOT);
        let r = &self.round;
        w.u32(self.tick);
        w.u16(r.id);
        w.u8(r.phase as u8);
        w.u8(r.stage as u8);
        w.u8(if r.playing() { 0 } else { (30.0 - r.ended_t).max(0.0) as u8 });
        w.u16(r.time_left as u16);
        w.u16(r.tickets_left().min(u16::MAX as u32) as u16);
        for p in r.progress {
            w.u8((p * 255.0) as u8);
        }
        w.u8(r.contested);
        // Bit 0..4: erobert, Bit 6: Gegenrichtung, Bit 7: freie Reihenfolge
        w.u8((0..MAX_OBJECTIVES).map(|k| (r.done[k] as u8) << k).sum::<u8>() | (self.leg().reversed as u8) << 6 | (r.free_order as u8) << 7);
        w.u32(self.level.hash);
        // Nächste Runde: Bit 0 Gegenrichtung, darüber der Index in `MAPS`.
        let next = self.next_leg();
        w.u8((next.map as u8) << 1 | next.reversed as u8);

        // Eigenzustand unquantisiert, damit der Client sauber nachrechnen kann.
        w.u32(h.ack_seq);
        w.f32(me.pos.x);
        w.f32(me.pos.y);
        w.f32(me.pos.z);
        w.u8(me.hp.ceil().clamp(0.0, 255.0) as u8);
        w.u8(me.ammo[(me.slot == 1) as usize].min(255) as u8);
        w.u8((me.reload_t.max(0.0) * 10.0).ceil() as u8);
        w.u8((me.ability_cd * 10.0).ceil() as u8);
        w.u8((me.respawn_t.max(0.0) * 10.0).ceil().min(255.0) as u8);
        w.u8(me.alive as u8 | (me.vehicle.is_some() as u8) << 1 | (me.crouching as u8) << 2 | (me.chute as u8) << 3);
        w.u8(me.vehicle.map(|v| v.0 as u8).unwrap_or(255));
        w.u8(me.vehicle.map(|v| v.1 as u8).unwrap_or(255));
        w.u8(me.class as u8);
        // Restzeit bis zum nächsten Schuss, für die Anzeige.
        let wait = match me.vehicle {
            Some((v, 0)) => self.vehicles[v].cooldown,
            _ => me.cooldown,
        };
        w.u8((wait.max(0.0) * 10.0).ceil().min(255.0) as u8);

        w.f32(me.vy);
        w.u8(me.slot);
        for k in 0..2 {
            w.u8(me.charges[k]);
            w.u8(me.recharge[k].ceil().clamp(0.0, 255.0) as u8);
        }
        w.u8((me.down_t * 10.0).ceil().min(255.0) as u8);
        w.u8(self.soldiers.len() as u8);
        for s in &self.soldiers {
            let alert = s.bot.as_ref().is_some_and(|b| b.mode == bots::Mode::Combat);
            let rocket = s.bot.is_some() && s.class == Class::Engineer;
            w.u8(s.id);
            w.u8(s.alive as u8
                | (s.bot.is_some() as u8) << 1
                | (s.class as u8) << 2
                | ((s.fired_t < 0.15) as u8) << 4
                | (alert as u8) << 5
                | (s.vehicle.is_some() as u8) << 6
                | (rocket as u8) << 7);
            w.u8(s.hp.ceil().clamp(0.0, 255.0) as u8);
            w.pos(s.pos);
            w.angle(s.yaw);
            w.tilt(s.pitch);
            // Bit 0: duckt sich, Bit 1..2: Slot, Bit 3: vom Sensor erfasst, Bit 4: kann wiederbelebt werden, Bit 5: Fallschirm
            w.u8(s.crouching as u8 | s.slot << 1 | (s.spotted as u8) << 3 | ((!s.alive && s.human.is_some() && s.down_t > 0.0) as u8) << 4 | (s.chute as u8) << 5);
        }

        w.u8(self.vehicles.len() as u8);
        for (k, v) in self.vehicles.iter().enumerate() {
            w.u8(k as u8);
            w.u8(v.kind);
            w.u8(v.alive as u8);
            w.u8((v.hp / vehicles::spec(v.kind).hp * 100.0).ceil().clamp(0.0, 100.0) as u8);
            w.pos(v.pos);
            w.angle(v.yaw);
            w.tilt(v.pitch);
            w.tilt(v.roll);
            w.angle(v.turret_yaw);
            w.u8(v.seats[0].unwrap_or(0));
            w.u8(v.seats.iter().flatten().count() as u8);
        }

        w.u8(self.devices.len() as u8);
        for d in &self.devices {
            w.u8(d.id);
            // Bit 7: Gerät der Bots
            w.u8(d.kind | (d.team == TEAM_BOTS) as u8 * 0x80);
            w.pos(d.pos);
        }

        // Ereignisse füllen den Restplatz. Zielwechsel haben Vorrang vor Kampfeffekten.
        let room = MAX_PACKET.saturating_sub(w.0.len() + 1) / EVENT_BYTES;
        let mine = |e: &&Event| e.kind != EV_CAPTURE
            && ((e.a == id && e.kind != EV_VEHICLE_HIT) || (matches!(e.kind, EV_HIT | EV_REVIVE | EV_VEHICLE_HIT) && e.b == id) || e.kind == EV_EXPLOSION);
        let recent = |e: &&Event| self.tick.wrapping_sub(e.tick) < 3;
        let chosen: Vec<&Event> = self
            .events
            .iter()
            .rev()
            .filter(recent)
            .filter(|e| e.kind == EV_CAPTURE)
            .chain(self.events.iter().rev().filter(recent).filter(mine))
            .chain(self.events.iter().rev().filter(recent).filter(|e| e.kind != EV_CAPTURE && !mine(e)))
            .take(room.min(255))
            .collect();
        w.u8(chosen.len() as u8);
        for e in chosen {
            w.u16(e.id);
            w.u8(e.kind);
            w.u8(e.a);
            w.u8(e.b);
            w.u8(e.value);
            w.pos(e.from);
            w.pos(e.to);
        }
        Some(w.0)
    }

    pub fn roster(&self) -> Vec<u8> {
        let mut w = Writer::packet(ROSTER);
        let humans: Vec<&Soldier> = self.soldiers.iter().filter(|s| s.human.is_some()).collect();
        w.u8(humans.len() as u8);
        for s in humans {
            w.u8(s.id);
            w.u8(s.class as u8);
            w.u16(s.kills);
            w.u16(s.deaths);
            w.str(&s.name);
        }
        w.0
    }
}
