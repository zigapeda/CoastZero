//! Zustand als Pakete: Snapshot je Client, Teilnehmerliste.

use super::*;
use crate::proto::{Writer, MAX_PACKET, ROSTER, SNAPSHOT};

const EVENT_BYTES: usize = 18;
pub const VEHICLE_BYTES: usize = 16;
pub const DEVICE_BYTES: usize = 8;
/// So viele Ereignisse finden immer Platz, auch wenn viel anderes ansteht.
const RESERVED_EVENTS: usize = 8;
/// Änderungen gehen so viele Ticks in Folge mit, damit ein verlorenes Paket nicht auffällt.
const URGENT_TICKS: u32 = 3;
/// Kennzeichnet in der Art eines Geräts den Gegner.
const FOE_BIT: u8 = 0x80;
/// Platz für Einträge in einem Paket der Teilnehmerliste.
const ROSTER_ROOM: usize = MAX_PACKET - 7;
/// So viele Bäume beschreibt ein Snapshot; größere Wälder gehen reihum durch.
const TREE_WINDOW: usize = 64;
/// So lange nach einer Änderung kommen nur geänderte Fenster an die Reihe.
const FALLEN_FRESH: u32 = 12;
/// Unverändertes wird höchstens so oft aufgefrischt.
const REFRESH_TICKS: u32 = 8;

/// Zuletzt gemeldeter Stand eines Fahrzeugs oder Geräts und der Tick seiner letzten Änderung.
#[derive(Clone, Debug, Default)]
pub struct News {
    record: Vec<u8>,
    changed: u32,
}

impl News {
    fn note(&mut self, record: Vec<u8>, tick: u32) {
        if self.record != record {
            self.record = record;
            self.changed = tick;
        }
    }

    /// Dringlichkeit für einen Client, der den Stand zuletzt bei `sent` bekam. None: noch nicht nötig.
    /// Sie wächst mit der Wartezeit, deshalb kommt auch bei Platzmangel alles reihum dran.
    fn urgency(&self, sent: Option<u32>, tick: u32) -> Option<u32> {
        let Some(sent) = sent else { return Some(u32::MAX) };
        let age = tick.wrapping_sub(sent).min(10_000);
        let unseen = self.changed.wrapping_sub(sent) as i32 > 0;
        if unseen || tick.wrapping_sub(self.changed) < URGENT_TICKS {
            return Some(age * 4);
        }
        (age >= REFRESH_TICKS).then_some(age)
    }
}

/// Wann ein Client jedes Fahrzeug und jeden Geräteplatz zuletzt bekam.
#[derive(Default)]
pub struct Sent {
    vehicles: Vec<Option<u32>>,
    devices: Vec<Option<u32>>,
}

fn vehicle_record(k: usize, v: &vehicles::Vehicle) -> Vec<u8> {
    let mut w = Writer(Vec::with_capacity(VEHICLE_BYTES));
    w.u8(k as u8);
    w.u8(v.kind);
    w.u8(v.alive as u8 | ((!v.alive && v.wreck_t > 0.0) as u8) << 1);
    w.u8((v.hp / vehicles::spec(v.kind).hp * 100.0).ceil().clamp(0.0, 100.0) as u8);
    w.pos(v.pos);
    w.angle(v.yaw);
    if v.kind == vehicles::KIND_CRUISER {
        // Der Kreuzer liegt waagerecht: statt Neigung die Rohrerhöhungen (je 4 Bit, vorn oben) und den hinteren
        // Turm relativ zum vorderen, gegenüber der Gegenrichtung und halbiert, damit ±π in `tilt` passt.
        let step = |p: f32| (((p - vehicles::CRUISER_PITCH.0) / (vehicles::CRUISER_PITCH.1 - vehicles::CRUISER_PITCH.0)) * 15.0).round().clamp(0.0, 15.0) as u8;
        w.u8(step(v.gun_pitch) << 4 | step(v.gun_pitch2));
        w.tilt(wrap_angle(v.turret2_yaw - v.turret_yaw - std::f32::consts::PI) / 2.0);
    } else {
        w.tilt(v.pitch);
        w.tilt(v.roll);
    }
    w.angle(v.turret_yaw);
    w.0
}

fn device_record(d: &gear::Device) -> Vec<u8> {
    let mut w = Writer(Vec::with_capacity(DEVICE_BYTES));
    w.u8(d.id);
    // Bit 7: Gerät der Bots
    w.u8(d.kind | (d.team == TEAM_BOTS) as u8 * FOE_BIT);
    w.pos(d.pos);
    w.0
}

impl World {
    /// Merkt sich, dass Stück `n` aus `Level::fallen` gefallen ist.
    pub(super) fn mark_fallen(&mut self, n: usize) {
        let window = n / TREE_WINDOW;
        if self.fallen_at.len() <= window {
            self.fallen_at.resize(window + 1, 0);
        }
        self.fallen_at[window] = self.tick.max(1);
    }

    /// Frisch Geändertes bekommt zwei von drei Snapshots. Der Rest gehört abwechselnd allem in dieser Runde
    /// Geänderten (für später Beigetretene und nach Paketverlust) und der Reihe nach allen.
    pub(super) fn fallen_window(&self) -> usize {
        let tick = self.tick as usize;
        let pick = |list: Vec<usize>, turn: usize| (!list.is_empty()).then(|| list[turn % list.len()]);
        let since = |fits: &dyn Fn(u32) -> bool| self.fallen_at.iter().enumerate().filter(|(_, t)| **t > 0 && fits(**t)).map(|(w, _)| w).collect::<Vec<_>>();
        let windows = (self.level.trees.len() + self.level.walls.len()).div_ceil(TREE_WINDOW).max(1);
        let fresh = since(&|t| self.tick.wrapping_sub(t) < FALLEN_FRESH);
        let turn = match pick(fresh, tick - tick / 3) {
            Some(window) if tick % 3 != 2 => return window,
            Some(_) => tick / 3,
            None => tick,
        };
        (turn % 2 == 0).then(|| pick(since(&|_| true), turn / 2)).flatten().unwrap_or(turn / 2 % windows)
    }

    /// Merkt sich am Ende jedes Schritts, was sich an Fahrzeugen und Geräten geändert hat.
    pub fn note_changes(&mut self) {
        for (k, v) in self.vehicles.iter_mut().enumerate() {
            let record = vehicle_record(k, v);
            v.news.note(record, self.tick);
        }
        for d in &mut self.devices {
            let record = device_record(d);
            d.news.note(record, self.tick);
        }
    }

    /// Soldaten und besetzte Fahrzeuge stehen in jedem Snapshot, alles andere nur bei Änderungen
    /// und sonst reihum. Der Client behält, was er schon kennt.
    pub fn snapshot_for(&mut self, id: u8) -> Option<Vec<u8>> {
        let i = self.index_of(id)?;
        let mut sent = std::mem::take(&mut self.soldiers[i].human.as_mut()?.sent);
        let packet = self.write_snapshot(i, &mut sent);
        self.soldiers[i].human.as_mut()?.sent = sent;
        Some(packet)
    }

    fn write_snapshot(&self, i: usize, sent: &mut Sent) -> Vec<u8> {
        let me = &self.soldiers[i];
        let id = me.id;
        let h = me.human.as_ref().unwrap();
        let mut w = Writer::packet(SNAPSHOT);
        let r = &self.round;
        // Jeder bekommt die Lage aus Sicht seiner Seite: „eigene“ sind Team 1 oder Team 2.
        let (team, foes) = (me.team, enemy_of(me.team));
        let flipped = team == TEAM_BOTS;
        w.u32(self.tick);
        w.u16(r.id);
        w.u8(match r.phase {
            round::Phase::Won if flipped => round::Phase::Lost,
            round::Phase::Lost if flipped => round::Phase::Won,
            phase => phase,
        } as u8);
        w.u8(r.section as u8);
        w.u8(if r.playing() { 0 } else { (30.0 - r.ended_t).max(0.0) as u8 });
        w.u16(r.time_left as u16);
        // Eigener Nachschub und der des Gegners; 0xFFFF = unbegrenzt
        for supply in [r.supply_of(team), r.supply_of(foes)] {
            w.u16(supply.map_or(u16::MAX, |n| n.min(u16::MAX as u32 - 1) as u16));
        }
        for p in r.progress {
            w.u8((if flipped { 1.0 - p } else { p } * 255.0) as u8);
        }
        w.u8(r.contested[team as usize]);
        // Bit 0..4: eigene Ziele, Bit 6: Gegenrichtung, Bit 7: Verlängerung; danach die Ziele des Gegners, Bit 7: Nacht
        let held = |team: u8| (0..r.stages).map(|k| (r.owns(team, k) as u8) << k).sum::<u8>();
        w.u8(held(team) | (self.leg().reversed as u8) << 6 | (r.overtime as u8) << 7);
        w.u8(held(foes) | (self.leg().night as u8) << 7);
        w.u32(self.level.hash);
        // Nächste Runde: Bit 0 Gegenrichtung, Bit 1..6 der Index in `MAPS`, Bit 7 Nacht.
        let next = self.next_leg();
        w.u8((next.map as u8) << 1 | next.reversed as u8 | (next.night as u8) << 7);
        // Wetter: Bit 0..1 jetzt, Bit 2..3 in der nächsten Runde, dort auch „zufällig“.
        w.u8(self.leg().weather as u8 | (next.weather as u8) << 2);

        // Umgefallene Bäume und herausgerissene Wände: Nummer des Fensters und ein Bit je Stück darin.
        let window = self.fallen_window();
        let down = self.level.fallen().skip(window * TREE_WINDOW).take(TREE_WINDOW).enumerate().fold(0u64, |m, (n, felled)| m | (felled as u64) << n);
        w.u16(window as u16);
        w.u32(down as u32);
        w.u32((down >> 32) as u32);

        // Wer man ist: Nummer und Team; bis zur Teamwahl schickt der Server stattdessen LOBBY.
        w.u8(id);
        w.u8(team);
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
        w.u8(me.alive as u8 | (me.vehicle.is_some() as u8) << 1 | (me.crouching as u8) << 2 | (me.chute as u8) << 3 | (me.prone as u8) << 4 | ((me.chute && me.canopy) as u8) << 5);
        w.u8(me.vehicle.map(|v| v.0 as u8).unwrap_or(255));
        w.u8(me.vehicle.map(|v| v.1 as u8).unwrap_or(255));
        w.u8(me.class as u8);
        // Restzeit bis zum nächsten Schuss, für die Anzeige.
        let wait = match me.vehicle {
            Some((v, seat)) if vehicles::deck_flak(self.vehicles[v].kind, seat).is_some() => self.vehicles[v].flak[vehicles::deck_flak(self.vehicles[v].kind, seat).unwrap()].cooldown,
            Some((v, seat)) if seat == vehicles::gunner_seat(self.vehicles[v].kind) => self.vehicles[v].cooldown,
                        _ => me.cooldown,
        };
        w.u8((wait.max(0.0) * 10.0).ceil().min(255.0) as u8);

        w.f32(me.vy);
        // Bit 0..2: Slot, darüber die übrigen Leuchtraketen
        w.u8(me.slot | me.flares << 4);
        for k in 0..gear::GADGETS {
            w.u8(me.charges[k]);
            w.u8(me.recharge[k].ceil().clamp(0.0, 255.0) as u8);
        }
        w.u8((me.down_t * 10.0).ceil().min(255.0) as u8);
        // Bomben im eigenen Flugzeug; am Turm-MG und an der MG-Stellung Hitze in Prozent, Bit 7 überhitzt; sonst 0. Zehntelsekunden außerhalb des Kampfgebiets.
        w.u8(me.vehicle.map_or(0, |(v, seat)| match &self.vehicles[v] {
            v if matches!(v.kind, vehicles::KIND_TANK | vehicles::KIND_MG) && seat == 0 => (v.heat * 100.0).ceil() as u8 | (v.overheated as u8) << 7,
            v => v.bombs,
        }));
        // Auch zu Fuß: die Zeit im gegnerischen Hauptquartier läuft über dasselbe Feld.
        let outside = me.vehicle.map_or(0.0, |(v, _)| self.vehicles[v].outside_t).max(me.hq_t);
        w.u8((outside * 10.0).ceil().min(255.0) as u8);
        // Ersatzmunition der Waffe in der Hand (255 = unbegrenzt) und Klasse der Hauptwaffe.
        let reserve = if me.slot >= 2 { 0 } else if me.bot.is_some() { 255 } else { me.reserve[(me.slot == 1) as usize].min(254) };
        w.u8(reserve as u8);
        w.u8(me.primary as u8);
        w.u16(me.kit.0);
        w.u8(self.work_byte(i));
        self.write_pings(i, &mut w);
        w.u8(self.soldiers.len() as u8);
        for s in &self.soldiers {
            let alert = s.bot.as_ref().is_some_and(|b| b.mode == bots::Mode::Combat);
            let rocket = s.bot.is_some() && s.class == Class::Engineer;
            w.u8(s.id);
            w.u8(s.alive as u8
                | ((s.team != team) as u8) << 1
                | (s.class as u8) << 2
                | ((s.fired_t < 0.15) as u8) << 4
                | (alert as u8) << 5
                | (s.vehicle.is_some() as u8) << 6
                | (rocket as u8) << 7);
            // Für das fünfte Stück Ausrüstung reicht der Platz beim Slot nicht, es steht in Bit 7.
            w.u8(s.hp.ceil().clamp(0.0, 127.0) as u8 | ((s.slot == 4) as u8) << 7);
            // Insassen: statt der Position nur Fahrzeug und Sitz, je ein Byte.
            match s.vehicle {
                Some((v, seat)) => {
                    w.u8(v as u8);
                    w.u8(seat as u8);
                }
                None => w.pos(s.pos),
            }
            w.angle(s.yaw);
            w.tilt(s.pitch);
            // Bit 0: duckt sich, Bit 1..2: Slot, Bit 3: vom Sensor erfasst, Bit 4: kann wiederbelebt werden, Bit 5: Fallschirm, Bit 6: liegt (im Sprung: Schirm von Hand geöffnet), Bit 7: Taschenlampe an
            w.u8(s.crouching as u8 | (s.slot & 3) << 1 | ((s.spotted && s.team != team) as u8) << 3 | ((!s.alive && s.team == team && s.down_t > 0.0) as u8) << 4 | (s.chute as u8) << 5 | ((if s.chute { s.canopy } else { s.prone }) as u8) << 6 | (self.lamp_on(s) as u8) << 7);
        }

        let recent = |e: &&Event| self.tick.wrapping_sub(e.tick) < 3;
        // Drei Zähler, die Belegung der Geräteplätze und der feste Anteil für Ereignisse.
        let reserved = 3 + 8 + self.events.iter().filter(recent).count().min(RESERVED_EVENTS) * EVENT_BYTES;
        let mut room = MAX_PACKET.saturating_sub(w.0.len() + reserved);
        sent.vehicles.resize(self.vehicles.len(), None);
        sent.devices.resize(gear::MAX_DEVICES, None);

        let mut cars: Vec<usize> = (0..self.vehicles.len()).filter(|k| self.vehicles[*k].occupied()).collect();
        room = room.saturating_sub(cars.len() * VEHICLE_BYTES);
        let mut gadgets: Vec<usize> = vec![];
        // (Dringlichkeit, Fahrzeug?, Index)
        let mut waiting: Vec<(u32, bool, usize)> = vec![];
        for (k, v) in self.vehicles.iter().enumerate().filter(|(_, v)| !v.occupied()) {
            waiting.extend(v.news.urgency(sent.vehicles[k], self.tick).map(|u| (u, true, k)));
        }
        for (n, d) in self.devices.iter().enumerate() {
            // Raketen und Schiffsgranaten sind am schnellsten und springen sonst sichtbar.
            let weight = if matches!(d.kind, gear::DEV_ROCKET | gear::DEV_SHELL | gear::DEV_MORTAR) { 3 } else { 1 };
            waiting.extend(d.news.urgency(sent.devices[d.id as usize], self.tick).map(|u| (u.saturating_mul(weight), false, n)));
        }
        waiting.sort_by(|a, b| b.cmp(a));
        for (_, vehicle, k) in waiting {
            let size = if vehicle { VEHICLE_BYTES } else { DEVICE_BYTES };
            if size <= room {
                room -= size;
                if vehicle { cars.push(k) } else { gadgets.push(k) }
            }
        }

        w.u8(cars.len() as u8);
        for k in cars {
            sent.vehicles[k] = Some(self.tick);
            w.0.extend(vehicle_record(k, &self.vehicles[k]));
        }
        // Belegte Plätze stehen immer vollständig da: Was hier fehlt, ist verschwunden.
        let slots = self.devices.iter().fold(0u64, |m, d| m | 1 << d.id);
        w.u32(slots as u32);
        w.u32((slots >> 32) as u32);
        w.u8(gadgets.len() as u8);
        for n in gadgets {
            let d = &self.devices[n];
            sent.devices[d.id as usize] = Some(self.tick);
            let mut record = device_record(d);
            if d.team != TEAM_NONE {
                record[1] = record[1] & !FOE_BIT | (d.team != team) as u8 * FOE_BIT;
            }
            w.0.extend(record);
        }

        // Ereignisse füllen den Restplatz. Zielwechsel haben Vorrang vor Kampfeffekten.
        let room = MAX_PACKET.saturating_sub(w.0.len() + 1) / EVENT_BYTES;
        let mine = |e: &&Event| e.kind != EV_CAPTURE
            && ((e.a == id && e.kind != EV_VEHICLE_HIT) || (matches!(e.kind, EV_HIT | EV_REVIVE | EV_VEHICLE_HIT) && e.b == id) || e.kind == EV_EXPLOSION);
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
            // Wer ein Ziel genommen hat, zählt ebenfalls aus Sicht des Empfängers: 0 eigene Seite, 1 Gegner.
            w.u8(if e.kind == EV_CAPTURE { (e.b != team) as u8 } else { e.b });
            w.u8(e.value);
            w.pos(e.from);
            w.pos(e.to);
        }
        w.0
    }

    /// Teilnehmerliste, auf so viele Pakete verteilt wie nötig: Nummer und Zahl der Pakete, dann die Einträge.
    pub fn roster(&self) -> Vec<Vec<u8>> {
        let mut parts: Vec<(u8, Vec<u8>)> = vec![(0, vec![])];
        for s in self.soldiers.iter().filter(|s| s.human.is_some()) {
            let mut w = Writer(vec![]);
            w.u8(s.id);
            w.u8(s.class as u8 | s.team << 7);
            w.u16(s.kills);
            w.u16(s.deaths);
            for n in [s.score.assists, s.score.vehicles, s.score.support, s.score.captures, s.points()] {
                w.u16(n);
            }
            // Wer eine fremde Waffe trägt, wird mit der Standardwaffe seiner Klasse gezeichnet.
            w.u16(if s.primary == s.class { s.kit.0 } else { 0 });
            w.str(&s.name);
            if parts.last().unwrap().1.len() + w.0.len() > ROSTER_ROOM {
                parts.push((0, vec![]));
            }
            let part = parts.last_mut().unwrap();
            part.0 += 1;
            part.1.extend(w.0);
        }
        let total = parts.len() as u8;
        parts.into_iter().enumerate().map(|(n, (count, entries))| {
            let mut w = Writer::packet(ROSTER);
            w.u8(n as u8);
            w.u8(total);
            w.u8(count);
            w.0.extend(entries);
            w.0
        }).collect()
    }
}
