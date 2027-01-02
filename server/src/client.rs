//! Schlanker Protokoll-Client für Integrationstests und Lastmessungen (kein Spielclient).

use std::io;
use std::net::{SocketAddr, UdpSocket};
use std::time::{Duration, Instant};

use crate::auth::{self, Challenge, Id, Proof};
use crate::level::MAX_OBJECTIVES;
use crate::math::V3;
use crate::proto::*;
use crate::sim::{Class, Cmd, SPAWN_ANY};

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
    pub bot_tickets: u16,
    pub progress: [u8; MAX_OBJECTIVES],
    pub reversed: bool,
    pub level_hash: u32,
    /// Fenster und Bitmaske der umgefallenen Bäume
    pub trees: (u16, u64),
    /// Eigene Nummer und eigenes Team (0 = Team 1)
    pub player: u8,
    pub team: u8,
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
    /// Marken: Nummer, Art, Rufer, Ort
    pub pings: Vec<(u8, u8, u8, V3)>,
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
    s.bot_tickets = r.u16()?;
    for p in &mut s.progress {
        *p = r.u8()?;
    }
    r.u8()?; // umkämpft
    s.reversed = r.u8()? & 0x40 != 0; // außerdem: Ziele der Menschen, Verlängerung
    r.u8()?; // Ziele der Bots
    s.level_hash = r.u32()?;
    r.u8()?; // nächste Runde
    r.u8()?; // Wetter
    s.trees = (r.u16()?, r.u32()? as u64 | (r.u32()? as u64) << 32);
    (s.player, s.team) = (r.u8()?, r.u8()?);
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
    for _ in 0..12 {
        r.u8()?; // Slot, Ausrüstung, Liegezeit, Bomben, Zeit außerhalb, Ersatzmunition, Hauptwaffe
    }
    r.u16()?; // Anbauteile
    r.u8()?; // laufende Tätigkeit
    for _ in 0..r.u8()? {
        let (id, kind, owner, _) = (r.u8()?, r.u8()?, r.u8()?, r.u8()?);
        s.pings.push((id, kind, owner, r.pos()?));
    }
    for _ in 0..r.u8()? {
        let (id, flags, hp) = (r.u8()?, r.u8()?, r.u8()? & 0x7F); // Bit 7: Panzermine in der Hand
        let seat = if flags & 0x40 != 0 { Some((r.u8()?, r.u8()?)) } else { None };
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

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct AdminState {
    pub ack: u32,
    pub result: u8,
    pub admin: bool,
    pub difficulty: u8,
    pub bans: u8,
    pub players: u8,
    pub bots: bool,
    /// Plätze von Team 1
    pub team_one: u8,
}

/// Was der Server vor der Teamwahl schickt.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Lobby {
    pub level_hash: u32,
    pub reversed: bool,
    /// Menschen und Bots je Team
    pub humans: [u8; 2],
    pub bots: [u8; 2],
}

fn parse_lobby(r: &mut Reader) -> Option<Lobby> {
    let (level_hash, reversed) = (r.u32()?, r.u8()? & 1 != 0);
    let [one, two] = [(r.u8()?, r.u8()?), (r.u8()?, r.u8()?)];
    Some(Lobby { level_hash, reversed, humans: [one.0, two.0], bots: [one.1, two.1] })
}

fn parse_admin(r: &mut Reader) -> Option<AdminState> {
    Some(AdminState { ack: r.u32()?, result: r.u8()?, admin: r.u8()? != 0, difficulty: r.u8()?, bans: r.u8()?, players: r.u8()?, bots: r.u8()? != 0, team_one: r.u8()? })
}

pub struct Client {
    socket: UdpSocket,
    nonce: u32,
    challenge: Challenge,
    id: Id,
    admin_seal: Proof,
    pub session: u32,
    /// Nummer der eigenen Figur; 0 bis zur Teamwahl
    pub player: u8,
    pub lobby: Lobby,
    pub level_hash: u32,
    pub admin_available: bool,
    pub admin: AdminState,
    /// Letzte Antwort auf einen Fehlerbericht: Nummer, angekommene Stücke, Stand
    pub report: (u32, u32, u8),
    /// Grund, falls der Server die Sitzung beendet hat.
    pub rejected: Option<u8>,
    /// Wird mit fortlaufender Nummer bei jedem `send` übertragen.
    pub cmd: Cmd,
    history: Vec<Cmd>,
    pub last: Snapshot,
    pub snapshots: u32,
    pub largest: usize,
}

impl Client {
    pub fn connect(server: SocketAddr, name: &str, class: Class) -> io::Result<Client> {
        Self::connect_with(server, name, class, None)
    }

    /// `base`: Grundschlüssel des Serverpassworts
    pub fn connect_with(server: SocketAddr, name: &str, class: Class, base: Option<&Proof>) -> io::Result<Client> {
        let mut c = Self::connect_to(server, name, class, base)?;
        c.choose(1)?;
        Ok(c)
    }

    /// Wählt ein Team (1 oder 2), steigt am besten Platz ein und wartet auf die eigene Figur.
    pub fn choose(&mut self, team: u8) -> io::Result<()> {
        (self.cmd.team, self.cmd.spawn) = (team, SPAWN_ANY);
        let started = Instant::now();
        while started.elapsed() < Duration::from_secs(5) {
            self.send();
            std::thread::sleep(Duration::from_millis(33));
            self.poll();
            if self.last.alive {
                return Ok(());
            }
            if let Some(reason) = self.rejected {
                return Err(io::Error::other(format!("vom Server abgelehnt: {reason}")));
            }
        }
        Err(io::Error::new(io::ErrorKind::TimedOut, "keine Figur vom Server"))
    }

    /// Tritt bei, ohne schon ein Team zu wählen.
    pub fn connect_to(server: SocketAddr, name: &str, class: Class, base: Option<&Proof>) -> io::Result<Client> {
        let socket = UdpSocket::bind(if server.ip().is_loopback() { "127.0.0.1:0" } else { "0.0.0.0:0" })?;
        socket.connect(server)?;
        socket.set_read_timeout(Some(Duration::from_millis(200)))?;
        let nonce = std::process::id() ^ (socket.local_addr()?.port() as u32) << 16;
        let started = Instant::now();
        let mut buf = [0u8; 2048];
        let mut proof = None;
        let id = auth::challenge();
        while started.elapsed() < Duration::from_secs(5) {
            socket.send(&hello(nonce, name, proof))?;
            let Ok(n) = socket.recv(&mut buf) else { continue };
            let mut r = Reader::new(&buf[..n]);
            let Some((kind, _)) = r.header() else { continue };
            if kind == REJECT {
                return Err(io::Error::other(format!("vom Server abgelehnt: {}", buf[8])));
            }
            if kind == CHALLENGE && r.u32() == Some(nonce) {
                let Some(base) = base else {
                    return Err(io::Error::other(format!("vom Server abgelehnt: {REJECT_PASSWORD}")));
                };
                proof = r.bytes().map(|c| (c, id, auth::proof(&auth::seal(base, auth::JOIN, &id), nonce, &c, &[])));
                continue;
            }
            if kind == WELCOME && r.u32() == Some(nonce) {
                let (Some(session), Some(level_hash)) = (r.u32(), r.u32()) else { continue };
                let (_, _, Some(flags), Some(challenge)) = (r.u8(), r.u8(), r.u8(), r.bytes()) else { continue };
                socket.set_nonblocking(true)?;
                return Ok(Client {
                    socket,
                    nonce,
                    challenge,
                    id,
                    admin_seal: Proof::default(),
                    session,
                    player: 0,
                    lobby: Lobby::default(),
                    level_hash,
                    admin_available: flags & 1 != 0,
                    admin: AdminState::default(),
                    report: (0, 0, 0),
                    rejected: None,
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

    /// Setzt die Sitzung nach einem Abbruch von einem neuen Port aus fort. Err nennt den Ablehnungsgrund.
    pub fn resume(&mut self) -> Result<(), u8> {
        let server = self.socket.peer_addr().map_err(|_| 0)?;
        self.socket = UdpSocket::bind("127.0.0.1:0").and_then(|s| s.connect(server).map(|_| s)).map_err(|_| 0)?;
        let _ = self.socket.set_read_timeout(Some(Duration::from_millis(200)));
        let started = Instant::now();
        let mut buf = [0u8; 2048];
        while started.elapsed() < Duration::from_secs(5) {
            self.send_raw(&resume(self.nonce, self.session));
            let Ok(n) = self.socket.recv(&mut buf) else { continue };
            match Reader::new(&buf[..n]).header() {
                Some((WELCOME, _)) => {
                    let _ = self.socket.set_nonblocking(true);
                    return Ok(());
                }
                Some((REJECT, _)) => return Err(buf[8]),
                _ => {}
            }
        }
        Err(0)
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
            let mut r = Reader::new(&buf[..n]);
            match r.header() {
                Some((ADMIN_STATE, _)) => self.admin = parse_admin(&mut r).unwrap_or(self.admin),
                Some((LOBBY, _)) => self.lobby = parse_lobby(&mut r).unwrap_or(self.lobby),
                Some((REPORT_ACK, _)) => self.report = (r.u32().unwrap_or(0), r.u32().unwrap_or(0), r.u8().unwrap_or(0)),
                Some((REJECT, _)) => self.rejected = buf[..n].get(8).copied(),
                _ => {}
            }
            if let Some(mut s) = parse_snapshot(&buf[..n]) {
                if s.tick > self.last.tick {
                    self.largest = self.largest.max(n);
                    self.snapshots += 1;
                    s.absorb(&self.last);
                    self.player = s.player;
                    self.last = s;
                }
            }
        }
    }

    pub fn entity(&self, id: u8) -> Option<&Entity> {
        self.last.entities.iter().find(|e| e.id == id)
    }

    /// Adminbefehl mit Nachweis; `args` folgt der Aktion.
    pub fn admin_packet(&self, number: u32, action: u8, args: &[u8]) -> Vec<u8> {
        let mut w = Writer::packet(ADMIN);
        w.u32(self.session);
        w.u32(number);
        w.u8(action);
        w.0.extend_from_slice(args);
        let proof = auth::proof(&self.admin_seal, self.nonce, &self.challenge, &w.0[8..]);
        w.0.extend_from_slice(&proof);
        w.0
    }

    /// Ein Stück eines Fehlerberichts mit zusammen `total` Bytes.
    pub fn report_chunk(&self, id: u32, total: u32, index: u32, chunk: &[u8]) {
        let mut w = Writer::packet(REPORT);
        for v in [self.session, id, total, index] {
            w.u32(v);
        }
        w.0.extend_from_slice(chunk);
        self.send_raw(&w.0);
    }

    pub fn id(&self) -> &Id {
        &self.id
    }

    pub fn send_raw(&self, packet: &[u8]) {
        let _ = self.socket.send(packet);
    }

    /// Schickt einen Adminbefehl einmal.
    pub fn admin(&self, number: u32, action: u8, args: &[u8]) {
        self.send_raw(&self.admin_packet(number, action, args));
    }

    pub fn login(&mut self, number: u32, base: &Proof) {
        self.admin_seal = auth::seal(base, auth::ADMIN, &self.id);
        self.admin(number, ADMIN_LOGIN, &self.id);
    }

    pub fn bye(&self) {
        let mut w = Writer::packet(BYE);
        w.u32(self.session);
        let _ = self.socket.send(&w.0);
    }
}
