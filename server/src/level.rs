//! Level laden, Geländehöhe, Kollision, Sichtlinien und die Bewegungsregeln der Infanterie.
//! Die Bewegungsregeln sind in `client/scripts/level_data.gd` identisch nachgebaut.

use crate::math::{ray_aabb, v3, V3};

/// Eine wählbare Map; die Dateien liegen beim Client und werden hier einkompiliert.
pub struct MapInfo {
    pub id: &'static str,
    pub title: &'static str,
    /// Startseiten der Menschen: vorwärts und in Gegenrichtung.
    pub sides: [&'static str; 2],
    pub text: &'static str,
}

/// Die erste Map ist der Standard. Neue Maps: Datei nach client/level/ legen und hier eintragen.
pub const MAPS: &[MapInfo] = &[
    MapInfo { id: "coast", title: "Küste – Trägerverband und Festung Möwenkopf", sides: ["Flugzeugträger", "Festland"], text: include_str!("../../client/level/coast.txt") },
    MapInfo { id: "flusstal", title: "Flusstal – Dorf, Steinbrücke, Burgruine, Waldlager, Depot", sides: ["Südwestbasis", "Nordostbasis"], text: include_str!("../../client/level/flusstal.txt") },
    MapInfo { id: "flugplatz", title: "Flugplatz – Flakstellung, Lager, Rollfeld, Höhenposten", sides: ["Südwestbasis", "Nordostbasis"], text: include_str!("../../client/level/flugplatz.txt") },
    MapInfo { id: "silo", title: "Letztes Signal – Silo Morgenstern", sides: ["Tal", "Silokammer"], text: include_str!("../../client/level/silo.txt") },
];

/// Verfügbare Spielmodi. Karten wählen daraus ihre erlaubten Modi.
pub const MODES: [(&str, &str); 2] = [
    ("ordered", "Reihenfolge – Ziele nacheinander einnehmen"),
    ("free", "Frei – alle Ziele offen, Reihenfolge egal"),
];

/// So viele Ziele passen in Rundenstatus und Snapshot.
pub const MAX_OBJECTIVES: usize = 5;
/// Tiefer kommt niemand zu Fuß oder mit dem Panzer (Maps mit Höhenraster, Wasserspiegel 0).
const DEEP: f32 = -1.2;

pub const WALK_SPEED: f32 = 5.0;
pub const SPRINT_SPEED: f32 = 7.5;
pub const WADE_FACTOR: f32 = 0.6;
pub const BODY_HALF: f32 = 0.4;
/// Bloßes Berühren zählt nicht; so entscheiden f32 (Server) und f64 (Client) gleich.
const SKIN: f32 = 0.001;

pub const BTN_FWD: u8 = 1;
pub const BTN_BACK: u8 = 2;
pub const BTN_LEFT: u8 = 4;
pub const BTN_RIGHT: u8 = 8;
pub const BTN_SPRINT: u8 = 16;
pub const BTN_FIRE: u8 = 32;
/// Zielen (Infanterie) bzw. Steigen (Hubschrauber).
pub const BTN_UP: u8 = 64;
pub const BTN_DOWN: u8 = 128;

#[derive(Clone, Copy, Debug)]
pub struct Block {
    pub min: V3,
    pub max: V3,
    pub overhead: bool,
}

#[derive(Clone, Debug)]
pub struct Objective {
    pub x: f32,
    pub z: f32,
    pub radius: f32,
    pub name: String,
}

#[derive(Clone, Copy, Debug)]
pub struct Spot {
    pub stage: usize,
    pub x: f32,
    pub z: f32,
    pub yaw: f32,
}

#[derive(Clone, Copy, Debug)]
pub struct VehicleSpot {
    pub kind: u8,
    pub x: f32,
    pub z: f32,
    pub yaw: f32,
    pub restock_secs: f32,
    pub defender: bool,
    /// Erst nutzbar, wenn dieses Ziel erobert ist.
    pub needs: Option<usize>,
}

/// Höhenraster: `values[iz * nx + ix]`, zwischen den Punkten in zwei Dreiecken je Zelle interpoliert.
#[derive(Clone, Debug)]
pub struct Grid {
    pub x0: f32,
    pub z0: f32,
    pub cell: f32,
    pub nx: usize,
    pub nz: usize,
    pub values: Vec<f32>,
}

/// Begehbare Brücke: Längsachse (cos, sin) in der x/z-Ebene, Oberkante `y`.
#[derive(Clone, Copy, Debug)]
pub struct Deck {
    pub x: f32,
    pub z: f32,
    pub half_len: f32,
    pub half_width: f32,
    pub cos: f32,
    pub sin: f32,
    pub y: f32,
}

impl Deck {
    fn contains(&self, x: f32, z: f32, margin: f32) -> bool {
        let (dx, dz) = (x - self.x, z - self.z);
        (dx * self.cos + dz * self.sin).abs() <= self.half_len + margin
            && (dz * self.cos - dx * self.sin).abs() <= self.half_width + margin
    }
}

#[derive(Clone, Debug)]
pub struct Level {
    pub xmin: f32,
    pub xmax: f32,
    pub zmin: f32,
    pub zmax: f32,
    pub waterline: f32,
    pub wade: f32,
    pub tankmax: f32,
    pub boatmin: f32,
    pub heights: Vec<(f32, f32)>,
    pub grid: Option<Grid>,
    /// Steilere Hänge sind zu Fuß und für Fahrzeuge gesperrt (Höhenmeter je Meter).
    pub climb: f32,
    pub decks: Vec<Deck>,
    pub blocks: Vec<Block>,
    pub objectives: Vec<Objective>,
    pub spawns: Vec<Spot>,
    pub bot_spawns: Vec<Spot>,
    pub guards: Vec<Spot>,
    pub vehicles: Vec<VehicleSpot>,
    pub modes: Vec<&'static str>,
    pub defend_all_stages: bool,
    pub counterattacks: bool,
    pub hash: u32,
}

/// FNV-1a über die Zeilen ohne CR, damit Windows-Zeilenenden nichts ändern.
pub fn text_hash(text: &str) -> u32 {
    let mut h: u32 = 0x811c_9dc5;
    for b in text.bytes().filter(|b| *b != b'\r') {
        h ^= b as u32;
        h = h.wrapping_mul(0x0100_0193);
    }
    h
}

impl Level {
    pub fn builtin() -> Level {
        Level::named(MAPS[0].id).expect("Standard-Map fehlt")
    }

    pub fn named(id: &str) -> Option<Level> {
        MAPS.iter().position(|m| m.id == id).map(|map| Level::load(map, false))
    }

    /// `map` ist der Index in `MAPS`; `reversed` lässt die Menschen auf der Gegenseite beginnen.
    pub fn load(map: usize, reversed: bool) -> Level {
        Level::parse(MAPS[map].text, reversed).expect("eingebautes Level ist ungültig")
    }

    /// Zeilen mit `fwd` oder `rev` davor gelten nur in dieser Richtung. Die Zielnummern der Datei
    /// zählen immer vorwärts; in Gegenrichtung ist das letzte Ziel der Datei das erste.
    pub fn parse(text: &str, reversed: bool) -> Result<Level, String> {
        let mut l = Level {
            xmin: -100.0,
            xmax: 100.0,
            zmin: -100.0,
            zmax: 100.0,
            waterline: 80.0,
            wade: 96.0,
            tankmax: 86.0,
            boatmin: 77.0,
            heights: vec![],
            grid: None,
            climb: f32::INFINITY,
            decks: vec![],
            blocks: vec![],
            objectives: vec![],
            spawns: vec![],
            bot_spawns: vec![],
            guards: vec![],
            vehicles: vec![],
            modes: MODES.iter().map(|(id, _)| *id).collect(),
            defend_all_stages: false,
            counterattacks: true,
            hash: text_hash(text),
        };
        let mut boxes = vec![];
        for (n, line) in text.lines().enumerate() {
            let line = line.trim();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            let mut p: Vec<&str> = line.split_whitespace().collect();
            let only = matches!(p[0], "fwd" | "rev").then(|| p.remove(0) == "rev");
            if p.is_empty() {
                return Err(format!("Zeile {}: nach fwd oder rev fehlt der Eintrag", n + 1));
            }
            // Start und Nachschub liegen je Richtung woanders und gelten ohne Zusatz nur vorwärts.
            let one_way = matches!(p[0], "spawn" | "botspawn");
            if only.or(one_way.then_some(false)).is_some_and(|rev| rev != reversed) {
                continue;
            }
            let num = |i: usize| -> Result<f32, String> {
                p.get(i)
                    .and_then(|s| s.parse::<f32>().ok())
                    .ok_or_else(|| format!("Zeile {}: Zahl {} fehlt", n + 1, i))
            };
            match p[0] {
                "modes" => {
                    if p.len() < 2 {
                        return Err(format!("Zeile {}: mindestens ein Modus nötig", n + 1));
                    }
                    l.modes.clear();
                    for mode in &p[1..] {
                        let (id, _) = MODES.iter().find(|(id, _)| id == mode)
                            .ok_or_else(|| format!("Zeile {}: unbekannter Modus '{mode}'", n + 1))?;
                        if l.modes.contains(id) {
                            return Err(format!("Zeile {}: doppelter Modus '{mode}'", n + 1));
                        }
                        l.modes.push(*id);
                    }
                }
                "defenders" if p.as_slice() == ["defenders", "all"] => l.defend_all_stages = true,
                "counterattacks" if p.as_slice() == ["counterattacks", "off"] => l.counterattacks = false,
                "bounds" => {
                    l.xmin = num(1)?;
                    l.xmax = num(2)?;
                    l.zmin = num(3)?;
                    l.zmax = num(4)?;
                }
                "waterline" => l.waterline = num(1)?,
                "climb" => l.climb = num(1)?,
                "wade" => l.wade = num(1)?,
                "tankmax" => l.tankmax = num(1)?,
                "boatmin" => l.boatmin = num(1)?,
                "h" => l.heights.push((num(1)?, num(2)?)),
                "grid" => {
                    l.grid = Some(Grid { x0: num(1)?, z0: num(2)?, cell: num(3)?, nx: num(4)? as usize, nz: num(5)? as usize, values: vec![] })
                }
                // Eine Rasterzeile in Dezimetern
                "r" => {
                    let g = l.grid.as_mut().ok_or_else(|| format!("Zeile {}: r vor grid", n + 1))?;
                    for i in 1..p.len() {
                        g.values.push(num(i)? / 10.0);
                    }
                }
                "deck" => {
                    let a = num(5)?.to_radians();
                    l.decks.push(Deck { x: num(1)?, z: num(2)?, half_len: num(3)? / 2.0, half_width: num(4)? / 2.0, cos: a.cos(), sin: a.sin(), y: num(6)? });
                }
                "box" | "roof" => boxes.push((num(1)?, num(2)?, num(3)?, num(4)?, num(5)?, if p[0] == "roof" { Some(num(7)?) } else { None })),
                "obj" => l.objectives.push(Objective {
                    x: num(2)?,
                    z: num(3)?,
                    radius: num(4)?,
                    name: p[5..].join(" "),
                }),
                "spawn" => l.spawns.push(Spot { stage: num(1)? as usize, x: num(2)?, z: num(3)?, yaw: num(4)?.to_radians() }),
                "botspawn" => l.bot_spawns.push(Spot { stage: num(1)? as usize, x: num(2)?, z: num(3)?, yaw: 0.0 }),
                "guard" => {
                    // Blickrichtung ist optional; ohne Angabe nach Süden.
                    let yaw = if p.len() > 4 { num(4)?.to_radians() } else { std::f32::consts::PI };
                    l.guards.push(Spot { stage: num(1)? as usize, x: num(2)?, z: num(3)?, yaw })
                }
                "vehicle" | "botvehicle" | "reservevehicle" => l.vehicles.push(VehicleSpot {
                    kind: num(1)? as u8, x: num(2)?, z: num(3)?, yaw: num(4)?.to_radians(),
                    restock_secs: if p[0] == "reservevehicle" { num(5)? } else { 0.0 },
                    defender: p[0] == "botvehicle",
                    needs: if p[0] == "vehicle" && p.len() > 5 { Some(num(5)? as usize) } else { None },
                }),
                // Nur Optik bzw. Anzeige im Client
                "strip" | "labels" | "paint" | "p" | "prop" => {}
                other => return Err(format!("Zeile {}: unbekannt '{}'", n + 1, other)),
            }
        }
        if let Some(g) = &l.grid {
            if g.nx < 2 || g.nz < 2 || g.values.len() != g.nx * g.nz {
                return Err(format!("Höhenraster: {} Werte statt {}x{}", g.values.len(), g.nx, g.nz));
            }
            l.wade = l.zmax - BODY_HALF;
            l.tankmax = l.zmax - 2.5;
        } else if l.heights.len() < 2 {
            return Err("Gelände fehlt".into());
        }
        if l.objectives.is_empty() || l.objectives.len() > MAX_OBJECTIVES {
            return Err(format!("1 bis {MAX_OBJECTIVES} Ziele nötig"));
        }
        if l.vehicles.iter().any(|v| v.needs.is_some_and(|k| k >= l.objectives.len())) {
            return Err("Fahrzeug hängt an einem unbekannten Ziel".into());
        }
        if l.spawns.iter().chain(&l.bot_spawns).chain(&l.guards).any(|s| s.stage >= l.objectives.len()) {
            return Err("spawn, botspawn oder guard hängt an einem unbekannten Ziel".into());
        }
        if reversed {
            l.reverse();
        }
        for stage in 0..l.objectives.len() {
            if [&l.bot_spawns, &l.guards].iter().any(|list| !list.iter().any(|s| s.stage == stage)) {
                return Err(format!("Ziel {stage}: botspawn oder guard fehlt"));
            }
        }
        if !l.spawns.iter().any(|s| s.stage == 0) {
            return Err("spawn für den Start fehlt".into());
        }
        for (cx, cz, sx, sz, h, clearance) in boxes {
            let base = l.height(cx, cz);
            let mut low = f32::MAX;
            for (x, z) in [(cx - sx / 2.0, cz - sz / 2.0), (cx + sx / 2.0, cz - sz / 2.0), (cx - sx / 2.0, cz + sz / 2.0), (cx + sx / 2.0, cz + sz / 2.0)] {
                low = low.min(l.height(x, z));
            }
            l.blocks.push(Block {
                min: v3(cx - sx / 2.0, clearance.map_or(low - 0.5, |y| base + y), cz - sz / 2.0),
                max: v3(cx + sx / 2.0, base + clearance.unwrap_or(0.0) + h, cz + sz / 2.0),
                overhead: clearance.is_some(),
            });
        }
        Ok(l)
    }

    /// Dreht die Reihenfolge der Ziele um; die Posten blicken dann dorthin, woher der Angriff kommt.
    fn reverse(&mut self) {
        let last = self.objectives.len() - 1;
        self.objectives.reverse();
        for s in self.spawns.iter_mut().chain(&mut self.bot_spawns).chain(&mut self.guards) {
            s.stage = last - s.stage;
        }
        for goal in self.vehicles.iter_mut().filter_map(|v| v.needs.as_mut()) {
            *goal = last - *goal;
        }
        let base: Vec<Spot> = self.spawns.iter().copied().filter(|s| s.stage == 0).collect();
        let n = base.len().max(1) as f32;
        let start = (base.iter().map(|s| s.x).sum::<f32>() / n, base.iter().map(|s| s.z).sum::<f32>() / n);
        for g in &mut self.guards {
            let (x, z) = if g.stage == 0 { start } else { (self.objectives[g.stage - 1].x, self.objectives[g.stage - 1].z) };
            g.yaw = (g.x - x).atan2(g.z - z);
        }
    }

    /// Begehbare Höhe: Gelände oder Brücke darüber.
    pub fn height(&self, x: f32, z: f32) -> f32 {
        let mut y = self.ground(x, z);
        for d in &self.decks {
            if d.contains(x, z, 0.0) {
                y = y.max(d.y);
            }
        }
        y
    }

    pub fn boat_height(&self, x: f32, z: f32) -> f32 {
        self.ground(x, z).max(0.0)
    }

    pub fn boat_hits_deck(&self, x: f32, z: f32) -> bool {
        self.decks.iter().any(|d| d.contains(x, z, 1.5))
    }

    /// Geländehöhe: aus dem Raster oder, ohne Raster, als Profil entlang z.
    fn ground(&self, x: f32, z: f32) -> f32 {
        if let Some(g) = &self.grid {
            let fx = ((x - g.x0) / g.cell).clamp(0.0, (g.nx - 1) as f32);
            let fz = ((z - g.z0) / g.cell).clamp(0.0, (g.nz - 1) as f32);
            let ix = (fx as usize).min(g.nx - 2);
            let iz = (fz as usize).min(g.nz - 2);
            let (tx, tz) = (fx - ix as f32, fz - iz as f32);
            let at = |i: usize, j: usize| g.values[(iz + j) * g.nx + ix + i];
            let (b, c) = (at(1, 0), at(0, 1));
            // Dieselbe Diagonale wie im Mesh des Clients.
            return if tx + tz <= 1.0 {
                let a = at(0, 0);
                a + (b - a) * tx + (c - a) * tz
            } else {
                let d = at(1, 1);
                d + (c - d) * (1.0 - tx) + (b - d) * (1.0 - tz)
            };
        }
        let h = &self.heights;
        if z <= h[0].0 {
            return h[0].1;
        }
        for w in h.windows(2) {
            if z <= w[1].0 {
                let t = (z - w[0].0) / (w[1].0 - w[0].0);
                return w[0].1 + (w[1].1 - w[0].1) * t;
            }
        }
        h[h.len() - 1].1
    }

    /// Gesperrtes Gelände: tiefes Wasser oder zu steiler Fels.
    pub fn too_deep(&self, x: f32, z: f32) -> bool {
        z > self.wade || (self.grid.is_some() && (self.height(x, z) < DEEP || self.too_steep(x, z)))
    }

    /// Fels statt Weg: Steigung des Rasterdreiecks über der Grenze der Map.
    fn too_steep(&self, x: f32, z: f32) -> bool {
        let Some(g) = self.grid.as_ref().filter(|_| self.climb.is_finite()) else { return false };
        let fx = ((x - g.x0) / g.cell).clamp(0.0, (g.nx - 1) as f32);
        let fz = ((z - g.z0) / g.cell).clamp(0.0, (g.nz - 1) as f32);
        let (ix, iz) = ((fx as usize).min(g.nx - 2), (fz as usize).min(g.nz - 2));
        let at = iz * g.nx + ix;
        let (b, c) = (g.values[at + 1], g.values[at + g.nx]);
        let lower = fx - ix as f32 + fz - iz as f32 <= 1.0;
        let corner = if lower { g.values[at] } else { g.values[at + g.nx + 1] };
        (b - corner).hypot(c - corner) > self.climb * g.cell
    }

    /// Personen zählen als Punkt (wie im Client), Fahrzeuge mit ihren vier Ecken.
    pub fn footprint_deep(&self, x: f32, z: f32, half: f32) -> bool {
        if half <= BODY_HALF {
            return self.too_deep(x, z);
        }
        let r = half * 0.8;
        [(-r, -r), (r, -r), (-r, r), (r, r)].iter().any(|(dx, dz)| self.too_deep(x + dx, z + dz))
    }

    fn wading(&self, x: f32, z: f32) -> bool {
        if self.grid.is_some() { self.height(x, z) < 0.0 } else { z > self.waterline }
    }

    /// Verschiebt einen quadratischen Grundriss (halbe Kante `half`) achsweise und blockiert an Quadern.
    pub fn slide(&self, x: f32, z: f32, dx: f32, dz: f32, half: f32) -> (f32, f32) {
        // Tiefes Wasser sperrt nur Raster-Maps achsweise; wer schon drin ist, kommt heraus.
        let guard = self.grid.is_some() && !self.footprint_deep(x, z, half);
        let x_old = x;
        let mut x = x + dx;
        if dx != 0.0 {
            for b in &self.blocks {
                if !b.overhead && x + half > b.min.x + SKIN && x - half < b.max.x - SKIN && z + half > b.min.z + SKIN && z - half < b.max.z - SKIN {
                    x = if dx > 0.0 { b.min.x - half } else { b.max.x + half };
                }
            }
        }
        if guard && self.footprint_deep(x, z, half) {
            x = x_old;
        }
        let z_old = z;
        let mut z = z + dz;
        if dz != 0.0 {
            for b in &self.blocks {
                if !b.overhead && x + half > b.min.x + SKIN && x - half < b.max.x - SKIN && z + half > b.min.z + SKIN && z - half < b.max.z - SKIN {
                    z = if dz > 0.0 { b.min.z - half } else { b.max.z + half };
                }
            }
        }
        if guard && self.footprint_deep(x, z, half) {
            z = z_old;
        }
        (x, z)
    }

    pub fn overlaps_block(&self, x: f32, z: f32, half: f32) -> bool {
        self.blocks
            .iter()
            .any(|b| !b.overhead && x + half > b.min.x && x - half < b.max.x && z + half > b.min.z && z - half < b.max.z)
    }

    /// Ein 30-Hz-Schritt der Fußbewegung.
    pub fn move_infantry(&self, x: f32, z: f32, yaw: f32, buttons: u8, dt: f32) -> (f32, f32) {
        let bit = |m: u8| if buttons & m != 0 { 1.0f32 } else { 0.0 };
        let mx = bit(BTN_RIGHT) - bit(BTN_LEFT);
        let mz = bit(BTN_FWD) - bit(BTN_BACK);
        let len = (mx * mx + mz * mz).sqrt();
        if len == 0.0 {
            return (x, z);
        }
        let mut speed = if buttons & BTN_UP != 0 { WALK_SPEED * 0.55 } else if buttons & BTN_SPRINT != 0 && mz > 0.0 { SPRINT_SPEED } else { WALK_SPEED };
        if self.wading(x, z) {
            speed *= WADE_FACTOR;
        }
        let (s, c) = (yaw.sin(), yaw.cos());
        let step = speed * dt / len;
        let dx = (-s * mz + c * mx) * step;
        let dz = (-c * mz - s * mx) * step;
        let (x, z) = self.slide(x, z, dx, dz, BODY_HALF);
        (
            x.clamp(self.xmin + BODY_HALF, self.xmax - BODY_HALF),
            z.clamp(self.zmin + BODY_HALF, self.wade),
        )
    }

    /// Distanz bis zum ersten Treffer auf Quader oder Gelände, höchstens `range`.
    pub fn raycast(&self, o: V3, d: V3, range: f32) -> f32 {
        let mut best = range;
        for b in &self.blocks {
            if let Some(t) = ray_aabb(o, d, b.min, b.max) {
                if t < best {
                    best = t;
                }
            }
        }
        // Gelände abtasten; das Profil ist flach genug für 2-m-Schritte mit Nachverfeinerung.
        let step = 2.0f32;
        let mut t = 0.0f32;
        while t < best {
            let next = (t + step).min(best);
            let p = o.add(d.scale(next));
            if p.y < self.height(p.x, p.z) {
                let (mut lo, mut hi) = (t, next);
                for _ in 0..8 {
                    let mid = (lo + hi) * 0.5;
                    let q = o.add(d.scale(mid));
                    if q.y < self.height(q.x, q.z) {
                        hi = mid;
                    } else {
                        lo = mid;
                    }
                }
                return lo;
            }
            t = next;
        }
        best
    }

    pub fn line_of_sight(&self, a: V3, b: V3) -> bool {
        let d = b.sub(a);
        let len = d.len();
        if len < 0.01 {
            return true;
        }
        self.raycast(a, d.scale(1.0 / len), len) >= len - 0.05
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn both_directions() -> impl Iterator<Item = (&'static MapInfo, Level)> {
        MAPS.iter().enumerate().flat_map(|(k, m)| [false, true].map(|reversed| (m, Level::load(k, reversed))))
    }

    #[test]
    fn the_other_direction_swaps_the_start_and_the_order() {
        for (k, m) in MAPS.iter().enumerate() {
            let (there, back) = (Level::load(k, false), Level::load(k, true));
            let names = |l: &Level| l.objectives.iter().map(|o| o.name.clone()).collect::<Vec<_>>();
            let mut order = names(&back);
            order.reverse();
            assert_eq!(names(&there), order);
            assert_eq!(there.hash, back.hash);
            // Das Silo ist eine kompakte Infanteriemap ohne Fahrzeuge.
            let compact = there.vehicles.is_empty();
            let (start_gap, reserve_gap) = if compact { (28.0, 12.0) } else { (70.0, 40.0) };
            for l in [&there, &back] {
                let gap = |x: f32, z: f32| l.spawns.iter().filter(|s| s.stage == 0).map(|s| (s.x - x).hypot(s.z - z)).fold(f32::MAX, f32::min);
                assert!(l.objectives.iter().all(|o| gap(o.x, o.z) > start_gap), "{}: Start zu nah an einem Ziel", m.id);
                assert!(compact || l.vehicles.iter().any(|v| v.kind == 1 && !v.defender && gap(v.x, v.z) < 110.0), "{}: kein Panzer am Start", m.id);
                for g in &l.guards {
                    let o = &l.objectives[g.stage];
                    assert!((g.x - o.x).hypot(g.z - o.z) < 95.0, "{}: Posten am falschen Ziel", m.id);
                }
                for s in &l.bot_spawns {
                    let o = &l.objectives[s.stage];
                    assert!((s.x - o.x).hypot(s.z - o.z) > reserve_gap, "{}: Nachschub auf dem Ziel: {} {}", m.id, s.x, s.z);
                }
            }
        }
    }

    #[test]
    fn level_parses_and_is_playable() {
        for (m, l) in both_directions() {
            for s in l.spawns.iter().chain(&l.bot_spawns).chain(&l.guards) {
                assert!(!l.overlaps_block(s.x, s.z, BODY_HALF), "{}: Punkt in Quader: {} {}", m.id, s.x, s.z);
                assert!(!l.too_deep(s.x, s.z), "{}: Punkt im Wasser: {} {}", m.id, s.x, s.z);
            }
            for v in &l.vehicles {
                assert!((v.kind == crate::sim::vehicles::KIND_FLAK) == l.overlaps_block(v.x, v.z, 2.4), "{}: Fahrzeug in Quader: {} {}", m.id, v.x, v.z);
            }
        }
        assert_eq!(Level::builtin().objectives.len(), 3);
        assert!(Level::named("gibtsnicht").is_none());
    }

    #[test]
    fn the_river_can_only_be_crossed_on_bridges() {
        let l = Level::named("flusstal").unwrap();
        let bridge = l.objectives[1].clone();
        let run = |mut x: f32, mut z: f32| {
            for _ in 0..900 {
                (x, z) = l.move_infantry(x, z, -std::f32::consts::FRAC_PI_2, BTN_FWD, 1.0 / 30.0);
            }
            x
        };
        assert!(run(bridge.x - 40.0, bridge.z) > bridge.x + 40.0, "über die Brücke");
        assert!(run(bridge.x - 40.0, bridge.z + 25.0) < bridge.x, "neben der Brücke hält der Fluss auf");
    }

    #[test]
    fn the_silo_is_only_reached_along_the_spiral() {
        let l = Level::named("silo").unwrap();
        // Flutfüllung im 1-m-Raster vom Start aus; `open` sperrt Teile der Karte.
        let flood = |open: &dyn Fn(f32, f32) -> bool| {
            let mut seen = std::collections::HashSet::new();
            let mut todo = vec![(l.spawns[0].x as i32, l.spawns[0].z as i32)];
            while let Some((x, z)) = todo.pop() {
                let (fx, fz) = (x as f32, z as f32);
                if fx < l.xmin || fx > l.xmax || fz < l.zmin || !open(fx, fz) || l.too_deep(fx, fz) || l.overlaps_block(fx, fz, BODY_HALF) || !seen.insert((x, z)) {
                    continue;
                }
                todo.extend([(x + 1, z), (x - 1, z), (x, z + 1), (x, z - 1)]);
            }
            l.objectives.iter().map(|o| seen.contains(&(o.x as i32, o.z as i32))).collect::<Vec<_>>()
        };
        assert_eq!(flood(&|_, _| true), [true; 5]);
        assert_eq!(flood(&|_, z| z > -30.0), [true, false, false, false, false], "Abkürzung durch das Massiv");
        assert_eq!(flood(&|x, z| x < 0.0 || z > -30.0), [true, true, false, false, false], "Abkürzung hinter der Nordkehre");
        // Wer vom Start gerade auf das Silo zuläuft, bleibt am Fels hängen.
        let (mut x, mut z) = (l.spawns[0].x, l.spawns[0].z);
        for _ in 0..900 {
            (x, z) = l.move_infantry(x, z, -std::f32::consts::FRAC_PI_2, BTN_FWD | BTN_SPRINT, 1.0 / 30.0);
        }
        assert!(x < -25.0 && l.height(x, z) < 6.0, "{x} {z}");
    }

    #[test]
    fn grid_height_is_continuous_and_hits_its_points() {
        let l = Level::named("flusstal").unwrap();
        let g = l.grid.as_ref().unwrap();
        for iz in (0..g.nz).step_by(7) {
            for ix in (0..g.nx).step_by(7) {
                let (x, z) = (g.x0 + ix as f32 * g.cell, g.z0 + iz as f32 * g.cell);
                assert!((l.ground(x, z) - g.values[iz * g.nx + ix]).abs() < 0.01);
                assert!((l.ground(x + 1.49, z + 1.5) - l.ground(x + 1.51, z + 1.5)).abs() < 0.1);
            }
        }
    }

    #[test]
    fn the_carrier_docks_connect_to_the_deck() {
        let l = Level::builtin();
        for (start, yaw, berth) in [(-44.0, std::f32::consts::FRAC_PI_2, -52.0), (-20.0, -std::f32::consts::FRAC_PI_2, -12.0)] {
            let mut x = start;
            for _ in 0..60 {
                (x, _) = l.move_infantry(x, 151.0, yaw, BTN_FWD, 1.0 / 30.0);
            }
            assert!((x - berth).abs() < 4.6 && !l.too_deep(x, 151.0), "kein Einstieg vom Deck zum Boot bei {berth}");
        }
    }

    #[test]
    fn movement_stops_at_walls_and_water() {
        let l = Level::builtin();
        // Gegen die Brustwehr westlich des Strandkopfs laufen.
        let (mut x, mut z) = (-21.0, 32.0);
        for _ in 0..300 {
            (x, z) = l.move_infantry(x, z, 0.0, BTN_FWD, 1.0 / 30.0);
        }
        assert!((z - (25.0 + BODY_HALF)).abs() < 0.01, "z={z}");
        let (mut x, mut z) = (-16.0, 70.0);
        // Die Watgrenze trennt Strand und Träger.
        for _ in 0..900 {
            (x, z) = l.move_infantry(x, z, 0.0, BTN_BACK, 1.0 / 30.0);
        }
        assert!((77.0..91.0).contains(&z) && !l.too_deep(x, z) && l.too_deep(x, z + 0.2), "z={z}");
    }
}
