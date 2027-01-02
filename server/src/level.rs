//! Level laden, Geländehöhe, Kollision, Sichtlinien und die Bewegungsregeln der Infanterie.
//! Die Bewegungsregeln sind in `client/scripts/level_data.gd` identisch nachgebaut.

use crate::airfield::{self, Airfield, Owner, Runway};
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
    MapInfo { id: "silo", title: "Letztes Signal – Silo Morgenstern", sides: ["Westkehre", "Silokammer"], text: include_str!("../../client/level/silo.txt") },
    MapInfo { id: "stadt", title: "Stadt – Markthalle, Platz, Kirche (Häuserkampf auf mehreren Etagen)", sides: ["Stützpunkt Süd", "Stützpunkt Nord"], text: include_str!("../../client/level/stadt.txt") },
    MapInfo { id: "insel", title: "Insel – Vulkangipfel, Flugfeld Süd, Motoyama, Steinbruch, Reservefeld", sides: ["Flugzeugträger", "Nordplateau"], text: include_str!("../../client/level/insel.txt") },
    MapInfo { id: "hafen", title: "Hafen – Zolltor, Containerlager, Lagerhalle, Krankai, Frachterbrücke", sides: ["Landseite", "Hafenamt"], text: include_str!("../../client/level/hafen.txt") },
    MapInfo { id: "oelfeld", title: "Ölfeld – Wadi, Pumpenfeld, Karawanserei, Raffinerie, Bohrturm", sides: ["Südlager", "Nordlager"], text: include_str!("../../client/level/oelfeld.txt") },
    MapInfo { id: "polar", title: "Polarstation – Depot, Flugzeugwrack, Gletscherspalte, Forschungsstation", sides: ["Südlager", "Nordlager"], text: include_str!("../../client/level/polar.txt") },
    MapInfo { id: "staudamm", title: "Staudamm – Dorf, Kraftwerk, Kehre, Dammkrone, Leitwarte", sides: ["Tal", "Westplateau"], text: include_str!("../../client/level/staudamm.txt") },
    MapInfo { id: "dschungel", title: "Dschungel – Fischerdorf, Holzbrücke, Tempel, Flugzeugwrack, Funklager", sides: ["Südwestbasis", "Nordostbasis"], text: include_str!("../../client/level/dschungel.txt") },
    MapInfo { id: "bunker", title: "Bunker – Westtor, Nordtor, Osttor, Bunkerhalle", sides: ["Südlager", "Sperrzone"], text: include_str!("../../client/level/bunker.txt") },
    MapInfo { id: "insel_konzept", title: "Insel (Konzept) – Testkarte für Neuerungen, sonst wie Insel", sides: ["Flugzeugträger", "Nordplateau"], text: include_str!("../../client/level/insel_konzept.txt") },
];

/// Wer in einer Runde angreift. Die Map legt es fest: Mit `sections` greift die erste Startseite an und die
/// andere verteidigt, ohne ist alles neutral.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Mode {
    /// Die Menschen greifen an, den Bots gehört alles.
    Attack = 0,
    /// Die Bots greifen an, den Menschen gehört alles.
    Defend = 1,
    /// Gefecht: Alle Ziele beginnen neutral und bleiben offen.
    Battle = 2,
}

impl Mode {
    pub fn title(self) -> &'static str {
        ["Angriff", "Verteidigung", "Gefecht"][self as usize]
    }
}

/// So viele Ziele passen in Rundenstatus und Snapshot.
pub const MAX_OBJECTIVES: usize = 6;
/// Ab hier steht niemand mehr (Wasserspiegel 0): Menschen schwimmen, Bots und Panzer kehren um.
pub const DEEP: f32 = -1.2;
/// So tief hängen die Füße beim Schwimmen; der Kopf bleibt über Wasser.
pub const SWIM_FEET: f32 = -1.3;
/// So niedrige Quader (`box`) überspringt man wie ein Fenster und kann oben darauf stehen.
pub const VAULT_HEIGHT: f32 = 1.2;
/// Bis zu dieser Geländehöhe gleitet ein Boot noch auf den Strand.
pub const BOAT_SHORE: f32 = 0.5;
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
/// Höhere Stufen an einem Brückenrand sind für Fahrzeuge eine Kante, kein Hang.
const DECK_LEDGE: f32 = 1.5;
/// Von höheren Kanten, etwa Brücken, fällt man, statt hinabzugleiten.
const MAX_STEP_DOWN: f32 = 0.7;
/// So hoch über dem Wasser eines Sees reicht seine Uferböschung.
const BANK: f32 = 2.0;
/// Spielraum für Schritte quer zur Böschung, damit Server und Client trotz Rundung gleich entscheiden.
const BANK_CREEP: f32 = 0.02;
const JUMP_SPEED: f32 = 5.5;
pub const GRAVITY: f32 = 15.0;
/// Suchfelder für `solid`-Quader; der Rand deckt Körper und einen Schritt ab.
const BUCKET: f32 = 2.0;
const BUCKET_MARGIN: f32 = 0.8;
/// Bloßes Berühren zählt nicht; so entscheiden f32 (Server) und f64 (Client) gleich.
const SKIN: f32 = 0.001;
/// So viel höher als ein Bauteil darf das Gelände an der Naht sein, damit man noch auf dem Bauteil steht.
const HELD_SLACK: f32 = 0.05;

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
    /// Niedrig genug zum Überspringen, etwa Sandsäcke: zu Fuß nur im Weg, solange die Füße tiefer sind.
    pub vault: bool,
}

#[derive(Clone, Debug)]
pub struct Objective {
    pub x: f32,
    pub z: f32,
    pub radius: f32,
    pub name: String,
    /// Etage des Ziels (`objfloor`-Zeile): Nur wer dort steht, zählt. Ohne Angabe zählt der Boden darunter.
    pub floor: Option<f32>,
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
    /// Ausguck (`guard`-Zeile mit `lookout` am Ende): Wer hier Wache steht, sieht und schießt weiter.
    pub lookout: bool,
}

/// Schrank an einem Ziel (`locker`-Zeile): Wer dort steht, versorgt sich, solange das Ziel seinem Team sicher gehört.
/// Einer im Hauptquartier versorgt immer, aber nur dessen Team.
/// Gegenstück: `lockers` in client/scripts/level_data.gd
#[derive(Clone, Copy, Debug)]
pub struct Locker {
    /// Sanitätsschrank statt Munitionsschrank
    pub medical: bool,
    /// Ohne Bedeutung, wenn `hq` gesetzt ist
    pub goal: usize,
    /// Team, dessen Hauptquartier ihn beherbergt
    pub hq: Option<u8>,
    /// Mitte am Boden
    pub pos: V3,
    /// Dorthin zeigen die Türen, immer im rechten Winkel.
    pub yaw: f32,
}

/// Breite, Tiefe und Höhe eines Schranks.
pub const LOCKER_SIZE: (f32, f32, f32) = (1.0, 0.5, 1.9);
/// So nah steht man an seiner Mitte, um ihn zu benutzen, und so weit darf man danebenschauen.
pub const LOCKER_REACH: f32 = 2.0;
const LOCKER_VIEW: f32 = 1.0;
/// Material des Quaders; der Client zeichnet dafür den Schrank.
const MAT_LOCKER: u8 = 36;

impl Locker {
    /// Steht jemand mit Füßen auf `at` und Blick nach `yaw` davor und sieht hin?
    pub fn serves(&self, at: V3, yaw: f32) -> bool {
        let (dx, dz) = (at.x - self.pos.x, at.z - self.pos.z);
        dx.hypot(dz) <= LOCKER_REACH
            && (at.y - self.pos.y).abs() < 1.2
            && -dx * self.yaw.sin() - dz * self.yaw.cos() > 0.0
            && crate::math::wrap_angle(dx.atan2(dz) - yaw).abs() < LOCKER_VIEW
    }

    /// Standplatz mitten vor den Türen.
    pub fn front(&self) -> (f32, f32) {
        (self.pos.x - self.yaw.sin() * 1.1, self.pos.z - self.yaw.cos() * 1.1)
    }
}

#[derive(Clone, Copy, Debug)]
pub struct VehicleSpot {
    pub kind: u8,
    pub x: f32,
    pub z: f32,
    pub yaw: f32,
    /// Etage, auf der es steht (nur `botvehicle`); ohne Angabe das Gelände.
    pub floor: Option<f32>,
    pub restock_secs: f32,
    /// Gehört den Bots, unabhängig von den Zielen.
    pub defender: bool,
    /// Festes Geschütz an diesem Ziel: gehört dem, der es hält.
    pub holder: Option<usize>,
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

/// So schnell schiebt ein Fahrzeug jemanden beiseite (Meter je Schritt); etwas mehr als seine Fahrt.
const BOAT_PUSH: f32 = 0.5;

/// Rumpf eines Landungsboots als gedrehter Quader, passend zu `Models.vehicle` im Client.
#[derive(Clone, Copy, Debug)]
pub struct Boat {
    pub pos: V3,
    pub yaw: f32,
}

impl Boat {
    /// Halbe Breite und Länge des Rumpfs.
    fn half() -> (f32, f32) {
        let part = footprint_parts(0)[0];
        (part[2], part[3])
    }

    /// Eindringtiefe quer und längs samt Lage im Boot; negativ heißt daneben.
    fn depth(&self, x: f32, z: f32, margin: f32) -> (f32, f32, f32, f32) {
        let (s, c) = self.yaw.sin_cos();
        let (dx, dz) = (x - self.pos.x, z - self.pos.z);
        let (across, along) = (c * dx - s * dz, s * dx + c * dz);
        let (width, len) = Self::half();
        (width + margin - across.abs(), len + margin - along.abs(), across, along)
    }

    pub fn contains(&self, x: f32, z: f32, margin: f32) -> bool {
        let (a, b, ..) = self.depth(x, z, margin);
        a > SKIN && b > SKIN
    }

    /// Prüfpunkte über den ganzen Rumpf, dichter als jedes Hindernis breit ist.
    pub fn points(&self) -> impl Iterator<Item = (f32, f32)> + '_ {
        let (s, c) = self.yaw.sin_cos();
        let (width, len) = Self::half();
        (0..15).map(move |i| {
            let (across, along) = ((i % 3 - 1) as f32 * width, (i / 3 - 2) as f32 * len / 2.0);
            (self.pos.x + c * across + s * along, self.pos.z - s * across + c * along)
        })
    }

    pub fn overlaps(&self, other: &Boat) -> bool {
        self.points().any(|(x, z)| other.contains(x, z, 0.0)) || other.points().any(|(x, z)| self.contains(x, z, 0.0))
    }
}

/// Grundriss eines Fahrzeugs aus gedrehten Quadern `[Mitte quer, Mitte längs, halbe Breite, halbe Länge, Höhe von, bis]`,
/// passend zu `Models.vehicle` im Client; vorn ist -z. Gegenstück: FOOTPRINTS in client/scripts/level_data.gd.
pub fn footprint_parts(kind: u8) -> &'static [[f32; 6]] {
    match kind {
        // Landungsboot bis zur Oberkante der Bordwand
        0 => &[[0.0, 0.0, 1.65, 3.6, 0.0, 1.4]],
        // Wanne samt Ketten (tank.gd, 1,3-fach vergrößert)
        1 => &[[0.0, 0.0, 2.34, 3.25, 0.0, 2.7]],
        // Kabine, Heckausleger (heli.gd, 1,15-fach vergrößert)
        2 => &[[0.0, -0.58, 1.15, 2.43, 0.0, 2.6], [0.0, 3.98, 0.29, 2.12, 1.4, 3.55]],
        // Jäger (fighter.gd): Rumpf vorn, Rumpf hinten, Tragflächen, Höhenleitwerk
        3 => &[[0.0, -1.55, 0.8, 2.05, 0.0, 2.5], [0.0, 2.15, 0.45, 1.65, 0.0, 2.2], [0.0, -0.05, 5.1, 1.15, 0.7, 1.9], [0.0, 3.2, 1.95, 0.6, 0.8, 1.9]],
        // Flugplatz-Flak auf ihrem Sockel: Lafette in jeder Drehung
        4 => &[[0.0, 0.0, 0.8, 0.8, 0.0, 1.11]],
        // Festgeschütz und Küstenflak: Bodenplatte bis zur Oberkante des Verschlusses (gun_parts in sim/vehicles.rs)
        5 | 6 => &[[0.0, 0.0, 1.25, 1.25, 0.0, 1.68]],
        // MG-Stellung: Dreibein und Gehäuse, schmaler als die Füße, damit der Schütze (seat_offset) dahinter Platz hat
        7 => &[[0.0, 0.0, 0.45, 0.45, 0.0, 1.37]],
        // Kreuzer: Aufbauten an Deck (Brücke, Brückenhaus, Schornstein, Mast, Geschütztürme, Ankerspill); den Rumpf hält das Deck
        8 => &[
            [0.0, 3.48, 4.0, 5.8, 0.0, 4.5],
            [0.0, 1.98, 2.56, 1.5, 0.0, 7.0],
            [0.0, 11.6, 1.5, 1.5, 0.0, 8.5],
            [0.0, -4.64, 0.3, 0.3, 0.0, 12.0],
            [0.0, -16.0, 2.1, 2.1, 0.0, 1.8],
            [0.0, 20.2, 2.1, 2.1, 0.0, 1.8],
            [0.0, -24.0, 1.6, 0.8, 0.0, 1.0],
        ],
        _ => &[],
    }
}

/// Wo ein Fahrzeug steht, damit niemand zu Fuß hindurchläuft.
#[derive(Clone, Copy, Debug)]
pub struct Footprint {
    pub pos: V3,
    pub yaw: f32,
    pub kind: u8,
}

impl Footprint {
    /// Schub aus dem Fahrzeug für einen Körper bei (x, z) mit Füßen auf `feet`, in Weltkoordinaten; None = frei.
    pub fn push(&self, x: f32, z: f32, feet: f32, margin: f32) -> Option<(f32, f32)> {
        let (s, c) = self.yaw.sin_cos();
        let (dx, dz) = (x - self.pos.x, z - self.pos.z);
        let (across, along) = (c * dx - s * dz, s * dx + c * dz);
        for &[cx, cz, hx, hz, y0, y1] in footprint_parts(self.kind) {
            if feet + STEP_UP >= self.pos.y + y1 || feet + BODY_HEIGHT <= self.pos.y + y0 {
                continue;
            }
            let (a, l) = (hx + margin - (across - cx).abs(), hz + margin - (along - cz).abs());
            if a <= SKIN || l <= SKIN {
                continue;
            }
            let (px, pz) = if a <= l { (a * (across - cx).signum(), 0.0) } else { (0.0, l * (along - cz).signum()) };
            return Some((c * px + s * pz, c * pz - s * px));
        }
        None
    }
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
    /// Schiff statt Brücke: Unter dem Deck sitzt ein massiver Rumpf.
    pub hull: bool,
    /// Länge des spitz zulaufenden Bugs in Fahrtrichtung (+Länge); 0 bei Trägern und Brücken.
    pub bow: f32,
    /// Ein versenkter Kreuzer trägt niemanden, bis er wieder an seinem Platz liegt.
    pub active: bool,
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

/// Hält ein `box`-Quader jemanden auf, dessen Füße auf Höhe `feet` sind? Niedrige nur, solange er nicht hinaufsteigt.
fn stops(b: &Block, feet: f32) -> bool {
    !b.overhead && (!b.vault || b.max.y > feet + STEP_UP + SKIN)
}

/// Steht der Quader jemandem dieser Größe im Weg, dessen Füße auf Höhe `feet` sind?
fn obstructs(b: &Block, feet: f32, height: f32) -> bool {
    b.max.y > feet + STEP_UP && b.min.y < feet + height - SKIN
}

/// Anteil des spitzen Bugs an der Länge eines Kriegsschiffs; der Client rechnet genauso.
pub const BOW_SHARE: f32 = 0.3;

impl Deck {
    /// Längs- und Querlage eines Punkts im Schiff.
    fn local(&self, x: f32, z: f32) -> (f32, f32) {
        let (dx, dz) = (x - self.x, z - self.z);
        (dx * self.cos + dz * self.sin, dz * self.cos - dx * self.sin)
    }

    /// Halbe Breite an der Längslage `u`: Am Bug läuft sie gerade bis zur Spitze zu.
    fn half_width_at(&self, u: f32) -> f32 {
        if self.bow > 0.0 && u > self.half_len - self.bow {
            self.half_width * ((self.half_len - u) / self.bow).max(0.0)
        } else {
            self.half_width
        }
    }

    /// Halbe Breite an der Längslage `u` (zum Bug positiv), für den Kreuzerrumpf.
    pub fn half_width_at_bow(&self, u: f32) -> f32 {
        self.half_width_at(u)
    }

    pub fn world(&self, u: f32, v: f32) -> (f32, f32) {
        (self.x + u * self.cos - v * self.sin, self.z + u * self.sin + v * self.cos)
    }

    /// Längslagen der Leitern dieses Schiffs.
    pub fn ladders(&self) -> impl Iterator<Item = f32> + '_ {
        let shares = if !self.hull { &[] } else if self.bow > 0.0 { WARSHIP_LADDERS } else { CARRIER_LADDERS };
        shares.iter().map(|s| s * self.half_len)
    }

    /// Längslage der Leiter, vor der dieser Punkt außen an der Bordwand liegt.
    fn ladder_at(&self, x: f32, z: f32) -> Option<f32> {
        if !self.hull || !self.active {
            return None;
        }
        let (u, v) = self.local(x, z);
        let out = v.abs() - self.half_width;
        if out <= 0.0 || out > SHIP_LADDER_REACH {
            return None;
        }
        self.ladders().find(|l| (u - l).abs() <= LADDER_HALF)
    }

    /// Fährt mit, wer an Deck steht oder springt, und wer über dem Wasser an einer Leiter hängt.
    pub fn carries(&self, p: V3) -> bool {
        p.y < self.y + 4.0 && (p.y > self.y - 0.3 && self.contains(p.x, p.z, 0.3) || p.y > SWIM_FEET + 0.01 && p.y <= self.y && self.ladder_at(p.x, p.z).is_some())
    }

    pub fn contains(&self, x: f32, z: f32, margin: f32) -> bool {
        if !self.active {
            return false;
        }
        let (u, v) = self.local(x, z);
        u.abs() <= self.half_len + margin && v.abs() <= self.half_width_at(u) + margin
    }

    /// Bordwand nicht längs einer Achse: am spitzen Bug oder wenn das Schiff schräg liegt.
    pub fn slanted(&self) -> bool {
        self.bow > 0.0 || (self.cos * self.sin).abs() > 0.001
    }

    /// Halbe Kantenlängen des Schiffsrumpfs in x und z.
    fn hull_half(&self) -> (f32, f32) {
        let (c, s) = (self.cos.abs(), self.sin.abs());
        (c * self.half_len + s * self.half_width, s * self.half_len + c * self.half_width)
    }

    /// Wie tief ein Grundriss (halbe Kante `half`) im Schiffsrumpf steckt; negativ heißt daneben.
    fn hull_depth(&self, x: f32, z: f32, half: f32) -> f32 {
        if !self.active {
            return -1.0;
        }
        if self.slanted() {
            let (u, v) = self.local(x, z);
            // Am Bug zählt die breitere hintere Kante des Grundrisses.
            return (self.half_len + half - u.abs()).min(self.half_width_at(u - half) + half - v.abs());
        }
        let (hx, hz) = self.hull_half();
        (hx + half - (x - self.x).abs()).min(hz + half - (z - self.z).abs())
    }

    /// Hält einen Schritt von `old` nach `new` am Rumpf auf: Liefert die Stelle an der Bordwand.
    /// Wer gerade vom Deck gefallen ist, berührt den Rumpf schon und kommt nur noch weg von ihm.
    fn hull_stop(&self, old: (f32, f32), new: (f32, f32), feet: f32, half: f32) -> (f32, f32) {
        if !self.hull || feet + STEP_UP >= self.y {
            return new;
        }
        let (before, after) = (self.hull_depth(old.0, old.1, half), self.hull_depth(new.0, new.1, half));
        if after <= SKIN || after <= before + 0.0001 {
            return new;
        }
        if before > SKIN {
            return old;
        }
        if self.slanted() {
            // Schräge Bordwand: die Stelle an der Wand halbierend suchen, je Aufruf bewegt sich nur eine Achse.
            let (mut lo, mut hi) = (0.0f32, 1.0f32);
            for _ in 0..24 {
                let t = (lo + hi) / 2.0;
                if self.hull_depth(old.0 + (new.0 - old.0) * t, old.1 + (new.1 - old.1) * t, half) > SKIN {
                    hi = t;
                } else {
                    lo = t;
                }
            }
            return (old.0 + (new.0 - old.0) * lo, old.1 + (new.1 - old.1) * lo);
        }
        // Von außen: genau bis an die Wand, je Aufruf bewegt sich nur eine Achse.
        let (hx, hz) = self.hull_half();
        let wall = |from: f32, to: f32, center: f32, reach: f32| if to == from { to } else { center + (from - center).signum() * (reach + half) };
        (wall(old.0, new.0, self.x, hx), wall(old.1, new.1, self.z, hz))
    }
}

/// Baum, den ein Panzer umfahren kann. Umgefallen liegt sein Quader außerhalb der Welt und hält nichts mehr auf.
#[derive(Clone, Copy, Debug)]
pub struct Tree {
    /// Platz in `Level::blocks`
    pub block: usize,
    /// Der stehende Stamm
    pub standing: Block,
    pub felled: bool,
}

/// Materialien der Bäume: `TREE`, `PALM`, `FIR`, `SNOWFIR` und `JUNGLE` der Map-Werkzeuge (tools/mapkit.py)
const MAT_TREES: [u8; 5] = [5, 17, 18, 19, 29];
const NOWHERE: V3 = v3(1e6, -1e6, 1e6);
const GONE: Block = Block { min: NOWHERE, max: NOWHERE, overhead: false, vault: false };

/// Stück einer Hauswand, das eine Explosion herausreißt. Teilung und Reihenfolge sind im Client gleich
/// (`_split_box` und `_split_solid` in client/scripts/level_data.gd).
#[derive(Clone, Copy, Debug)]
pub struct Wall {
    /// Platz in `Level::solids` statt in `Level::blocks`
    solid: bool,
    index: usize,
    pub standing: Block,
    pub felled: bool,
    /// Pfosten, Sturz oder Dach: hält Explosionen stand und fällt nur mit dem ganzen Haus.
    pub frame: bool,
    /// Dach, das nicht selbst aufhält: Bei Turm und Kanzel tun das eigene Quader, sonst seine Felder (`panel`).
    hollow: bool,
    /// Dachfeld: bricht einzeln heraus, trägt aber nichts und zählt nicht zu den Wandfeldern des Hauses.
    pub panel: bool,
    /// Platz in `Level::houses`
    pub house: Option<usize>,
    /// So viele Treffer braucht es, und so viele hat es schon.
    pub tough: u8,
    hits: u8,
}

/// Haus unter einem Dach (`roof`), das einstürzt, sobald die Hälfte seiner Wandfelder fehlt, bei großen Hallen `HOUSE_BREAKS`.
#[derive(Clone, Debug)]
pub struct House {
    pub roof: Block,
    /// Seine Stücke in `Level::walls`, das Dach zuletzt
    pub parts: Vec<usize>,
    pub fallen: bool,
    /// Seine Dachfelder in `Level::blocks`: erste Nummer und Anzahl
    panels: (usize, usize),
    /// So viel haben Schiffsgranaten schon angerichtet, siehe `bombard`.
    shaken: u8,
}

/// Weniger Wandfelder tragen kein Dach, das einstürzen könnte.
const HOUSE_FIELDS: usize = 4;
const HOUSE_BREAKS: usize = 40;
/// Schiffsgranaten: Ein Treffer aufs Dach zählt doppelt. So viel hält ein Haus aus, und so viel ein Bunker oder Hangar.
const HOUSE_SHAKES: u8 = 2;
const STURDY_SHAKES: u8 = 6;
/// Dächer aus Containern (`MODULE`, `ORANGE`) stürzen nicht ein.
const STURDY_ROOFS: [u8; 2] = [27, 30];

/// Materialien dünner Hauswände (`box`): Beton, Holz, Haus, Bruchstein, Baracke, Ruine, Lehm
const MAT_WALLS: [u8; 7] = [0, 1, 2, 7, 8, 10, 23];
/// Dasselbe für Maps mit Etagen (`solid`): Putz, Ziegel, Naturstein
const SOLID_WALLS: [u8; 3] = [0, 8, 9];
const SOLID_SLAB: u8 = 1;
/// Breite eines Wandfelds, Pfosten an beiden Enden und Höhe eines Lochs; darüber bleibt ein Sturz stehen.
/// Bunker: Betonwände dieser Dicke haben ab `SLIT_WALL` Länge eine Schießscharte auf Augenhöhe und brechen erst
/// nach mehreren Treffern (`BUNKER_HITS`; eine Bombe zählt doppelt).
const BUNKER_THICK: std::ops::Range<f32> = 0.7..0.9;
const BUNKER_HITS: u8 = 3;
const SLIT_WALL: f32 = 5.0;
const SLIT: (f32, f32) = (1.3, 1.85);
/// Offene Fenster in dünnen Hauswänden, nur auf Maps mit der Zeile `fenster`: Brüstung und Sturz.
const WINDOW: (f32, f32) = (1.1, 2.1);
/// Haus, Stein, Baracke und Lehm
const MAT_WINDOWS: [u8; 4] = [2, 7, 8, 23];
const WALL_BAY: f32 = 1.0;
const WALL_POST: f32 = 0.4;
const WALL_HOLE: f32 = 2.6;
/// Löcher in den hohen Wänden eines Hangars
const HANGAR_HOLE: f32 = 6.0;

/// Bauten, die in der Map aus einem `prop` und Quadern darunter bestehen; Gegenstück: `BUILDINGS` in level_data.gd.
/// (Name, halbe Breite x und z, Höhe der zugehörigen Quader, Dach: Breite, Tiefe, Höhe, Unterkante, Material)
const BUILDINGS: [(&str, f32, f32, f32, [f32; 4], u8); 3] = [
    ("tower", 2.0, 2.0, 5.0, [4.4, 4.4, 1.25, 4.85], 1),
    ("hangar", 21.1, 22.1, 9.5, [43.0, 44.0, 0.5, 10.5], 11),
    ("control", 1.0, 1.0, 20.0, [12.4, 12.4, 4.0, 19.2], 0),
];
/// Der Schaft eines Kontrollturms bricht unten in 3 x 3 Blöcken dieser Höhe.
const SHAFT_FOOT: f32 = 4.0;

/// Feste Form eines Dachs, das level_view.gd zeichnet: hält Schüsse, Bomben und Flugzeuge auf, bis das Haus einstürzt.
/// Gegenstück: `_roof_cover` in level_data.gd
#[derive(Clone, Debug)]
pub struct RoofShell {
    house: usize,
    first: usize,
    cover: Vec<Block>,
    /// Schaft des Kontrollturms: Treffer an jeder Stelle zählen auf dasselbe Konto wie die auf der Kanzel.
    shaft: Option<Block>,
    /// So viel hält es aus (Granate 1, Bombe `BOMB_FORCE`), und so viel hat es schon abbekommen.
    tough: u8,
    hits: u8,
}
const HANGAR_ROOF: u8 = 12;
/// Der ganze Kontrollturm, egal wo getroffen: drei Bomben. Seine Wandstücke brechen nicht einzeln heraus.
const CONTROL_ROOF: u8 = 12;
const CONTROL_FOOT: u8 = u8::MAX;
const BOMB_FORCE: u8 = 4;

fn hangar_arch(u: f32) -> f32 {
    7.0 + 5.5 * (1.0 - u * u * 0.92).sqrt()
}

/// Dachfelder: Kantenlänge, und wie weit eine Explosion sie im Verhältnis zu Wandfeldern aufreißt (von Feldmitte gemessen).
/// Die großen Felder der Hangars reißen so weit wie Wände.
const PANEL: f32 = 1.5;
const PANEL_SHARE: f32 = 0.65;
const PANEL_TOUCH: f32 = 0.35;
/// Hangardach: Felder längs und quer zum Bogen
const ARCH_PANELS: (usize, usize) = (14, 22);

/// Ein Dach in Felder teilen, der Hangar entlang seines Bogens. Türme (`hollow`, aber kein Hangar) haben keine.
/// Gegenstück: `_roof_panels` in level_data.gd
fn roof_panels(roof: &Block, hollow: bool) -> Vec<Block> {
    let (sx, sz) = (roof.max.x - roof.min.x, roof.max.z - roof.min.z);
    let arched = hollow && sx > 40.0;
    if hollow && !arched {
        return vec![];
    }
    let count = |s: f32| ((s / PANEL + 0.51) as usize).max(1);
    let (nx, nz) = if arched { ARCH_PANELS } else { (count(sx), count(sz)) };
    let base = roof.min.y - BUILDINGS[1].4[3];
    let crest = |j: usize| hangar_arch((j as f32 + 0.5) / nz as f32 * 2.0 - 1.0).max(9.62);
    let mut out = vec![];
    for j in 0..nz {
        let (mut low, mut high) = (roof.min.y, roof.max.y);
        if arched {
            // Bis zum tieferen Nachbarn hinab, damit zwischen den Stufen des Bogens keine Lücke bleibt.
            let beside = crest(j.saturating_sub(1)).min(crest((j + 1).min(nz - 1)));
            (low, high) = (base + crest(j).min(beside) - 0.25, base + crest(j) + 0.25);
        }
        for i in 0..nx {
            let at = |k: usize, n: usize, from: f32, size: f32| from + size * k as f32 / n as f32;
            out.push(Block {
                min: v3(at(i, nx, roof.min.x, sx), low, at(j, nz, roof.min.z, sz)),
                max: v3(at(i + 1, nx, roof.min.x, sx), high, at(j + 1, nz, roof.min.z, sz)),
                overhead: true,
                vault: false,
            });
        }
    }
    out
}

/// Beim Hangar nur die Giebel, das Dach selbst sind seine Felder.
fn roof_cover(kind: &str, x: f32, base: f32, z: f32, roof: &Block) -> Vec<Block> {
    if kind != "hangar" {
        return vec![*roof];
    }
    let part = |cx: f32, y: f32, cz: f32, sx: f32, h: f32, sz: f32| Block {
        min: v3(x + cx - sx / 2.0, base + y - h / 2.0, z + cz - sz / 2.0),
        max: v3(x + cx + sx / 2.0, base + y + h / 2.0, z + cz + sz / 2.0),
        overhead: true,
        vault: false,
    };
    let mut out = vec![];
    for i in 0..11 {
        let u = (i as f32 + 0.5) / 11.0 * 2.0 - 1.0;
        let y = hangar_arch(u);
        out.extend([-20.5, 20.5].map(|side| part(side, (y + 9.4) / 2.0, u * 22.0, 1.0, (y - 9.4).abs(), 4.2)));
    }
    out
}

/// Wachturm zum Hinaufklettern: Kanzelboden, Brüstung und an der Seite -z eine Leiter; Gegenstück in level_data.gd.
#[derive(Clone, Debug)]
pub struct Lookout {
    pub x: f32,
    pub z: f32,
    /// Oberkante des Kanzelbodens
    pub deck: f32,
    house: usize,
    /// Boden und Brüstung als Deckung gegen Schüsse: erste Nummer in `blocks` und wie sie stehen
    first: usize,
    cover: [Block; 6],
}
const LOOKOUT_DECK: f32 = 5.15;
const LOOKOUT_HALF: f32 = 2.3;
/// So weit kommt man oben mit der Körpermitte an die Brüstung.
const LOOKOUT_RAIL: f32 = 1.62;
const LOOKOUT_HEADROOM: f32 = 2.27;
const LADDER_HALF: f32 = 0.7;
const LADDER_NEAR: f32 = 2.2;
const LADDER_FAR: f32 = 3.0;
const LADDER_Z: f32 = 2.6;
const LADDER_SPEED: f32 = 2.4;
/// Leitern an beiden Bordwänden: Lage längs als Anteil der halben Schiffslänge, bei Trägern und bei Kriegsschiffen.
/// Sie hängen neben den Liegeplätzen der Landungsboote und nicht am spitzen Bug.
/// Gegenstück: CARRIER_LADDERS und WARSHIP_LADDERS in client/scripts/level_data.gd
const CARRIER_LADDERS: &[f32] = &[-0.6, 0.0, 0.6];
const WARSHIP_LADDERS: &[f32] = &[-0.6, 0.372];
/// So weit vor der Bordwand greift man die Leiter noch, und so weit davor hängt man an ihr.
const SHIP_LADDER_REACH: f32 = 0.9;
const SHIP_LADDER_HANG: f32 = 0.42;

impl Lookout {
    fn new(x: f32, z: f32, base: f32, house: usize, first: usize) -> Lookout {
        let part = |cx: f32, y: f32, cz: f32, sx: f32, h: f32, sz: f32| Block {
            min: v3(x + cx - sx / 2.0, base + y, z + cz - sz / 2.0),
            max: v3(x + cx + sx / 2.0, base + y + h, z + cz + sz / 2.0),
            overhead: true,
            vault: false,
        };
        let cover = [
            part(0.0, 4.85, 0.0, 4.4, 0.3, 4.4),
            part(0.0, 5.1, 2.1, 4.4, 1.0, 0.15),
            part(-2.1, 5.1, 0.0, 0.15, 1.0, 4.4),
            part(2.1, 5.1, 0.0, 0.15, 1.0, 4.4),
            part(-1.45, 5.1, -2.1, 1.5, 1.0, 0.15),
            part(1.45, 5.1, -2.1, 1.5, 1.0, 0.15),
        ];
        Lookout { x, z, deck: base + LOOKOUT_DECK, house, first, cover }
    }

    /// Über dem Boden der Kanzel oder oben an der Leiter.
    fn over(&self, x: f32, z: f32) -> bool {
        let (dx, dz) = (x - self.x, z - self.z);
        dx.abs() <= LOOKOUT_HALF && dz <= LOOKOUT_HALF && (dz >= -LOOKOUT_HALF || dz >= -LADDER_FAR && dx.abs() <= LADDER_HALF)
    }

    /// Wer auf der Brüstung landet, rutscht nach innen; an der Leiter bleibt es offen.
    fn landed(&self, x: f32, z: f32) -> (f32, f32) {
        let (dx, dz) = (x - self.x, z - self.z);
        let front = if dx.abs() <= LADDER_HALF { LADDER_FAR } else { LOOKOUT_RAIL };
        (self.x + dx.clamp(-LOOKOUT_RAIL, LOOKOUT_RAIL), self.z + dz.clamp(-front, LOOKOUT_RAIL))
    }

    fn at_ladder(&self, x: f32, z: f32) -> bool {
        (x - self.x).abs() <= LADDER_HALF && (LADDER_NEAR..=LADDER_FAR).contains(&(self.z - z))
    }

    /// Die Brüstung hält auf, wer in der Kanzel steht; nur zur Leiter ist sie offen.
    fn rail(&self, from: V3, x: f32, z: f32) -> (f32, f32) {
        let (ox, oz) = (from.x - self.x, from.z - self.z);
        let (mut dx, mut dz) = (x - self.x, z - self.z);
        if from.y > self.deck + 0.5 || ox.abs() > LOOKOUT_RAIL + 0.01 || oz > LOOKOUT_RAIL + 0.01 {
            return (x, z);
        }
        if oz < -LOOKOUT_RAIL - 0.01 {
            if ox.abs() <= LADDER_HALF {
                dx = dx.clamp(-LADDER_HALF, LADDER_HALF);
            }
            return (self.x + dx, z);
        }
        dx = dx.clamp(-LOOKOUT_RAIL, LOOKOUT_RAIL);
        dz = dz.min(LOOKOUT_RAIL);
        if dx.abs() > LADDER_HALF {
            dz = dz.max(-LOOKOUT_RAIL);
        }
        (self.x + dx, self.z + dz)
    }
}

fn bays(length: f32) -> usize {
    // Die 0,01 halten runde Maße von der Rundungsgrenze fern: Der Client rechnet in f64.
    (length / WALL_BAY + 0.01).round().max(1.0) as usize
}

/// Schneidet einen Quader längs auf den Abschnitt `from..to` zu.
fn cut(b: &Block, along_x: bool, from: f32, to: f32) -> Block {
    let mut c = *b;
    if along_x {
        (c.min.x, c.max.x) = (b.min.x + from, b.min.x + to);
    } else {
        (c.min.z, c.max.z) = (b.min.z + from, b.min.z + to);
    }
    c
}

/// Teilt eine Hauswand in zwei Pfosten, den Sturz und die Felder dazwischen: (Quader, herausreißbar).
/// `building`: gehört zu einem Turm oder Hangar und bricht unabhängig von Material und Dicke.
fn is_bunker(b: &Block, mat: u8) -> bool {
    mat == 0 && !b.overhead && BUNKER_THICK.contains(&(b.max.x - b.min.x).min(b.max.z - b.min.z))
}

fn split_box(b: Block, mat: u8, base: f32, h: f32, building: bool, windows: bool) -> Vec<(Block, bool)> {
    let (sx, sz) = (b.max.x - b.min.x, b.max.z - b.min.z);
    let (along_x, length) = (sx >= sz, sx.max(sz));
    if building && length < 1.93 {
        return vec![(b, true)];
    }
    let bunker = is_bunker(&b, mat);
    if !building && (b.overhead || !MAT_WALLS.contains(&mat) || sx.min(sz) > 0.62 && !bunker || length < 1.93 || h < 2.23) {
        return vec![(b, false)];
    }
    let mut out = vec![(cut(&b, along_x, 0.0, WALL_POST), false), (cut(&b, along_x, length - WALL_POST, length), false)];
    let mut field = b;
    if building && sx.min(sz) > 2.0 {
        let mut out = vec![];
        for k in 0..9 {
            let (i, j) = ((k % 3) as f32, (k / 3) as f32);
            let mut c = cut(&cut(&b, true, i * sx / 3.0, (i + 1.0) * sx / 3.0), false, j * sz / 3.0, (j + 1.0) * sz / 3.0);
            c.max.y = base + SHAFT_FOOT;
            out.push((c, true));
        }
        let mut shaft = b;
        (shaft.min.y, shaft.overhead) = (base + SHAFT_FOOT, true);
        out.push((shaft, false));
        return out;
    }
    let hole = if building { HANGAR_HOLE } else { WALL_HOLE };
    if b.max.y - (base + hole) > 0.29 {
        field.max.y = base + hole;
        let mut lintel = cut(&b, along_x, WALL_POST, length - WALL_POST);
        (lintel.min.y, lintel.overhead) = (field.max.y, true);
        out.push((lintel, false));
    }
    let n = bays(length - 2.0 * WALL_POST);
    let w = (length - 2.0 * WALL_POST) / n as f32;
    if bunker && length > SLIT_WALL {
        let mut lintel = cut(&b, along_x, WALL_POST + w, length - WALL_POST - w);
        (lintel.min.y, lintel.overhead) = (base + SLIT.1, true);
        out.push((lintel, false));
        for k in 0..n {
            let mut c = cut(&b, along_x, WALL_POST + k as f32 * w, WALL_POST + (k + 1) as f32 * w);
            if k > 0 && k + 1 < n {
                c.max.y = base + SLIT.0;
            }
            out.push((c, true));
        }
        return out;
    }
    for k in 0..n {
        let mut c = cut(&field, along_x, WALL_POST + k as f32 * w, WALL_POST + (k + 1) as f32 * w);
        if windows && MAT_WINDOWS.contains(&mat) && !building && window_bay(k, n) {
            let mut lintel = c;
            (lintel.min.y, lintel.overhead) = (base + WINDOW.1, true);
            out.push((lintel, false));
            c.max.y = base + WINDOW.0;
        }
        out.push((c, true));
    }
    out
}

/// Jedes dritte Feld einer Wand ist ein Fenster, die äußeren bleiben zu. Gegenstück: `window_bay` in client/scripts/level_data.gd
fn window_bay(k: usize, n: usize) -> bool {
    k % 3 == 1 && k + 1 < n
}

/// Wandstücke der Etagen-Maps in ein Raster von etwa 1 m Breite und 0,5 bis 1 m Höhe zerlegen. Stürze bleiben:
/// Zwischen zwei Etagen (1,75 m) ist nur der obere Meter, die Brüstung der nächsten, herausreißbar.
fn split_solid(b: Block, mat: u8, side: &str) -> Vec<(Block, bool)> {
    let (sx, sz, h) = (b.max.x - b.min.x, b.max.z - b.min.z, b.max.y - b.min.y);
    let (along_x, length) = (sx >= sz, sx.max(sz));
    // Der Sockel unter den Wänden ist eine schmale Bodenplatte von 0,5 m Höhe.
    let plinth = mat == SOLID_SLAB && (0.44..0.56).contains(&h);
    if !(plinth || SOLID_WALLS.contains(&mat)) || side == "c" || sx.min(sz) > 0.62 || length < 0.89 || !(0.19..2.09).contains(&h) {
        return vec![(b, false)];
    }
    if (1.69..1.81).contains(&h) {
        let (mut lintel, mut sill) = (b, b);
        (lintel.max.y, sill.min.y) = (b.max.y - 1.0, b.max.y - 1.0);
        let mut out = vec![(lintel, false)];
        out.extend(split_solid(sill, mat, side));
        return out;
    }
    let (n, rows) = (bays(length), if h > 1.09 { 2 } else { 1 });
    let (w, tall) = (length / n as f32, h / rows as f32);
    let mut out = vec![];
    for r in 0..rows {
        for k in 0..n {
            let mut c = cut(&b, along_x, k as f32 * w, (k + 1) as f32 * w);
            (c.min.y, c.max.y) = (b.min.y + r as f32 * tall, b.min.y + (r + 1) as f32 * tall);
            out.push((c, true));
        }
    }
    out
}

/// Granattrichter im Gelände: runde Mulde mit aufgeworfenem Rand.
#[derive(Clone, Debug)]
pub struct Crater {
    pub x: f32,
    pub z: f32,
    pub radius: f32,
    pub depth: f32,
}

impl Crater {
    /// So weit reicht der Trichter samt Rand.
    pub fn reach(&self) -> f32 {
        self.radius * 1.5
    }

    /// Höhe gegenüber dem ebenen Boden; der Client rechnet mit derselben Formel.
    fn offset(&self, x: f32, z: f32) -> f32 {
        let (dx, dz) = (x - self.x, z - self.z);
        if dx.abs() >= self.reach() || dz.abs() >= self.reach() {
            return 0.0;
        }
        let d = dx.hypot(dz) / self.radius;
        let lip = self.depth * 0.2;
        if d < 1.0 {
            (self.depth + lip) * d * d - self.depth
        } else if d < 1.5 {
            lip * (3.0 - 2.0 * d) * (3.0 - 2.0 * d)
        } else {
            0.0
        }
    }
}

/// See über dem Meeresspiegel, etwa ein Stausee: Rechteck in x/z mit eigenem Wasserspiegel `y`.
#[derive(Clone, Copy, Debug)]
pub struct Lake {
    pub x0: f32,
    pub z0: f32,
    pub x1: f32,
    pub z1: f32,
    pub y: f32,
}

/// Rand der Sperrzone um die Startplätze einer Basis und ihr Mindestabstand zum Kreis eines Ziels.
const HQ_MARGIN: f32 = 15.0;
const HQ_CLEARANCE: f32 = 20.0;

/// Gesperrtes Hauptquartier: Gegner von `team` haben dort OUTSIDE_SECS, dann sind sie tot (kein Spawnkill).
#[derive(Clone, Copy, Debug)]
pub struct Hq {
    pub team: u8,
    /// Nur wer mit den Füßen darunter ist, steht darin; unendlich ohne Angabe. Auf der Map Bunker ist es das unterste Geschoss.
    pub top: f32,
    pub x0: f32,
    pub z0: f32,
    pub x1: f32,
    pub z1: f32,
}

impl Hq {
    pub fn contains(&self, x: f32, z: f32) -> bool {
        self.near(x, z, 0.0)
    }

    /// Steht jemand mit den Füßen an dieser Stelle in der Sperrzone? Über `top` beginnt das nächste Geschoss.
    pub fn encloses(&self, feet: V3) -> bool {
        feet.y < self.top && self.contains(feet.x, feet.z)
    }

    /// Wie `contains`, mit `margin` Metern Rand rundum.
    pub fn near(&self, x: f32, z: f32, margin: f32) -> bool {
        x >= self.x0.min(self.x1) - margin && x <= self.x0.max(self.x1) + margin && z >= self.z0.min(self.z1) - margin && z <= self.z0.max(self.z1) + margin
    }
}

#[derive(Clone, Debug)]
pub struct Level {
    /// Höchstens eines je Team, siehe `fence_bases`.
    pub hqs: Vec<Hq>,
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
    pub craters: Vec<Crater>,
    pub lakes: Vec<Lake>,
    /// Steilere Hänge sind zu Fuß und für Fahrzeuge gesperrt (Höhenmeter je Meter).
    pub climb: f32,
    pub decks: Vec<Deck>,
    pub blocks: Vec<Block>,
    pub trees: Vec<Tree>,
    /// Wandstücke, die Explosionen herausreißen
    pub walls: Vec<Wall>,
    pub houses: Vec<House>,
    pub lookouts: Vec<Lookout>,
    pub shells: Vec<RoofShell>,
    /// Lampen (x, z), die in der Nacht brennen.
    pub lamps: Vec<(f32, f32)>,
    pub solids: Solids,
    pub objectives: Vec<Objective>,
    pub lockers: Vec<Locker>,
    /// Flugplätze (`airfield`) und Träger: Hier werden Jäger und Hubschrauber versorgt.
    pub airfields: Vec<Airfield>,
    /// Bahnen, auf denen Bots landen, je zwei Richtungen hintereinander.
    pub runways: Vec<Runway>,
    pub spawns: Vec<Spot>,
    pub bot_spawns: Vec<Spot>,
    /// Nachschubplätze für Bots von Team 1: die der Gegenrichtung.
    pub ally_spawns: Vec<Spot>,
    /// Ungedeckte Vorposten: Die Verteidiger halten sie nur mit wenigen und rücken dort nicht nach.
    pub outposts: Vec<usize>,
    pub guards: Vec<Spot>,
    pub vehicles: Vec<VehicleSpot>,
    /// Hier beginnen im Gefecht die Bots: die Startseite gegenüber.
    pub bot_base: Vec<Spot>,
    /// Abschnitt je Ziel, ab 0; leer im Gefecht. Erst wenn ein Abschnitt fällt, öffnet sich der nächste.
    pub sections: Vec<usize>,
    pub mode: Mode,
    pub defend_all_stages: bool,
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

    /// Zeilen mit `fwd` oder `rev` davor gelten nur in dieser Richtung. Bei `spawn` und `vehicle` nennen sie
    /// die Startseite: Die der Menschen gehört ihnen, die andere den Bots.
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
            craters: vec![],
            lakes: vec![],
            hqs: vec![],
            climb: f32::INFINITY,
            decks: vec![],
            blocks: vec![],
            trees: vec![],
            walls: vec![],
            houses: vec![],
            lookouts: vec![],
            shells: vec![],
            lamps: vec![],
            solids: Solids::default(),
            objectives: vec![],
            lockers: vec![],
            airfields: vec![],
            runways: vec![],
            spawns: vec![],
            bot_spawns: vec![],
            ally_spawns: vec![],
            outposts: vec![],
            guards: vec![],
            vehicles: vec![],
            bot_base: vec![],
            sections: vec![],
            mode: match (text.lines().any(|t| t.starts_with("sections ")), reversed) {
                (false, _) => Mode::Battle,
                (true, false) => Mode::Attack,
                (true, true) => Mode::Defend,
            },
            defend_all_stages: false,
            hash: text_hash(text),
        };
        let mut boxes = vec![];
        let mut windows = false;
        let mut buildings = vec![];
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
            let only = only.or(one_way.then_some(false));
            let other_side = only.is_some_and(|rev| rev != reversed);
            // Von der Gegenseite zählt der Start, im Gefecht und für angreifende Bots auch deren Gerät.
            let shared = one_way || matches!(p[0], "vehicle" | "reservevehicle") && l.mode != Mode::Attack;
            if other_side && !shared {
                continue;
            }
            let num = |i: usize| -> Result<f32, String> {
                p.get(i)
                    .and_then(|s| s.parse::<f32>().ok())
                    .ok_or_else(|| format!("Zeile {}: Zahl {} fehlt", n + 1, i))
            };
            match p[0] {
                "sections" => {
                    for i in 1..p.len() {
                        l.sections.push((num(i)? as usize).checked_sub(1).ok_or_else(|| format!("Zeile {}: Abschnitte zählen ab 1", n + 1))?);
                    }
                }
                "defenders" if p.as_slice() == ["defenders", "all"] => l.defend_all_stages = true,
                "bounds" => {
                    l.xmin = num(1)?;
                    l.xmax = num(2)?;
                    l.zmin = num(3)?;
                    l.zmax = num(4)?;
                }
                "outpost" => l.outposts.push(num(1)? as usize),
                "waterline" => l.waterline = num(1)?,
                "climb" => l.climb = num(1)?,
                "fenster" => windows = true,
                "wade" => l.wade = num(1)?,
                "tankmax" => l.tankmax = num(1)?,
                "boatmin" => l.boatmin = num(1)?,
                // Welches Flugzeugmodell der Client zeigt; für den Server ohne Bedeutung.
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
                "lake" => l.lakes.push(Lake { x0: num(1)?, z0: num(2)?, x1: num(3)?, z1: num(4)?, y: num(5)? }),
                "crater" => l.craters.push(Crater { x: num(1)?, z: num(2)?, radius: num(3)?, depth: num(4)? }),
                "deck" => {
                    let a = num(5)?.to_radians();
                    l.decks.push(Deck { x: num(1)?, z: num(2)?, half_len: num(3)? / 2.0, half_width: num(4)? / 2.0, cos: a.cos(), sin: a.sin(), y: num(6)?, hull: matches!(p.get(7), Some(&"carrier" | &"warship")), bow: if p.get(7) == Some(&"warship") { num(3)? * BOW_SHARE } else { 0.0 }, active: true });
                }
                "prop" => {
                    if let Some(kind) = BUILDINGS.iter().find(|k| Some(&k.0) == p.get(1)) {
                        buildings.push((kind, num(2)?, num(3)?));
                    }
                    if p.get(1) == Some(&"lamp") {
                        l.lamps.push((num(2)?, num(3)?));
                    }
                }
                "box" | "roof" => boxes.push((num(1)?, num(2)?, num(3)?, num(4)?, num(5)?, if p[0] == "roof" { Some(num(7)?) } else { None }, num(6)? as u8)),
                "solid" => {
                    let b = Block { min: v3(num(1)?, num(2)?, num(3)?), max: v3(num(4)?, num(5)?, num(6)?), overhead: false, vault: false };
                    for (standing, wall) in split_solid(b, num(7)? as u8, p.get(8).unwrap_or(&"")) {
                        if wall {
                            l.walls.push(Wall { solid: true, index: solids.len(), standing, felled: false, frame: false, hollow: false, panel: false, house: None, tough: 1, hits: 0 });
                        }
                        solids.push(standing);
                    }
                }
                "obj" => l.objectives.push(Objective {
                    x: num(2)?,
                    z: num(3)?,
                    radius: num(4)?,
                    name: p[5..].join(" "),
                    floor: None,
                }),
                "objfloor" => {
                    let floor = num(2)?;
                    let k = num(1)? as usize;
                    l.objectives.get_mut(k).ok_or_else(|| format!("Zeile {}: objfloor vor obj {k}", n + 1))?.floor = Some(floor);
                }
                // Mit Etage ist der Schrank ein `solid`, sonst ein `box` auf dem Gelände.
                "locker" => {
                    let medical = match p.get(1) {
                        Some(&"ammo") => false,
                        Some(&"med") => true,
                        _ => return Err(format!("Zeile {}: locker braucht ammo oder med", n + 1)),
                    };
                    // hq0 ist das Hauptquartier, in dem vorwärts Team 0 beginnt; in der Gegenrichtung gehört es Team 1.
                    let hq = match p.get(2) {
                        Some(&"hq0") => Some(reversed as u8),
                        Some(&"hq1") => Some(!reversed as u8),
                        _ => None,
                    };
                    let goal = if hq.is_some() { 0 } else { num(2)? as usize };
                    let (x, z, turn) = (num(3)?, num(4)?, num(5)?);
                    if goal >= l.objectives.len() {
                        return Err(format!("Zeile {}: locker vor seinem obj", n + 1));
                    }
                    let (w, d, h) = LOCKER_SIZE;
                    // Schräg steht er nur an Bord eines schrägen Schiffs; sein Quader bleibt achsparallel.
                    let (w, d) = if turn.to_radians().sin().abs() < 0.7 { (w, d) } else { (d, w) };
                    let floor = if p.len() > 6 { Some(num(6)?) } else { None };
                    if let Some(y) = floor {
                        solids.push(Block { min: v3(x - w / 2.0, y, z - d / 2.0), max: v3(x + w / 2.0, y + h, z + d / 2.0), overhead: false, vault: false });
                    } else {
                        boxes.push((x, z, w, d, h, None, MAT_LOCKER));
                    }
                    l.lockers.push(Locker { medical, goal, hq, pos: v3(x, floor.unwrap_or(f32::NAN), z), yaw: turn.to_radians() });
                }
                // Fläche als Strecke mit Breite: airfield ziel|hq0|hq1 x1 z1 x2 z2 breite; Besitzer wie bei `locker`.
                "airfield" => {
                    let owner = match p.get(1) {
                        Some(&"hq0") => Owner::Team(reversed as u8),
                        Some(&"hq1") => Owner::Team(!reversed as u8),
                        _ => Owner::Goal(num(1)? as usize),
                    };
                    if matches!(owner, Owner::Goal(k) if k >= l.objectives.len()) {
                        return Err(format!("Zeile {}: airfield vor seinem obj", n + 1));
                    }
                    l.airfields.push(Airfield { owner, from: (num(2)?, num(3)?), to: (num(4)?, num(5)?), width: num(6)?, deck: false });
                }
                // Vorwärts zählt nur der Start; weiter vorn steigt man an den Zielen selbst ein.
                "spawn" if only == Some(false) && num(1)? != 0.0 => {}
                "spawn" => {
                    let spot = Spot { stage: 0, x: num(2)?, y: f32::NAN, z: num(3)?, yaw: num(4)?.to_radians(), second_base: p.len() > 5, lookout: false };
                    if other_side { l.bot_base.push(spot) } else { l.spawns.push(spot) }
                }
                "botspawn" => if other_side { &mut l.ally_spawns } else { &mut l.bot_spawns }.push(Spot { stage: num(1)? as usize, x: num(2)?, y: if p.len() > 4 { num(4)? } else { f32::NAN }, z: num(3)?, yaw: 0.0, second_base: false, lookout: false }),
                "guard" => {
                    // Blickrichtung ist optional; ohne Angabe nach Süden.
                    let yaw = if p.len() > 4 { num(4)?.to_radians() } else { std::f32::consts::PI };
                    let y = if p.len() > 5 { num(5)? } else { f32::NAN };
                    l.guards.push(Spot { stage: num(1)? as usize, x: num(2)?, y, z: num(3)?, yaw, second_base: false, lookout: p.last() == Some(&"lookout") })
                }
                "vehicle" | "botvehicle" | "reservevehicle" => l.vehicles.push(VehicleSpot {
                    kind: num(1)? as u8, x: num(2)?, z: num(3)?, yaw: num(4)?.to_radians(),
                    floor: if p[0] == "botvehicle" && p.len() > 5 { Some(num(5)?) } else { None },
                    restock_secs: if p[0] == "reservevehicle" { num(5)? } else { 0.0 },
                    defender: p[0] == "botvehicle" || other_side,
                    holder: None,
                    needs: if p[0] == "vehicle" && p.len() > 5 { Some(num(5)? as usize) } else { None },
                }),
                // Nur Optik bzw. Anzeige im Client
                "hq" => l.hqs.push(Hq { team: num(1)? as u8, x0: num(2)?, z0: num(3)?, x1: num(4)?, z1: num(5)?, top: if p.len() > 6 { num(6)? } else { f32::INFINITY } }),
                "look" | "bahn" | "pad" | "sky" | "deco" | "strip" | "labels" | "paint" | "p" => {}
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
        if l.bot_spawns.iter().chain(&l.ally_spawns).chain(&l.guards).any(|s| s.stage >= l.objectives.len()) {
            return Err("botspawn oder guard hängt an einem unbekannten Ziel".into());
        }
        if l.outposts.iter().any(|k| *k >= l.objectives.len()) {
            return Err("outpost nennt ein unbekanntes Ziel".into());
        }
        if l.mode != Mode::Battle && (l.sections.len() != l.objectives.len() || (0..l.section_count()).any(|n| !l.sections.contains(&n))) {
            return Err("sections braucht je Ziel eine Zahl, lückenlos ab 1".into());
        }
        if l.mode == Mode::Battle && reversed {
            l.turn_guards();
        }
        l.hand_out_vehicles();
        for stage in 0..l.objectives.len() {
            // Im Gefecht kommen Bots von Team 1 an ihrer Basis und eigenen Zielen ins Spiel.
            let needed = [&l.bot_spawns, &l.guards, &l.ally_spawns];
            if needed.iter().take(if l.mode == Mode::Battle { 2 } else { 3 }).any(|list| !list.iter().any(|s| s.stage == stage)) {
                return Err(format!("Ziel {stage}: botspawn oder guard fehlt"));
            }
        }
        if l.spawns.is_empty() || l.bot_base.is_empty() {
            return Err("spawn für eine Startseite fehlt".into());
        }
        let (mut frames, mut roofs) = (vec![], vec![]);
        let part_of = |k: &(&str, f32, f32, f32, [f32; 4], u8), x: f32, z: f32, b: &(f32, f32, f32, f32, f32, Option<f32>, u8)| b.5.is_none() && (b.4 - k.3).abs() < 0.01 && b.6 == k.5 && (b.0 - x).abs() < k.1 && (b.1 - z).abs() < k.2;
        for (cx, cz, sx, sz, h, clearance, mat) in boxes {
            let base = l.height(cx, cz);
            let mut low = f32::MAX;
            for (x, z) in [(cx - sx / 2.0, cz - sz / 2.0), (cx + sx / 2.0, cz - sz / 2.0), (cx - sx / 2.0, cz + sz / 2.0), (cx + sx / 2.0, cz + sz / 2.0)] {
                low = low.min(l.height(x, z));
            }
            let whole = Block {
                min: v3(cx - sx / 2.0, clearance.map_or(low - 0.5, |y| base + y), cz - sz / 2.0),
                max: v3(cx + sx / 2.0, base + clearance.unwrap_or(0.0) + h, cz + sz / 2.0),
                overhead: clearance.is_some(),
                vault: clearance.is_none() && h <= VAULT_HEIGHT,
            };
            if whole.overhead && !STURDY_ROOFS.contains(&mat) {
                roofs.push((l.blocks.len(), whole, false));
            }
            let this = (cx, cz, sx, sz, h, clearance, mat);
            let pieces = split_box(whole, mat, base, h, buildings.iter().any(|(k, x, z)| part_of(k, *x, *z, &this)), windows);
            let split = pieces.len() > 1;
            let shaft = buildings.iter().any(|(k, x, z)| k.0 == "control" && part_of(k, *x, *z, &this));
            let tough = if shaft { CONTROL_FOOT } else if is_bunker(&whole, mat) { BUNKER_HITS } else { 1 };
            for (standing, wall) in pieces {
                if split && !wall {
                    frames.push(l.blocks.len());
                }
                if wall {
                    l.walls.push(Wall { solid: false, index: l.blocks.len(), standing, felled: false, frame: false, hollow: false, panel: false, house: None, tough, hits: 0 });
                }
                l.blocks.push(standing);
            }
            if clearance.is_none() && MAT_TREES.contains(&mat) {
                l.trees.push(Tree { block: l.blocks.len() - 1, standing: l.blocks[l.blocks.len() - 1], felled: false });
            }
        }
        for (&(_, _, _, _, [sx, sz, h, y], _), x, z) in &buildings {
            let y = l.height(*x, *z) + y;
            roofs.push((l.blocks.len(), Block { min: v3(x - sx / 2.0, y, z - sz / 2.0), max: v3(x + sx / 2.0, y + h, z + sz / 2.0), overhead: true, vault: false }, true));
            l.blocks.push(GONE);
        }
        use crate::sim::vehicles::{KIND_AA, KIND_FLAK, KIND_HELI, KIND_MG, KIND_TANK, KIND_TRANSPORT};
        if !solids.is_empty() && l.vehicles.iter().any(|v| !matches!(v.kind, KIND_TANK | KIND_HELI | KIND_FLAK | KIND_AA | KIND_MG | KIND_TRANSPORT)) {
            return Err("Boote, Flugzeuge und Kreuzer kennen keine Etagen: neben solid gehen sie nicht".into());
        }
        l.found_houses(&frames, &roofs);
        for (k, x, z) in buildings.iter().filter(|(k, ..)| k.0 != "tower") {
            if let Some(house) = l.houses.iter().position(|h| (h.roof.min.x + h.roof.max.x - 2.0 * x).abs() < 0.01 && (h.roof.min.z + h.roof.max.z - 2.0 * z).abs() < 0.01) {
                let cover = roof_cover(k.0, *x, l.height(*x, *z), *z, &l.houses[house].roof);
                let shaft = (k.0 == "control").then(|| {
                    let (top, y) = (l.houses[house].roof, l.height(*x, *z));
                    let parts = l.houses[house].parts.iter().map(|p| l.walls[*p].standing).filter(|b| b.min.y < top.min.y - 1.0);
                    parts.fold(Block { min: v3(*x, y, *z), max: v3(*x, y, *z), overhead: false, vault: false }, |a, b| Block {
                        min: v3(a.min.x.min(b.min.x), a.min.y.min(b.min.y), a.min.z.min(b.min.z)),
                        max: v3(a.max.x.max(b.max.x), a.max.y.max(b.max.y), a.max.z.max(b.max.z)),
                        ..a
                    })
                });
                l.shells.push(RoofShell { house, first: l.blocks.len(), cover: cover.clone(), shaft, tough: if k.0 == "hangar" { HANGAR_ROOF } else { CONTROL_ROOF }, hits: 0 });
                l.blocks.extend(cover);
            }
        }
        for (_, x, z) in buildings.iter().filter(|(k, ..)| k.0 == "tower") {
            if let Some(house) = l.houses.iter().position(|h| (h.roof.min.x + h.roof.max.x - 2.0 * x).abs() < 0.01 && (h.roof.min.z + h.roof.max.z - 2.0 * z).abs() < 0.01) {
                let tower = Lookout::new(*x, *z, l.height(*x, *z), house, l.blocks.len());
                l.blocks.extend(tower.cover);
                l.lookouts.push(tower);
            }
        }
        l.solids = Solids::new(solids);
        // Der Snapshot zählt die Fenster zu je 64 Stück in zwei Bytes.
        if l.trees.len() + l.walls.len() > 65536 * 64 {
            return Err("zu viele Bäume und Wandstücke".into());
        }
        for k in 0..l.lockers.len() {
            let p = l.lockers[k].pos;
            if p.y.is_nan() {
                l.lockers[k].pos.y = l.height(p.x, p.z);
            }
        }
        let on_floor = |s: &Spot| Spot { y: if s.y.is_nan() { l.height(s.x, s.z) } else { l.floor_at(s.x, s.z, s.y) }, ..*s };
        let [spawns, bot_base, bot_spawns, ally_spawns, guards] = [&l.spawns, &l.bot_base, &l.bot_spawns, &l.ally_spawns, &l.guards].map(|list| list.iter().map(on_floor).collect::<Vec<Spot>>());
        (l.spawns, l.bot_base, l.bot_spawns, l.ally_spawns, l.guards) = (spawns, bot_base, bot_spawns, ally_spawns, guards);
        if l.hqs.is_empty() {
            l.fence_bases();
        }
        // Wie in `hand_out_vehicles`: Was auf See liegt, gehört immer der ersten Startseite.
        let carriers = airfield::carriers(&l, (l.mode == Mode::Defend) as u8);
        l.airfields.extend(carriers);
        l.runways = airfield::survey(&l);
        Ok(l)
    }

    /// Ohne eigene `hq`-Zeile ist jede Basis an Land mit HQ_MARGIN Metern Rand um ihre Startplätze gesperrt. Schiffe
    /// brauchen das nicht, und neben einem Ziel bleibt der Weg frei. Gegenstück: `_fence_bases` in client/scripts/level_data.gd
    fn fence_bases(&mut self) {
        for team in [0, 1] {
            let spots = self.base(team);
            if spots.iter().any(|s| self.decks.iter().any(|d| d.contains(s.x, s.z, 0.0))) {
                continue;
            }
            let span = |of: fn(&Spot) -> f32| {
                let all = spots.iter().map(of);
                (all.clone().fold(f32::MAX, f32::min) - HQ_MARGIN, all.fold(f32::MIN, f32::max) + HQ_MARGIN)
            };
            let ((x0, x1), (z0, z1)) = (span(|s| s.x), span(|s| s.z));
            let beside = |o: &Objective| (x0 - o.x).max(o.x - x1).max(0.0).hypot((z0 - o.z).max(o.z - z1).max(0.0)) < o.radius + HQ_CLEARANCE;
            if !self.objectives.iter().any(beside) {
                self.hqs.push(Hq { team, x0, z0, x1, z1, top: f32::INFINITY });
            }
        }
    }

    /// Startplätze einer Seite.
    pub fn base(&self, team: u8) -> &[Spot] {
        if team == crate::sim::TEAM_BOTS { &self.bot_base } else { &self.spawns }
    }

    /// Wo Bots einer Seite außerhalb des Gefechts nachrücken, je Ziel.
    pub fn reinforcements(&self, team: u8) -> &[Spot] {
        if team == crate::sim::TEAM_BOTS { &self.bot_spawns } else { &self.ally_spawns }
    }

    /// Zahl der Abschnitte; im Gefecht einer.
    pub fn section_count(&self) -> usize {
        self.sections.iter().max().map_or(1, |n| n + 1)
    }

    pub fn section_of(&self, goal: usize) -> usize {
        self.sections.get(goal).copied().unwrap_or(0)
    }

    /// Im Gefecht von der Gegenseite blicken die Posten dorthin, woher die Menschen kommen.
    fn turn_guards(&mut self) {
        let n = self.spawns.len().max(1) as f32;
        let start = (self.spawns.iter().map(|s| s.x).sum::<f32>() / n, self.spawns.iter().map(|s| s.z).sum::<f32>() / n);
        for g in &mut self.guards {
            let (x, z) = self.objectives.get(g.stage + 1).map_or(start, |o| (o.x, o.z));
            g.yaw = (g.x - x).atan2(g.z - z);
        }
    }

    /// Feste Geschütze an einem Ziel gehören dem, der es hält. Was auf See liegt, gehört immer der ersten
    /// Startseite. Gegenstück: `_hand_out_vehicles` in client/scripts/level_data.gd
    fn hand_out_vehicles(&mut self) {
        for v in &mut self.vehicles {
            if v.kind == crate::sim::vehicles::KIND_TRANSPORT {
                v.defender = self.mode == Mode::Defend; // immer bei den Angreifern
            } else if self.decks.iter().any(|d| d.hull && d.contains(v.x, v.z, 0.0)) || v.kind == crate::sim::vehicles::KIND_CRUISER {
                v.defender = self.mode == Mode::Defend;
            } else if matches!(v.kind, crate::sim::vehicles::KIND_CANNON | crate::sim::vehicles::KIND_AA | crate::sim::vehicles::KIND_MG) {
                v.defender = false;
                let far = |k: &usize| (self.objectives[*k].x - v.x).hypot(self.objectives[*k].z - v.z);
                v.holder = (0..self.objectives.len()).min_by(|a, b| far(a).total_cmp(&far(b)));
            } else if v.needs.is_some() {
                v.defender = false;
            }
        }
    }

    /// Stehende Bäume, die ein quadratischer Grundriss berührt.
    pub fn trees_at(&self, x: f32, z: f32, half: f32) -> Vec<usize> {
        let hit = |t: &Tree| !t.felled && overlaps(&t.standing, x, z, half);
        self.trees.iter().enumerate().filter(|(_, t)| hit(t)).map(|(n, _)| n).collect()
    }

    pub fn fell_tree(&mut self, n: usize) {
        self.trees[n].felled = true;
        self.blocks[self.trees[n].block] = GONE;
    }

    /// Ordnet Wandfelder, Pfosten und Stürze dem Dach zu, unter dem sie stehen; Gegenstück im Client: `_found_houses`.
    fn found_houses(&mut self, frames: &[usize], roofs: &[(usize, Block, bool)]) {
        for &(r, roof, hollow) in roofs {
            let under = |b: &Block| {
                let (x, z) = ((b.min.x + b.max.x) / 2.0, (b.min.z + b.max.z) / 2.0);
                x > roof.min.x - 0.6 && x < roof.max.x + 0.6 && z > roof.min.z - 0.6 && z < roof.max.z + 0.6
            };
            let id = self.houses.len();
            let mut parts: Vec<usize> = (0..self.walls.len()).filter(|n| self.walls[*n].house.is_none() && !self.walls[*n].solid && !self.walls[*n].frame && under(&self.walls[*n].standing)).collect();
            if parts.len() < HOUSE_FIELDS {
                continue;
            }
            let cover = roof_panels(&roof, hollow);
            let panels = (self.blocks.len(), cover.len());
            // Bunkerdächer sind dick: Eine Bombe reißt sie auf, eine einzelne Granate nicht.
            let tough = if parts.iter().any(|p| self.walls[*p].tough == BUNKER_HITS) { 2 } else { 1 };
            let split = !cover.is_empty();
            for &index in frames.iter().filter(|f| under(&self.blocks[**f])) {
                if self.walls.iter().any(|w| w.frame && w.index == index) {
                    continue; // gehört schon zum Nachbarhaus
                }
                parts.push(self.walls.len());
                self.walls.push(Wall { solid: false, index, standing: self.blocks[index], felled: false, frame: true, hollow: false, panel: false, house: Some(id), tough: 1, hits: 0 });
            }
            for standing in cover {
                parts.push(self.walls.len());
                self.walls.push(Wall { solid: false, index: self.blocks.len(), standing, felled: false, frame: false, hollow: false, panel: true, house: Some(id), tough, hits: 0 });
                self.blocks.push(standing);
            }
            parts.push(self.walls.len());
            self.walls.push(Wall { solid: false, index: r, standing: roof, felled: false, frame: true, hollow: hollow || split, panel: false, house: Some(id), tough: 1, hits: 0 });
            if split {
                self.blocks[r] = GONE;
            }
            for &n in &parts {
                self.walls[n].house = Some(id);
            }
            self.houses.push(House { roof, parts, fallen: false, panels, shaken: 0 });
        }
    }

    fn fell_wall(&mut self, n: usize) {
        let w = &mut self.walls[n];
        w.felled = true;
        *(if w.solid { &mut self.solids.boxes[w.index] } else { &mut self.blocks[w.index] }) = GONE;
    }

    /// Lässt das Haus einstürzen, zu dem Wandstück `n` gehört, wenn genug fehlt: (Dach, neu gefallene Stücke).
    pub fn collapse(&mut self, n: usize) -> Option<(Block, Vec<usize>)> {
        let h = self.walls[n].house?;
        let fields = self.houses[h].parts.iter().filter(|p| !self.walls[**p].frame && !self.walls[**p].panel);
        let (all, down) = fields.fold((0, 0), |(a, d), p| (a + 1, d + self.walls[*p].felled as usize));
        if self.houses[h].fallen || down * 2 < all && down < HOUSE_BREAKS {
            return None;
        }
        Some(self.bring_down(h))
    }

    /// Explosion an einem festen Dach; bricht es, stürzt das Haus darunter mit ein: (Dach, gefallene Stücke).
    pub fn batter(&mut self, center: V3, reach: f32) -> Vec<(Block, Vec<usize>)> {
        let force = if reach > 3.0 { BOMB_FORCE } else { 1 };
        let mut down = vec![];
        let through: Vec<bool> = self.shells.iter().map(|s| self.fell_in(s.house, center)).collect();
        for (s, through) in self.shells.iter_mut().zip(through) {
            let near = |b: &Block| v3(center.x.clamp(b.min.x, b.max.x), center.y.clamp(b.min.y, b.max.y), center.z.clamp(b.min.z, b.max.z)).sub(center).len() <= reach;
            if !self.houses[s.house].fallen && (through || self.houses[s.house].parts.iter().any(|p| self.walls[*p].panel && near(&self.walls[*p].standing)) || s.cover.iter().chain(&s.shaft).any(near)) {
                s.hits = s.hits.saturating_add(force);
                if s.hits >= s.tough {
                    down.push(s.house);
                }
            }
        }
        down.into_iter().map(|h| self.bring_down(h)).collect()
    }

    /// Schiffsgranate an, auf oder in einem Haus: Schon wenige Treffer bringen es ganz zum Einsturz, egal wie viele
    /// Wände noch stehen. Der Kontrollturm und das Hangardach zählen in `batter`.
    pub fn bombard(&mut self, center: V3) -> Vec<(Block, Vec<usize>)> {
        const TOUCH: f32 = 0.7;
        let near = |b: &Block| v3(center.x.clamp(b.min.x, b.max.x), center.y.clamp(b.min.y, b.max.y), center.z.clamp(b.min.z, b.max.z)).sub(center).len() <= TOUCH;
        let mut down = vec![];
        let through: Vec<bool> = (0..self.houses.len()).map(|h| self.fell_in(h, center)).collect();
        for (n, h) in self.houses.iter_mut().enumerate().filter(|(_, h)| !h.fallen) {
            let shell = self.shells.iter().find(|s| s.house == n);
            if shell.is_some_and(|s| s.shaft.is_some()) {
                continue;
            }
            let r = &h.roof;
            let inside = center.x > r.min.x && center.x < r.max.x && center.z > r.min.z && center.z < r.max.z && center.y < r.max.y && center.y > self.walls[h.parts[0]].standing.min.y;
            let hit = if near(r) || through[n] {
                2
            } else if inside || h.parts.iter().any(|p| near(&self.walls[*p].standing)) {
                1
            } else {
                continue;
            };
            h.shaken = h.shaken.saturating_add(hit);
            let sturdy = shell.is_some() || h.parts.iter().any(|p| self.walls[*p].tough > 1);
            if h.shaken >= if sturdy { STURDY_SHAKES } else { HOUSE_SHAKES } {
                down.push(n);
            }
        }
        down.into_iter().map(|h| self.bring_down(h)).collect()
    }

    /// Durch ein Loch im Dach hineingefallen: zählt wie ein Treffer auf das Dach selbst.
    fn fell_in(&self, h: usize, center: V3) -> bool {
        let over = |b: &Block| center.x >= b.min.x && center.x <= b.max.x && center.z >= b.min.z && center.z <= b.max.z && center.y < b.max.y;
        let house = &self.houses[h];
        !house.fallen && over(&house.roof) && center.y > self.walls[house.parts[0]].standing.min.y && house.parts.iter().any(|p| self.walls[*p].panel && self.walls[*p].felled && over(&self.walls[*p].standing))
    }

    fn bring_down(&mut self, h: usize) -> (Block, Vec<usize>) {
        self.houses[h].fallen = true;
        let rest: Vec<usize> = self.houses[h].parts.iter().copied().filter(|p| !self.walls[*p].felled).collect();
        rest.iter().for_each(|p| self.fell_wall(*p));
        for s in self.shells.iter().filter(|s| s.house == h) {
            self.blocks[s.first..s.first + s.cover.len()].fill(GONE);
        }
        for t in self.lookouts.iter().filter(|t| t.house == h) {
            self.blocks[t.first..t.first + t.cover.len()].fill(GONE);
        }
        (self.houses[h].roof, rest)
    }

    /// Reißt alle Wandstücke heraus, die näher als `reach` an der Explosion liegen; liefert ihre Nummern.
    pub fn breach(&mut self, center: V3, reach: f32) -> Vec<usize> {
        let hit = |w: &Wall| {
            let (a, b) = (w.standing.min, w.standing.max);
            let near = v3(center.x.clamp(a.x, b.x), center.y.clamp(a.y, b.y), center.z.clamp(a.z, b.z));
            if w.panel {
                let middle = v3((a.x + b.x) / 2.0, near.y, (a.z + b.z) / 2.0);
                return near.sub(center).len() <= PANEL_TOUCH || middle.sub(center).len() <= reach * if b.x - a.x > 2.0 * PANEL { 1.0 } else { PANEL_SHARE };
            }
            near.sub(center).len() <= reach
        };
        let force = if reach > 3.0 { 2 } else { 1 };
        let mut gone = vec![];
        for (n, w) in self.walls.iter_mut().enumerate().filter(|(_, w)| !w.felled && !w.frame && hit(w)) {
            w.hits = w.hits.saturating_add(force);
            if w.hits >= w.tough {
                gone.push(n);
            }
        }
        gone.iter().for_each(|n| self.fell_wall(*n));
        gone
    }

    /// Umgefallene Bäume und dahinter herausgerissene Wandstücke, durchgezählt wie im Snapshot.
    pub fn fallen(&self) -> impl Iterator<Item = bool> + '_ {
        self.trees.iter().map(|t| t.felled).chain(self.walls.iter().map(|w| w.felled))
    }

    /// Zur neuen Runde stehen alle wieder.
    pub fn rebuild(&mut self) {
        for t in &mut self.trees {
            t.felled = false;
            self.blocks[t.block] = t.standing;
        }
        for h in &mut self.houses {
            (h.fallen, h.shaken) = (false, 0);
        }
        for t in &self.lookouts {
            self.blocks[t.first..t.first + t.cover.len()].copy_from_slice(&t.cover);
        }
        for s in &mut self.shells {
            s.hits = 0;
            self.blocks[s.first..s.first + s.cover.len()].copy_from_slice(&s.cover);
        }
        self.walls.iter_mut().for_each(|w| w.hits = 0);
        for w in self.walls.iter_mut().filter(|w| w.felled) {
            w.felled = false;
            *(if w.solid { &mut self.solids.boxes[w.index] } else { &mut self.blocks[w.index] }) = if w.hollow { GONE } else { w.standing };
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

    /// Oberste Fläche von oben gesehen, auch das Dach eines Bunkers: Darauf landen Hubschrauber und Fallschirme.
    /// `half` ist die halbe Kante des Grundrisses. Gegenstück: `surface` in client/scripts/level_data.gd
    pub fn surface(&self, x: f32, z: f32, half: f32) -> f32 {
        let mut y = self.height(x, z);
        if self.solids.boxes.is_empty() {
            return y;
        }
        let r = (half - BODY_HALF).max(0.0);
        for (dx, dz) in [(0.0, 0.0), (-r, -r), (0.0, -r), (r, -r), (-r, 0.0), (r, 0.0), (-r, r), (0.0, r), (r, r)] {
            for b in self.solids.near(x + dx, z + dz).filter(|b| overlaps(b, x, z, half)) {
                y = y.max(b.max.y);
            }
        }
        y
    }

    /// Liegt hier ein ganzes Geschoss über dem Gelände, etwa in einem Bunker?
    pub fn underground(&self, x: f32, z: f32) -> bool {
        self.surface(x, z, BODY_HALF) > self.height(x, z) + 7.0
    }

    fn lake(&self, x: f32, z: f32) -> Option<&Lake> {
        self.lakes.iter().find(|w| x > w.x0 && x < w.x1 && z > w.z0 && z < w.z1)
    }

    /// Wasserspiegel an dieser Stelle: 0, in einem See dessen Höhe. Ob dort Wasser steht, entscheidet das Gelände.
    pub fn water(&self, x: f32, z: f32) -> f32 {
        self.lake(x, z).map_or(0.0, |w| w.y)
    }

    /// Schwimmt jemand mit Füßen auf dieser Höhe?
    pub fn swims(&self, pos: V3) -> bool {
        pos.y < self.water(pos.x, pos.z) + DEEP
    }

    /// Worauf Menschen stehen oder schwimmen, abhängig von ihrer jetzigen Fußhöhe.
    pub fn footing(&self, x: f32, z: f32, feet: f32) -> f32 {
        let y = if feet < UNDER_DECK { self.ground(x, z) } else { self.height(x, z) };
        y.max(self.water(x, z) + SWIM_FEET)
    }

    /// Boden unter jemandem, dessen Füße auf Höhe `feet` sind: Gelände oder die höchste
    /// Oberseite, die er von dort aus betreten kann.
    pub fn floor_at(&self, x: f32, z: f32, feet: f32) -> f32 {
        self.floor_among(self.blocks.iter(), x, z, feet)
    }

    /// Wie `floor_at`, aber nur mit einer Vorauswahl von `box`-Quadern.
    fn floor_among<'a>(&self, blocks: impl Iterator<Item = &'a Block>, x: f32, z: f32, feet: f32) -> f32 {
        let mut y = self.footing(x, z, feet);
        for b in blocks.filter(|b| b.vault) {
            if b.max.y > y && b.max.y <= feet + STEP_UP + SKIN && overlaps(b, x, z, BODY_HALF) {
                y = b.max.y;
            }
        }
        for b in self.solids.near(x, z) {
            if b.max.y > y && b.max.y <= feet + STEP_UP && overlaps(b, x, z, BODY_HALF) {
                y = b.max.y;
            }
        }
        y
    }

    /// Steht jemand auf der Etage des Ziels? Ohne eigene Etage zählt, wer dicht über dem Boden ist.
    pub fn at_goal_height(&self, o: &Objective, pos: V3) -> bool {
        match o.floor {
            Some(y) => pos.y > y - 1.0 && pos.y < y + 2.5,
            None => pos.y - self.height(pos.x, pos.z) < 4.0,
        }
    }

    /// Worauf ein Gegenstand liegen bleibt: wie `floor_at`, dazu der Kanzelboden der Wachtürme.
    pub fn rest_at(&self, x: f32, z: f32, y: f32) -> f32 {
        let inside = |t: &&Lookout| (x - t.x).abs() < 2.0 && (z - t.z).abs() < 2.0 && y > t.deck - 0.5 && !self.houses[t.house].fallen;
        self.lookouts.iter().find(inside).map_or_else(|| self.floor_at(x, z, y), |t| t.deck)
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
        tops.retain(|y| self.floor_at(x, z, *y) == *y && !self.overlaps_at(x, z, *y, BODY_HALF) && !self.too_deep_at(x, z, *y));
        tops
    }

    /// Gerader Fußweg ohne Hindernis und ohne Absturz; liefert die Höhe am Ziel.
    pub fn walk_clear(&self, from: V3, x: f32, z: f32) -> Option<f32> {
        let (dx, dz) = (x - from.x, z - from.z);
        let n = (dx.hypot(dz) / 0.12).ceil().max(1.0);
        let mut y = from.y;
        // Quader (`box`) auf dem Weg; auf niedrige springt hier niemand.
        let r = BODY_HALF - SKIN;
        let (x0, x1, z0, z1) = (from.x.min(x) - r, from.x.max(x) + r, from.z.min(z) - r, from.z.max(z) + r);
        let near: Vec<&Block> = self.blocks.iter().filter(|b| !b.overhead && b.min.x < x1 && b.max.x > x0 && b.min.z < z1 && b.max.z > z0).collect();
        for k in 1..=n as usize {
            let t = k as f32 / n;
            let (px, pz) = (from.x + dx * t, from.z + dz * t);
            if self.blocked(px, pz, y, BODY_HALF) {
                return None;
            }
            let floor = self.floor_among(near.iter().copied(), px, pz, y);
            if y - floor > STEP_UP || self.blocked(px, pz, floor, BODY_HALF) || self.too_deep_at(px, pz, floor)
                || near.iter().any(|b| stops(b, floor) && overlaps(b, px, pz, BODY_HALF))
            {
                return None;
            }
            y = floor;
        }
        Some(y)
    }

    pub fn boat_height(&self, x: f32, z: f32) -> f32 {
        self.ground(x, z).max(0.0)
    }

    /// Höchster Grund unter dem Rumpf. Auf Maps mit Höhenraster laufen Boote damit am Ufer auf;
    /// die Küste begrenzt sie mit `boatmin`, dort zählt der Grund nicht.
    pub fn boat_draft(&self, boat: &Boat) -> f32 {
        if self.grid.is_none() {
            return f32::NEG_INFINITY;
        }
        boat.points().map(|(x, z)| self.ground(x, z)).fold(self.ground(boat.pos.x, boat.pos.z), f32::max)
    }

    pub fn boat_hits_deck(&self, boat: &Boat) -> bool {
        boat.points().any(|(x, z)| self.decks.iter().any(|d| d.contains(x, z, 0.0)))
    }

    /// Schiebt jemanden zu Fuß oder schwimmend aus Bootsrümpfen; Gegenstück: push_from_boats im Client.
    pub fn push_from_boats(&self, boats: &[Boat], pos: V3) -> V3 {
        let all: Vec<Footprint> = boats.iter().map(|b| Footprint { pos: b.pos, yaw: b.yaw, kind: 0 }).collect();
        self.push_from_vehicles(&all, pos)
    }

    /// Schiebt jemanden zu Fuß oder schwimmend aus Fahrzeugen; Gegenstück: push_from_vehicles im Client.
    pub fn push_from_vehicles(&self, vehicles: &[Footprint], mut pos: V3) -> V3 {
        for f in vehicles {
            let Some((px, pz)) = f.push(pos.x, pos.z, pos.y, BODY_HALF) else { continue };
            let k = BOAT_PUSH.min(px.hypot(pz)) / px.hypot(pz);
            let (x, z) = self.shift_infantry(pos.x, pos.z, pos.y, BODY_HEIGHT, px * k, pz * k);
            pos = v3(x, pos.y.max(self.floor_at(x, z, pos.y)), z);
        }
        pos
    }

    /// Geländehöhe samt Granattrichtern.
    pub fn ground(&self, x: f32, z: f32) -> f32 {
        self.terrain(x, z) + self.craters.iter().map(|c| c.offset(x, z)).sum::<f32>()
    }

    /// Aus dem Raster oder, ohne Raster, als Profil entlang z.
    fn terrain(&self, x: f32, z: f32) -> f32 {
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
        z > self.wade || (self.grid.is_some() && (self.height(x, z) < self.water(x, z) + DEEP || self.too_steep(x, z)))
    }

    /// Wie `too_deep` für jemanden mit Füßen auf Höhe `feet`: Auf Bauteilen (`solid`) über steilem Gelände
    /// geht man wie auf einer Brücke, etwa auf einem Bunkerdach, das in den Fels übergeht.
    pub fn too_deep_at(&self, x: f32, z: f32, feet: f32) -> bool {
        self.too_deep(x, z) && !self.held(x, z, feet)
    }

    /// Trägt ihn hier ein Bauteil statt des Geländes? Gegenstück: `_held` in client/scripts/level_data.gd
    fn held(&self, x: f32, z: f32, feet: f32) -> bool {
        let ground = self.ground(x, z) - HELD_SLACK;
        self.solids.near(x, z).any(|b| b.max.y >= ground && b.max.y <= feet + STEP_UP && overlaps(b, x, z, BODY_HALF))
    }

    /// Fels statt Weg: Steigung des Rasterdreiecks über der Grenze der Map. Brücken führen darüber hinweg.
    pub fn too_steep(&self, x: f32, z: f32) -> bool {
        let Some(g) = self.grid.as_ref().filter(|_| self.climb.is_finite()) else { return false };
        if !self.decks.is_empty() && self.height(x, z) > self.ground(x, z) {
            return false;
        }
        // Über tiefem Seegrund schwimmt man, er hält niemanden auf.
        if self.lake(x, z).is_some_and(|w| self.ground(x, z) < w.y + SWIM_FEET) {
            return false;
        }
        let fx = ((x - g.x0) / g.cell).clamp(0.0, (g.nx - 1) as f32);
        let fz = ((z - g.z0) / g.cell).clamp(0.0, (g.nz - 1) as f32);
        let (ix, iz) = ((fx as usize).min(g.nx - 2), (fz as usize).min(g.nz - 2));
        let at = iz * g.nx + ix;
        let (b, c) = (g.values[at + 1], g.values[at + g.nx]);
        let lower = fx - ix as f32 + fz - iz as f32 <= 1.0;
        let corner = if lower { g.values[at] } else { g.values[at + g.nx + 1] };
        (b - corner).hypot(c - corner) > self.climb * g.cell
    }

    /// Steilkante irgendwo in einem 2-m-Feld der Wegsuche. Die Mitte allein genügt nicht:
    /// Schmale Kanten zwischen zwei Feldern hielten Figuren auf.
    pub fn steep_cell(&self, x: f32, z: f32) -> bool {
        const R: f32 = 0.9;
        self.climb.is_finite() && [-R, 0.0, R].iter().any(|dx| [-R, 0.0, R].iter().any(|dz| self.too_steep(x + dx, z + dz)))
    }

    /// Personen zählen als Punkt (wie im Client), Fahrzeuge mit ihren vier Ecken.
    pub fn footprint_deep(&self, x: f32, z: f32, half: f32) -> bool {
        if half <= BODY_HALF {
            return self.too_deep(x, z);
        }
        let r = half * 0.8;
        [(-r, -r), (r, -r), (-r, r), (r, r)].iter().any(|(dx, dz)| self.too_deep(x + dx, z + dz))
    }

    /// Zwischen beiden Punkten liegt der Rand einer Brücke, nicht bloß ein Hang.
    pub fn deck_ledge(&self, from: (f32, f32), to: (f32, f32)) -> bool {
        if self.decks.is_empty() {
            return false;
        }
        let (a, b) = (self.height(from.0, from.1), self.height(to.0, to.1));
        (a - b).abs() > DECK_LEDGE && (a > self.ground(from.0, from.1) || b > self.ground(to.0, to.1))
    }

    /// Ein Fahrzeug ragt mit einer Ecke über einen Brückenrand oder von unten in die Brücke; Personen dürfen das.
    pub fn footprint_ledge(&self, x: f32, z: f32, half: f32) -> bool {
        if half <= BODY_HALF {
            return false;
        }
        let r = half * 0.8;
        [(-r, -r), (r, -r), (-r, r), (r, r)].iter().any(|(dx, dz)| self.deck_ledge((x, z), (x + dx, z + dz)))
    }

    fn wading(&self, x: f32, z: f32) -> bool {
        if self.grid.is_some() { self.height(x, z) < self.water(x, z) } else { z > self.waterline }
    }

    /// Verschiebt einen quadratischen Grundriss (halbe Kante `half`) achsweise und blockiert an Quadern.
    /// `feet` entscheidet, welche `solid`-Quader im Weg sind; wer schon in einem steckt, kommt heraus.
    /// Tiefes Wasser und für Fahrzeuge der Brückenrand sperren; wer schon drin ist, kommt heraus.
    pub fn slide(&self, x: f32, z: f32, feet: f32, dx: f32, dz: f32, half: f32) -> (f32, f32) {
        let deep = |x: f32, z: f32| self.footprint_deep(x, z, half) && !(half <= BODY_HALF && self.held(x, z, feet));
        let guard = self.grid.is_some() && !deep(x, z);
        let rail = !self.footprint_ledge(x, z, half);
        self.slide_with(x, z, feet, BODY_HEIGHT, dx, dz, half, |x, z| (guard && deep(x, z)) || (rail && self.footprint_ledge(x, z, half)))
    }

    #[allow(clippy::too_many_arguments)]
    fn slide_with(&self, x: f32, z: f32, feet: f32, height: f32, dx: f32, dz: f32, half: f32, barred: impl Fn(f32, f32) -> bool) -> (f32, f32) {
        let x_old = x;
        let mut x = x + dx;
        if dx != 0.0 {
            for b in &self.blocks {
                if stops(b, feet) && x + half > b.min.x + SKIN && x - half < b.max.x - SKIN && z + half > b.min.z + SKIN && z - half < b.max.z - SKIN {
                    x = if dx > 0.0 { b.min.x - half } else { b.max.x + half };
                }
            }
            for b in self.solids.near(x_old, z) {
                if obstructs(b, feet, height) && overlaps(b, x, z, half) && !overlaps(b, x_old, z, half) {
                    x = if dx > 0.0 { b.min.x - half } else { b.max.x + half };
                }
            }
        }
        for d in &self.decks {
            x = d.hull_stop((x_old, z), (x, z), feet, half).0;
        }
        if barred(x, z) {
            x = x_old;
        }
        let z_old = z;
        let mut z = z + dz;
        if dz != 0.0 {
            for b in &self.blocks {
                if stops(b, feet) && x + half > b.min.x + SKIN && x - half < b.max.x - SKIN && z + half > b.min.z + SKIN && z - half < b.max.z - SKIN {
                    z = if dz > 0.0 { b.min.z - half } else { b.max.z + half };
                }
            }
            for b in self.solids.near(x_old, z_old) {
                if obstructs(b, feet, height) && overlaps(b, x, z, half) && !overlaps(b, x, z_old, half) {
                    z = if dz > 0.0 { b.min.z - half } else { b.max.z + half };
                }
            }
        }
        for d in &self.decks {
            z = d.hull_stop((x, z_old), (x, z), feet, half).1;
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

    /// Ein niedriger Quader in der Nähe; die Wegsuche mit ihrem 2-m-Raster übersieht sonst schmale Sandsackreihen.
    pub fn near_vault(&self, x: f32, z: f32, half: f32) -> bool {
        self.blocks.iter().any(|b| b.vault && x + half > b.min.x && x - half < b.max.x && z + half > b.min.z && z - half < b.max.z)
    }

    /// Auf Standhöhe `feet` durch einen Quader versperrt.
    pub fn overlaps_at(&self, x: f32, z: f32, feet: f32, half: f32) -> bool {
        self.blocks
            .iter()
            .any(|b| stops(b, feet) && x + half > b.min.x && x - half < b.max.x && z + half > b.min.z && z - half < b.max.z)
            || self.blocked(x, z, feet, half)
    }

    /// Ein 30-Hz-Schritt zu Fuß samt Springen, Fallen, Stufen und Decken: (Position, vy).
    /// `pace` ist das Tempo (geduckt 0,5). In der Luft und in engen Öffnungen zieht man die Beine an.
    #[allow(clippy::too_many_arguments)]
    pub fn step_foot(&self, pos: V3, mut vy: f32, yaw: f32, buttons: u8, dt: f32, pace: f32, jump: bool) -> (V3, f32) {
        if let Some(done) = self.lookouts.iter().filter(|t| !self.houses[t.house].fallen).find_map(|t| self.step_lookout(t, pos, vy, yaw, buttons, dt, pace, jump)) {
            return done;
        }
        if let Some(done) = self.decks.iter().find_map(|d| self.step_ship_ladder(d, pos, vy, yaw, buttons, dt, pace, jump)) {
            return done;
        }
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
            if jump && !self.swims(pos) {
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

    /// Klettern an der Leiter und Gehen in der Kanzel; None, wenn der Turm gerade keine Rolle spielt.
    #[allow(clippy::too_many_arguments)]
    fn step_lookout(&self, t: &Lookout, pos: V3, mut vy: f32, yaw: f32, buttons: u8, dt: f32, pace: f32, jump: bool) -> Option<(V3, f32)> {
        if !t.over(pos.x, pos.z) || pos.y > t.deck + LOOKOUT_HEADROOM {
            return None;
        }
        let up = pos.y >= t.deck - 0.02;
        let (dx, dz) = self.stride(pos.x, pos.z, pos.y, yaw, buttons, dt * pace);
        let toward = dz / dx.hypot(dz).max(1e-6);
        if t.at_ladder(pos.x, pos.z) && !jump {
            let ground = self.floor_at(pos.x, pos.z, pos.y);
            let climbs = toward > 0.3 && !up;
            let sinks = toward < -0.3 && vy == 0.0 && pos.y > ground + 0.001 && pos.y <= t.deck + 0.02;
            let hangs = vy == 0.0 && !up && pos.y > ground + 0.001;
            if climbs || sinks || hangs {
                let step = LADDER_SPEED * pace * dt;
                let y = if climbs { (pos.y + step).min(t.deck) } else if sinks { (pos.y - step).max(ground) } else { pos.y };
                let pull = if climbs || sinks { step } else { 0.0 };
                let x = pos.x + (t.x - pos.x).clamp(-pull, pull);
                let z = pos.z + (t.z - LADDER_Z - pos.z).clamp(-pull, pull);
                return Some((v3(x, y, z), 0.0));
            }
        }
        if !up {
            return None;
        }
        let (x, z) = t.rail(pos, pos.x + dx, pos.z + dz);
        let floor = if t.over(x, z) { t.deck } else { f32::MIN };
        if vy == 0.0 && pos.y <= t.deck + 0.02 {
            if jump {
                vy = JUMP_SPEED;
            } else if floor == t.deck {
                return Some((v3(x, t.deck, z), 0.0));
            }
        }
        vy -= GRAVITY * dt;
        let mut y = pos.y + vy * dt;
        let ceiling = t.deck + LOOKOUT_HEADROOM - BODY_HEIGHT;
        if vy > 0.0 && y > ceiling {
            y = ceiling.max(pos.y);
            vy = -SKIN;
        }
        if y <= floor {
            let (x, z) = t.landed(x, z);
            return Some((v3(x, t.deck, z), 0.0));
        }
        Some((v3(x, y, z), vy))
    }

    /// Klettern an der Bordwand: zum Schiff hin geht es hinauf und oben über die Kante, vom Schiff weg hinunter,
    /// ohne Taste hält man sich fest. Springen lässt los. None, wenn hier keine Leiter ist.
    #[allow(clippy::too_many_arguments)]
    fn step_ship_ladder(&self, d: &Deck, pos: V3, vy: f32, yaw: f32, buttons: u8, dt: f32, pace: f32, jump: bool) -> Option<(V3, f32)> {
        if pos.y > d.y + 0.02 || (jump && !self.swims(pos)) {
            return None;
        }
        let ladder = d.ladder_at(pos.x, pos.z)?;
        let (u, v) = d.local(pos.x, pos.z);
        let side = v.signum();
        let (dx, dz) = self.stride(pos.x, pos.z, pos.y, yaw, buttons, dt * pace);
        let toward = -side * (dz * d.cos - dx * d.sin) / dx.hypot(dz).max(1e-6);
        let floor = self.floor_at(pos.x, pos.z, pos.y);
        // Wer eben über die Deckkante getreten ist, fällt schon einen Takt und greift trotzdem noch zu.
        let slipped = vy < 0.0 && vy > -0.6 && pos.y > d.y - 0.1;
        let above = (vy == 0.0 || slipped) && pos.y > floor + 0.001;
        let step = LADDER_SPEED * pace * dt;
        let (y, out) = if toward > 0.3 {
            // Oben angekommen über die Kante aufs Deck.
            (if pos.y < d.y { (pos.y + step).min(d.y) } else { d.y }, if pos.y >= d.y - 0.001 { -0.05 } else { SHIP_LADDER_HANG })
        } else if toward < -0.3 && above {
            ((pos.y - step).max(floor), SHIP_LADDER_HANG)
        } else if above && !slipped {
            return Some((pos, 0.0));
        } else {
            return None;
        };
        let u = u + (ladder - u).clamp(-step, step);
        let v = v + (side * (d.half_width + out) - v).clamp(-step, step);
        let (x, z) = d.world(u, v);
        Some((v3(x, y, z), 0.0))
    }

    #[allow(clippy::too_many_arguments)]
    fn move_sized(&self, x: f32, z: f32, feet: f32, height: f32, yaw: f32, buttons: u8, dt: f32) -> (f32, f32) {
        let (dx, dz) = self.stride(x, z, feet, yaw, buttons, dt);
        if dx == 0.0 && dz == 0.0 {
            return (x, z);
        }
        self.shift_infantry(x, z, feet, height, dx, dz)
    }

    /// Was die Tasten in `dt` an Weg ergeben, ohne Hindernisse.
    fn stride(&self, x: f32, z: f32, feet: f32, yaw: f32, buttons: u8, dt: f32) -> (f32, f32) {
        let bit = |m: u8| if buttons & m != 0 { 1.0f32 } else { 0.0 };
        let mx = bit(BTN_RIGHT) - bit(BTN_LEFT);
        let mz = bit(BTN_FWD) - bit(BTN_BACK);
        let len = (mx * mx + mz * mz).sqrt();
        if len == 0.0 {
            return (0.0, 0.0);
        }
        let mut speed = if buttons & BTN_UP != 0 { WALK_SPEED * 0.55 } else if buttons & BTN_SPRINT != 0 && mz > 0.0 { SPRINT_SPEED } else { WALK_SPEED };
        if self.swims(v3(x, feet, z)) {
            speed = if buttons & BTN_SPRINT != 0 && mz > 0.0 { SWIM_SPRINT } else { SWIM_SPEED };
        } else if self.wading(x, z) {
            speed *= WADE_FACTOR;
        }
        let (s, c) = (yaw.sin(), yaw.cos());
        let step = speed * dt / len;
        ((-s * mz + c * mx) * step, (-c * mz - s * mx) * step)
    }

    /// Uferböschung eines Sees: Hier geht es auch steil hinab ins Wasser, aber nur flach wieder hinauf.
    fn on_bank(&self, x: f32, z: f32) -> bool {
        self.lake(x, z).is_some_and(|w| self.ground(x, z) <= w.y + BANK)
    }

    fn shift_infantry(&self, x: f32, z: f32, feet: f32, height: f32, dx: f32, dz: f32) -> (f32, f32) {
        // Menschen schwimmen, aber steiler Fels hält auch sie auf.
        let steep = |x: f32, z: f32| self.too_steep(x, z) && !self.held(x, z, feet);
        let on_rock = steep(x, z);
        let bank = self.on_bank(x, z);
        let from = if self.lakes.is_empty() { 0.0 } else { self.ground(x, z) };
        let (x, z) = self.slide_with(x, z, feet, height, dx, dz, BODY_HALF, |x, z| {
            if self.on_bank(x, z) { steep(x, z) && self.ground(x, z) > from + BANK_CREEP } else { (!on_rock || bank) && steep(x, z) }
        });
        (
            x.clamp(self.xmin + BODY_HALF, self.xmax - BODY_HALF),
            z.clamp(self.zmin + BODY_HALF, self.zmax - BODY_HALF),
        )
    }

    /// Distanz bis zum ersten Treffer auf Quader oder Gelände, höchstens `range`.
    pub fn raycast(&self, o: V3, d: V3, range: f32) -> f32 {
        let mut best = range;
        let mut check = |blocks: &[Block]| {
            for b in blocks {
                if let Some(t) = ray_aabb(o, d, b.min, b.max) {
                    if t < best {
                        best = t;
                    }
                }
            }
        };
        // Dächer bestehen aus vielen Feldern: Sie werden nur geprüft, wo der Strahl das ganze Dach trifft.
        let mut from = 0;
        for h in self.houses.iter().filter(|h| h.panels.1 > 0) {
            let (first, n) = h.panels;
            check(&self.blocks[from..first]);
            from = first + n;
            let (r, tall) = (&h.roof, if n == ARCH_PANELS.0 * ARCH_PANELS.1 { 3.0 } else { 0.0 });
            if !h.fallen && ray_aabb(o, d, r.min.sub(v3(0.01, tall + 0.01, 0.01)), r.max.add(v3(0.01, tall + 0.01, 0.01))).is_some() {
                check(&self.blocks[first..from]);
            }
        }
        check(&self.blocks[from..]);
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

    /// Was man an dieser Stelle von oben sieht: Dach, Boden oder Wasser. Gegenstück: `top_at` in client/scripts/level_data.gd
    pub fn top_below(&self, x: f32, z: f32) -> f32 {
        150.0 - self.raycast(v3(x, 150.0, z), v3(0.0, -1.0, 0.0), 150.0)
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
        let boats: Vec<Boat> = l.vehicles.iter().filter(|v| v.kind == 0).map(|v| Boat { pos: v3(v.x, l.boat_height(v.x, v.z), v.z), yaw: v.yaw }).collect();
        // Die Wandstücke: Ihre Nummern stehen in jedem Snapshot und müssen im Client dieselben sein.
        for w in &l.walls {
            let (a, b, roof) = (w.standing.min, w.standing.max, w.house.map_or(-1, |h| *l.houses[h].parts.last().unwrap() as i32));
            let _ = writeln!(out, "wall {} {} {} {} {} {} {} {roof}", a.x, a.y, a.z, b.x, b.y, b.z, w.frame as u8);
        }
        for h in &l.hqs {
            let _ = writeln!(out, "hq {} {} {} {} {}", h.team, h.x0, h.z0, h.x1, h.z1);
        }
        for b in &boats {
            let _ = writeln!(out, "boat {} {} {} {}", b.pos.x, b.pos.y, b.pos.z, b.yaw);
        }
        // Dicht an Bordwänden: im Wasser rund um Schiffe und Boote und oben an der Deckkante.
        for d in l.decks.iter().filter(|d| d.hull) {
            let (across, along) = (d.half_width, d.half_len);
            // Lage im Deck (längs, quer) in Weltkoordinaten, wie Deck::local umgekehrt.
            let world = |u: f32, v: f32| (d.x + u * d.cos - v * d.sin, d.z + u * d.sin + v * d.cos);
            for t in [-0.8, -0.3, 0.2, 0.7] {
                for side in [-1.0, 1.0] {
                    starts.extend([world(t * along, side * (across + 0.6)), world(t * along, side * (across - 0.3)), world(side * (along + 0.6), t * across)]);
                }
            }
        }
        // Jede Schiffsleiter hinauf und wieder hinunter.
        for d in l.decks.iter().filter(|d| d.hull) {
            for ladder in d.ladders() {
                for side in [-1.0f32, 1.0] {
                    let (x, z) = d.world(ladder + 0.3, side * (d.half_width + 2.0));
                    let (mut pos, mut vy) = (v3(x, SWIM_FEET, z), 0.0f32);
                    let _ = writeln!(out, "start {} {} {}", pos.x, pos.z, pos.y);
                    // Hinauf mit einer Pause, übers Deck, umdrehen und wieder hinunter, zuletzt loslassen.
                    let (ix, iz) = (d.x + (ladder + 0.3) * d.cos - pos.x, d.z + (ladder + 0.3) * d.sin - pos.z);
                    let inward = (-ix).atan2(-iz);
                    for i in 0..260 {
                        let (yaw, buttons) = match i {
                            50..=60 => (inward, 0),
                            0..=119 => (inward + 0.2, BTN_FWD),
                            120..=219 => (inward + std::f32::consts::PI, BTN_FWD),
                            _ => (inward, BTN_FWD),
                        };
                        let jump = i == 240;
                        (pos, vy) = l.step_foot(pos, vy, yaw, buttons, dt, 1.0, jump);
                        pos = l.push_from_boats(&boats, pos);
                        let _ = writeln!(out, "step {yaw} {buttons} {} {} {} {vy} {}", pos.x, pos.z, pos.y, jump as u8);
                    }
                }
            }
        }
        for b in &boats {
            starts.extend([(-2.3, 0.0), (2.3, 1.0), (0.0, -4.4), (0.5, 4.4)].map(|(x, z)| (b.pos.x + x, b.pos.z + z)));
        }
        // Seen: am Ufer entlang und quer über das Wasser.
        for w in &l.lakes {
            let (x0, x1, z0, z1) = (w.x0.max(l.xmin + 1.0), w.x1.min(l.xmax - 1.0), w.z0.max(l.zmin + 1.0), w.z1.min(l.zmax - 1.0));
            for k in 0..24 {
                let t = (k as f32 + 0.5) / 24.0;
                let (x, z) = (x0 + (x1 - x0) * t, z0 + (z1 - z0) * t);
                starts.extend([(x, z1 - 0.8), (x, z1 - 3.0), (x, z1 + 1.5), (x0 + 1.0, z), (x0 - 1.0, z), (x1 - 1.5, z), (x, z)]);
            }
        }
        for c in &l.craters {
            starts.extend([(c.x, c.z), (c.x + c.radius, c.z), (c.x, c.z - c.reach())]);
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
                pos = l.push_from_boats(&boats, pos);
                let _ = writeln!(out, "step {yaw} {buttons} {} {} {} {vy} {}", pos.x, pos.z, pos.y, jump as u8);
            }
        }
        // Von erhöhten Posten, etwa auf einem Bunkerdach, in alle Richtungen: über die Naht zum Fels und über Kanten.
        for g in l.guards.iter().filter(|g| g.y > l.height(g.x, g.z) + 1.0) {
            for k in 0..8 {
                let yaw = k as f32 * std::f32::consts::PI / 4.0;
                let (mut pos, mut vy) = (v3(g.x, g.y, g.z), 0.0f32);
                let _ = writeln!(out, "start {} {} {}", pos.x, pos.z, pos.y);
                for i in 0..90 {
                    let buttons = BTN_FWD | BTN_SPRINT;
                    (pos, vy) = l.step_foot(pos, vy, yaw, buttons, dt, 1.0, i % 40 == 20);
                    let _ = writeln!(out, "step {yaw} {buttons} {} {} {} {vy} {}", pos.x, pos.z, pos.y, (i % 40 == 20) as u8);
                }
            }
        }
        // Wachtürme: hinauf, oben umher und springen, wieder hinunter.
        for t in &l.lookouts {
            let (mut pos, mut vy) = (v3(t.x + 0.3, l.height(t.x + 0.3, t.z - 2.9), t.z - 2.9), 0.0f32);
            let _ = writeln!(out, "start {} {} {}", pos.x, pos.z, pos.y);
            for i in 0..420 {
                let (yaw, buttons) = match i {
                    0..=110 => (3.0, BTN_FWD),
                    111..=299 => ((i / 9) as f32 * 1.7, if i / 9 % 3 == 0 { BTN_FWD | BTN_SPRINT } else { BTN_FWD }),
                    300..=330 => ((pos.x - t.x).atan2(pos.z - t.z), BTN_FWD),
                    _ => (0.1, if i % 50 < 10 { 0 } else { BTN_FWD }),
                };
                let jump = (130..290).contains(&i) && i % 37 == 0;
                (pos, vy) = l.step_foot(pos, vy, yaw, buttons, dt, 1.0, jump);
                let _ = writeln!(out, "step {yaw} {buttons} {} {} {} {vy} {}", pos.x, pos.z, pos.y, jump as u8);
            }
        }
        // Mit Anlauf über jeden vierten niedrigen Quader, abwechselnd aus beiden Richtungen.
        for (k, b) in l.blocks.iter().filter(|b| b.vault).step_by(4).enumerate() {
            let (cx, cz) = ((b.min.x + b.max.x) / 2.0, (b.min.z + b.max.z) / 2.0);
            let across_x = b.max.z - b.min.z > b.max.x - b.min.x;
            let yaw = if across_x { std::f32::consts::FRAC_PI_2 } else { 0.0 } + if k % 2 == 0 { 0.0 } else { std::f32::consts::PI };
            let (x, z) = (cx + yaw.sin() * 2.5, cz + yaw.cos() * 2.5);
            if l.too_deep(x, z) || l.overlaps_block(x, z, BODY_HALF) || x.abs() > l.xmax - 3.0 || z < l.zmin + 3.0 || z > l.zmax - 3.0 {
                continue;
            }
            let (mut pos, mut vy) = (v3(x, l.height(x, z), z), 0.0f32);
            let _ = writeln!(out, "start {} {} {}", pos.x, pos.z, pos.y);
            for i in 0..45 {
                (pos, vy) = l.step_foot(pos, vy, yaw, BTN_FWD, dt, 1.0, i == 2);
                let _ = writeln!(out, "step {yaw} {BTN_FWD} {} {} {} {vy} {}", pos.x, pos.z, pos.y, (i == 2) as u8);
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
    fn the_other_direction_swaps_the_start_and_the_attacker() {
        for (k, m) in MAPS.iter().enumerate() {
            let (there, back) = (Level::load(k, false), Level::load(k, true));
            let names = |l: &Level| l.objectives.iter().map(|o| o.name.clone()).collect::<Vec<_>>();
            assert_eq!(names(&there), names(&back));
            assert_eq!(there.hash, back.hash);
            assert!(matches!((there.mode, back.mode), (Mode::Attack, Mode::Defend) | (Mode::Battle, Mode::Battle)), "{}", m.id);
            // Silo und Stadt sind kompakte Infanteriemaps ohne Panzer.
            let compact = there.vehicles.iter().all(|v| v.kind != 1);
            let (start_gap, reserve_gap) = if compact { (28.0, 12.0) } else { (70.0, 40.0) };
            for l in [&there, &back] {
                // Im Bunker liegt die Basis der Verteidiger als Sperrzone ein Geschoss unter dem letzten Ziel.
                let below = |s: &Spot| l.hqs.iter().any(|hq| hq.top.is_finite() && hq.encloses(v3(s.x, s.y, s.z)));
                let gap = |base: &[Spot], x: f32, z: f32| base.iter().map(|s| (s.x - x).hypot(s.z - z)).fold(f32::MAX, f32::min);
                // Wer auf Schiffen beginnt, findet die Panzer erst an Land.
                let at_sea = |base: &[Spot]| base.iter().all(|s| l.decks.iter().any(|d| d.hull && d.contains(s.x, s.z, 0.0)));
                for (base, bots) in [(&l.spawns, false), (&l.bot_base, true)] {
                    // Der Platz im Transportflugzeug liegt nicht am Boden.
                    let flies = l.vehicles.iter().any(|v| v.kind == crate::sim::vehicles::KIND_TRANSPORT);
                    let base = &base.iter().copied().filter(|s| !(flies && s.second_base)).collect::<Vec<_>>()[..];
                    assert!(base.iter().any(below) || l.objectives.iter().all(|o| gap(base, o.x, o.z) > start_gap), "{}: Start zu nah an einem Ziel", m.id);
                    assert!(compact || at_sea(base) || bots && l.mode == Mode::Attack
                        || l.vehicles.iter().any(|v| v.kind == 1 && v.defender == bots && gap(base, v.x, v.z) < 125.0), "{}: kein Panzer am Start", m.id);
                }
                for g in &l.guards {
                    let o = &l.objectives[g.stage];
                    assert!((g.x - o.x).hypot(g.z - o.z) < 95.0, "{}: Posten am falschen Ziel", m.id);
                }
                for s in &l.bot_spawns {
                    let o = &l.objectives[s.stage];
                    assert!(below(s) || (s.x - o.x).hypot(s.z - o.z) > reserve_gap, "{}: Nachschub auf dem Ziel: {} {}", m.id, s.x, s.z);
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
            for s in l.spawns.iter().chain(&l.bot_base).chain(&l.bot_spawns).chain(&l.guards) {
                assert!(!l.overlaps_at(s.x, s.z, s.y, BODY_HALF), "{}: Punkt in Quader: {} {}", m.id, s.x, s.z);
                assert!(!l.too_deep_at(s.x, s.z, s.y), "{}: Punkt im Wasser: {} {}", m.id, s.x, s.z);
            }
            for v in &l.vehicles {
                // In der MG-Stellung muss der Schütze rundum Platz haben.
                let room = if v.kind == crate::sim::vehicles::KIND_MG { 0.9 } else { 2.4 };
                assert!((v.kind == crate::sim::vehicles::KIND_FLAK) == l.overlaps_at(v.x, v.z, v.floor.unwrap_or(l.height(v.x, v.z)), room), "{}: Fahrzeug in Quader: {} {}", m.id, v.x, v.z);
            }
        }
        assert_eq!(Level::builtin().objectives.len(), 4);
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

    /// Wo Menschen zu Fuß hinkommen: Felder zu je 1 m samt Standhöhe, Sprünge hinab eingeschlossen.
    fn walkable(l: &Level, open: impl Fn(V3) -> bool) -> std::collections::HashSet<(i32, i32, i32)> {
        let key = |p: V3| (p.x.round() as i32, p.z.round() as i32, p.y.round() as i32);
        let mut seen = std::collections::HashSet::new();
        let start = l.spawns[0];
        let mut todo = vec![v3(start.x, start.y, start.z)];
        while let Some(p) = todo.pop() {
            if !open(p) || !seen.insert(key(p)) {
                continue;
            }
            for k in 0..8 {
                let yaw = k as f32 * std::f32::consts::PI / 4.0;
                let (mut q, mut vy) = (p, 0.0);
                for i in 0..60 {
                    // Einmal mit Sprung, sonst bis der Fuß wieder steht.
                    if i >= 8 && vy == 0.0 {
                        break;
                    }
                    (q, vy) = l.step_foot(q, vy, yaw, if i < 8 { BTN_FWD } else { 0 }, 1.0 / 30.0, 1.0, i == 0 && k % 2 == 0);
                }
                todo.push(q);
            }
        }
        seen
    }

    #[test]
    fn the_silo_is_only_reached_along_the_serpentines() {
        let l = Level::named("silo").unwrap();
        let reached = |open: &dyn Fn(V3) -> bool| {
            let seen = walkable(&l, open);
            l.objectives.iter().map(|o| seen.iter().any(|s| (s.0 as f32 - o.x).hypot(s.1 as f32 - o.z) < 2.0 && (s.2 as f32 - l.height(o.x, o.z)).abs() < 1.5)).collect::<Vec<_>>()
        };
        // In den Bunker führen Haupttor, Westtor, Osttor und der Bergpfad übers Dach, jeder für sich.
        let gates = [(-5.0, 5.0), (-28.0, -24.0), (23.0, 26.0), (36.0, 46.0)];
        std::thread::scope(|s| {
            s.spawn(|| assert_eq!(reached(&|_| true), [true; 4]));
            // Wer an einer Kehre nicht vorbeikommt, kommt auch nirgends sonst den Fels hinauf.
            for (x, z, name) in [(-61.0, 51.0, "Westkehre"), (61.0, 25.0, "Ostkehre")] {
                let reached = &reached;
                s.spawn(move || {
                    let got = reached(&|p| (p.x - x).hypot(p.z - z) > 14.0);
                    assert!(got[1..].iter().all(|r| !r), "Abkürzung an {name} vorbei: {got:?}");
                });
            }
            for (a, b) in gates {
                let reached = &reached;
                s.spawn(move || {
                    let got = reached(&|p| !(-35.0..=-31.0).contains(&p.z) || p.x > a - 0.5 && p.x < b + 0.5);
                    assert!(got[2] && got[3], "Weg bei x {a} bis {b} führt nicht zum Leitstand");
                });
            }
        });
        // Rakete samt Spitze unter dem Dach
        assert!(l.height(0.0, -91.0) + 22.8 < 47.0 && l.underground(0.0, -91.0));
    }

    /// Vom Bunkerdach aus sind auf jeder Bahn Stellen einsehbar und andere nicht; an den Kehren steht man geschützt.
    #[test]
    fn the_silo_roof_overlooks_parts_of_the_climb() {
        let l = Level::named("silo").unwrap();
        let posts: Vec<V3> = l.guards.iter().filter(|g| g.lookout).map(|g| v3(g.x, g.y + 1.6, g.z)).collect();
        assert!(posts.len() >= 4 && posts.iter().all(|p| p.y > 49.0), "{posts:?}");
        let seen = |x: f32, z: f32| posts.iter().any(|p| l.line_of_sight(*p, v3(x, l.height(x, z) + 1.25, z)));
        let share = |spots: Vec<(f32, f32)>| spots.iter().filter(|(x, z)| seen(*x, *z)).count() as f32 / spots.len() as f32;
        for z in [37.0, 12.0] {
            let lane = share((-40..=40).step_by(2).flat_map(|x| [-4.0, 0.0, 4.0].map(|dz| (x as f32, z + dz))).collect());
            assert!((0.1..0.7).contains(&lane), "Bahn bei z {z}: {lane}");
        }
        let o = &l.objectives[0];
        let bend = share((0..64).map(|k| (o.x + ((k % 8) as f32 - 3.5) * 2.0, o.z + ((k / 8) as f32 - 3.5) * 2.0)).collect());
        assert!(bend < 0.15, "{}: {bend}", o.name);
        // Am Start trifft niemand, der in der Ostkehre, auf der ersten Bahn oder auf dem Dach steht.
        let mut eyes = posts.clone();
        for x in (-20..=66).step_by(4) {
            for z in (16..=42).step_by(3) {
                let (x, z) = (x as f32, z as f32);
                if !l.too_deep(x, z) && !l.overlaps_block(x, z, BODY_HALF) {
                    eyes.push(v3(x, l.height(x, z) + 1.6, z));
                }
            }
        }
        for s in l.spawns.iter().filter(|s| s.stage == 0) {
            for e in &eyes {
                assert!(!l.line_of_sight(*e, v3(s.x, s.y + 1.6, s.z)), "Start {} {} einsehbar von {e:?}", s.x, s.z);
            }
        }
    }

    /// Trichter liegen frei auf der Straße, und man kommt überall hinein und wieder heraus.
    #[test]
    fn stadt_craters_are_open_and_walkable() {
        let l = Level::named("stadt").unwrap();
        assert!(l.craters.len() >= 10);
        for (i, c) in l.craters.iter().enumerate() {
            let flat = l.terrain(c.x, c.z);
            assert!((l.height(c.x, c.z) - (flat - c.depth)).abs() < 0.001);
            assert_eq!(l.height(c.x + c.reach(), c.z), flat);
            let r = c.reach();
            for b in &l.solids.boxes {
                let near = b.min.x < c.x + r && b.max.x > c.x - r && b.min.z < c.z + r && b.max.z > c.z - r;
                assert!(!near || b.min.y > flat + 2.0, "Trichter {i} liegt unter {b:?}");
            }
            for o in &l.craters[i + 1..] {
                assert!((c.x - o.x).hypot(c.z - o.z) > r + o.reach());
            }
            for k in 0..8 {
                let yaw = k as f32 * std::f32::consts::PI / 4.0;
                let (mut pos, mut vy) = (v3(c.x + yaw.sin() * r, flat, c.z + yaw.cos() * r), 0.0);
                let mut low = flat;
                for _ in 0..90 {
                    (pos, vy) = l.step_foot(pos, vy, yaw, BTN_FWD, 1.0 / 30.0, 0.5, false);
                    low = low.min(pos.y);
                    if (pos.x - c.x).hypot(pos.z - c.z) > r && pos.y == flat && low < flat {
                        break;
                    }
                }
                assert!(low < flat - c.depth * 0.8 && pos.y == flat, "Trichter {i}, Richtung {k}: {pos:?}");
                let across = l.walk_clear(v3(c.x + yaw.sin() * r, flat, c.z + yaw.cos() * r), c.x - yaw.sin() * r, c.z - yaw.cos() * r);
                assert!(across.is_some(), "Trichter {i}: kein Weg für Bots");
            }
        }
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
    fn boats_lie_alongside_the_ships_without_piers() {
        let l = Level::builtin();
        assert!(l.decks.iter().filter(|d| d.z > 100.0).all(|d| d.hull) && l.decks.iter().filter(|d| d.hull).count() == 2, "im Meer nur Schiffe, keine Stege");
        let boats: Vec<Boat> = l.vehicles.iter().filter(|v| v.kind == 0).map(|v| Boat { pos: v3(v.x, 0.0, v.z), yaw: v.yaw }).collect();
        assert_eq!(boats.len(), 3);
        for b in &boats {
            assert!(!l.boat_hits_deck(b), "{b:?} steckt im Schiff");
            let gap = l.decks.iter().filter(|d| d.hull).map(|d| -d.hull_depth(b.pos.x, b.pos.z, Boat::half().0)).fold(f32::MAX, f32::min);
            assert!(gap < 1.5, "{b:?} liegt {gap} m vom Schiff entfernt");
        }
    }

    /// Aus allen Richtungen kommt niemand durch oder unter ein Schiff; an der Bordwand gleitet man entlang.
    #[test]
    fn ship_hulls_stop_swimmers() {
        let l = Level::builtin();
        for d in l.decks.iter().filter(|d| d.hull) {
            for k in 0..48 {
                let yaw = k as f32 * std::f32::consts::TAU / 48.0;
                // Start auf der Gegenseite, Blick zur Mitte; -z ist vorn.
                let (mut pos, mut vy) = (v3(d.x, SWIM_FEET, d.z), 0.0);
                while l.decks.iter().any(|d| d.hull_depth(pos.x, pos.z, 1.0) > 0.0) {
                    pos = v3(pos.x + yaw.sin(), SWIM_FEET, pos.z + yaw.cos());
                }
                for _ in 0..30 * 40 {
                    (pos, vy) = l.step_foot(pos, vy, yaw, BTN_FWD | BTN_SPRINT, 1.0 / 30.0, 1.0, false);
                    if pos.y > SWIM_FEET {
                        // An Bord geht es nur über eine Leiter.
                        assert!(l.decks.iter().any(|d| d.ladder_at(pos.x, pos.z).is_some()), "ohne Leiter aus dem Wasser: {pos:?}");
                        break;
                    }
                    assert!(l.decks.iter().all(|d| d.hull_depth(pos.x, pos.z, BODY_HALF) <= 0.002), "im Rumpf: {pos:?}");
                }
            }
        }
        // Vom Deck gefallen und sofort zurückgelenkt: ins Wasser, nicht in den Rumpf und nicht zurück aufs Deck.
        let (mut pos, mut vy) = (v3(-18.3, 2.8, 200.0), 0.0);
        for i in 0..300 {
            let yaw = if pos.y > 2.0 && i < 20 { -1.0 } else { 1.0 } * std::f32::consts::FRAC_PI_2;
            (pos, vy) = l.step_foot(pos, vy, yaw, BTN_FWD, 1.0 / 30.0, 1.0, false);
        }
        assert!(pos.x > -18.0 && pos.y == SWIM_FEET, "{pos:?}");
    }

    #[test]
    fn swimmers_climb_every_ship_ladder_and_get_down_again() {
        let mut climbed = 0;
        for (m, l) in both_directions() {
            let boats: Vec<Boat> = l.vehicles.iter().filter(|v| v.kind == 0).map(|v| Boat { pos: v3(v.x, l.boat_height(v.x, v.z), v.z), yaw: v.yaw }).collect();
            for d in l.decks.iter().filter(|d| d.hull) {
                for ladder in d.ladders() {
                    for side in [-1.0f32, 1.0] {
                        let (x, z) = d.world(ladder, side * (d.half_width + 2.0));
                        let (ix, iz) = d.world(ladder, 0.0);
                        let inward = (x - ix).atan2(z - iz);
                        // Einmal springen lässt los, auch dicht unter der Deckkante.
                        let (px, pz) = d.world(ladder, side * (d.half_width + SHIP_LADDER_HANG));
                        let mut hang = (v3(px, d.y - 0.05, pz), 0.0);
                        for n in 0..90 {
                            hang = l.step_foot(hang.0, hang.1, inward, 0, 1.0 / 30.0, 1.0, n == 0);
                        }
                        assert!(hang.0.y == SWIM_FEET, "{}: Leiter {ladder} hält trotz Sprung: {:?}", m.id, hang.0);
                        let (mut pos, mut vy) = (v3(x, SWIM_FEET, z), 0.0);
                        let mut go = |pos: &mut V3, yaw: f32, buttons: u8, ticks: usize, end: &dyn Fn(V3) -> bool| {
                            for _ in 0..ticks {
                                let before = pos.y;
                                (*pos, vy) = l.step_foot(*pos, vy, yaw, buttons, 1.0 / 30.0, 1.0, false);
                                *pos = l.push_from_boats(&boats, *pos);
                                assert!((pos.y - before).abs() < 0.1, "{}: gefallen statt geklettert {pos:?}", m.id);
                                if end(*pos) {
                                    return true;
                                }
                            }
                            false
                        };
                        let place = format!("{}: Leiter {ladder} Seite {side}", m.id);
                        let (hx, hz) = d.world(ladder, side * (d.half_width + SHIP_LADDER_HANG));
                        assert!(!boats.iter().any(|b| b.contains(hx, hz, BODY_HALF)), "{place}: ein Boot liegt davor");
                        assert!(!go(&mut pos, inward, BTN_FWD, 60, &|_| false) && pos.y > SWIM_FEET + 0.5 && pos.y < d.y, "{place}: {pos:?}");
                        let hung = pos;
                        go(&mut pos, inward, 0, 30, &|_| false);
                        assert!(pos == hung, "{place}: rutscht ab");
                        assert!(go(&mut pos, inward, BTN_FWD, 150, &|p| d.contains(p.x, p.z, -0.4)), "{place}: nicht an Deck {pos:?}");
                        assert!(pos.y == d.y && !l.overlaps_at(pos.x, pos.z, pos.y, BODY_HALF), "{place}: oben verstellt {pos:?}");
                        assert!(go(&mut pos, inward + std::f32::consts::PI, BTN_FWD, 150, &|p| p.y == SWIM_FEET), "{place}: nicht hinunter {pos:?}");
                        climbed += 1;
                    }
                }
            }
        }
        assert!(climbed > 0);
    }

    #[test]
    fn warships_run_to_a_point_at_the_bow_but_carriers_stay_square() {
        for (m, l) in both_directions() {
            for d in l.decks.iter().filter(|d| d.hull) {
                let at = |u: f32, v: f32| (d.x + u * d.cos - v * d.sin, d.z + u * d.sin + v * d.cos);
                let (bx, bz) = at(d.half_len - 0.5, 0.0);
                let (cx, cz) = at(d.half_len - 0.5, d.half_width - 0.5);
                let (sx, sz) = at(-d.half_len + 0.5, d.half_width - 0.5);
                assert!(d.contains(bx, bz, 0.0) && d.contains(sx, sz, 0.0), "{}: Bugspitze und Heck sind Deck", m.id);
                assert_eq!(d.contains(cx, cz, 0.0), d.bow == 0.0, "{}: Bugecke nur beim Träger", m.id);
                assert_eq!(d.hull_depth(cx, cz, 0.0) > 0.0, d.bow == 0.0, "{}: Rumpf an der Bugecke", m.id);
            }
            let bows: Vec<f32> = l.decks.iter().filter(|d| d.hull).map(|d| d.bow).collect();
            assert!(bows.iter().all(|b| *b >= 0.0), "{}: {bows:?}", m.id);
        }
        assert!(Level::builtin().decks.iter().any(|d| d.bow > 0.0) && Level::builtin().decks.iter().any(|d| d.hull && d.bow == 0.0));
    }

    #[test]
    fn boat_hulls_stop_and_push_people() {
        let l = Level::builtin();
        for turn in 0..8 {
            let boat = Boat { pos: v3(0.0, 0.0, 180.0), yaw: turn as f32 * 0.4 };
            for k in 0..24 {
                let yaw = k as f32 * std::f32::consts::TAU / 24.0;
                let mut pos = v3(yaw.sin() * 6.0, SWIM_FEET, 180.0 + yaw.cos() * 6.0);
                let mut vy = 0.0;
                for _ in 0..200 {
                    (pos, vy) = l.step_foot(pos, vy, yaw, BTN_FWD | BTN_SPRINT, 1.0 / 30.0, 1.0, false);
                    pos = l.push_from_boats(&[boat], pos);
                    assert!(!boat.contains(pos.x, pos.z, BODY_HALF - 0.01), "im Boot: {pos:?}");
                }
            }
        }
        // Ein fahrendes Boot schiebt einen Schwimmer vor sich her.
        let mut boat = Boat { pos: v3(0.0, 0.0, 180.0), yaw: 0.0 };
        let mut pos = v3(0.2, SWIM_FEET, 174.0);
        for _ in 0..60 {
            boat.pos.z -= 13.0 / 30.0;
            pos = l.push_from_boats(&[boat], pos);
            assert!(!boat.contains(pos.x, pos.z, 0.0));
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
        // Vom Strand ins Meer geht es schwimmend weiter, am Träger vorbei; mitten davor ist sein Bug im Weg.
        (x, z) = (-16.0, 130.0);
        let mut feet = l.height(x, z);
        for _ in 0..2400 {
            (x, z) = l.move_infantry(x, z, feet, 0.0, BTN_BACK, 1.0 / 30.0);
            feet = l.footing(x, z, feet);
        }
        assert!(z > 160.0 && feet == SWIM_FEET, "{x} {z} {feet}");
        (x, z) = (-30.0, 170.0);
        for _ in 0..600 {
            (x, z) = l.move_infantry(x, z, feet, 0.0, BTN_BACK, 1.0 / 30.0);
        }
        assert!((z - 185.6).abs() < 0.01, "{x} {z}");
    }

    /// Unter jedem Dach (`roof`) liegt ein Raum mit Ausgang: von der Mitte kommt man zu Fuß ins Freie.
    #[test]
    fn every_roofed_room_has_a_way_out() {
        for (m, l) in both_directions() {
            // Die Dachstreifen der Hangars gehören zu einem Raum, den schon seine Stürze prüfen.
            let shell = |n: usize| l.shells.iter().any(|s| (s.first..s.first + s.cover.len()).contains(&n));
            let panel = |n: usize| l.houses.iter().any(|h| (h.panels.0..h.panels.0 + h.panels.1).contains(&n));
            let whole = l.houses.iter().filter(|h| h.panels.1 > 0).map(|h| &h.roof);
            for r in l.blocks.iter().enumerate().filter(|(n, b)| b.overhead && !shell(*n) && !panel(*n)).map(|(_, b)| b).chain(whole) {
                let (cx, cz) = ((r.min.x + r.max.x) / 2.0, (r.min.z + r.max.z) / 2.0);
                let reach = (r.max.x - r.min.x).max(r.max.z - r.min.z) / 2.0 + 2.0;
                const STEP: f32 = 0.25;
                let n = (reach * 2.0 / STEP) as i32;
                let at = |i: i32, j: i32| (cx - reach + i as f32 * STEP, cz - reach + j as f32 * STEP);
                let free = |i: i32, j: i32| {
                    let (x, z) = at(i, j);
                    !l.overlaps_block(x, z, BODY_HALF)
                };
                let start = (n / 2, n / 2);
                if !free(start.0, start.1) {
                    continue; // massiver Bau mit Vordach, kein Raum
                }
                let mut seen = vec![false; (n * n) as usize];
                let mut todo = vec![start];
                let mut out = false;
                while let Some((i, j)) = todo.pop() {
                    if i < 0 || j < 0 || i >= n || j >= n || seen[(i * n + j) as usize] || !free(i, j) {
                        continue;
                    }
                    seen[(i * n + j) as usize] = true;
                    let (x, z) = at(i, j);
                    if x < r.min.x - 1.0 || x > r.max.x + 1.0 || z < r.min.z - 1.0 || z > r.max.z + 1.0 {
                        out = true;
                        break;
                    }
                    todo.extend([(i + 1, j), (i - 1, j), (i, j + 1), (i, j - 1)]);
                }
                assert!(out, "{}: Raum unter dem Dach bei {cx} {cz} hat keinen Ausgang", m.id);
            }
        }
    }

    #[test]
    fn low_boxes_can_be_vaulted_but_not_walked_through() {
        let row = format!("r{}\n", " 40".repeat(21));
        let text = format!(
            "bounds -20 20 -20 20\ngrid -20 -20 2 21 21\n{}box 0 -5 4 0.5 0.875 3\nbox 8 -5 4 0.5 2 1\nobj 0 0 -15 5 Ziel\nspawn 0 0 10 0\nbotspawn 0 0 -18\nguard 0 0 -15\nrev spawn 0 0 -18 0\n",
            row.repeat(21)
        );
        let l = Level::parse(&text, false).unwrap();
        let run = |x: f32, jump: bool| {
            let (mut pos, mut vy) = (v3(x, 4.0, 0.0), 0.0);
            for _ in 0..90 {
                (pos, vy) = l.step_foot(pos, vy, 0.0, BTN_FWD, 1.0 / 30.0, 1.0, jump);
            }
            pos
        };
        // Gehend hält der Sandsack auf, im Sprung kommt man darüber; die hohe Kiste bleibt im Weg.
        assert!((run(0.0, false).z + 4.35).abs() < 0.01);
        assert!(run(0.0, true).z < -6.0, "{:?}", run(0.0, true));
        assert!((run(8.0, true).z + 4.35).abs() < 0.01);
        // Fahrzeuge und Bots am Boden sehen den Sandsack weiter als Hindernis.
        assert!(l.overlaps_block(0.0, -5.0, 0.4));
    }
}
