//! Binärprotokoll über UDP, little-endian. Gegenstück: `client/scripts/net.gd`.
//! Beschreibung in `docs/PROTOCOL.md`.

use crate::auth::{Challenge, Id, Proof};
use crate::math::V3;
use crate::sim::Cmd;

pub const MAGIC: u16 = 0x5A43; // "CZ"
pub const VERSION: u8 = 34;
/// Obergrenze je Datagramm, damit nichts fragmentiert.
pub const MAX_PACKET: usize = 1400;

pub const HELLO: u8 = 1;
pub const INPUT: u8 = 2;
pub const BYE: u8 = 3;
pub const DISCOVER: u8 = 4;
pub const ADMIN: u8 = 5;
pub const REPORT: u8 = 6;
pub const RESUME: u8 = 7;
pub const WELCOME: u8 = 10;
pub const REJECT: u8 = 11;
pub const SNAPSHOT: u8 = 12;
pub const ROSTER: u8 = 13;
pub const SERVER_INFO: u8 = 14;
pub const ADMIN_STATE: u8 = 15;
pub const CHALLENGE: u8 = 16;
pub const REPORT_ACK: u8 = 17;
pub const PRIVACY: u8 = 18;
pub const LOBBY: u8 = 19;
pub const DISCOVER_BYTES: usize = 32;

/// Steht im HELLO statt der Klasse: Der Client fragt erst nach der Datenschutzerklärung und nennt noch keinen Namen.
/// Es bleibt ein HELLO, damit auch Server anderer Versionen mit REJECT antworten.
pub const ASK_PRIVACY: u8 = 0xFF;
/// Bytes der Erklärung je Paket.
pub const PRIVACY_CHUNK: usize = 1200;
/// So groß ist die Frage mindestens; die Antwort ist nie größer, taugt also nicht zum Verstärken von Angriffen.
pub const PRIVACY_BYTES: usize = 12 + PRIVACY_CHUNK;
/// Längste Datenschutzerklärung in Bytes.
pub const MAX_PRIVACY: usize = 32 * 1024;

pub const REJECT_VERSION: u8 = 1;
pub const REJECT_FULL: u8 = 2;
pub const REJECT_PASSWORD: u8 = 3;
pub const REJECT_KICKED: u8 = 4;
pub const REJECT_BANNED: u8 = 5;
/// Der nach einem Verbindungsabbruch reservierte Platz ist verfallen.
pub const REJECT_EXPIRED: u8 = 6;
/// Die Runde, in der die Verbindung abriss, ist vorbei.
pub const REJECT_ROUND_OVER: u8 = 7;

/// Längstes Passwort in Bytes.
pub const MAX_PASSWORD: usize = 64;

// Adminbefehle: nach der Nummer Aktion u8, dann je Aktion das Angegebene, zuletzt der Nachweis.
/// Kennung des Siegels (16 Byte)
pub const ADMIN_LOGIN: u8 = 1;
/// Spieler u8
pub const ADMIN_KICK: u8 = 2;
/// Spieler u8; sperrt dessen IP-Adresse, bis der Server endet
pub const ADMIN_BAN: u8 = 3;
pub const ADMIN_UNBAN_ALL: u8 = 4;
/// Map u8 (Index in `MAPS`), Bit 0 Gegenrichtung, Bit 1 Nacht
pub const ADMIN_MAP: u8 = 5;
pub const ADMIN_NEXT: u8 = 6;
pub const ADMIN_RESTART: u8 = 7;
/// Schwierigkeit u8
pub const ADMIN_DIFFICULTY: u8 = 8;
/// Plätze, Bots an oder aus, davon Plätze von Team 1 (je u8)
pub const ADMIN_CREW: u8 = 9;
/// Nachschub je Kopf, Zeitlimit in Minuten (je u8); gilt ab der nächsten Runde.
pub const ADMIN_RULES: u8 = 10;

pub const ADMIN_OK: u8 = 0;
pub const ADMIN_WRONG_PASSWORD: u8 = 1;
/// Nicht angemeldet
pub const ADMIN_DENIED: u8 = 2;
/// Unbekannter Spieler, ungültiger Wert oder gegen sich selbst gerichtet
pub const ADMIN_INVALID: u8 = 3;

pub const CMD_BYTES: usize = 40;
pub const MAX_CMDS: usize = 4;

pub struct Writer(pub Vec<u8>);

impl Writer {
    pub fn packet(kind: u8) -> Writer {
        let mut w = Writer(Vec::with_capacity(MAX_PACKET));
        w.u16(MAGIC);
        w.u8(VERSION);
        w.u8(kind);
        w
    }
    pub fn u8(&mut self, v: u8) {
        self.0.push(v);
    }
    pub fn i8(&mut self, v: i8) {
        self.0.push(v as u8);
    }
    pub fn u16(&mut self, v: u16) {
        self.0.extend_from_slice(&v.to_le_bytes());
    }
    pub fn i16(&mut self, v: i16) {
        self.0.extend_from_slice(&v.to_le_bytes());
    }
    pub fn u32(&mut self, v: u32) {
        self.0.extend_from_slice(&v.to_le_bytes());
    }
    pub fn f32(&mut self, v: f32) {
        self.0.extend_from_slice(&v.to_le_bytes());
    }
    pub fn str(&mut self, s: &str) {
        let b = &s.as_bytes()[..s.len().min(64)];
        self.u8(b.len() as u8);
        self.0.extend_from_slice(b);
    }
    /// Position in 2-cm-Schritten.
    pub fn pos(&mut self, p: V3) {
        for v in [p.x, p.y, p.z] {
            self.i16((v * 50.0).round().clamp(-32767.0, 32767.0) as i16);
        }
    }
    pub fn angle(&mut self, a: f32) {
        let t = a.rem_euclid(std::f32::consts::TAU) / std::f32::consts::TAU;
        self.u16((t * 65536.0) as u32 as u16);
    }
    pub fn tilt(&mut self, a: f32) {
        self.i8((a / std::f32::consts::FRAC_PI_2 * 127.0).clamp(-127.0, 127.0) as i8);
    }
}

pub struct Reader<'a> {
    buf: &'a [u8],
    at: usize,
}

impl<'a> Reader<'a> {
    pub fn new(buf: &'a [u8]) -> Self {
        Reader { buf, at: 0 }
    }
    fn take<const N: usize>(&mut self) -> Option<[u8; N]> {
        let out: [u8; N] = self.buf.get(self.at..self.at + N)?.try_into().ok()?;
        self.at += N;
        Some(out)
    }
    pub fn u8(&mut self) -> Option<u8> {
        self.take::<1>().map(|b| b[0])
    }
    pub fn i8(&mut self) -> Option<i8> {
        self.u8().map(|v| v as i8)
    }
    pub fn u16(&mut self) -> Option<u16> {
        self.take().map(u16::from_le_bytes)
    }
    pub fn i16(&mut self) -> Option<i16> {
        self.take().map(i16::from_le_bytes)
    }
    pub fn u32(&mut self) -> Option<u32> {
        self.take().map(u32::from_le_bytes)
    }
    pub fn f32(&mut self) -> Option<f32> {
        self.take().map(f32::from_le_bytes)
    }
    pub fn bytes<const N: usize>(&mut self) -> Option<[u8; N]> {
        self.take()
    }
    pub fn str(&mut self) -> Option<String> {
        let n = self.u8()? as usize;
        let s = self.buf.get(self.at..self.at + n)?;
        self.at += n;
        Some(String::from_utf8_lossy(s).into_owned())
    }
    pub fn pos(&mut self) -> Option<V3> {
        let x = self.i16()? as f32 / 50.0;
        let y = self.i16()? as f32 / 50.0;
        let z = self.i16()? as f32 / 50.0;
        Some(V3 { x, y, z })
    }
    /// Alles bis zum Paketende.
    pub fn rest(&mut self) -> &'a [u8] {
        let out = &self.buf[self.at..];
        self.at = self.buf.len();
        out
    }
    /// (Typ, Version) nach geprüfter Kennung.
    pub fn header(&mut self) -> Option<(u8, u8)> {
        if self.u16()? != MAGIC {
            return None;
        }
        let version = self.u8()?;
        let kind = self.u8()?;
        Some((kind, version))
    }
}

/// `proof` erst, wenn der Server mit CHALLENGE nach dem Passwort gefragt hat.
pub fn hello(nonce: u32, name: &str, proof: Option<(Challenge, Id, Proof)>) -> Vec<u8> {
    let mut w = Writer::packet(HELLO);
    w.u32(nonce);
    w.str(name);
    if let Some((challenge, id, proof)) = proof {
        w.0.extend_from_slice(&challenge);
        w.0.extend_from_slice(&id);
        w.0.extend_from_slice(&proof);
    }
    w.0
}

/// Bittet nach einem Verbindungsabbruch um die alte Sitzung, auch von einer neuen Adresse.
pub fn resume(nonce: u32, session: u32) -> Vec<u8> {
    let mut w = Writer::packet(RESUME);
    w.u32(nonce);
    w.u32(session);
    w.0
}

/// Fragt nach Stück `index` der Datenschutzerklärung.
pub fn ask_privacy(nonce: u32, index: u16) -> Vec<u8> {
    let mut w = Writer::packet(HELLO);
    w.u32(nonce);
    w.u8(ASK_PRIVACY);
    w.u16(index);
    w.0.resize(PRIVACY_BYTES, 0);
    w.0
}

pub fn input(session: u32, cmds: &[Cmd]) -> Vec<u8> {
    let mut w = Writer::packet(INPUT);
    w.u32(session);
    let cmds = &cmds[cmds.len().saturating_sub(MAX_CMDS)..];
    w.u8(cmds.len() as u8);
    for c in cmds {
        w.u32(c.seq);
        w.u8(c.buttons);
        w.f32(c.yaw);
        w.f32(c.pitch);
        w.f32(c.view_tick);
        for v in [c.shot, c.use_, c.ability, c.reload, c.restart, c.class, c.stance, c.slot, c.confirm, c.spawn, c.team, c.lamp, c.flare] {
            w.u8(v);
        }
        w.u16(c.kit);
        w.u8(c.ping);
        w.u8(c.ping_kind);
        w.pos(c.ping_at);
    }
    w.0
}

pub fn read_cmd(r: &mut Reader) -> Option<Cmd> {
    Some(Cmd {
        seq: r.u32()?,
        buttons: r.u8()?,
        yaw: r.f32()?,
        pitch: r.f32()?,
        view_tick: r.f32()?,
        shot: r.u8()?,
        use_: r.u8()?,
        ability: r.u8()?,
        reload: r.u8()?,
        restart: r.u8()?,
        class: r.u8()?,
        stance: r.u8()?,
        slot: r.u8()?,
        confirm: r.u8()?,
        spawn: r.u8()?,
        team: r.u8()?,
        lamp: r.u8()?,
        flare: r.u8()?,
        kit: r.u16()?,
        ping: r.u8()?,
        ping_kind: r.u8()?,
        ping_at: r.pos()?,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn input_roundtrip_keeps_newest_commands() {
        let cmds: Vec<Cmd> = (1..=6).map(|i| Cmd { seq: i, buttons: 3, yaw: 1.25, pitch: -0.5, view_tick: 99.5, shot: 7, use_: 1, ..Cmd::default() }).collect();
        let p = input(42, &cmds);
        assert_eq!(p.len(), 4 + 4 + 1 + MAX_CMDS * CMD_BYTES);
        let mut r = Reader::new(&p);
        assert_eq!(r.header(), Some((INPUT, VERSION)));
        assert_eq!(r.u32(), Some(42));
        assert_eq!(r.u8(), Some(4));
        let first = read_cmd(&mut r).unwrap();
        assert_eq!((first.seq, first.yaw, first.pitch, first.shot, first.use_), (3, 1.25, -0.5, 7, 1));
    }

    #[test]
    fn truncated_packets_are_rejected() {
        let p = hello(1, "Test", None);
        for n in 0..4 {
            assert!(Reader::new(&p[..n]).header().is_none());
        }
        let mut r = Reader::new(&[1, 2, 3]);
        assert!(r.u32().is_none());
    }
}
