//! Fehlerberichte der Spieler: Der Client schickt eine ZIP-Datei in Stücken, der Server legt sie in einen Ordner.

use std::fs::{self, OpenOptions};
use std::io::{self, Write as _};
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

/// Größter Bericht; fünf Minuten im vollen Gefecht sind gepackt etwa 2 MB.
pub const MAX_BYTES: u32 = 8 << 20;
/// So viele Berichte sammelt der Ordner, danach nimmt der Server keine mehr an.
pub const MAX_FILES: usize = 100;
/// Danach löscht der Server einen Bericht.
pub const KEEP_DAYS: u64 = 30;

pub const RUNNING: u8 = 0;
pub const SAVED: u8 = 1;
pub const REFUSED: u8 = 2;

/// Ein Bericht, der gerade ankommt oder schon abgeschlossen ist.
pub struct Upload {
    pub id: u32,
    total: u32,
    data: Vec<u8>,
    /// Zahl der Stücke, die lückenlos da sind.
    pub chunks: u32,
    pub state: u8,
}

impl Upload {
    pub fn new(id: u32, total: u32, dir: Option<&Path>) -> Upload {
        let welcome = (1..=MAX_BYTES).contains(&total) && dir.is_some_and(|d| stored(d) < MAX_FILES);
        Upload { id, total, data: vec![], chunks: 0, state: if welcome { RUNNING } else { REFUSED } }
    }

    /// Nimmt nur das nächste fehlende Stück an; der Client wiederholt ab dort. true: Der Bericht ist vollständig.
    pub fn take(&mut self, index: u32, chunk: &[u8]) -> bool {
        if self.state != RUNNING || index != self.chunks || chunk.is_empty() {
            return false;
        }
        if self.data.len() + chunk.len() > self.total as usize {
            self.state = REFUSED;
            self.data = vec![];
            return false;
        }
        self.data.extend_from_slice(chunk);
        self.chunks += 1;
        self.data.len() == self.total as usize
    }

    pub fn save(&mut self, dir: &Path, player: u8) -> io::Result<PathBuf> {
        let data = std::mem::take(&mut self.data);
        self.state = REFUSED;
        fs::create_dir_all(dir)?;
        let secs = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs());
        // Den Namen vergibt allein der Server, vom Client kommt nichts davon.
        let path = dir.join(format!("bugreport-{}-spieler{player}.zip", stamp(secs)));
        OpenOptions::new().write(true).create_new(true).open(&path)?.write_all(&data)?;
        self.state = SAVED;
        Ok(path)
    }
}

fn stored(dir: &Path) -> usize {
    fs::read_dir(dir).map_or(0, |files| files.flatten().filter(|f| f.path().extension().is_some_and(|e| e == "zip")).count())
}

/// Löscht abgelaufene Berichte; liefert, wie viele weg sind und wie viele sich nicht löschen ließen.
/// Es zählt die Zeit im Namen, den nur der Server vergibt. Andere Dateien im Ordner bleiben liegen.
pub fn expire(dir: &Path, now: SystemTime) -> (usize, usize) {
    let now = now.duration_since(UNIX_EPOCH).map_or(0, |d| d.as_secs());
    let oldest = stamp(now.saturating_sub(KEEP_DAYS * 86_400));
    let Ok(files) = fs::read_dir(dir) else { return (0, 0) };
    let (mut gone, mut failed) = (0, 0);
    for file in files.flatten() {
        if file.file_name().to_str().and_then(saved_at).is_some_and(|at| at < oldest.as_str()) {
            match fs::remove_file(file.path()) {
                Ok(()) => gone += 1,
                Err(_) => failed += 1,
            }
        }
    }
    (gone, failed)
}

/// Zeitstempel aus einem Dateinamen, wie `save` ihn vergibt.
fn saved_at(name: &str) -> Option<&str> {
    let (at, player) = name.strip_prefix("bugreport-")?.strip_suffix(".zip")?.split_once("-spieler")?;
    let digits = |s: &str| !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit());
    let (day, time) = at.split_once('-')?;
    (day.len() == 8 && time.len() == 6 && digits(day) && digits(time) && digits(player)).then_some(at)
}

/// Unixzeit als JJJJMMTT-HHMMSS (UTC).
fn stamp(secs: u64) -> String {
    let (mut days, mut year) = (secs / 86_400, 1970);
    let leap = |y: u64| y % 4 == 0 && (y % 100 != 0 || y % 400 == 0);
    while days >= 365 + leap(year) as u64 {
        days -= 365 + leap(year) as u64;
        year += 1;
    }
    let mut month = 0;
    let lengths = [31, 28 + leap(year) as u64, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    while days >= lengths[month] {
        days -= lengths[month];
        month += 1;
    }
    let s = secs % 86_400;
    format!("{year}{:02}{:02}-{:02}{:02}{:02}", month + 1, days + 1, s / 3600, s / 60 % 60, s % 60)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stamps_follow_the_calendar() {
        assert_eq!(stamp(0), "19700101-000000");
        assert_eq!(stamp(951_782_400), "20000229-000000");
        assert_eq!(stamp(1_798_761_599), "20261231-235959");
    }

    #[test]
    fn only_expired_reports_are_deleted() {
        let dir = std::env::temp_dir().join(format!("coastzero-ablauf-{}", std::process::id()));
        fs::create_dir_all(&dir).unwrap();
        let now = 1_798_761_600; // 2027-01-01
        let kept = [
            format!("bugreport-{}-spieler0.zip", stamp(now)),
            format!("bugreport-{}-spieler1.zip", stamp(now - KEEP_DAYS * 86_400)),
            "bugreport-20200101-000000-kopie.zip".into(),
            "20200101-000000.zip".into(),
            "urlaub.zip".into(),
        ];
        let old = [format!("bugreport-{}-spieler2.zip", stamp(now - KEEP_DAYS * 86_400 - 1)), "bugreport-20200101-000000-spieler15.zip".into()];
        for name in kept.iter().chain(&old) {
            fs::write(dir.join(name), b"x").unwrap();
        }
        assert_eq!(expire(&dir, UNIX_EPOCH + std::time::Duration::from_secs(now)), (2, 0));
        assert!(kept.iter().all(|n| dir.join(n).exists()) && old.iter().all(|n| !dir.join(n).exists()));
        fs::remove_dir_all(&dir).unwrap();
        assert_eq!(expire(&dir, SystemTime::now()), (0, 0), "Ordner fehlt");
    }

    #[test]
    fn only_the_next_chunk_counts_and_the_size_is_binding() {
        let dir = std::env::temp_dir();
        let mut u = Upload { id: 1, total: 5, data: vec![], chunks: 0, state: RUNNING };
        assert!(!u.take(1, b"xx"), "Lücke");
        assert!(!u.take(0, b"abc"));
        assert!(!u.take(0, b"abc"), "Wiederholung");
        assert_eq!((u.chunks, u.data.len()), (1, 3));
        assert!(u.take(1, b"de"));
        let mut u = Upload { id: 1, total: 2, data: vec![], chunks: 0, state: RUNNING };
        assert!(!u.take(0, b"abc"));
        assert_eq!(u.state, REFUSED);
        assert_eq!(Upload::new(1, MAX_BYTES + 1, Some(&dir)).state, REFUSED);
        assert_eq!(Upload::new(1, 5, None).state, REFUSED);
    }
}
