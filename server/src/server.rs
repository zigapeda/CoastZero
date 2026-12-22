//! UDP-Schleife: ein Thread, fester Takt, Messwerte.

use std::io::{self, Write as _};
use std::net::{SocketAddr, UdpSocket};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use crate::math::Rng;
use crate::proto::*;
use crate::sim::{Class, Config, World, DT, TICK_RATE};

const TIMEOUT: Duration = Duration::from_secs(5);

#[derive(Clone, Default)]
pub struct NetSim {
    /// Verlust in Prozent je Richtung (nur für Tests).
    pub loss: f32,
    /// Zusätzliche Verzögerung eingehender Pakete, gleichverteilt bis zu so vielen ms (nur für Tests).
    pub jitter_ms: f32,
}

struct Session {
    token: u32,
    nonce: u32,
    addr: SocketAddr,
    player: u8,
    seen: Instant,
}

#[derive(Default)]
struct Stats {
    ticks_us: Vec<u32>,
    bytes_in: u64,
    bytes_out: u64,
    max_packet: usize,
    late: u32,
}

pub struct Server {
    socket: UdpSocket,
    pub world: World,
    sessions: Vec<Session>,
    rng: Rng,
    netsim: NetSim,
    delayed: Vec<(Instant, SocketAddr, Vec<u8>)>,
    stats: Stats,
    pub stats_every: Option<Duration>,
    pub verbose: bool,
}

impl Server {
    pub fn bind(addr: &str, cfg: Config, netsim: NetSim) -> io::Result<Server> {
        let socket = UdpSocket::bind(addr)?;
        socket.set_nonblocking(true)?;
        let seed = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_nanos() as u64).unwrap_or(1);
        Ok(Server {
            socket,
            world: World::new(cfg),
            sessions: vec![],
            rng: Rng::new(seed),
            netsim,
            delayed: vec![],
            stats: Stats::default(),
            stats_every: None,
            verbose: true,
        })
    }

    pub fn local_addr(&self) -> io::Result<SocketAddr> {
        self.socket.local_addr()
    }

    fn log(&self, msg: &str) {
        if self.verbose {
            println!("{msg}");
            let _ = io::stdout().flush();
        }
    }

    fn lost(&mut self) -> bool {
        self.netsim.loss > 0.0 && self.rng.unit() * 100.0 < self.netsim.loss
    }

    fn send(&mut self, addr: SocketAddr, data: &[u8]) {
        self.stats.max_packet = self.stats.max_packet.max(data.len());
        if self.lost() {
            return;
        }
        if let Ok(n) = self.socket.send_to(data, addr) {
            self.stats.bytes_out += n as u64;
        }
    }

    fn receive(&mut self) {
        let mut buf = [0u8; 2048];
        // Obergrenze je Takt, damit eine Paketflut den Takt nicht anhält.
        for _ in 0..1024 {
            match self.socket.recv_from(&mut buf) {
                Ok((n, addr)) => {
                    self.stats.bytes_in += n as u64;
                    if self.lost() {
                        continue;
                    }
                    if self.netsim.jitter_ms > 0.0 {
                        let ms = self.rng.range(0.0, self.netsim.jitter_ms);
                        self.delayed.push((Instant::now() + Duration::from_micros((ms * 1000.0) as u64), addr, buf[..n].to_vec()));
                    } else {
                        self.handle(addr, &buf[..n]);
                    }
                }
                Err(e) if e.kind() == io::ErrorKind::WouldBlock => break,
                // Z. B. ICMP "port unreachable" eines beendeten Clients.
                Err(_) => continue,
            }
        }
        if !self.delayed.is_empty() {
            let now = Instant::now();
            let mut due: Vec<_> = vec![];
            self.delayed.retain(|p| {
                if p.0 <= now {
                    due.push(p.clone());
                    false
                } else {
                    true
                }
            });
            due.sort_by_key(|p| p.0);
            for (_, addr, data) in due {
                self.handle(addr, &data);
            }
        }
    }

    fn handle(&mut self, addr: SocketAddr, data: &[u8]) {
        let mut r = Reader::new(data);
        let Some((kind, version)) = r.header() else { return };
        if version != VERSION {
            if kind == HELLO {
                let nonce = r.u32().unwrap_or(0);
                self.reject(addr, nonce, REJECT_VERSION);
            }
            return;
        }
        match kind {
            DISCOVER if data.len() == DISCOVER_BYTES => {
                let Some(nonce) = r.u32() else { return };
                let mut reply = Writer::packet(SERVER_INFO);
                reply.u32(nonce);
                reply.u8(self.sessions.len() as u8);
                reply.u8(self.world.cfg.max_players as u8);
                reply.u8(u8::from(self.world.cfg.free_order));
                reply.str(self.world.leg().id());
                if reply.0.len() <= DISCOVER_BYTES {
                    self.send(addr, &reply.0);
                }
            }
            HELLO => {
                let (Some(nonce), Some(class), Some(name)) = (r.u32(), r.u8(), r.str()) else { return };
                if let Some(s) = self.sessions.iter().find(|s| s.addr == addr) {
                    if s.nonce == nonce {
                        let (token, player) = (s.token, s.player);
                        self.welcome(addr, nonce, token, player);
                        return;
                    }
                    // Neuer Start vom selben Port: alte Sitzung ablösen.
                    let old = s.player;
                    self.drop_player(old, "ersetzt");
                }
                let name = if name.trim().is_empty() { "Rekrut".to_string() } else { name };
                let Some(player) = self.world.add_human(&name, Class::from_u8(class)) else {
                    self.reject(addr, nonce, REJECT_FULL);
                    return;
                };
                let token = (self.rng.next_u64() >> 16) as u32 | 1;
                self.sessions.push(Session { token, nonce, addr, player, seen: Instant::now() });
                self.log(&format!("+ Spieler {player} '{name}' von {addr} ({} verbunden)", self.sessions.len()));
                self.welcome(addr, nonce, token, player);
            }
            INPUT => {
                let (Some(token), Some(count)) = (r.u32(), r.u8()) else { return };
                let Some(s) = self.sessions.iter_mut().find(|s| s.token == token && s.addr == addr) else { return };
                s.seen = Instant::now();
                let player = s.player;
                for _ in 0..(count as usize).min(MAX_CMDS) {
                    let Some(cmd) = read_cmd(&mut r) else { return };
                    self.world.push_cmd(player, cmd);
                }
            }
            BYE => {
                let Some(token) = r.u32() else { return };
                if let Some(s) = self.sessions.iter().find(|s| s.token == token && s.addr == addr) {
                    let player = s.player;
                    self.drop_player(player, "abgemeldet");
                }
            }
            _ => {}
        }
    }

    fn drop_player(&mut self, player: u8, why: &str) {
        self.sessions.retain(|s| s.player != player);
        self.world.remove_human(player);
        self.log(&format!("- Spieler {player} {why} ({} verbunden)", self.sessions.len()));
    }

    fn welcome(&mut self, addr: SocketAddr, nonce: u32, token: u32, player: u8) {
        let mut w = Writer::packet(WELCOME);
        w.u32(nonce);
        w.u32(token);
        w.u8(player);
        w.u32(self.world.level.hash);
        w.u8(TICK_RATE as u8);
        w.u8(self.world.leg().reversed as u8);
        self.send(addr, &w.0);
    }

    fn reject(&mut self, addr: SocketAddr, nonce: u32, reason: u8) {
        let mut w = Writer::packet(REJECT);
        w.u32(nonce);
        w.u8(reason);
        self.send(addr, &w.0);
    }

    fn tick(&mut self) {
        let started = Instant::now();
        self.receive();
        let stale: Vec<u8> = self.sessions.iter().filter(|s| s.seen.elapsed() > TIMEOUT).map(|s| s.player).collect();
        for p in stale {
            self.drop_player(p, "Zeitüberschreitung");
        }
        let phase = self.world.round.phase;
        let done = self.world.round.done;
        let round = self.world.round.id;
        self.world.step();
        for (k, o) in self.world.level.objectives.iter().enumerate() {
            if self.world.round.done[k] && !done[k] {
                self.log(&format!("* Ziel {} eingenommen", o.name));
            }
        }
        if self.world.round.id != round {
            let leg = self.world.leg();
            self.log(&format!("* Runde {}: {} · Start {}", self.world.round.id, leg.id(), leg.side()));
        } else if self.world.round.phase != phase {
            self.log(&format!("* Runde {}: {:?}", self.world.round.id, self.world.round.phase));
        }
        let roster = (self.world.tick % TICK_RATE == 0).then(|| self.world.roster());
        let targets: Vec<(SocketAddr, u8)> = self.sessions.iter().map(|s| (s.addr, s.player)).collect();
        for (addr, player) in targets {
            if let Some(snap) = self.world.snapshot_for(player) {
                self.send(addr, &snap);
            }
            if let Some(r) = &roster {
                self.send(addr, r);
            }
        }
        if self.stats_every.is_some() {
            self.stats.ticks_us.push(started.elapsed().as_micros() as u32);
        }
    }

    fn report(&mut self, window: Duration) {
        let mut t = std::mem::take(&mut self.stats.ticks_us);
        if t.is_empty() {
            return;
        }
        t.sort_unstable();
        let mean = t.iter().map(|v| *v as u64).sum::<u64>() as f64 / t.len() as f64;
        let pick = |q: f64| t[((t.len() - 1) as f64 * q) as usize];
        let secs = window.as_secs_f64();
        let bots_alive = self.world.soldiers.iter().filter(|s| s.bot.is_some() && s.alive).count();
        println!(
            "STATS clients={} bots={} bots_alive={} ticks={} tick_mean_us={:.0} tick_p99_us={} tick_max_us={} late={} out_kib_s={:.1} in_kib_s={:.1} max_packet={}",
            self.sessions.len(),
            self.world.soldiers.iter().filter(|s| s.bot.is_some()).count(),
            bots_alive,
            t.len(),
            mean,
            pick(0.99),
            t[t.len() - 1],
            self.stats.late,
            self.stats.bytes_out as f64 / 1024.0 / secs,
            self.stats.bytes_in as f64 / 1024.0 / secs,
            self.stats.max_packet,
        );
        let _ = io::stdout().flush();
        self.stats.bytes_in = 0;
        self.stats.bytes_out = 0;
        self.stats.late = 0;
    }

    /// Läuft, bis `stop` true liefert.
    pub fn run(&mut self, mut stop: impl FnMut() -> bool) {
        let step = Duration::from_secs_f32(DT);
        let mut next = Instant::now();
        let mut reported = Instant::now();
        while !stop() {
            self.tick();
            next += step;
            let now = Instant::now();
            if next > now {
                std::thread::sleep(next - now);
            } else {
                self.stats.late += 1;
                // Nicht endlos nachholen.
                if now - next > step * 5 {
                    next = now;
                }
            }
            if let Some(every) = self.stats_every {
                if reported.elapsed() >= every {
                    self.report(reported.elapsed());
                    reported = Instant::now();
                }
            }
        }
    }
}
