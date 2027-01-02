//! Flugplätze und Träger: wo Jäger und Hubschrauber versorgt werden, und auf welchen Bahnen Bots dort landen.

use crate::level::{Block, Level};
use crate::math::{v3, V3};
use crate::sim::vehicles::fixed_gun;

/// So weit neben der eingezeichneten Fläche gilt sie an Land noch.
const VERGE: f32 = 2.0;
/// Landebahn eines Trägers: so weit neben der Mittellinie zur Seeseite, am Turm vorbei.
const CARRIER_LANE: f32 = 8.2;
/// Halbe Breite, die ein Jäger samt Spielraum braucht: am Boden und in der Luft.
const WING: f32 = 5.4;
const WING_ALOFT: f32 = 6.0;
/// Gleitpfad: Höhe je Meter bis zum Aufsetzpunkt, und die Höhe, in der er beginnt.
pub const GLIDE: f32 = 0.25;
pub const GLIDE_TOP: f32 = 32.0;
/// So weit vor dem Aufsetzpunkt beginnt der Anflug.
pub const GATE: f32 = 170.0;
/// Ausrollen nach dem Aufsetzen, mit Spielraum nach beiden Seiten.
const ROLL: (f32, f32) = (10.0, 24.0);
/// Anlauf bis zum Abheben, und wie steil es danach sicher steigt.
const RUN_UP: f32 = 36.0;
const CLIMB: f32 = 0.35;

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Owner {
    /// Wer dieses Ziel hält
    Goal(usize),
    /// Immer dieses Team
    Team(u8),
}

/// Fläche eines Flugplatzes (`airfield`-Zeile) oder das Deck eines Trägers.
/// Gegenstück: `airfields` in client/scripts/level_data.gd
#[derive(Clone, Copy, Debug)]
pub struct Airfield {
    pub owner: Owner,
    /// Anfang und Ende der Mittellinie
    pub from: (f32, f32),
    pub to: (f32, f32),
    pub width: f32,
    /// Träger: Sein Deck endet an der Kante.
    pub deck: bool,
}

impl Airfield {
    fn length(&self) -> f32 {
        (self.to.0 - self.from.0).hypot(self.to.1 - self.from.1)
    }

    /// Ort `s` Meter hinter dem Anfang und `w` Meter rechts der Mittellinie (in Laufrichtung).
    pub fn at(&self, s: f32, w: f32) -> (f32, f32) {
        let len = self.length().max(0.01);
        let (dx, dz) = ((self.to.0 - self.from.0) / len, (self.to.1 - self.from.1) / len);
        (self.from.0 + dx * s - dz * w, self.from.1 + dz * s + dx * w)
    }

    pub fn contains(&self, x: f32, z: f32) -> bool {
        let len = self.length().max(0.01);
        let (dx, dz) = ((self.to.0 - self.from.0) / len, (self.to.1 - self.from.1) / len);
        let (px, pz) = (x - self.from.0, z - self.from.1);
        let (s, w) = (px * dx + pz * dz, pz * dx - px * dz);
        let margin = if self.deck { 0.0 } else { VERGE };
        s >= -margin && s <= len + margin && w.abs() <= self.width / 2.0 + margin
    }

    /// Plätze, auf denen ein Hubschrauber aufsetzen könnte.
    pub fn pads(&self) -> impl Iterator<Item = (f32, f32)> + '_ {
        let side = (self.width / 2.0 - 4.0).max(0.0);
        let count = ((self.length() - 8.0) / 6.0).max(0.0) as usize;
        (0..=count).flat_map(move |n| [-side, 0.0, side].map(|w| self.at(4.0 + n as f32 * 6.0, w)))
    }
}

/// Landebahn für Bots in einer Richtung. Die Gegenrichtung liegt in `Level::runways` daneben (`n ^ 1`).
#[derive(Clone, Debug)]
pub struct Runway {
    pub field: usize,
    /// Schwelle auf Bodenhöhe
    pub start: V3,
    /// Richtung in der Ebene
    pub dir: V3,
    pub yaw: f32,
    pub length: f32,
    /// Mögliche Aufsetzpunkte in Metern hinter der Schwelle, der beste zuerst; leer, wenn der Anflug verbaut ist.
    pub touches: Vec<f32>,
    /// Bis hierher reicht der Platz voraus noch für einen Start; negativ, wenn nie.
    pub leave: f32,
}

impl Runway {
    /// Ort `s` Meter hinter der Schwelle, auf Höhe der Schwelle.
    pub fn at(&self, s: f32) -> V3 {
        self.start.add(self.dir.scale(s))
    }

    /// Längs hinter der Schwelle und quer dazu (rechts positiv).
    pub fn local(&self, p: V3) -> (f32, f32) {
        let d = p.sub(self.start);
        (d.x * self.dir.x + d.z * self.dir.z, d.z * self.dir.x - d.x * self.dir.z)
    }
}

/// Träger des Levels als Flugplätze; sie gehören wie ihre Fahrzeuge immer derselben Seite.
pub fn carriers(l: &Level, team: u8) -> Vec<Airfield> {
    l.decks.iter().filter(|d| d.hull && d.bow == 0.0).map(|d| Airfield {
        owner: Owner::Team(team),
        from: d.world(d.half_len, 0.0),
        to: d.world(-d.half_len, 0.0),
        width: d.half_width * 2.0,
        deck: true,
    }).collect()
}

/// Sucht auf jeder Fläche die längste freie Bahn und prüft An- und Abflug in beiden Richtungen.
pub fn survey(l: &Level) -> Vec<Runway> {
    let mut out = vec![];
    for (field, f) in l.airfields.iter().enumerate() {
        if f.length() < RUN_UP + ROLL.0 {
            continue;
        }
        let side = (f.width / 2.0 - 3.0).max(0.0);
        let step = if f.width < 20.0 { 0.6 } else { 2.0 };
        // Vom Heck zum Bug gesehen liegt die Seeseite links.
        let lanes: Vec<f32> = if f.deck { vec![-CARRIER_LANE] } else {
            (0..=(side / step) as i32).flat_map(|n| [n as f32 * step, n as f32 * -step]).collect()
        };
        let near = near_blocks(l, f.at(0.0, 0.0), f.at(f.length(), 0.0), side + WING);
        let mut best: Option<(f32, (f32, f32))> = None;
        for w in lanes {
            let run = longest_run(l, f, w, &near);
            // Weiter außen nur, wenn es sich lohnt.
            if best.is_none_or(|(_, b)| run.1 - run.0 > b.1 - b.0 + 5.0) {
                best = Some((w, run));
            }
            if run.1 - run.0 > f.length() - 9.0 {
                break;
            }
        }
        let Some((w, (a, b))) = best.filter(|(_, r)| r.1 - r.0 >= RUN_UP + ROLL.0) else { continue };
        let pair = [(a, b), (b, a)].map(|(a, b)| direction(l, field, f.at(a, w), f.at(b, w)));
        let leaves = [pair[0].leave, pair[1].leave];
        let pair: Vec<Runway> = pair.into_iter().enumerate().map(|(n, r)| {
            let pref = (r.length - 20.0) * 0.4;
            let blocks = near_blocks(l, (r.at(-GATE).x, r.at(-GATE).z), (r.at(0.0).x, r.at(0.0).z), 15.0);
            // Nach dem Ausrollen muss ein Start geradeaus oder nach dem Wenden möglich sein.
            let stays = |t: f32| t + ROLL.1 <= leaves[n] || r.length - t - ROLL.0 <= leaves[1 - n];
            let mut touches: Vec<f32> = (0..).map(|n| 12.0 + n as f32 * 3.0).take_while(|t| t + ROLL.1 + 4.0 <= r.length)
                .filter(|t| stays(*t) && glide_clear(l, &r, *t, &blocks)).collect();
            touches.sort_by(|a, b| (a - pref).abs().total_cmp(&(b - pref).abs()));
            Runway { touches, ..r }
        }).collect();
        if pair.iter().any(|r| !r.touches.is_empty()) {
            out.extend(pair);
        }
    }
    out
}

/// Quader und feste Geschütze in der Nähe einer Strecke.
fn near_blocks(l: &Level, a: (f32, f32), b: (f32, f32), margin: f32) -> Vec<Block> {
    let (x0, x1, z0, z1) = (a.0.min(b.0) - margin, a.0.max(b.0) + margin, a.1.min(b.1) - margin, a.1.max(b.1) + margin);
    let guns = l.vehicles.iter().filter(|v| fixed_gun(v.kind)).map(|v| {
        let y = l.height(v.x, v.z);
        Block { min: v3(v.x - 1.5, y, v.z - 1.5), max: v3(v.x + 1.5, y + 2.5, v.z + 1.5), overhead: false, vault: false }
    });
    l.blocks.iter().copied().chain(guns).filter(|b| b.max.x > x0 && b.min.x < x1 && b.max.z > z0 && b.min.z < z1).collect()
}

/// Längster freier und ebener Abschnitt einer Spur: dort rollt ein Jäger, ohne irgendwo anzustoßen.
fn longest_run(l: &Level, f: &Airfield, w: f32, blocks: &[Block]) -> (f32, f32) {
    let free = |s: f32| {
        let (x, z) = f.at(s, w);
        let y = l.height(x, z);
        y > 0.3 && (l.height(f.at(s + 1.0, w).0, f.at(s + 1.0, w).1) - y).abs() < 0.3 && (-9..=9).all(|n| {
            let across = n as f32 * 0.6;
            let (x, z) = f.at(s, w + across);
            // Unter den Tragflächen ist Platz, unter dem Rumpf nicht.
            let low = y + if across.abs() <= 1.3 { 0.1 } else { 1.1 };
            l.height(x, z) < y + 0.8 && !blocks.iter().any(|b| b.max.y > low && b.min.y < y + 3.4 && x > b.min.x - 0.3 && x < b.max.x + 0.3 && z > b.min.z - 0.3 && z < b.max.z + 0.3)
        })
    };
    let (mut best, mut begin) = ((0.0, 0.0), None);
    for n in 2..=(f.length() as i32 - 2).max(2) {
        let s = n as f32;
        if free(s) {
            let from = *begin.get_or_insert(s);
            if s - from > best.1 - best.0 {
                best = (from, s);
            }
        } else {
            begin = None;
        }
    }
    best
}

fn direction(l: &Level, field: usize, a: (f32, f32), b: (f32, f32)) -> Runway {
    let length = (b.0 - a.0).hypot(b.1 - a.1);
    let dir = v3((b.0 - a.0) / length, 0.0, (b.1 - a.1) / length);
    let mut r = Runway { field, start: v3(a.0, l.height(a.0, a.1), a.1), dir, yaw: (-dir.x).atan2(-dir.z), length, touches: vec![], leave: length - RUN_UP };
    let end = r.at(length);
    let blocks = near_blocks(l, (end.x, end.z), (r.at(length + 200.0).x, r.at(length + 200.0).z), 15.0);
    let ground = l.height(end.x, end.z);
    for n in 0..100 {
        let s = length + n as f32 * 2.0;
        let high = tallest(l, &r, s, &blocks) - ground;
        if high > -0.5 {
            r.leave = r.leave.min(s - RUN_UP - (high + 1.0) / CLIMB);
        }
    }
    r
}

/// Höchstes Hindernis quer zur Bahn an der Stelle `s`.
fn tallest(l: &Level, r: &Runway, s: f32, blocks: &[Block]) -> f32 {
    let mid = r.at(s);
    (-4..=4).map(|n| {
        let w = n as f32 * WING_ALOFT / 4.0;
        let (x, z) = (mid.x - r.dir.z * w, mid.z + r.dir.x * w);
        blocks.iter().filter(|b| x > b.min.x - 0.6 && x < b.max.x + 0.6 && z > b.min.z - 0.6 && z < b.max.z + 0.6).map(|b| b.max.y).fold(l.height(x, z).max(0.0), f32::max)
    }).fold(0.0, f32::max)
}

/// Ob der Gleitpfad zum Aufsetzpunkt `t` über allem liegt, was davor steht.
fn glide_clear(l: &Level, r: &Runway, t: f32, blocks: &[Block]) -> bool {
    let at = r.at(t);
    let y = l.height(at.x, at.z);
    let gate = r.at(t - GATE);
    // Das Wenden vor dem Anflug braucht Platz im Flugraum.
    let room = |p: f32, min: f32, max: f32| p > (min - 120.0).max(-600.0) && p < (max + 120.0).min(600.0);
    room(gate.x, l.xmin, l.xmax) && room(gate.z, l.zmin, l.zmax) && (4..(GATE / 2.0) as i32).all(|n| {
        let d = n as f32 * 2.0;
        y + (d * GLIDE).min(GLIDE_TOP) - tallest(l, r, t - d, blocks) > (d * 0.1).min(3.0)
    })
}

/// Ein Boot im Wasser unter dem Deck oder etwas hoch in der Luft stört auf der Bahn nicht.
fn aside(r: &Runway, p: V3, height: f32) -> bool {
    p.y < 0.3 && p.y + height < r.start.y - 0.5 || p.y > r.start.y + 8.0
}

/// Steht etwas mit dieser Höhe und halben Breite an Ort `p` der Landung bei `t` im Weg?
pub fn blocks_landing(r: &Runway, t: f32, p: V3, height: f32, half: f32) -> bool {
    let (s, w) = r.local(p);
    if w.abs() > WING + half || s > t + ROLL.1 + half || aside(r, p, height) {
        return false;
    }
    s > t - 10.0 || s > t - GATE && (t - s - half) * GLIDE < height + 1.0
}

/// Steht es auf den ersten Metern eines Starts ab `s` im Weg?
pub fn blocks_start(r: &Runway, s: f32, p: V3, height: f32, half: f32) -> bool {
    let (at, w) = r.local(p);
    w.abs() < WING + half && at > s + 1.0 && at < s + RUN_UP + 12.0 + half && !aside(r, p, height)
}
