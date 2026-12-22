//! Level laden, Geländehöhe, Kollision, Sichtlinien und die Bewegungsregeln der Infanterie.
//! Die Bewegungsregeln sind in `client/scripts/level_data.gd` identisch nachgebaut.

use crate::math::{ray_aabb, v3, V3};

pub const LEVEL_TEXT: &str = include_str!("../../client/level/coast.txt");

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
    pub blocks: Vec<Block>,
    pub objectives: Vec<Objective>,
    pub spawns: Vec<Spot>,
    pub bot_spawns: Vec<Spot>,
    pub guards: Vec<Spot>,
    pub vehicles: Vec<VehicleSpot>,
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
        Level::parse(LEVEL_TEXT).expect("eingebautes Level ist ungültig")
    }

    pub fn parse(text: &str) -> Result<Level, String> {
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
            blocks: vec![],
            objectives: vec![],
            spawns: vec![],
            bot_spawns: vec![],
            guards: vec![],
            vehicles: vec![],
            hash: text_hash(text),
        };
        let mut boxes = vec![];
        for (n, line) in text.lines().enumerate() {
            let line = line.trim();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            let p: Vec<&str> = line.split_whitespace().collect();
            let num = |i: usize| -> Result<f32, String> {
                p.get(i)
                    .and_then(|s| s.parse::<f32>().ok())
                    .ok_or_else(|| format!("Zeile {}: Zahl {} fehlt", n + 1, i))
            };
            match p[0] {
                "bounds" => {
                    l.xmin = num(1)?;
                    l.xmax = num(2)?;
                    l.zmin = num(3)?;
                    l.zmax = num(4)?;
                }
                "waterline" => l.waterline = num(1)?,
                "wade" => l.wade = num(1)?,
                "tankmax" => l.tankmax = num(1)?,
                "boatmin" => l.boatmin = num(1)?,
                "h" => l.heights.push((num(1)?, num(2)?)),
                "box" => boxes.push((num(1)?, num(2)?, num(3)?, num(4)?, num(5)?)),
                "obj" => l.objectives.push(Objective {
                    x: num(2)?,
                    z: num(3)?,
                    radius: num(4)?,
                    name: p[5..].join(" "),
                }),
                "spawn" => l.spawns.push(Spot { stage: num(1)? as usize, x: num(2)?, z: num(3)?, yaw: num(4)?.to_radians() }),
                "botspawn" => l.bot_spawns.push(Spot { stage: num(1)? as usize, x: num(2)?, z: num(3)?, yaw: 0.0 }),
                "guard" => l.guards.push(Spot { stage: num(1)? as usize, x: num(2)?, z: num(3)?, yaw: 0.0 }),
                "vehicle" => l.vehicles.push(VehicleSpot { kind: num(1)? as u8, x: num(2)?, z: num(3)?, yaw: num(4)?.to_radians() }),
                "strip" => {}
                other => return Err(format!("Zeile {}: unbekannt '{}'", n + 1, other)),
            }
        }
        if l.heights.len() < 2 || l.objectives.is_empty() || l.spawns.is_empty() {
            return Err("Level unvollständig".into());
        }
        for (cx, cz, sx, sz, h) in boxes {
            let base = l.height(cz);
            let low = l.height(cz - sz / 2.0).min(l.height(cz + sz / 2.0));
            l.blocks.push(Block {
                min: v3(cx - sx / 2.0, low - 0.5, cz - sz / 2.0),
                max: v3(cx + sx / 2.0, base + h, cz + sz / 2.0),
            });
        }
        Ok(l)
    }

    /// Geländehöhe; hängt nur von z ab (stückweise linear).
    pub fn height(&self, z: f32) -> f32 {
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

    /// Verschiebt einen quadratischen Grundriss (halbe Kante `half`) achsweise und blockiert an Quadern.
    pub fn slide(&self, x: f32, z: f32, dx: f32, dz: f32, half: f32) -> (f32, f32) {
        let mut x = x + dx;
        if dx != 0.0 {
            for b in &self.blocks {
                if x + half > b.min.x + SKIN && x - half < b.max.x - SKIN && z + half > b.min.z + SKIN && z - half < b.max.z - SKIN {
                    x = if dx > 0.0 { b.min.x - half } else { b.max.x + half };
                }
            }
        }
        let mut z = z + dz;
        if dz != 0.0 {
            for b in &self.blocks {
                if x + half > b.min.x + SKIN && x - half < b.max.x - SKIN && z + half > b.min.z + SKIN && z - half < b.max.z - SKIN {
                    z = if dz > 0.0 { b.min.z - half } else { b.max.z + half };
                }
            }
        }
        (x, z)
    }

    pub fn overlaps_block(&self, x: f32, z: f32, half: f32) -> bool {
        self.blocks
            .iter()
            .any(|b| x + half > b.min.x && x - half < b.max.x && z + half > b.min.z && z - half < b.max.z)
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
        if z > self.waterline {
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
            if p.y < self.height(p.z) {
                let (mut lo, mut hi) = (t, next);
                for _ in 0..8 {
                    let mid = (lo + hi) * 0.5;
                    let q = o.add(d.scale(mid));
                    if q.y < self.height(q.z) {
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

    #[test]
    fn level_parses_and_is_playable() {
        let l = Level::builtin();
        assert_eq!(l.objectives.len(), 3);
        for s in l.spawns.iter().chain(&l.bot_spawns).chain(&l.guards) {
            assert!(!l.overlaps_block(s.x, s.z, BODY_HALF), "Punkt in Quader: {} {}", s.x, s.z);
        }
        for v in &l.vehicles {
            assert!(!l.overlaps_block(v.x, v.z, 2.4), "Fahrzeug in Quader: {} {}", v.x, v.z);
        }
    }

    #[test]
    fn movement_stops_at_walls_and_water() {
        let l = Level::builtin();
        // Gegen die Ufermauer bei x=30 laufen.
        let (mut x, mut z) = (30.0, 45.0);
        for _ in 0..300 {
            (x, z) = l.move_infantry(x, z, 0.0, BTN_FWD, 1.0 / 30.0);
        }
        assert!((z - (37.8 + BODY_HALF)).abs() < 0.01, "z={z}");
        // Ins Meer laufen endet an der Watgrenze.
        for _ in 0..900 {
            (x, z) = l.move_infantry(x, z, 0.0, BTN_BACK, 1.0 / 30.0);
        }
        assert!(z <= l.wade && x > 29.0);
    }
}
