//! Ausrüstung der Klassen (Slot 3 und 4) und alles, was dabei in der Welt liegt oder fliegt.

use super::combat::Shot;
use super::*;

/// Slots: 0 Hauptwaffe, 1 Pistole, ab 2 Ausrüstung. Ein fünftes Stück haben nur Mechaniker und Scharfschütze.
pub fn slots(class: Class) -> u8 {
    if matches!(class, Class::Engineer | Class::Sniper) { 5 } else { 4 }
}
/// So viele Ausrüstungsplätze hat eine Klasse höchstens.
pub const GADGETS: usize = 3;
/// Zeit zum Ziehen nach einem Wechsel.
pub const DRAW: f32 = 0.35;
/// Geräteplätze; der Snapshot meldet ihre Belegung als 64-Bit-Maske.
pub const MAX_DEVICES: usize = 64;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Gadget {
    Frag,
    AmmoBox,
    Claymore,
    Sensor,
    Defib,
    Smoke,
    Welder,
    Rocket,
    Mine,
    Mortar,
    Nothing,
}

pub fn gadget(class: Class, slot: u8) -> Gadget {
    match (class, slot) {
        (Class::Engineer, 4) => Gadget::Mine,
        (Class::Sniper, 4) => Gadget::Mortar,
        (_, 4..) => Gadget::Nothing,
        (Class::Rifle, 2) => Gadget::Frag,
        (Class::Rifle, _) => Gadget::AmmoBox,
        (Class::Sniper, 2) => Gadget::Claymore,
        (Class::Sniper, _) => Gadget::Sensor,
        (Class::Medic, 2) => Gadget::Defib,
        (Class::Medic, _) => Gadget::Smoke,
        (Class::Engineer, 2) => Gadget::Welder,
        (Class::Engineer, _) => Gadget::Rocket,
    }
}

/// (Vorrat, Sekunden je nachgefülltem Stück). Vorrat 0 = unbegrenzt.
pub fn supply(g: Gadget) -> (u8, f32) {
    match g {
        Gadget::Frag => (2, 25.0),
        Gadget::AmmoBox => (1, 40.0),
        Gadget::Claymore => (2, 30.0),
        Gadget::Sensor => (1, 40.0),
        Gadget::Defib => (0, 0.0),
        Gadget::Smoke => (2, 30.0),
        Gadget::Welder => (0, 0.0),
        Gadget::Rocket => (2, 30.0),
        Gadget::Mine => (2, 40.0),
        Gadget::Mortar => (3, 30.0),
        Gadget::Nothing => (0, 0.0),
    }
}

pub const DEV_FRAG: u8 = 0;
pub const DEV_SMOKE: u8 = 1;
pub const DEV_CLOUD: u8 = 2;
pub const DEV_ROCKET: u8 = 3;
pub const DEV_AMMO: u8 = 4;
pub const DEV_CLAYMORE: u8 = 5;
pub const DEV_SENSOR: u8 = 6;
/// Fliegerbombe: fällt mit dem Schwung des Flugzeugs und explodiert beim Aufschlag.
pub const DEV_BOMB: u8 = 7;
/// Liegengebliebene Hauptwaffe eines Gefallenen: `DEV_WEAPON` + Klasse der Waffe (8 bis 11).
pub const DEV_WEAPON: u8 = 8;
/// Leuchtrakete: steigt auf und sinkt dann brennend an einem Schirm.
pub const DEV_FLARE: u8 = 12;
/// Granate der Kreuzertürme: fliegt im Bogen. `rounds` ist das eigene Schiff, über das sie hinweggeht.
pub const DEV_SHELL: u8 = 13;
/// Panzermine: zündet nur unter besetzten Fahrzeugen der Gegenseite.
pub const DEV_MINE: u8 = 14;
/// Mörsergranate, siehe mortar.rs.
pub const DEV_MORTAR: u8 = 15;
/// So lange liegt eine Waffe, und höchstens so viele liegen zugleich.
const WEAPON_SECS: f32 = 60.0;
const MAX_WEAPONS: usize = 12;
/// Reichweite zum Aufheben, waagerecht.
pub const PICKUP_REACH: f32 = 2.0;

pub fn is_weapon(kind: u8) -> bool {
    (DEV_WEAPON..DEV_WEAPON + 4).contains(&kind)
}

pub const CLOUD_RADIUS: f32 = 4.5;
const CLOUD_SECS: f32 = 14.0;
const AMMO_RADIUS: f32 = 4.0;
const AMMO_EVERY: f32 = 4.0;
const SENSOR_RADIUS: f32 = 32.0;
const CLAYMORE_TRIGGER: f32 = 2.6;
const CLAYMORE_ARM: f32 = 1.5;
/// Halbe Breite der Trefferfläche von Minen und Claymores, etwas größer als das Modell.
const MINE_HALF: f32 = 0.24;
const MINE_ARM: f32 = 1.5;
/// Anteil des vollen Zustands, den eine Mine kostet: Die zweite zerstört jedes Fahrzeug.
pub const MINE_SHARE: f32 = 0.65;
const MINE_BLAST: f32 = 100.0;
const MINE_RADIUS: f32 = 4.0;
/// So viele Minen eines Soldaten liegen höchstens; die älteste weicht.
pub const MAX_MINES: usize = 3;
const ROCKET_DAMAGE: f32 = 150.0;
const BOMB_DAMAGE: f32 = 220.0;
pub const BOMB_RADIUS: f32 = 15.0;
/// Wurfgeschwindigkeit beim Antippen, beim Wurf der Bots und nach voller Haltezeit.
pub const THROW_MIN: f32 = 9.0;
pub const THROW_BOT: f32 = 17.0;
pub const THROW_MAX: f32 = 24.0;
/// So lange (s) wächst die Wurfweite beim Halten. Gegenstück: THROW_SECS in client/scripts/game.gd
pub const THROW_SECS: f32 = 1.0;
const FRAG_RADIUS: f32 = 5.0;
const ROCKET_RADIUS: f32 = 4.5;
const REVIVE_REACH: f32 = 2.6;
const REVIVE_HP: f32 = 60.0;
const WELD_REACH: f32 = 2.2;
const WELD_INTERVAL: f32 = 0.2;
/// Anteil der vollen Fahrzeug-LP je Sekunde.
pub const WELD_RATE: f32 = 0.08;

pub struct Device {
    /// Belegter Platz, 0 bis `MAX_DEVICES` - 1.
    pub id: u8,
    pub kind: u8,
    pub owner: u8,
    /// Seite des Besitzers; bei liegenden Waffen `TEAM_NONE`.
    pub team: u8,
    /// Von einem Bot eingesetzt.
    pub by_bot: bool,
    /// Anteil des vollen Schadens; bei Bots je nach Schwierigkeit.
    pub power: f32,
    pub pos: V3,
    pub vel: V3,
    pub age: f32,
    /// Zeit bis zur nächsten Ausgabe der Munitionskiste.
    pub timer: f32,
    /// Patronen einer liegenden Waffe im Magazin und als Ersatz.
    pub rounds: u16,
    pub spare: u16,
    /// Anbauteile einer liegenden Waffe.
    pub kit: kit::Kit,
    /// Von einer Kugel oder Explosion getroffen: geht im nächsten Takt hoch. Nur Minen und Claymores.
    pub lit: bool,
    pub news: snapshot::News,
}

impl Soldier {
    /// Volle Ausstattung der aktuellen Klasse.
    pub fn equip(&mut self) {
        self.slot = 0;
        self.throw_t = None;
        self.dropped = false;
        self.primary = self.class;
        self.kit = self.human.as_ref().map_or(kit::Kit::look(self.id), |h| kit::Kit(h.wanted_kit)).fitting(self.class);
        self.ammo = [self.weapon_in(0).magazine, self.weapon_in(1).magazine];
        self.reserve = [spare(self.class, 0), spare(self.class, 1)];
        self.reload_t = 0.0;
        self.work = None;
        self.stowed_cd = 0.0;
        self.mortar_cd = 0.0;
        (self.flares, self.flare_cd) = (night::FLARES, 0.0);
        for k in 0..GADGETS {
            (self.charges[k], self.recharge[k]) = supply(gadget(self.class, k as u8 + 2));
        }
    }

    /// Ersatzmunition ganz auffüllen, bei `gadgets` auch eine Leuchtrakete und je Gerät ein Stück.
    /// Das Magazin bleibt, wie es ist: Wer vorher nachlädt, nimmt am meisten mit.
    pub fn resupply(&mut self, gadgets: bool) {
        self.reserve = [spare(self.primary, 0), spare(self.primary, 1)];
        if !gadgets {
            return;
        }
        self.flares = (self.flares + 1).min(night::FLARES);
        for k in 0..GADGETS {
            let g = gadget(self.class, k as u8 + 2);
            // Die Kiste füllt keine Kisten nach, sonst stünden endlos welche, und keinen Mörser, sonst schösse er pausenlos.
            if !matches!(g, Gadget::AmmoBox | Gadget::Mortar) {
                self.charges[k] = (self.charges[k] + 1).min(supply(g).0);
            }
        }
    }

    /// Gibt es Patronen zum Nachladen der Waffe in der Hand?
    pub fn can_reload(&self) -> bool {
        self.bot.is_some() || self.slot >= 2 || self.reserve[(self.slot != 0) as usize] > 0
    }

    /// Nachladen beendet: Das Magazin füllt sich aus der Ersatzmunition, bei Bots ganz.
    pub fn finish_reload(&mut self) {
        let k = (self.slot != 0) as usize;
        let need = self.weapon_in(self.slot).magazine.saturating_sub(self.ammo[k]);
        let take = if self.bot.is_some() { need } else { need.min(self.reserve[k]) };
        self.ammo[k] += take;
        if self.bot.is_none() {
            self.reserve[k] -= take;
        }
    }

    /// Magazin und Ersatz der Hauptwaffe, für eine Waffe, die liegen bleibt.
    pub fn primary_rounds(&self) -> (u16, u16) {
        (self.ammo[0].min(self.weapon_in(0).magazine), if self.bot.is_some() { spare(self.primary, 0) } else { self.reserve[0] })
    }

    /// Fehlt etwas, das eine Munitionskiste auffüllt?
    pub fn needs_ammo(&self) -> bool {
        (0..2).any(|k| self.reserve[k as usize] < spare(self.primary, k)) || (0..GADGETS).any(|k| {
            let g = gadget(self.class, k as u8 + 2);
            !matches!(g, Gadget::AmmoBox | Gadget::Mortar) && self.charges[k] < supply(g).0
        })
    }

    pub fn select_slot(&mut self, slot: u8) {
        if slot == self.slot || slot >= slots(self.class) {
            return;
        }
        // Hauptwaffe und Mörser behalten ihre Restzeit, sonst ließe sich die Kadenz per Wechsel umgehen.
        let left = self.cooldown.max(0.0);
        if self.slot == 0 {
            self.stowed_cd = left;
        }
        self.cooldown = match slot {
            0 => self.stowed_cd.max(DRAW),
            _ if gadget(self.class, slot) == Gadget::Mortar => self.mortar_cd.max(DRAW),
            _ => DRAW,
        };
        self.slot = slot;
        self.throw_t = None;
        self.reload_t = 0.0;
        self.queued_shot = 0.0;
    }

    /// Füllt Ausrüstung langsam von selbst nach.
    pub fn step_supply(&mut self) {
        self.stowed_cd = (self.stowed_cd - DT).max(0.0);
        self.mortar_cd = (self.mortar_cd - DT).max(0.0);
        self.locker_cd = (self.locker_cd - DT).max(0.0);
        for k in 0..GADGETS {
            let (max, secs) = supply(gadget(self.class, k as u8 + 2));
            if self.charges[k] >= max {
                self.recharge[k] = secs;
                continue;
            }
            self.recharge[k] -= DT;
            if self.recharge[k] <= 0.0 {
                self.charges[k] += 1;
                self.recharge[k] = secs;
            }
        }
    }
}

impl World {
    pub fn use_gadget(&mut self, i: usize, edge: bool) {
        if edge {
            self.soldiers[i].queued_shot = CLICK_BUFFER;
        }
        let s = &self.soldiers[i];
        if s.vehicle.is_some() {
            return;
        }
        let g = gadget(s.class, s.slot);
        if s.bot.is_none() && matches!(g, Gadget::Frag | Gadget::Smoke) {
            return self.charge_throw(i, edge);
        }
        if s.cooldown > 0.0 {
            return;
        }
        if g == Gadget::Welder {
            if s.buttons & BTN_FIRE != 0 {
                self.weld(i);
            }
            return;
        }
        if s.queued_shot > 0.0 {
            self.spend_gadget(i, THROW_BOT);
        }
    }

    /// Granate eines Menschen: Drücken holt aus, Loslassen wirft. Je länger gehalten, desto weiter, bis THROW_SECS.
    fn charge_throw(&mut self, i: usize, edge: bool) {
        let s = &mut self.soldiers[i];
        if edge {
            s.throw_t = Some(0.0);
        }
        let Some(t) = s.throw_t else { return };
        let ready = s.cooldown <= 0.0;
        if s.buttons & BTN_FIRE != 0 {
            // Wer noch zieht oder gerade geworfen hat, holt erst danach aus.
            s.throw_t = Some(if ready { t + DT } else { t });
        } else if ready {
            s.throw_t = None;
            // Ein Antippen in dieser Pause bleibt wie beim Schießen nur kurz vorgemerkt.
            if t > 0.0 || s.queued_shot > 0.0 {
                self.spend_gadget(i, THROW_MIN + (THROW_MAX - THROW_MIN) * (t / THROW_SECS).min(1.0));
            }
        }
    }

    /// Setzt ein Stück der Ausrüstung in der Hand ein; `force` ist die Wurfgeschwindigkeit von Granaten.
    fn spend_gadget(&mut self, i: usize, force: f32) {
        let s = &self.soldiers[i];
        let g = gadget(s.class, s.slot);
        let k = s.slot as usize - 2;
        if supply(g).0 > 0 && s.charges[k] == 0 {
            return;
        }
        let (id, pos) = (s.id, s.pos);
        let dir = dir_from(s.yaw, s.pitch);
        let eye = pos.add(v3(0.0, EYE - s.stance_drop(), 0.0));
        // Nicht durch die Wand werfen, vor der man steht.
        let (hand, lob) = self.throw_from(eye, dir, force);
        let ground = self.place_ahead(pos, s.yaw);
        match g {
            Gadget::Frag => self.spawn_device(DEV_FRAG, id, hand, lob),
            Gadget::Smoke => self.spawn_device(DEV_SMOKE, id, hand, lob),
            Gadget::Rocket => self.spawn_device(DEV_ROCKET, id, hand, dir.scale(48.0)),
            Gadget::AmmoBox => self.spawn_device(DEV_AMMO, id, ground, V3::default()),
            Gadget::Sensor => self.spawn_device(DEV_SENSOR, id, ground, V3::default()),
            Gadget::Claymore => {
                self.trim_devices(DEV_CLAYMORE, id, 2);
                self.spawn_device(DEV_CLAYMORE, id, ground, V3::default());
            }
            Gadget::Mine => {
                self.trim_devices(DEV_MINE, id, MAX_MINES);
                self.spawn_device(DEV_MINE, id, ground, V3::default());
            }
            Gadget::Defib => self.start_revive(i),
            Gadget::Mortar => {
                if !self.fire_mortar(i) {
                    self.soldiers[i].queued_shot = 0.0;
                    return;
                }
            }
            Gadget::Welder | Gadget::Nothing => {}
        }
        let s = &mut self.soldiers[i];
        s.queued_shot = 0.0;
        (s.fired_t, s.fired_quiet) = (0.0, false);
        s.cooldown = 0.8;
        if g == Gadget::Mortar {
            (s.cooldown, s.mortar_cd) = (mortar::MORTAR_RELOAD, mortar::MORTAR_RELOAD);
        }
        if supply(g).0 > 0 {
            s.charges[k] -= 1;
        }
    }

    /// Liegen von diesem Soldaten schon `most` Geräte der Art, verschwindet das älteste.
    fn trim_devices(&mut self, kind: u8, owner: u8, most: usize) {
        let own = |d: &Device| d.kind == kind && d.owner == owner;
        if self.devices.iter().filter(|d| own(d)).count() >= most {
            let oldest = self.devices.iter().position(own).unwrap();
            self.devices.remove(oldest);
        }
    }

    /// Eine Kugel bringt die erste Mine oder Claymore auf ihrer Bahn zur Explosion, egal von wem.
    pub(super) fn shoot_mines(&mut self, origin: V3, dir: V3, dist: f32) {
        let hit = self.devices.iter().enumerate().filter_map(|(n, d)| {
            let high = match d.kind {
                DEV_MINE => 0.2,
                DEV_CLAYMORE => 0.4,
                _ => return None,
            };
            let (min, max) = (d.pos.sub(v3(MINE_HALF, 0.05, MINE_HALF)), d.pos.add(v3(MINE_HALF, high, MINE_HALF)));
            ray_aabb(origin, dir, min, max).filter(|t| *t <= dist + 0.1).map(|t| (t, n))
        }).min_by(|a, b| a.0.total_cmp(&b.0));
        if let Some((_, n)) = hit {
            self.devices[n].lit = true;
        }
    }

    /// Startpunkt und Geschwindigkeit eines Wurfs.
    pub fn throw_from(&self, eye: V3, dir: V3, force: f32) -> (V3, V3) {
        let hand = eye.add(dir.scale((self.level.raycast(eye, dir, 0.6) - 0.15).max(0.0)));
        (hand, dir.scale(force).add(v3(0.0, 3.0, 0.0)))
    }

    pub(super) fn place_ahead(&self, pos: V3, yaw: f32) -> V3 {
        let l = &self.level;
        let (x, z) = (pos.x - yaw.sin(), pos.z - yaw.cos());
        let inside = x > l.xmin + 0.5 && x < l.xmax - 0.5 && z > l.zmin + 0.5 && z < l.zmax - 0.5;
        let free = inside && !l.overlaps_at(x, z, pos.y, 0.3) && (l.rest_at(x, z, pos.y) - pos.y).abs() < 1.2;
        let (x, z) = if free { (x, z) } else { (pos.x, pos.z) };
        v3(x, l.rest_at(x, z, pos.y), z)
    }

    pub(super) fn spawn_device(&mut self, kind: u8, owner: u8, pos: V3, vel: V3) {
        if self.devices.len() >= MAX_DEVICES {
            // Geräte der Bots weichen zuerst.
            let old = self.devices.iter().position(|d| d.by_bot).unwrap_or(0);
            self.devices.remove(old);
        }
        let (team, by_bot) = self.index_of(owner).map_or((TEAM_PLAYERS, false), |i| (self.soldiers[i].team, self.soldiers[i].bot.is_some()));
        let power = if by_bot { tactics::skill(self.cfg.difficulty).gadget } else { 1.0 };
        // Reihum vergeben, damit ein frei gewordener Platz möglichst lange leer bleibt.
        while self.devices.iter().any(|d| d.id == self.next_device) {
            self.next_device = (self.next_device + 1) % MAX_DEVICES as u8;
        }
        self.devices.push(Device { id: self.next_device, kind, owner, team, by_bot, power, pos, vel, age: 0.0, timer: 0.0, rounds: 0, spare: 0, kit: Default::default(), lit: false, news: Default::default() });
        if kind == DEV_AMMO {
            // Auch die Kiste braucht ihre Zeit bis zur ersten Ausgabe.
            self.devices.last_mut().unwrap().timer = WORK_SECS;
        }
        self.next_device = (self.next_device + 1) % MAX_DEVICES as u8;
    }

    /// Legt eine Hauptwaffe mit Magazin und Ersatz auf den Boden; die älteste weicht, wenn zu viele liegen.
    /// `owner` ist der Gefallene, dem sie gehört (0 = getauscht): Steht er wieder auf, nimmt er sie zurück.
    pub(super) fn drop_weapon(&mut self, class: Class, kit: kit::Kit, (rounds, spare): (u16, u16), pos: V3, owner: u8) {
        if rounds + spare == 0 || self.level.too_deep_at(pos.x, pos.z, pos.y) {
            return;
        }
        if self.devices.iter().filter(|d| is_weapon(d.kind)).count() >= MAX_WEAPONS {
            let old = self.devices.iter().position(|d| is_weapon(d.kind)).unwrap();
            self.devices.remove(old);
        }
        let low = self.level.height(pos.x, pos.z);
        let ground = v3(pos.x, if !self.level.solids.boxes.is_empty() || pos.y > low + 2.0 && !self.level.lookouts.is_empty() { self.level.rest_at(pos.x, pos.z, pos.y) } else { low }, pos.z);
        self.spawn_device(DEV_WEAPON + class as u8, 0, ground, v3(0.0, 0.0, 0.0));
        let d = self.devices.last_mut().unwrap();
        (d.rounds, d.spare, d.owner, d.team, d.kit) = (rounds, spare, owner, TEAM_NONE, kit);
    }

    /// Versorgt dieser Schrank den Soldaten gerade? Nur solange das Ziel dem eigenen Team gehört und dort kein
    /// Gegner steht; im Hauptquartier immer, aber nur dessen Team. Gegenstück: `locker_open` in game.gd
    pub(super) fn locker_serves(&self, i: usize, k: usize) -> bool {
        let (s, l) = (&self.soldiers[i], &self.level.lockers[k]);
        s.vehicle.is_none() && l.serves(s.pos, s.yaw) && l.hq.map_or_else(|| self.round.owns(s.team, l.goal) && !self.round.is_contested(s.team, l.goal), |team| team == s.team)
    }

    /// Benutzen-Taste vor einem Schrank: beginnt das Auffüllen oder Heilen. true, wenn die Taste dem Schrank galt.
    pub fn use_locker(&mut self, i: usize) -> bool {
        // Wie beim Aufheben geht ein Fahrzeug in Reichweite vor.
        if !self.soldiers[i].alive || self.soldiers[i].vehicle.is_some() || self.vehicle_in_reach(i).is_some() {
            return false;
        }
        let Some(k) = (0..self.level.lockers.len()).find(|k| self.locker_serves(i, *k)) else {
            return false;
        };
        self.start_work(i, Work::Locker(k));
        true
    }

    pub(super) fn open_locker(&mut self, i: usize, k: usize) {
        let locker = self.level.lockers[k];
        let s = &mut self.soldiers[i];
        let id = s.id;
        if locker.medical {
            s.hp = 100.0;
        } else {
            // Raketen und Granaten gibt es nicht schneller als an der Munitionskiste.
            let gadgets = s.locker_cd <= 0.0;
            s.resupply(gadgets);
            if gadgets {
                s.locker_cd = AMMO_EVERY;
            }
        }
        self.event(EV_LOCKER, id, locker.medical as u8, locker.pos, locker.pos);
    }

    /// Benutzen-Taste neben einer liegenden Waffe: tauschen gegen die eigene Hauptwaffe. true, wenn getauscht.
    pub fn pick_up_weapon(&mut self, i: usize) -> bool {
        let s = &self.soldiers[i];
        // Ein Fahrzeug in Reichweite geht vor, sonst ließe es sich neben einer Waffe nicht besteigen.
        if !s.alive || s.vehicle.is_some() || s.bot.is_some() || self.vehicle_in_reach(i).is_some() {
            return false;
        }
        let pos = s.pos;
        let found = self
            .devices
            .iter()
            .enumerate()
            .filter(|(_, d)| is_weapon(d.kind) && d.pos.sub(pos).len_xz() <= PICKUP_REACH && (d.pos.y - pos.y).abs() < 2.0)
            .map(|(n, d)| (d.pos.sub(pos).len_xz(), n))
            .min_by(|a, b| a.0.total_cmp(&b.0));
        let Some((_, n)) = found else {
            return false;
        };
        let d = self.devices.remove(n);
        let s = &mut self.soldiers[i];
        let (own, own_kit, own_rounds) = (s.primary, s.kit, (s.ammo[0], s.reserve[0]));
        s.primary = Class::from_u8(d.kind - DEV_WEAPON);
        s.kit = d.kit;
        // Magazin und Ersatz bleiben, wie sie lagen: Tauschen ersetzt kein Nachladen.
        (s.ammo[0], s.reserve[0]) = (d.rounds, d.spare);
        s.select_slot(0);
        s.reload_t = 0.0;
        s.cooldown = DRAW;
        s.stowed_cd = 0.0;
        self.drop_weapon(own, own_kit, own_rounds, d.pos, 0);
        true
    }

    /// Liegt dieser Soldat so, dass ein Sanitäter des Teams an dieser Stelle ihm helfen kann?
    pub(super) fn revivable(&self, team: u8, pos: V3, k: usize) -> bool {
        // Ohne Nachschub bleibt Hilfe jederzeit möglich, einen anderen Weg zurück gibt es nicht.
        let last_hope = self.round.tickets_left(team) == 0;
        let o = &self.soldiers[k];
        o.team == team && !o.alive && (o.down_t > 0.0 || (last_hope && o.human.is_some())) && o.pos.sub(pos).len() <= REVIVE_REACH
    }

    /// Defibrillator: beginnt, den nächsten Gefallenen in Reichweite wiederzubeleben.
    fn start_revive(&mut self, i: usize) {
        let (team, pos) = (self.soldiers[i].team, self.soldiers[i].pos);
        let found = (0..self.soldiers.len())
            .filter(|k| self.revivable(team, pos, *k))
            .min_by(|a, b| self.soldiers[*a].pos.sub(pos).len().total_cmp(&self.soldiers[*b].pos.sub(pos).len()));
        if let Some(k) = found {
            self.start_work(i, Work::Revive(self.soldiers[k].id));
        }
    }

    pub(super) fn revive(&mut self, medic: u8, k: usize) {
        let o = &mut self.soldiers[k];
        o.alive = true;
        o.hp = REVIVE_HP;
        o.vy = 0.0;
        o.respawn_t = 0.0;
        o.down_t = 0.0;
        o.reload_t = 0.0;
        o.history = [o.pos; HISTORY];
        if let Some(b) = o.bot.as_mut() {
            b.stand_up(o.pos);
        }
        let (id, at, bot) = (o.id, o.pos, o.bot.is_some());
        // Dummys bekommen keine Aufträge: Wer nichts zu halten hat, bleibt gleich hier stehen.
        if bot && self.cfg.difficulty == DUMMY && (self.unstationed(k) || self.at_sea(k)) {
            self.go_home(k);
        }
        // Die beim Fallen liegen gebliebene Waffe: noch da, nimmt er sie zurück; schon getauscht, steht er ohne Munition auf.
        if let Some(n) = self.devices.iter().position(|d| is_weapon(d.kind) && d.owner == id) {
            self.devices.remove(n);
        } else if self.soldiers[k].human.is_some() && self.soldiers[k].dropped {
            self.soldiers[k].ammo[0] = 0;
            self.soldiers[k].reserve[0] = 0;
        }
        self.soldiers[k].dropped = false;
        self.credit_revive(medic);
        self.event(EV_REVIVE, medic, id, at, at);
    }

    pub fn weld(&mut self, i: usize) {
        let s = &self.soldiers[i];
        let (id, pos, yaw) = (s.id, s.pos, s.yaw);
        let found = self
            .vehicles
            .iter()
            .enumerate()
            .filter(|(k, v)| v.alive && (v.pos.y - pos.y).abs() < 3.5
                && self.vehicle_team(*k).is_none_or(|team| team == s.team))
            .map(|(k, v)| (v.pos.sub(pos).len_xz() - vehicles::spec(v.kind).radius, k))
            .filter(|(d, k)| *d <= WELD_REACH && wrap_angle(yaw_pitch_to(pos, self.vehicles[*k].pos).0 - yaw).abs() < 1.2)
            .min_by(|a, b| a.0.total_cmp(&b.0));
        let Some((_, k)) = found else { return };
        let v = &mut self.vehicles[k];
        let max = vehicles::spec(v.kind).hp;
        if v.hp >= max {
            return;
        }
        let before = v.hp;
        v.hp = (v.hp + max * WELD_RATE * WELD_INTERVAL).min(max);
        let restored = v.hp - before;
        v.idle_t = 0.0;
        let to = v.aim_point();
        let s = &mut self.soldiers[i];
        s.cooldown = WELD_INTERVAL + s.cooldown.max(-DT);
        (s.fired_t, s.fired_quiet) = (0.0, false);
        self.credit_repair(i, k, restored);
        self.event(EV_REPAIR, id, k as u8, pos.add(v3(0.0, 1.2, 0.0)), to);
    }

    /// Verdeckt eine Rauchwolke die Sicht?
    pub fn smoke_between(&self, a: V3, b: V3) -> bool {
        let ab = b.sub(a);
        let len2 = ab.len().powi(2).max(0.01);
        self.devices.iter().filter(|d| d.kind == DEV_CLOUD).any(|d| {
            let c = d.pos.add(v3(0.0, 1.2, 0.0));
            let ac = c.sub(a);
            let t = ((ac.x * ab.x + ac.y * ab.y + ac.z * ab.z) / len2).clamp(0.0, 1.0);
            a.add(ab.scale(t)).sub(c).len() < CLOUD_RADIUS
        })
    }

    pub fn step_devices(&mut self) {
        for s in &mut self.soldiers {
            s.spotted = false;
        }
        if !self.round.playing() {
            return;
        }
        let mut n = 0;
        while n < self.devices.len() {
            self.devices[n].age += DT;
            let id = self.devices[n].id;
            let stays = self.step_device(n);
            // Eine Explosion lässt Waffen fallen, und dafür kann weiter vorn die älteste verschwunden sein.
            match self.devices.iter().position(|d| d.id == id) {
                Some(at) if stays => n = at + 1,
                Some(at) => {
                    self.devices.remove(at);
                    n = at;
                }
                None => {}
            }
        }
    }

    /// false, wenn das Gerät verschwindet. Entfernt selbst nichts aus der Liste.
    fn step_device(&mut self, n: usize) -> bool {
        let d = &self.devices[n];
        let (kind, owner, team, by_bot, power, pos, age, lit) = (d.kind, d.owner, d.team, d.by_bot, d.power, d.pos, d.age, d.lit);
        match kind {
            DEV_FRAG => {
                self.roll_device(n);
                if age < 2.4 {
                    return true;
                }
                self.explode(self.devices[n].pos, FRAG_RADIUS, 130.0 * power, team, owner, None);
                false
            }
            DEV_SMOKE => {
                self.roll_device(n);
                // Erst am Boden: Eine Wolke in der Luft bliebe dort stehen.
                let at = self.devices[n].pos.add(v3(0.0, 0.05, 0.0));
                let drop = self.level.raycast(at, v3(0.0, -1.0, 0.0), 0.5);
                if age >= 1.6 && drop < 0.5 {
                    let d = &mut self.devices[n];
                    d.pos.y -= (drop - 0.05).max(0.0);
                    d.kind = DEV_CLOUD;
                    d.age = 0.0;
                }
                true
            }
            DEV_CLOUD => age < CLOUD_SECS,
            DEV_ROCKET => {
                let vel = d.vel;
                let len = vel.len() * DT;
                let dir = vel.norm();
                let shot = Shot { shooter: owner, team, origin: pos, dir, range: len, damage: 0.0, rewind: 0.0, vehicle_damage: (ROCKET_DAMAGE * combat::SHELL_BASE * power).max(0.001), kind: combat::Damage::Shell };
                let (target, dist) = self.trace(&shot);
                let d = &mut self.devices[n];
                d.vel.y -= 3.0 * DT;
                if dist < len || age > 5.0 {
                    let center = pos.add(dir.scale((dist - 0.3).max(0.0)));
                    let direct = if let combat::Target::Vehicle(v) = target { Some(v) } else { None };
                    if let Some(v) = direct {
                        self.hit_vehicle(v, shot.vehicle_damage, shot.kind, owner, center);
                    }
                    self.explode(center, ROCKET_RADIUS, ROCKET_DAMAGE * power, team, owner, direct);
                    return false;
                }
                d.pos = pos.add(dir.scale(len));
                true
            }
            DEV_BOMB => {
                let vel = d.vel;
                let len = vel.len() * DT;
                let dir = vel.norm();
                let shot = Shot { shooter: owner, team, origin: pos, dir, range: len, damage: 0.0, rewind: 0.0, vehicle_damage: BOMB_DAMAGE * combat::SHELL_BASE * power, kind: combat::Damage::Shell };
                let (target, dist) = self.trace(&shot);
                // Am Wasserspiegel zündet sie; was erst dahinter läge, trifft sie nicht direkt.
                let water = if dir.y < 0.0 && pos.y > 0.0 { pos.y / -dir.y } else { f32::INFINITY };
                let stop = dist.min(water);
                if stop < len || age > 20.0 {
                    let center = pos.add(dir.scale((stop.min(len) - 0.3).max(0.0)));
                    let direct = if let (combat::Target::Vehicle(v), true) = (target, dist <= water) { Some(v) } else { None };
                    if let Some(v) = direct {
                        self.hit_vehicle(v, shot.vehicle_damage, shot.kind, owner, center);
                    }
                    self.explode(center, BOMB_RADIUS, BOMB_DAMAGE * power, team, owner, direct);
                    return false;
                }
                let d = &mut self.devices[n];
                d.pos = pos.add(dir.scale(len));
                d.vel.y -= GRAVITY * DT;
                true
            }
            DEV_AMMO => {
                self.devices[n].timer -= DT;
                if self.devices[n].timer <= 0.0 {
                    self.devices[n].timer = AMMO_EVERY;
                    for s in &mut self.soldiers {
                        if s.team != team || !s.alive || s.vehicle.is_some() || s.pos.sub(pos).len() > AMMO_RADIUS {
                            continue;
                        }
                        s.resupply(true);
                    }
                }
                age < 40.0
            }
            DEV_CLAYMORE => {
                let eye = pos.add(v3(0.0, 0.4, 0.0));
                let near = lit || age > CLAYMORE_ARM
                    && self.soldiers.iter().any(|s| s.alive && s.team != team && s.pos.sub(pos).len() < CLAYMORE_TRIGGER && self.level.line_of_sight(eye, s.chest()));
                if near {
                    self.explode(eye, 5.0, 150.0 * power, team, owner, None);
                }
                // Bot-Claymores verfallen, damit alte Stellungen nicht vermint bleiben.
                !near && (!by_bot || age < 90.0)
            }
            DEV_MINE => {
                // Im Hauptquartier der Gegner zündet sie nicht, sonst ließe sich dort jede Ausfahrt sperren.
                if self.hq_closed(team, pos) {
                    if lit {
                        self.event(EV_EXPLOSION, owner, 0, pos, pos);
                    }
                    return !lit;
                }
                if age < MINE_ARM && !lit {
                    return true;
                }
                let over = (0..self.vehicles.len()).find(|k| {
                    let v = &self.vehicles[*k];
                    let near = v.nearest_point(pos).sub(pos);
                    v.alive && !vehicles::fixed_gun(v.kind) && self.vehicle_team(*k).is_some_and(|t| t != team) && near.len_xz() < 0.2 && near.y.abs() < 0.6
                });
                if let Some(k) = over {
                    self.hit_vehicle(k, vehicles::spec(self.vehicles[k].kind).hp * MINE_SHARE * power, combat::Damage::Shell, owner, pos);
                } else if !lit {
                    return true;
                }
                self.explode(pos.add(v3(0.0, 0.2, 0.0)), MINE_RADIUS, MINE_BLAST * power, team, owner, over);
                false
            }
            DEV_FLARE => self.step_flare(n),
            DEV_SHELL => self.step_shell(n),
            DEV_MORTAR => self.step_mortar(n),
            k if is_weapon(k) => age < WEAPON_SECS,
            _ => {
                for s in &mut self.soldiers {
                    s.spotted |= s.alive && s.team != team && s.pos.sub(pos).len_xz() < SENSOR_RADIUS;
                }
                age < 45.0
            }
        }
    }

    fn roll_device(&mut self, n: usize) {
        let d = &mut self.devices[n];
        roll(&self.level, &mut d.pos, &mut d.vel);
    }
}

/// Ein Takt eines Wurfkörpers: fliegt, prallt ab, bleibt liegen.
pub fn roll(l: &Level, pos: &mut V3, vel: &mut V3) {
    const SIZE: f32 = 0.08;
    if *vel == V3::default() {
        return;
    }
    vel.y -= 14.0 * DT;
    let step = vel.scale(DT);
    let len = step.len();
    let dir = vel.norm();
    let hit = l.raycast(*pos, dir, len + SIZE);
    if hit < len + SIZE {
        *pos = pos.add(dir.scale((hit - SIZE).max(0.0)));
        let floor = l.raycast(pos.add(v3(0.0, 0.05, 0.0)), v3(0.0, -1.0, 0.0), 0.35) < 0.35;
        if floor {
            *vel = v3(vel.x * 0.55, vel.y.abs() * 0.3, vel.z * 0.55);
            if vel.len() < 1.2 {
                *vel = V3::default();
            }
        } else {
            *vel = v3(vel.x * -0.3, vel.y, vel.z * -0.3);
        }
    } else {
        *pos = pos.add(step);
    }
    pos.x = pos.x.clamp(l.xmin + 0.5, l.xmax - 0.5);
    pos.z = pos.z.clamp(l.zmin + 0.5, l.zmax - 0.5);
    pos.y = pos.y.max(l.height(pos.x, pos.z) + 0.02);
}
