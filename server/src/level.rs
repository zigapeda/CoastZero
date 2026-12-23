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
    MapInfo { id: "stadt", title: "Stadt – Markthalle, Platz, Kirche (Häuserkampf auf mehreren Etagen)", sides: ["Stützpunkt Süd", "Stützpunkt Nord"], text: include_str!("../../client/level/stadt.txt") },
];

/// Verfügbare Spielmodi. Karten wählen daraus ihre erlaubten Modi.
pub const MODES: [(&str, &str); 2] = [
    ("ordered", "Reihenfolge – Ziele nacheinander einnehmen"),
    ("free", "Frei – alle Ziele offen, Reihenfolge egal"),
];

/// So viele Ziele passen in Rundenstatus und Snapshot.
pub const MAX_OBJECTIVES: usize = 5;
/// Ab hier steht niemand mehr (Wasserspiegel 0): Menschen schwimmen, Bots und Panzer kehren um.
pub const DEEP: f32 = -1.2;
/// So tief hängen die Füße beim Schwimmen; der Kopf bleibt über Wasser.
pub const SWIM_FEET: f32 = -1.3;
/// Wer tiefer ist, taucht unter Brücken durch, statt auf ihnen zu stehen.
const UNDER_DECK: f32 = -0.6;

pub const WALK_SPEED: f32 = 5.0;
pub const SPRINT_SPEED: f32 = 7.5;
pub const WADE_FACTOR: f32 = 0.6;
pub const SWIM_SPEED: f32 = 2.8;
pub const SWIM_SPRINT: f32 = 4.0;
pub const BODY_HALF: f32 = 0.4;
/// Körpergröße für Decken und Stürze; so hohe Stufen steigt man ohne Sprung.
pub const BODY_HEIGHT: f32 = 1.8;
/// Mit angezogenen Beinen im Sprung; so passt man durch Fenster (1,5 m).
pub const TUCK_HEIGHT: f32 = 1.3;
pub const STEP_UP: f32 = 0.45;
/// Gehtempo im Zielfernrohr, zusätzlich zum Faktor fürs Zielen.
pub const SCOPE_PACE: f32 = 0.45;
/// Von höheren Kanten, etwa Brücken, fällt man, statt hinabzugleiten.
const MAX_STEP_DOWN: f32 = 0.7;
const JUMP_SPEED: f32 = 5.5;
pub const GRAVITY: f32 = 15.0;
/// Suchfelder für `solid`-Quader; der Rand deckt Körper und einen Schritt ab.
const BUCKET: f32 = 2.0;
const BUCKET_MARGIN: f32 = 0.8;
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
    /// Standhöhe: Gelände oder die Etage, die in der Map angegeben ist.
    pub y: f32,
    pub z: f32,
    pub yaw: f32,
    /// Gehört zur zweiten Basis (`spawn`-Zeile mit Namen am Ende).
    pub second_base: bool,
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

/// Freistehende Quader mit Ober- und Unterseite (Wände, Decken, Stufen) samt Suchfeldern.
/// Anders als `blocks` kann man auf, unter und über ihnen sein.
#[derive(Clone, Debug, Default)]
pub struct Solids {
    pub boxes: Vec<Block>,
    x0: i32,
    z0: i32,
    w: i32,
    h: i32,
    buckets: Vec<Vec<u32>>,
}

impl Solids {
    fn new(boxes: Vec<Block>) -> Solids {
        if boxes.is_empty() {
            return Solids::default();
        }
        let cell = |v: f32| (v / BUCKET).floor() as i32;
        let span = |b: &Block| (cell(b.min.x - BUCKET_MARGIN), cell(b.max.x + BUCKET_MARGIN), cell(b.min.z - BUCKET_MARGIN), cell(b.max.z + BUCKET_MARGIN));
        let (mut x0, mut x1, mut z0, mut z1) = (i32::MAX, i32::MIN, i32::MAX, i32::MIN);
        for b in &boxes {
            let s = span(b);
            (x0, x1, z0, z1) = (x0.min(s.0), x1.max(s.1), z0.min(s.2), z1.max(s.3));
        }
        let (w, h) = (x1 - x0 + 1, z1 - z0 + 1);
        let mut buckets = vec![vec![]; (w * h) as usize];
        for (k, b) in boxes.iter().enumerate() {
            let s = span(b);
            for j in s.2..=s.3 {
                for i in s.0..=s.1 {
                    buckets[((j - z0) * w + i - x0) as usize].push(k as u32);
                }
            }
        }
        Solids { boxes, x0, z0, w, h, buckets }
    }

    fn bucket(&self, i: i32, j: i32) -> &[u32] {
        let (i, j) = (i - self.x0, j - self.z0);
        if i < 0 || j < 0 || i >= self.w || j >= self.h {
            return &[];
        }
        &self.buckets[(j * self.w + i) as usize]
    }

    fn near(&self, x: f32, z: f32) -> impl Iterator<Item = &Block> {
        self.bucket((x / BUCKET).floor() as i32, (z / BUCKET).floor() as i32).iter().map(|k| &self.boxes[*k as usize])
    }

    /// Nächster Treffer vor `best`: geht nur die Suchfelder entlang des Strahls durch.
    fn raycast(&self, o: V3, d: V3, mut best: f32) -> f32 {
        if self.boxes.is_empty() {
            return best;
        }
        let (mut i, mut j) = ((o.x / BUCKET).floor() as i32, (o.z / BUCKET).floor() as i32);
        let axis = |o: f32, d: f32, c: i32| {
            if d.abs() < 1e-9 {
                return (0, f32::INFINITY, f32::INFINITY);
            }
            let edge = (if d > 0.0 { c + 1 } else { c }) as f32 * BUCKET;
            (if d > 0.0 { 1 } else { -1 }, (edge - o) / d, BUCKET / d.abs())
        };
        let (si, mut ti, di) = axis(o.x, d.x, i);
        let (sj, mut tj, dj) = axis(o.z, d.z, j);
        loop {
            for k in self.bucket(i, j) {
                let b = &self.boxes[*k as usize];
                if let Some(t) = ray_aabb(o, d, b.min, b.max) {
                    best = best.min(t);
                }
            }
            if best <= ti.min(tj) {
                return best;
            }
            if ti < tj {
                i += si;
                ti += di;
            } else {
                j += sj;
                tj += dj;
            }
        }
    }
}

fn overlaps(b: &Block, x: f32, z: f32, half: f32) -> bool {
    x + half > b.min.x + SKIN && x - half < b.max.x - SKIN && z + half > b.min.z + SKIN && z - half < b.max.z - SKIN
}

/// Steht der Quader jemandem dieser Größe im Weg, dessen Füße auf Höhe `feet` sind?
fn obstructs(b: &Block, feet: f32, height: f32) -> bool {
    b.max.y > feet + STEP_UP && b.min.y < feet + height - SKIN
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
    pub solids: Solids,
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
            solids: Solids::default(),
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
        let mut solids = vec![];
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
                "solid" => solids.push(Block { min: v3(num(1)?, num(2)?, num(3)?), max: v3(num(4)?, num(5)?, num(6)?), overhead: false }),
                "obj" => l.objectives.push(Objective {
                    x: num(2)?,
                    z: num(3)?,
                    radius: num(4)?,
                    name: p[5..].join(" "),
                }),
                "spawn" => l.spawns.push(Spot { stage: num(1)? as usize, x: num(2)?, y: f32::NAN, z: num(3)?, yaw: num(4)?.to_radians(), second_base: p.len() > 5 }),
                "botspawn" => l.bot_spawns.push(Spot { stage: num(1)? as usize, x: num(2)?, y: f32::NAN, z: num(3)?, yaw: 0.0, second_base: false }),
                "guard" => {
                    // Blickrichtung ist optional; ohne Angabe nach Süden.
                    let yaw = if p.len() > 4 { num(4)?.to_radians() } else { std::f32::consts::PI };
                    let y = if p.len() > 5 { num(5)? } else { f32::NAN };
                    l.guards.push(Spot { stage: num(1)? as usize, x: num(2)?, y, z: num(3)?, yaw, second_base: false })
                }
                "vehicle" | "botvehicle" | "reservevehicle" => l.vehicles.push(VehicleSpot {
                    kind: num(1)? as u8, x: num(2)?, z: num(3)?, yaw: num(4)?.to_radians(),
                    restock_secs: if p[0] == "reservevehicle" { num(5)? } else { 0.0 },
                    defender: p[0] == "botvehicle",
                    needs: if p[0] == "vehicle" && p.len() > 5 { Some(num(5)? as usize) } else { None },
                }),
                // Nur Optik bzw. Anzeige im Client
                "sky" | "deco" | "strip" | "labels" | "paint" | "p" | "prop" => {}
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
        if !solids.is_empty() && !l.vehicles.is_empty() {
            return Err("Fahrzeuge kennen keine Etagen: vehicle und solid schließen sich aus".into());
        }
        l.solids = Solids::new(solids);
        let on_floor = |s: &Spot| Spot { y: if s.y.is_nan() { l.height(s.x, s.z) } else { l.floor_at(s.x, s.z, s.y) }, ..*s };
        let [spawns, bot_spawns, guards] = [&l.spawns, &l.bot_spawns, &l.guards].map(|list| list.iter().map(on_floor).collect::<Vec<Spot>>());
        (l.spawns, l.bot_spawns, l.guards) = (spawns, bot_spawns, guards);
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

    /// Worauf Menschen stehen oder schwimmen, abhängig von ihrer jetzigen Fußhöhe.
    pub fn footing(&self, x: f32, z: f32, feet: f32) -> f32 {
        let y = if feet < UNDER_DECK { self.ground(x, z) } else { self.height(x, z) };
        y.max(SWIM_FEET)
    }

    /// Boden unter jemandem, dessen Füße auf Höhe `feet` sind: Gelände oder die höchste
    /// Oberseite, die er von dort aus betreten kann.
    pub fn floor_at(&self, x: f32, z: f32, feet: f32) -> f32 {
        let mut y = self.footing(x, z, feet);
        for b in self.solids.near(x, z) {
            if b.max.y > y && b.max.y <= feet + STEP_UP && overlaps(b, x, z, BODY_HALF) {
                y = b.max.y;
            }
        }
        y
    }

    /// Kein Platz zum Stehen auf Höhe `feet`.
    pub fn blocked(&self, x: f32, z: f32, feet: f32, half: f32) -> bool {
        self.blocked_for(x, z, feet, half, BODY_HEIGHT)
    }

    fn blocked_for(&self, x: f32, z: f32, feet: f32, half: f32, height: f32) -> bool {
        self.solids.near(x, z).any(|b| obstructs(b, feet, height) && overlaps(b, x, z, half))
    }

    /// Hockt in einer Öffnung, in der man nicht aufrecht stehen kann, etwa im Fenster.
    pub fn cramped(&self, pos: V3) -> bool {
        self.blocked(pos.x, pos.z, pos.y, BODY_HALF)
    }

    /// Alle Böden übereinander, auf denen man an dieser Stelle stehen kann.
    pub fn floors_at(&self, x: f32, z: f32) -> Vec<f32> {
        let mut tops = vec![self.height(x, z)];
        tops.extend(self.solids.near(x, z).filter(|b| overlaps(b, x, z, BODY_HALF)).map(|b| b.max.y));
        tops.sort_by(f32::total_cmp);
        tops.dedup();
        tops.retain(|y| self.floor_at(x, z, *y) == *y && !self.overlaps_at(x, z, *y, BODY_HALF));
        tops
    }

    /// Gerader Fußweg ohne Hindernis und ohne Absturz; liefert die Höhe am Ziel.
    pub fn walk_clear(&self, from: V3, x: f32, z: f32) -> Option<f32> {
        let (dx, dz) = (x - from.x, z - from.z);
        let n = (dx.hypot(dz) / 0.12).ceil().max(1.0);
        let mut y = from.y;
        for k in 1..=n as usize {
            let t = k as f32 / n;
            let (px, pz) = (from.x + dx * t, from.z + dz * t);
            if self.blocked(px, pz, y, BODY_HALF) {
                return None;
            }
            let floor = self.floor_at(px, pz, y);
            if y - floor > STEP_UP || self.blocked(px, pz, floor, BODY_HALF) {
                return None;
            }
            y = floor;
        }
        Some(y)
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
    pub fn too_steep(&self, x: f32, z: f32) -> bool {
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
    /// `feet` entscheidet, welche `solid`-Quader im Weg sind; wer schon in einem steckt, kommt heraus.
    /// Tiefes Wasser sperrt; wer schon drin ist, kommt heraus.
    pub fn slide(&self, x: f32, z: f32, feet: f32, dx: f32, dz: f32, half: f32) -> (f32, f32) {
        let guard = self.grid.is_some() && !self.footprint_deep(x, z, half);
        self.slide_with(x, z, feet, BODY_HEIGHT, dx, dz, half, |x, z| guard && self.footprint_deep(x, z, half))
    }

    #[allow(clippy::too_many_arguments)]
    fn slide_with(&self, x: f32, z: f32, feet: f32, height: f32, dx: f32, dz: f32, half: f32, barred: impl Fn(f32, f32) -> bool) -> (f32, f32) {
        let x_old = x;
        let mut x = x + dx;
        if dx != 0.0 {
            for b in &self.blocks {
                if !b.overhead && x + half > b.min.x + SKIN && x - half < b.max.x - SKIN && z + half > b.min.z + SKIN && z - half < b.max.z - SKIN {
                    x = if dx > 0.0 { b.min.x - half } else { b.max.x + half };
                }
            }
            for b in self.solids.near(x_old, z) {
                if obstructs(b, feet, height) && overlaps(b, x, z, half) && !overlaps(b, x_old, z, half) {
                    x = if dx > 0.0 { b.min.x - half } else { b.max.x + half };
                }
            }
        }
        if barred(x, z) {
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
            for b in self.solids.near(x_old, z_old) {
                if obstructs(b, feet, height) && overlaps(b, x, z, half) && !overlaps(b, x, z_old, half) {
                    z = if dz > 0.0 { b.min.z - half } else { b.max.z + half };
                }
            }
        }
        if barred(x, z) {
            z = z_old;
        }
        (x, z)
    }

    /// Am Boden durch einen Quader versperrt.
    pub fn overlaps_block(&self, x: f32, z: f32, half: f32) -> bool {
        self.overlaps_at(x, z, self.height(x, z), half)
    }

    /// Auf Standhöhe `feet` durch einen Quader versperrt.
    pub fn overlaps_at(&self, x: f32, z: f32, feet: f32, half: f32) -> bool {
        self.blocks
            .iter()
            .any(|b| !b.overhead && x + half > b.min.x && x - half < b.max.x && z + half > b.min.z && z - half < b.max.z)
            || self.blocked(x, z, feet, half)
    }

    /// Ein 30-Hz-Schritt zu Fuß samt Springen, Fallen, Stufen und Decken: (Position, vy).
    /// `pace` ist das Tempo (geduckt 0,5). In der Luft und in engen Öffnungen zieht man die Beine an.
    #[allow(clippy::too_many_arguments)]
    pub fn step_foot(&self, pos: V3, mut vy: f32, yaw: f32, buttons: u8, dt: f32, pace: f32, jump: bool) -> (V3, f32) {
        let height = if vy != 0.0 || self.cramped(pos) { TUCK_HEIGHT } else { BODY_HEIGHT };
        let grounded = vy == 0.0 && pos.y <= self.floor_at(pos.x, pos.z, pos.y) + 0.001;
        let (mut x, mut z) = self.move_sized(pos.x, pos.z, pos.y, height, yaw, buttons, dt * pace);
        let mut floor = self.floor_at(x, z, pos.y);
        if floor > pos.y && self.blocked_for(x, z, floor, BODY_HALF, height) {
            // Oben auf der Stufe wäre kein Platz für den Kopf.
            (x, z) = (pos.x, pos.z);
            floor = self.floor_at(x, z, pos.y);
        }
        if grounded {
            if jump && pos.y >= DEEP {
                vy = JUMP_SPEED;
            } else if pos.y - floor <= if self.solids.boxes.is_empty() { MAX_STEP_DOWN } else { STEP_UP } {
                return (v3(x, floor, z), 0.0);
            }
        }
        vy -= GRAVITY * dt;
        let mut y = pos.y + vy * dt;
        if vy > 0.0 {
            for b in self.solids.near(x, z) {
                if b.max.y > pos.y + BODY_HEIGHT && b.min.y > pos.y + 1.0 && y + BODY_HEIGHT > b.min.y && overlaps(b, x, z, BODY_HALF) {
                    y = (b.min.y - BODY_HEIGHT).max(pos.y);
                    vy = -SKIN;
                }
            }
        }
        if y <= floor {
            return (v3(x, floor, z), 0.0);
        }
        (v3(x, y, z), vy)
    }

    /// Waagerechter Teil eines 30-Hz-Schritts der Fußbewegung von Menschen, auch schwimmend.
    pub fn move_infantry(&self, x: f32, z: f32, feet: f32, yaw: f32, buttons: u8, dt: f32) -> (f32, f32) {
        self.move_sized(x, z, feet, BODY_HEIGHT, yaw, buttons, dt)
    }

    #[allow(clippy::too_many_arguments)]
    fn move_sized(&self, x: f32, z: f32, feet: f32, height: f32, yaw: f32, buttons: u8, dt: f32) -> (f32, f32) {
        let bit = |m: u8| if buttons & m != 0 { 1.0f32 } else { 0.0 };
        let mx = bit(BTN_RIGHT) - bit(BTN_LEFT);
        let mz = bit(BTN_FWD) - bit(BTN_BACK);
        let len = (mx * mx + mz * mz).sqrt();
        if len == 0.0 {
            return (x, z);
        }
        let mut speed = if buttons & BTN_UP != 0 { WALK_SPEED * 0.55 } else if buttons & BTN_SPRINT != 0 && mz > 0.0 { SPRINT_SPEED } else { WALK_SPEED };
        if feet < DEEP {
            speed = if buttons & BTN_SPRINT != 0 && mz > 0.0 { SWIM_SPRINT } else { SWIM_SPEED };
        } else if self.wading(x, z) {
            speed *= WADE_FACTOR;
        }
        let (s, c) = (yaw.sin(), yaw.cos());
        let step = speed * dt / len;
        let dx = (-s * mz + c * mx) * step;
        let dz = (-c * mz - s * mx) * step;
        // Menschen schwimmen, aber steiler Fels hält auch sie auf.
        let on_rock = self.too_steep(x, z);
        let (x, z) = self.slide_with(x, z, feet, height, dx, dz, BODY_HALF, |x, z| !on_rock && self.too_steep(x, z));
        (
            x.clamp(self.xmin + BODY_HALF, self.xmax - BODY_HALF),
            z.clamp(self.zmin + BODY_HALF, self.zmax - BODY_HALF),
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
        best = self.solids.raycast(o, d, best);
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

    /// Fenster: (Mitte auf der Brüstung, Laufrichtung hindurch als Blickwinkel).
    pub fn windows(&self) -> Vec<(V3, f32)> {
        let all = &self.solids.boxes;
        let mut out: Vec<(V3, f32)> = Vec::new();
        for sill in all {
            for top in all.iter().filter(|t| (1.45..1.55).contains(&(t.min.y - sill.max.y))) {
                let (x0, x1) = (sill.min.x.max(top.min.x), sill.max.x.min(top.max.x));
                let (z0, z1) = (sill.min.z.max(top.min.z), sill.max.z.min(top.max.z));
                if x1 <= x0 || z1 <= z0 || (x1 - x0).min(z1 - z0) > 0.8 {
                    continue;
                }
                // Brüstung und Sturz laufen oft über mehrere Fenster: die freien Stücke dazwischen suchen.
                let in_x = x1 - x0 > z1 - z0;
                let (from, to) = if in_x { (x0, x1) } else { (z0, z1) };
                let spot = |u: f32| if in_x { v3(u, sill.max.y, (z0 + z1) / 2.0) } else { v3((x0 + x1) / 2.0, sill.max.y, u) };
                let mut start = None;
                for k in 0..=((to - from) / 0.05) as i32 + 1 {
                    let u = from + k as f32 * 0.05;
                    let at = spot(u);
                    let free = u < to && !self.blocked_for(at.x, at.z, at.y, BODY_HALF, TUCK_HEIGHT) && self.cramped(at);
                    match (free, start) {
                        (true, None) => start = Some(u),
                        (false, Some(first)) => {
                            let at = spot((first + u - 0.05) / 2.0);
                            if u - first > 0.5 && !out.iter().any(|(o, _)| o.sub(at).len() < 0.5) {
                                out.push((at, if in_x { 0.0 } else { std::f32::consts::FRAC_PI_2 }));
                            }
                            start = None;
                        }
                        _ => {}
                    }
                }
            }
        }
        out
    }

    /// Referenzbahnen, gegen die der Godot-Client seine Vorhersage prüft.
    pub fn movement_vectors(&self) -> String {
        use std::fmt::Write;
        let l = self;
        let dt = 1.0 / 30.0;
        let mut out = String::new();
        let mut starts = vec![(30.0, 45.0), (-70.0, 45.0), (0.0, 94.0), (-22.0, -12.0), (10.0, 16.0), (-119.0, -30.0), (50.0, 62.0), (2.0, 34.0), (-40.0, 110.0), (60.0, 97.0)];
        if l.grid.is_some() {
            // Sammelpunkte, Posten und Uferstellen, an denen man zu schwimmen beginnt.
            starts = l.spawns.iter().chain(&l.guards).step_by(4).map(|s| (s.x, s.z)).collect();
            for k in 1..12 {
                let z = l.zmin + (l.zmax - l.zmin) * k as f32 / 12.0;
                let shore = (0..(l.xmax - l.xmin) as i32).map(|i| l.xmin + i as f32).find(|x| (-1.1..-0.2).contains(&l.height(*x, z)));
                starts.extend(shore.map(|x| (x, z)));
                let river = (0..(l.xmax - l.xmin) as i32).map(|i| l.xmin + i as f32).find(|x| l.height(*x, z) < -2.0);
                starts.extend(river.map(|x| (x, z)));
            }
        }
        let mut starts: Vec<V3> = starts.into_iter().map(|(x, z)| v3(x, l.height(x, z), z)).collect();
        if !l.solids.boxes.is_empty() {
            // Alle Posten auf ihrer Etage und jede dritte Stufe oder Decke, auf der Platz ist.
            starts.extend(l.guards.iter().map(|g| v3(g.x, g.y, g.z)));
            let tops = l.solids.boxes.iter().step_by(3).map(|b| v3((b.min.x + b.max.x) / 2.0, b.max.y, (b.min.z + b.max.z) / 2.0));
            starts.extend(tops.filter(|p| p.x.abs() < l.xmax - 1.0 && p.z > l.zmin + 1.0 && p.z < l.zmax - 1.0 && !l.blocked(p.x, p.z, p.y, BODY_HALF)).take(400));
        }
        let mut seed = 7u64;
        for (k, start) in starts.iter().enumerate() {
            let (mut pos, mut vy) = (*start, 0.0f32);
            let _ = writeln!(out, "start {} {} {}", pos.x, pos.z, pos.y);
            let mut buttons = 1u8;
            let mut yaw = k as f32 * 0.7;
            for i in 0..150 {
                if i % 15 == 0 {
                    seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
                    buttons = ((seed >> 33) & 0x5F) as u8;
                    yaw = ((seed >> 41) % 628) as f32 / 100.0;
                }
                let jump = i % 40 == 20;
                (pos, vy) = l.step_foot(pos, vy, yaw, buttons, dt, 1.0, jump);
                let _ = writeln!(out, "step {yaw} {buttons} {} {} {} {vy} {}", pos.x, pos.z, pos.y, jump as u8);
            }
        }
        // Mit Anlauf durch jedes vierte Fenster, abwechselnd aus beiden Richtungen.
        for (k, (at, yaw)) in l.windows().into_iter().step_by(4).enumerate() {
            let yaw = if k % 2 == 0 { yaw } else { yaw + std::f32::consts::PI };
            let (x, z) = (at.x + yaw.sin() * 2.0, at.z + yaw.cos() * 2.0);
            let (mut pos, mut vy) = (v3(x, l.floor_at(x, z, at.y - 1.0), z), 0.0f32);
            let _ = writeln!(out, "start {} {} {}", pos.x, pos.z, pos.y);
            for i in 0..45 {
                (pos, vy) = l.step_foot(pos, vy, yaw, BTN_FWD, dt, 1.0, i == 3);
                let _ = writeln!(out, "step {yaw} {BTN_FWD} {} {} {} {vy} {}", pos.x, pos.z, pos.y, (i == 3) as u8);
            }
        }
        out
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
            // Silo und Stadt sind kompakte Infanteriemaps ohne Fahrzeuge.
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

    /// Mit COASTZERO_VECTORS=ORDNER landen die Bahnen für client/tests/movement_test.gd in Dateien.
    #[test]
    fn movement_vectors_stay_inside_the_map() {
        for m in MAPS {
            let l = Level::named(m.id).unwrap();
            let text = l.movement_vectors();
            for line in text.lines().filter(|t| t.starts_with("step")) {
                let n: Vec<f32> = line.split(' ').skip(1).map(|v| v.parse().unwrap()).collect();
                assert!(n[2] >= l.xmin && n[2] <= l.xmax && n[3] >= l.zmin && n[3] <= l.zmax && n[4] >= l.ground(n[2], n[3]) - 0.01, "{}: {line}", m.id);
            }
            if let Ok(dir) = std::env::var("COASTZERO_VECTORS") {
                std::fs::write(format!("{dir}/vectors-{}.txt", m.id), text).unwrap();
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
    fn the_river_can_be_crossed_on_bridges_or_swimming() {
        let l = Level::named("flusstal").unwrap();
        let bridge = l.objectives[1].clone();
        let run = |mut x: f32, mut z: f32| {
            let mut feet = l.height(x, z);
            let mut swam = 0;
            for _ in 0..1200 {
                (x, z) = l.move_infantry(x, z, feet, -std::f32::consts::FRAC_PI_2, BTN_FWD, 1.0 / 30.0);
                feet = l.footing(x, z, feet);
                assert!(feet >= SWIM_FEET);
                swam += (feet < DEEP) as u32;
            }
            (x, swam)
        };
        let (x, swam) = run(bridge.x - 40.0, bridge.z);
        assert!(x > bridge.x + 40.0 && swam == 0, "über die Brücke: {x} {swam}");
        let (x, swam) = run(bridge.x - 40.0, bridge.z + 25.0);
        assert!(x > bridge.x + 25.0 && swam > 60, "daneben schwimmend: {x} {swam}");
        // Bots und Panzer hält das Wasser weiterhin auf.
        let (mut x, mut z) = (bridge.x - 40.0, bridge.z + 25.0);
        for _ in 0..900 {
            (x, z) = l.slide(x, z, 0.0, 0.1, 0.0, BODY_HALF);
        }
        assert!(x < bridge.x);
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
            (x, z) = l.move_infantry(x, z, l.height(x, z), -std::f32::consts::FRAC_PI_2, BTN_FWD | BTN_SPRINT, 1.0 / 30.0);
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
        for (start, yaw, berth) in [(-44.0f32, std::f32::consts::FRAC_PI_2, -52.0f32), (-20.0, -std::f32::consts::FRAC_PI_2, -12.0)] {
            let mut x = start;
            for _ in 0..60 {
                if (x - berth).abs() < 4.5 {
                    break;
                }
                (x, _) = l.move_infantry(x, 151.0, l.height(x, 151.0), yaw, BTN_FWD, 1.0 / 30.0);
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
            (x, z) = l.move_infantry(x, z, 2.0, 0.0, BTN_FWD, 1.0 / 30.0);
        }
        // Vom Strand ins Meer geht es schwimmend weiter, unter dem Träger hindurch bis zum Kartenrand.
        (x, z) = (-16.0, 70.0);
        let mut feet = l.height(x, z);
        for _ in 0..2400 {
            (x, z) = l.move_infantry(x, z, feet, 0.0, BTN_BACK, 1.0 / 30.0);
            feet = l.footing(x, z, feet);
        }
        assert!(z > 100.0 && feet == SWIM_FEET, "{x} {z} {feet}");
    }
}
