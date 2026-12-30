//! UDP-Schleife: ein Thread, fester Takt, Messwerte.

use std::io::{self, Write as _};
use std::net::{IpAddr, SocketAddr, UdpSocket};
use std::path::PathBuf;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use crate::auth::{self, Challenge, Id, Proof, PROOF_BYTES};
use crate::level::MAPS;
use crate::math::Rng;
use crate::proto::*;
use crate::report::{self, Upload};
use crate::rotation::{has_night, Leg, Weather};
use crate::sim::{Class, Config, World, DT, MAX_DIFFICULTY, TEAM_BOTS, TEAM_PLAYERS, TICK_RATE};

const TIMEOUT: Duration = Duration::from_secs(5);
/// So lange bleibt der Platz nach einem Verbindungsabbruch reserviert; Gegenstück: RESUME_SECS in client/scripts/game.gd
pub const RESERVED: Duration = Duration::from_secs(60);
/// So oft sieht ein leerer Server nach Post; das Gefecht ruht dann ohnehin.
const IDLE_STEP: Duration = Duration::from_millis(100);
/// Jeder wievielte Takt geht vor der Teamwahl als LOBBY hinaus.
const LOBBY_EVERY: u32 = 3;
/// So lange bleibt eine Adresse nach einem falschen Passwort ungehört, damit niemand Passwörter durchprobiert.
/// Der Client wiederholt seine Pakete, ein richtiger zweiter Versuch kommt also von selbst durch.
const PASSWORD_PAUSE: Duration = Duration::from_secs(1);

/// So oft sucht der Server nach abgelaufenen Fehlerberichten.
const CLEAN_EVERY: Duration = Duration::from_secs(3600);

/// So lange gilt eine Challenge; der Client gibt nach 6 s auf.
const CHALLENGE_TTL: Duration = Duration::from_secs(10);
/// Mehr offene Beitritte merkt sich der Server nicht, die ältesten verfallen.
const MAX_ASKED: usize = 256;

/// Grundschlüssel der Passwörter. None bedeutet: ohne Passwort beitreten bzw. keine Verwaltung über den Client.
#[derive(Clone, Default)]
pub struct Access {
    pub join: Option<Proof>,
    pub admin: Option<Proof>,
    /// Selbst gehostet: Nur der Host kennt das Adminpasswort, Gästen wird keine Verwaltung angeboten.
    pub host_only: bool,
}

impl Access {
    /// Leer bedeutet: kein Passwort. Rechnet je Passwort einen Sekundenbruchteil.
    pub fn new(password: &str, admin_password: &str) -> Access {
        let key = |text: &str| (!text.is_empty()).then(|| auth::base_key(text));
        Access { join: key(password), admin: key(admin_password), host_only: false }
    }
}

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
    name: String,
    /// Nummer der Figur; 0, bis der Spieler ein Team gewählt hat.
    player: u8,
    seen: Instant,
    /// Siegel, mit dem sich der Spieler als Admin angemeldet hat.
    admin: Option<Proof>,
    /// Bindet die Nachweise der Adminbefehle an diese Sitzung.
    challenge: Challenge,
    /// Nummer und Ergebnis des letzten ausgeführten Adminbefehls.
    admin_ack: (u32, u8),
    /// Letzter Fehlerbericht dieses Spielers.
    report: Option<Upload>,
}

/// Beitritt, der noch das Passwort nachweisen muss.
struct Asked {
    addr: SocketAddr,
    nonce: u32,
    challenge: Challenge,
    at: Instant,
}

/// Sitzung mit abgerissener Verbindung. Ihr Platz bleibt eine Weile frei.
struct Away {
    session: Session,
    /// Runde, in der sie abriss; danach gibt es nichts mehr, wohin sie zurückkönnte.
    round: u16,
    since: Instant,
}

/// Entfernte Sitzung, deren Client es vielleicht noch nicht weiß.
struct Removed {
    token: u32,
    nonce: u32,
    addr: SocketAddr,
    reason: u8,
    at: Instant,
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
    pub access: Access,
    /// Ordner für Fehlerberichte der Spieler; None nimmt keine an.
    pub reports: Option<PathBuf>,
    /// Datenschutzerklärung des Betreibers, die Clients vor dem Beitritt zeigen; leer: keine.
    pub privacy: String,
    sessions: Vec<Session>,
    away: Vec<Away>,
    /// Siehe `RESERVED`; Tests kürzen es ab.
    pub reserved: Duration,
    removed: Vec<Removed>,
    banned: Vec<IpAddr>,
    asked: Vec<Asked>,
    /// Letzter falscher Passwortversuch je Adresse.
    misses: Vec<(IpAddr, Instant)>,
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
            access: Access::default(),
            reports: None,
            privacy: String::new(),
            sessions: vec![],
            away: vec![],
            reserved: RESERVED,
            removed: vec![],
            banned: vec![],
            asked: vec![],
            misses: vec![],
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
                let cfg = &self.world.cfg;
                for v in [self.taken(), cfg.players, cfg.bots as usize, cfg.team_one] {
                    reply.u8(v as u8);
                }
                reply.u8(self.world.round.mode as u8 | u8::from(self.access.join.is_some()) << 2);
                reply.str(self.world.leg().id());
                if reply.0.len() <= DISCOVER_BYTES {
                    self.send(addr, &reply.0);
                }
            }
            HELLO => {
                let Some(nonce) = r.u32() else { return };
                // Kein Name ist so lang; an dieser Stelle steht sonst seine Länge.
                if data.get(8) == Some(&ASK_PRIVACY) {
                    if let (Some(_), Some(index), true) = (r.u8(), r.u16(), data.len() >= PRIVACY_BYTES) {
                        self.send_privacy(addr, nonce, index);
                    }
                    return;
                }
                let Some(name) = r.str() else { return };
                if let Some(s) = self.sessions.iter().find(|s| s.addr == addr) {
                    if s.nonce == nonce {
                        let token = s.token;
                        self.welcome(addr, nonce, token);
                        return;
                    }
                }
                if self.banned.contains(&addr.ip()) {
                    self.reject(addr, nonce, REJECT_BANNED);
                    return;
                }
                if let Some(base) = self.access.join {
                    let proof = r.bytes().and_then(|challenge| Some((challenge, r.bytes()?, r.bytes()?)));
                    if !self.may_join(&base, addr, nonce, proof) {
                        return;
                    }
                }
                if let Some(s) = self.sessions.iter().find(|s| s.addr == addr) {
                    // Neuer Start vom selben Port: alte Sitzung ablösen.
                    let old = s.token;
                    self.drop_session(old, "ersetzt");
                }
                let name = if name.trim().is_empty() { "Rekrut".to_string() } else { name };
                // Wer das Spiel nach einem Absturz neu startet, soll nicht sich selbst den Platz wegnehmen.
                let ghosts: Vec<u32> = self.away.iter().filter(|a| a.session.addr.ip() == addr.ip() && a.session.name == name).map(|a| a.session.token).collect();
                for token in ghosts {
                    self.release(token, "neu beigetreten");
                }
                // Auch wer noch sein Team wählt, belegt einen Platz.
                if self.taken() >= self.world.cfg.players {
                    self.reject(addr, nonce, REJECT_FULL);
                    return;
                }
                let token = (self.rng.next_u64() >> 16) as u32 | 1;
                self.sessions.push(Session { token, nonce, addr, name, player: 0, seen: Instant::now(), admin: None, challenge: auth::challenge(), admin_ack: (0, ADMIN_OK), report: None });
                self.log(&format!("+ Beitritt ({} verbunden)", self.sessions.len()));
                self.welcome(addr, nonce, token);
            }
            INPUT => {
                let (Some(token), Some(count)) = (r.u32(), r.u8()) else { return };
                let Some(s) = self.sessions.iter_mut().find(|s| s.token == token && s.addr == addr) else {
                    // Ging die erste Nachricht verloren, erfährt der Client es hier.
                    if let Some((nonce, reason)) = self.removed.iter().find(|k| k.token == token && k.addr == addr).map(|k| (k.nonce, k.reason)) {
                        self.reject(addr, nonce, reason);
                    }
                    return;
                };
                s.seen = Instant::now();
                for _ in 0..(count as usize).min(MAX_CMDS) {
                    let Some(cmd) = read_cmd(&mut r) else { return };
                    if s.player == 0 {
                        if !(1..=2).contains(&cmd.team) {
                            continue;
                        }
                        let Some(player) = self.world.enlist(&s.name, Class::from_u8(cmd.class), cmd.team - 1) else { return };
                        s.player = player;
                        if self.verbose {
                            println!("+ Spieler {player}, Team {}", cmd.team);
                        }
                    }
                    self.world.push_cmd(s.player, cmd);
                }
            }
            BYE => {
                let Some(token) = r.u32() else { return };
                if self.sessions.iter().any(|s| s.token == token && s.addr == addr) {
                    self.drop_session(token, "abgemeldet");
                }
                // Hat der Spieler inzwischen aufgegeben, kommt das auch von einer neuen Adresse.
                self.release(token, "abgemeldet");
            }
            RESUME => {
                let (Some(nonce), Some(token)) = (r.u32(), r.u32()) else { return };
                self.resume(addr, nonce, token);
            }
            REPORT => {
                let (Some(token), Some(id), Some(total), Some(index)) = (r.u32(), r.u32(), r.u32(), r.u32()) else { return };
                let Some(s) = self.sessions.iter_mut().find(|s| s.token == token && s.addr == addr) else { return };
                if s.report.as_ref().is_none_or(|u| u.id != id) {
                    s.report = Some(Upload::new(id, total, self.reports.as_deref()));
                }
                let player = s.player;
                let Some(upload) = &mut s.report else { return };
                let mut note = None;
                if let (true, Some(dir)) = (upload.take(index, r.rest()), &self.reports) {
                    note = Some(match upload.save(dir, player) {
                        Ok(path) => format!("! Fehlerbericht von Spieler {player}: {}", path.display()),
                        Err(e) => format!("! Fehlerbericht von Spieler {player} nicht gespeichert: {e}"),
                    });
                }
                let mut w = Writer::packet(REPORT_ACK);
                w.u32(id);
                w.u32(upload.chunks);
                w.u8(upload.state);
                if let Some(note) = note {
                    self.log(&note);
                }
                self.send(addr, &w.0);
            }
            ADMIN => {
                let (Some(token), Some(number), Some(action)) = (r.u32(), r.u32(), r.u8()) else { return };
                let Some(i) = self.sessions.iter().position(|s| s.token == token && s.addr == addr) else { return };
                // Wiederholte Pakete führen nichts doppelt aus, bekommen aber die Antwort noch einmal.
                if number > self.sessions[i].admin_ack.0 {
                    // Erst der Nachweis, dann die Nummer: Sonst könnte eine Fälschung Nummern verbrauchen und
                    // die echten Befehle blockieren.
                    let seal = self.proven_seal(i, action, data);
                    if self.sessions[i].admin.is_none() {
                        // Andere Befehle verraten nicht, ob ihr Nachweis stimmt, sonst ließe sich damit ohne Pause raten.
                        if action != ADMIN_LOGIN {
                            return self.send_admin_state(addr, Some((number, ADMIN_DENIED)));
                        }
                        if self.access.admin.is_none() {
                            return self.send_admin_state(addr, Some((number, ADMIN_WRONG_PASSWORD)));
                        }
                        match self.judge(addr, seal.is_some(), "Adminpasswort") {
                            Some(true) => {}
                            Some(false) => return self.send_admin_state(addr, Some((number, ADMIN_WRONG_PASSWORD))),
                            None => return,
                        }
                        self.sessions[i].admin = seal;
                        self.log(&format!("! Spieler {} ist jetzt Admin", self.sessions[i].player));
                    } else if seal.is_none() {
                        return;
                    }
                    let result = self.admin(i, action, &mut r);
                    // Ein Kick kann die Liste verschieben.
                    if let Some(s) = self.sessions.iter_mut().find(|s| s.token == token) {
                        s.admin_ack = (number, result);
                    }
                }
                self.send_admin_state(addr, None);
            }
            _ => {}
        }
    }

    /// Ein Stück der Datenschutzerklärung; ohne Erklärung ist die Gesamtgröße 0. Merkt sich nichts über den Fragenden.
    fn send_privacy(&mut self, addr: SocketAddr, nonce: u32, index: u16) {
        let text = self.privacy.as_bytes();
        let mut w = Writer::packet(PRIVACY);
        w.u32(nonce);
        w.u16(text.len() as u16);
        w.u16(index);
        w.0.extend_from_slice(text.chunks(PRIVACY_CHUNK).nth(index as usize).unwrap_or_default());
        self.send(addr, &w.0);
    }

    /// Prüft den Nachweis eines Beitritts und antwortet selbst, wenn er fehlt oder nicht stimmt.
    fn may_join(&mut self, base: &Proof, addr: SocketAddr, nonce: u32, proof: Option<(Challenge, Id, Proof)>) -> bool {
        self.asked.retain(|a| a.at.elapsed() < CHALLENGE_TTL);
        let open = self.asked.iter().position(|a| a.addr == addr && a.nonce == nonce);
        // Eine verfallene oder fremde Challenge ist kein falsches Passwort, der Client bekommt eine neue.
        if let (Some(i), Some((challenge, id, given))) = (open, proof) {
            if challenge == self.asked[i].challenge {
                let right = auth::same(&given, &auth::proof(&auth::seal(base, auth::JOIN, &id), nonce, &challenge, &[]));
                let Some(right) = self.judge(addr, right, "Passwort") else { return false };
                // Jede Challenge gilt nur für einen Versuch.
                self.asked.remove(i);
                if !right {
                    self.reject(addr, nonce, REJECT_PASSWORD);
                }
                return right;
            }
        }
        let challenge = open.map_or_else(auth::challenge, |i| self.asked[i].challenge);
        if open.is_none() {
            if self.asked.len() >= MAX_ASKED {
                self.asked.remove(0);
            }
            self.asked.push(Asked { addr, nonce, challenge, at: Instant::now() });
        }
        let mut w = Writer::packet(CHALLENGE);
        w.u32(nonce);
        w.0.extend_from_slice(&challenge);
        self.send(addr, &w.0);
        false
    }

    /// Wertet einen Passwortversuch. None: Die Adresse muss nach einem Fehlversuch noch warten.
    fn judge(&mut self, addr: SocketAddr, right: bool, what: &str) -> Option<bool> {
        self.misses.retain(|m| m.1.elapsed() < PASSWORD_PAUSE);
        if self.misses.iter().any(|m| m.0 == addr.ip()) {
            return None;
        }
        if !right {
            self.misses.push((addr.ip(), Instant::now()));
            self.log(&format!("! Falsches {what}"));
        }
        Some(right)
    }

    /// Siegel des Absenders, wenn der Nachweis am Paketende stimmt; er deckt alles ab der Befehlsnummer.
    /// Bei der Anmeldung nennt der Client die Kennung seines Siegels, danach gilt das der Sitzung.
    fn proven_seal(&self, i: usize, action: u8, data: &[u8]) -> Option<Proof> {
        let end = data.len().checked_sub(PROOF_BYTES)?;
        let command = data.get(8..end)?;
        let s = &self.sessions[i];
        let seal = match s.admin {
            Some(seal) => seal,
            None if action == ADMIN_LOGIN => auth::seal(self.access.admin.as_ref()?, auth::ADMIN, command.get(5..)?.try_into().ok()?),
            None => return None,
        };
        auth::same(&data[end..], &auth::proof(&seal, s.nonce, &s.challenge, command)).then_some(seal)
    }

    /// Führt einen Befehl mit geprüftem Nachweis aus.
    fn admin(&mut self, i: usize, action: u8, r: &mut Reader) -> u8 {
        let (addr, me) = (self.sessions[i].addr, self.sessions[i].player);
        if action == ADMIN_LOGIN {
            return ADMIN_OK;
        }
        let done = match action {
            ADMIN_KICK | ADMIN_BAN => self.expel(r.u8().filter(|p| *p != 0), action == ADMIN_BAN, addr, me),
            ADMIN_UNBAN_ALL => {
                self.banned.clear();
                Some("hebt alle Sperren auf".to_string())
            }
            ADMIN_MAP => match (r.u8(), r.u8()) {
                (Some(map), Some(how)) if (map as usize) < MAPS.len() && (how & 2 == 0 || has_night(map as usize)) => {
                    let leg = Leg { map: map as usize, reversed: how & 1 != 0, night: how & 2 != 0, weather: Weather::ALL[(how >> 2 & 3) as usize] };
                    self.world.change_map(leg);
                    Some(format!("wechselt zu {} · Start {}", leg.id(), leg.side()))
                }
                _ => None,
            },
            ADMIN_NEXT => {
                self.world.next_round();
                Some(format!("springt weiter zu {} · Start {}", self.world.leg().id(), self.world.leg().side()))
            }
            ADMIN_RESTART => {
                self.world.restart_round();
                Some("startet die Runde neu".to_string())
            }
            ADMIN_DIFFICULTY => r.u8().filter(|v| *v <= MAX_DIFFICULTY).map(|v| {
                self.world.cfg.difficulty = v;
                format!("stellt die Schwierigkeit auf {v}")
            }),
            ADMIN_CREW => match (r.u8(), r.u8(), r.u8()) {
                (Some(players), Some(bots), Some(one)) if self.taken() <= players as usize && self.world.set_crew(players as usize, bots != 0, one as usize) => {
                    Some(format!("stellt {}", self.world.cfg.crew_text()))
                }
                _ => None,
            },
            ADMIN_RULES => match (r.u8(), r.u8()) {
                (Some(supply), Some(minutes)) if minutes > 0 => {
                    let cfg = &mut self.world.cfg;
                    cfg.supply = supply as u32;
                    cfg.time_s = minutes as u32 * 60;
                    Some(format!("stellt ab der nächsten Runde Nachschub {supply} je Kopf, Zeitlimit {minutes} min ein"))
                }
                _ => None,
            },
            _ => None,
        };
        let Some(done) = done else { return ADMIN_INVALID };
        self.log(&format!("! Admin (Spieler {me}) {done}"));
        ADMIN_OK
    }

    /// Wirft einen Spieler hinaus und sperrt auf Wunsch seine Adresse. Sich selbst trifft der Admin damit nie,
    /// auch nicht über eine gemeinsame Adresse.
    fn expel(&mut self, player: Option<u8>, ban: bool, admin: SocketAddr, me: u8) -> Option<String> {
        let target = self.sessions.iter().find(|s| Some(s.player) == player && s.player != me)?;
        let (player, ip) = (target.player, target.addr.ip());
        if ban && ip == admin.ip() {
            return None;
        }
        let reason = if ban { REJECT_BANNED } else { REJECT_KICKED };
        self.removed.retain(|k| k.at.elapsed() < TIMEOUT * 2);
        let gone: Vec<Removed> = self
            .sessions
            .iter()
            .filter(|s| s.player == player || (ban && s.addr.ip() == ip))
            .map(|s| Removed { token: s.token, nonce: s.nonce, addr: s.addr, reason, at: Instant::now() })
            .collect();
        for k in gone {
            self.reject(k.addr, k.nonce, reason);
            self.drop_session(k.token, if ban { "gesperrt" } else { "hinausgeworfen" });
            self.removed.push(k);
        }
        if ban && !self.banned.contains(&ip) {
            self.banned.push(ip);
        }
        Some(if ban { format!("sperrt Spieler {player}") } else { format!("wirft Spieler {player} hinaus") })
    }

    /// `refused`: Nummer und Grund eines abgelehnten Befehls, der seine Nummer nicht verbraucht.
    fn send_admin_state(&mut self, addr: SocketAddr, refused: Option<(u32, u8)>) {
        let Some(s) = self.sessions.iter().find(|s| s.addr == addr) else { return };
        let mut w = Writer::packet(ADMIN_STATE);
        let (number, result) = refused.unwrap_or(s.admin_ack);
        w.u32(number);
        w.u8(result);
        w.u8(s.admin.is_some() as u8);
        // Einstellungen gehen nur Admins etwas an.
        let cfg = &self.world.cfg;
        let byte = |n: u32| n.min(255) as u8;
        let settings = if s.admin.is_some() {
            [cfg.difficulty, self.banned.len().min(255) as u8, cfg.players as u8, cfg.bots as u8, cfg.team_one as u8, byte(cfg.supply), byte(cfg.time_s.div_ceil(60))]
        } else {
            [0; 7]
        };
        for v in settings {
            w.u8(v);
        }
        self.send(addr, &w.0);
    }

    fn drop_session(&mut self, token: u32, why: &str) {
        let Some(i) = self.sessions.iter().position(|s| s.token == token) else { return };
        let player = self.sessions.remove(i).player;
        self.world.remove_human(player);
        self.log(&format!("- Spieler {player} {why} ({} verbunden)", self.sessions.len()));
    }

    /// Belegte Plätze: Verbundene und solche, die nach einem Abbruch noch zurückkönnen.
    fn taken(&self) -> usize {
        self.sessions.len() + self.away.iter().filter(|a| self.can_resume(a)).count()
    }

    /// Vor der Teamwahl gehört eine Sitzung zu keiner Runde.
    fn can_resume(&self, a: &Away) -> bool {
        a.session.player == 0 || a.round == self.world.round.id
    }

    /// Verbindung abgerissen: Platz reservieren, statt die Sitzung zu vergessen.
    fn suspend(&mut self, token: u32) {
        let Some(i) = self.sessions.iter().position(|s| s.token == token) else { return };
        let session = self.sessions.remove(i);
        let player = session.player;
        self.world.park(player);
        self.away.push(Away { session, round: self.world.round.id, since: Instant::now() });
        self.log(&format!("- Spieler {player} Verbindung abgerissen, Platz reserviert ({} verbunden)", self.sessions.len()));
    }

    /// Gibt einen reservierten Platz frei.
    fn release(&mut self, token: u32, why: &str) {
        let Some(k) = self.away.iter().position(|a| a.session.token == token) else { return };
        let a = self.away.remove(k);
        // Nach einem Rundenwechsel kann die Nummer schon jemand anderem gehören.
        if self.can_resume(&a) {
            self.world.forget_parked(a.session.player);
        }
        self.log(&format!("- Reservierung von Spieler {} aufgehoben: {why}", a.session.player));
    }

    /// Setzt eine Sitzung fort. Nonce und Token kennt nur ihr Client, die Adresse darf sich geändert haben.
    fn resume(&mut self, addr: SocketAddr, nonce: u32, token: u32) {
        if self.banned.contains(&addr.ip()) {
            return self.reject(addr, nonce, REJECT_BANNED);
        }
        let ours = |s: &Session| s.token == token && s.nonce == nonce;
        // Der Server hat vom Abbruch nichts gemerkt oder das WELCOME ging verloren: dieselbe Sitzung, keine zweite.
        if let Some(i) = self.sessions.iter().position(ours) {
            if self.sessions.iter().enumerate().any(|(k, s)| k != i && s.addr == addr) {
                return;
            }
            self.sessions[i].addr = addr;
            self.sessions[i].seen = Instant::now();
            return self.welcome(addr, nonce, token);
        }
        if let Some(reason) = self.removed.iter().find(|k| k.token == token && k.nonce == nonce).map(|k| k.reason) {
            return self.reject(addr, nonce, reason);
        }
        let Some(k) = self.away.iter().position(|a| ours(&a.session)) else {
            return self.reject(addr, nonce, REJECT_EXPIRED);
        };
        // Den Eintrag behalten: Geht die Absage verloren, fragt der Client noch einmal.
        if !self.can_resume(&self.away[k]) {
            return self.reject(addr, nonce, REJECT_ROUND_OVER);
        }
        if self.sessions.iter().any(|s| s.addr == addr) {
            return;
        }
        let mut session = self.away.remove(k).session;
        let player = session.player;
        if player != 0 && !self.world.unpark(player) {
            return self.reject(addr, nonce, REJECT_EXPIRED);
        }
        session.addr = addr;
        session.seen = Instant::now();
        self.sessions.push(session);
        self.log(&format!("+ Spieler {player} wieder da ({} verbunden)", self.sessions.len()));
        self.welcome(addr, nonce, token);
    }

    fn welcome(&mut self, addr: SocketAddr, nonce: u32, token: u32) {
        let mut w = Writer::packet(WELCOME);
        w.u32(nonce);
        w.u32(token);
        w.u32(self.world.level.hash);
        w.u8(TICK_RATE as u8);
        w.u8(self.how());
        w.u8((self.access.admin.is_some() && !self.access.host_only) as u8);
        let Some(s) = self.sessions.iter().find(|s| s.token == token) else { return };
        w.0.extend_from_slice(&s.challenge);
        self.send(addr, &w.0);
    }

    /// Laufende Runde: Bit 0 Gegenrichtung, Bit 1 Nacht, Bit 2–3 Wetter.
    fn how(&self) -> u8 {
        let leg = self.world.leg();
        leg.reversed as u8 | (leg.night as u8) << 1 | (leg.weather as u8) << 2
    }

    /// Für alle, die noch ihr Team wählen: Map, Richtung und je Team Menschen und Bots.
    fn lobby(&self) -> Vec<u8> {
        let mut w = Writer::packet(LOBBY);
        w.u32(self.world.level.hash);
        w.u8(self.how());
        for team in [TEAM_PLAYERS, TEAM_BOTS] {
            w.u8(self.world.humans_in(team) as u8);
            w.u8(self.world.target_bots(team) as u8);
        }
        w.0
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
        let stale: Vec<u32> = self.sessions.iter().filter(|s| s.seen.elapsed() > TIMEOUT).map(|s| s.token).collect();
        for token in stale {
            self.suspend(token);
        }
        let expired: Vec<u32> = self.away.iter().filter(|a| a.since.elapsed() > self.reserved).map(|a| a.session.token).collect();
        for token in expired {
            self.release(token, "Frist abgelaufen");
        }
        let phase = self.world.round.phase;
        let owner = self.world.round.owner;
        let round = self.world.round.id;
        self.world.step();
        for (k, o) in self.world.level.objectives.iter().enumerate() {
            if self.world.round.id == round && self.world.round.owner[k] != owner[k] {
                self.log(&format!("* Ziel {}: {}", o.name, match self.world.round.owner[k] {
                    TEAM_PLAYERS => "Team 1",
                    TEAM_BOTS => "Team 2",
                    _ => "neutral",
                }));
            }
        }
        if self.world.round.id != round {
            let leg = self.world.leg();
            self.log(&format!("* Runde {}: {} · {} · Start {}", self.world.round.id, leg.id(), self.world.round.mode.title(), leg.side()));
        } else if self.world.round.phase != phase {
            self.log(&format!("* Runde {}: {:?}", self.world.round.id, self.world.round.phase));
        }
        let roster = (self.world.tick % TICK_RATE == 0).then(|| self.world.roster());
        let lobby = (self.world.tick % LOBBY_EVERY == 0 && self.sessions.iter().any(|s| s.player == 0)).then(|| self.lobby());
        let targets: Vec<(SocketAddr, u8)> = self.sessions.iter().map(|s| (s.addr, s.player)).collect();
        for (addr, player) in targets {
            if let Some(snap) = self.world.snapshot_for(player) {
                self.send(addr, &snap);
            } else if let Some(lobby) = &lobby {
                self.send(addr, lobby);
            }
            if let Some(parts) = &roster {
                for part in parts {
                    self.send(addr, part);
                }
                // Mehrere Admins sehen so auch die Änderungen der anderen.
                if self.sessions.iter().any(|s| s.addr == addr && s.admin.is_some()) {
                    self.send_admin_state(addr, None);
                }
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

    fn clean_reports(&self) {
        let Some(dir) = &self.reports else { return };
        let (gone, failed) = report::expire(dir, SystemTime::now());
        if gone > 0 {
            self.log(&format!("! {gone} Fehlerberichte nach {} Tagen gelöscht", report::KEEP_DAYS));
        }
        if failed > 0 {
            self.log(&format!("! {failed} abgelaufene Fehlerberichte in {} lassen sich nicht löschen", dir.display()));
        }
    }

    /// Läuft, bis `stop` true liefert.
    pub fn run(&mut self, mut stop: impl FnMut() -> bool) {
        let step = Duration::from_secs_f32(DT);
        let mut next = Instant::now();
        let mut reported = Instant::now();
        let mut cleaned: Option<Instant> = None;
        while !stop() {
            if cleaned.is_none_or(|at| at.elapsed() >= CLEAN_EVERY) {
                cleaned = Some(Instant::now());
                self.clean_reports();
            }
            self.tick();
            next += if self.sessions.is_empty() { IDLE_STEP } else { step };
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
