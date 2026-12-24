//! Schlanker Protokoll-Client für Integrationstests und Lastmessungen (kein Spielclient).

use std::io;
use std::net::{SocketAddr, UdpSocket};
use std::time::{Duration, Instant};

use crate::level::MAX_OBJECTIVES;
use crate::math::V3;
use crate::proto::*;
use crate::sim::{Class, Cmd};

#[derive(Clone, Debug, Default)]
pub struct Entity {
    pub id: u8,
    pub flags: u8,
    pub hp: u8,
    pub crouching: bool,
    pub prone: bool,
    /// Bei Insassen die Position des Fahrzeugs.
    pub pos: V3,
    /// (Fahrzeug, Sitz)
    pub seat: Option<(u8, u8)>,
}

#[derive(Clone, Debug, Default)]
pub struct VehicleState {
    pub id: u8,
    pub kind: u8,
    pub pos: V3,
    pub driver: u8,
    pub crew: u8,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct DeviceState {
    pub id: u8,
    pub kind: u8,
    pub pos: V3,
}

#[derive(Clone, Debug, Default)]
pub struct Snapshot {
    pub tick: u32,
    pub round: u16,
    pub phase: u8,
    pub stage: u8,
    pub tickets: u16,
    pub progress: [u8; MAX_OBJECTIVES],
    pub reversed: bool,
    pub level_hash: u32,
    /// Fenster und Bitmaske der umgefallenen Bäume
    pub trees: (u8, u64),
    pub ack: u32,
    pub pos: V3,
    pub hp: u8,
    pub ammo: u8,
    pub vy: f32,
    pub crouching: bool,
    pub prone: bool,
    pub alive: bool,
    pub vehicle: u8,
    pub class: u8,
    pub entities: Vec<Entity>,
    pub vehicles: Vec<VehicleState>,
    /// Belegte Geräteplätze als Bitmaske.
    pub slots: u64,
    pub devices: Vec<DeviceState>,
    pub events: Vec<u8>,
    pub bytes: usize,
}

pub fn parse_snapshot(data: &[u8]) -> Option<Snapshot> {
    let mut r = Reader::new(data);
    if r.header()? != (SNAPSHOT, VERSION) {
        return None;
    }
    let mut s = Snapshot { bytes: data.len(), ..Snapshot::default() };
    s.tick = r.u32()?;
    s.round = r.u16()?;
    s.phase = r.u8()?;
    s.stage = r.u8()?;
    r.u8()?; // Neustart in s
    r.u16()?; // Restzeit
    s.tickets = r.u16()?;
    for p in &mut s.progress {
        *p = r.u8()?;
    }
    r.u8()?; // umkämpft
    s.reversed = r.u8()? & 0x40 != 0; // außerdem: erobert, Modus
    s.level_hash = r.u32()?;
    r.u8()?; // nächste Runde
    s.trees = (r.u8()?, r.u32()? as u64 | (r.u32()? as u64) << 32);
    s.ack = r.u32()?;
    s.pos = V3 { x: r.f32()?, y: r.f32()?, z: r.f32()? };
    s.hp = r.u8()?;
    s.ammo = r.u8()?;
    r.u8()?;
    r.u8()?;
    r.u8()?;
    let flags = r.u8()?;
    s.alive = flags & 1 != 0;
    s.crouching = flags & 4 != 0;
    s.prone = flags & 16 != 0;
    s.vehicle = r.u8()?;
    r.u8()?;
    s.class = r.u8()?;
    r.u8()?; // Ladezeit
    s.vy = r.f32()?;
    for _ in 0..10 {
        r.u8()?; // Slot, Ausrüstung, Liegezeit, Bomben, Zeit außerhalb, Ersatzmunition, Hauptwaffe
    }
    for _ in 0..r.u8()? {
        let (id, flags, hp) = (r.u8()?, r.u8()?, r.u8()?);
        let seat = if flags & 0x40 != 0 { Some(r.u8()?).map(|b| (b >> 3, b & 7)) } else { None };
        let pos = if seat.is_none() { r.pos()? } else { V3::default() };
        r.u16()?;
        r.i8()?;
        let pose = r.u8()?;
        let (crouching, prone) = (pose & 1 != 0, pose & 64 != 0);
        s.entities.push(Entity { id, flags, hp, pos, crouching, prone, seat });
    }
    for _ in 0..r.u8()? {
        let id = r.u8()?;
        let kind = r.u8()?;
        r.u8()?;
        r.u8()?;
        let pos = r.pos()?;
        r.u16()?;
        r.i8()?;
        r.i8()?;
        r.u16()?;
        s.vehicles.push(VehicleState { id, kind, pos, driver: 0, crew: 0 });
    }
    s.slots = r.u32()? as u64 | (r.u32()? as u64) << 32;
    for _ in 0..r.u8()? {
        s.devices.push(DeviceState { id: r.u8()?, kind: r.u8()?, pos: r.pos()? });
    }
    for _ in 0..r.u8()? {
        r.u16()?;
        s.events.push(r.u8()?);
        r.u8()?;
        r.u8()?;
        r.u8()?;
        r.pos()?;
        r.pos()?;
    }
    s.seat_crew();
    Some(s)
}

impl Snapshot {
    /// Ergänzt, was dieses Paket nicht enthält, aus dem vorigen Stand.
    pub fn absorb(&mut self, before: &Snapshot) {
        if (before.level_hash, before.reversed) != (self.level_hash, self.reversed) {
            return;
        }
        let missing: Vec<_> = before.vehicles.iter().filter(|v| self.vehicles.iter().all(|n| n.id != v.id)).cloned().collect();
        self.vehicles.extend(missing);
        let missing: Vec<_> = before.devices.iter().filter(|d| self.slots >> d.id & 1 == 1 && self.devices.iter().all(|n| n.id != d.id)).cloned().collect();
        self.devices.extend(missing);
        self.seat_crew();
    }

    fn seat_crew(&mut self) {
        for v in &mut self.vehicles {
            (v.driver, v.crew) = (0, 0);
            for e in &mut self.entities {
                if let Some((_, seat)) = e.seat.filter(|s| s.0 == v.id) {
                    e.pos = v.pos;
                    v.crew += 1;
                    if seat == 0 {
                        v.driver = e.id;
                    }
                }
            }
        }
    }
}

pub struct Client {
    socket: UdpSocket,
    pub session: u32,
    pub player: u8,
    pub level_hash: u32,
    /// Wird mit fortlaufender Nummer bei jedem `send` übertragen.
    pub cmd: Cmd,
    history: Vec<Cmd>,
    pub last: Snapshot,
    pub snapshots: u32,
    pub largest: usize,
}

impl Client {
    pub fn connect(server: SocketAddr, name: &str, class: Class) -> io::Result<Client> {
        let socket = UdpSocket::bind(if server.ip().is_loopback() { "127.0.0.1:0" } else { "0.0.0.0:0" })?;
        socket.connect(server)?;
        socket.set_read_timeout(Some(Duration::from_millis(200)))?;
        let nonce = std::process::id() ^ (socket.local_addr()?.port() as u32) << 16;
        let started = Instant::now();
        let mut buf = [0u8; 2048];
        while started.elapsed() < Duration::from_secs(5) {
            socket.send(&hello(nonce, class as u8, name))?;
            let Ok(n) = socket.recv(&mut buf) else { continue };
            let mut r = Reader::new(&buf[..n]);
            let Some((kind, _)) = r.header() else { continue };
            if kind == REJECT {
                return Err(io::Error::other("vom Server abgelehnt"));
            }
            if kind == WELCOME && r.u32() == Some(nonce) {
                let (Some(session), Some(player), Some(level_hash)) = (r.u32(), r.u8(), r.u32()) else { continue };
                socket.set_nonblocking(true)?;
                return Ok(Client {
                    socket,
                    session,
                    player,
                    level_hash,
                    cmd: Cmd { class: class as u8, ..Cmd::default() },
                    history: vec![],
                    last: Snapshot::default(),
                    snapshots: 0,
                    largest: 0,
                });
            }
        }
        Err(io::Error::new(io::ErrorKind::TimedOut, "keine Antwort vom Server"))
    }

    pub fn send(&mut self) {
        self.cmd.seq += 1;
        self.cmd.view_tick = self.last.tick as f32;
        self.history.push(self.cmd);
        let excess = self.history.len().saturating_sub(MAX_CMDS);
        self.history.drain(..excess);
        let _ = self.socket.send(&input(self.session, &self.history));
    }

    pub fn poll(&mut self) {
        let mut buf = [0u8; 2048];
        while let Ok(n) = self.socket.recv(&mut buf) {
            if let Some(mut s) = parse_snapshot(&buf[..n]) {
                if s.tick > self.last.tick {
                    self.largest = self.largest.max(n);
                    self.snapshots += 1;
                    s.absorb(&self.last);
                    self.last = s;
                }
            }
        }
    }

    pub fn entity(&self, id: u8) -> Option<&Entity> {
        self.last.entities.iter().find(|e| e.id == id)
    }

    pub fn bye(&self) {
        let mut w = Writer::packet(BYE);
        w.u32(self.session);
        let _ = self.socket.send(&w.0);
    }
}
