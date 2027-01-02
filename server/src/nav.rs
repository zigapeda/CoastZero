//! 2-m-Gitter mit vorberechnetem Distanzfeld je Wachposten. Maps mit Etagen bekommen stattdessen ein Gitter,
//! in dem jede Zelle mehrere Böden übereinander haben kann: 1 m fein, auf großen Maps (`WIDE`) auch 2 m.

use std::cmp::Reverse;
use std::collections::{BinaryHeap, HashMap, HashSet, VecDeque};

use crate::level::{Block, Level, BODY_HALF, STEP_UP};
use crate::math::{v3, V3};

const CELL: f32 = 2.0;
const UNREACHED: u32 = u32::MAX;
/// Ab dieser Fläche (m²) hat auch das Wegenetz über Etagen 2-m-Zellen: Türen und Treppen sind dort breit gebaut.
const WIDE: f32 = 200_000.0;
/// Höher ist kein begehbarer Hang zwischen zwei Zellen, sondern die Kante einer Brücke.
const LEDGE: f32 = 2.5;

pub struct Nav {
    w: usize,
    h: usize,
    xmin: f32,
    zmin: f32,
    fields: Vec<Vec<u32>>,
    floors: Option<Floors>,
    berths: Vec<Option<Vec<u32>>>,
    driving: Vec<Vec<u32>>,
    /// Bodenhöhe je Zelle; auf Maps mit Etagen nur, wenn Bots dort Panzer fahren
    heights: Vec<f32>,
    /// Zu Fuß gesperrte Zellen, leer auf Maps mit Etagen
    blocked: Vec<bool>,
    /// Durchgänge in gesprengten Wänden, die nicht in der Zellmitte liegen: Zelle und Stelle zum Durchgehen.
    gaps: HashMap<usize, (f32, f32)>,
    /// Schritte von und zu solchen Durchgängen, bei denen noch etwas im Weg steht.
    severed: HashSet<(usize, usize)>,
    /// Zielpunkte der Distanzfelder: erst die Posten, dahinter die Fahrzeuge.
    goals: Vec<Option<V3>>,
    /// Öffnungen, die noch nicht in allen Distanzfeldern stehen.
    news: VecDeque<News>,
    /// Seit dem Laden sind Wände gefallen.
    pub altered: bool,
}

/// Eine frische Öffnung und das nächste Distanzfeld, das sie noch nicht kennt.
struct News {
    nodes: Vec<usize>,
    /// Es fielen auch Standplätze weg: Dann hilft nur neu rechnen.
    full: bool,
    next: usize,
}

/// So viele Distanzfelder lernen je Tick eine neue Öffnung kennen.
const LEARN_PER_TICK: usize = 6;

/// Weg eines Trupps zu einem frei gewählten Punkt, auch auf Umwegen.
pub struct Route {
    /// Bewertete Kosten bis zum Ziel; ihnen folgt man abwärts.
    cost: Vec<u32>,
    /// Wahre Länge desselben Wegs.
    length: Vec<u32>,
}

/// Übliches Gewicht einer Zelle für `Nav::route`; das Doppelte macht sie doppelt so weit.
pub const PLAIN: u32 = 4;

/// Wegenetz über Etagen: Knoten sind Standplätze, Kanten sind mit der Fußbewegung geprüft.
struct Floors {
    /// Kantenlänge einer Zelle
    cell: f32,
    w: i32,
    h: i32,
    xmin: f32,
    zmin: f32,
    nodes: Vec<V3>,
    /// Knoten je Zelle
    cells: Vec<Vec<u32>>,
    /// (Nachbar, Kosten)
    edges: Vec<Vec<(u32, u32)>>,
}

impl Floors {
    fn build(l: &Level) -> Floors {
        let cell = if (l.xmax - l.xmin) * (l.zmax - l.zmin) > WIDE { CELL } else { 1.0 };
        let (w, h) = (((l.xmax - l.xmin) / cell) as i32, ((l.zmax - l.zmin) / cell) as i32);
        let mut f = Floors { cell, w, h, xmin: l.xmin, zmin: l.zmin, nodes: vec![], cells: vec![vec![]; (w * h) as usize], edges: vec![] };
        for c in 0..(w * h) {
            let (x, z) = f.middle(c);
            for y in l.floors_at(x, z) {
                f.cells[c as usize].push(f.nodes.len() as u32);
                f.nodes.push(v3(x, y, z));
            }
        }
        f.edges = vec![vec![]; f.nodes.len()];
        for c in 0..(w * h) {
            for (dx, dz, cost) in [(1, 0, 10), (0, 1, 10), (1, 1, 14), (-1, 1, 14)] {
                let Some(n) = f.cell(c % w + dx, c / w + dz) else { continue };
                f.connect(l, c as usize, n, cost);
            }
        }
        f
    }

    /// Verbindet die Standplätze zweier Nachbarzellen, zwischen denen man gehen kann.
    fn connect(&mut self, l: &Level, c: usize, n: usize, cost: u32) {
        for a in self.cells[c].clone() {
            let from = self.nodes[a as usize];
            for b in self.cells[n].clone() {
                let to = self.nodes[b as usize];
                // Steiler als eine Treppe geht es zu Fuß nicht.
                if (to.y - from.y).abs() > 1.5 || self.edges[a as usize].iter().any(|e| e.0 == b)
                    || !l.walk_clear(from, to.x, to.z).is_some_and(|y| (y - to.y).abs() < 0.01) {
                    continue;
                }
                self.edges[a as usize].push((b, cost));
                self.edges[b as usize].push((a, cost));
            }
        }
    }

    fn middle(&self, c: i32) -> (f32, f32) {
        (self.xmin + ((c % self.w) as f32 + 0.5) * self.cell, self.zmin + ((c / self.w) as f32 + 0.5) * self.cell)
    }

    /// Spalte und Zeile der Zelle, in der (x, z) liegt.
    fn index(&self, x: f32, z: f32) -> (i32, i32) {
        (((x - self.xmin) / self.cell).floor() as i32, ((z - self.zmin) / self.cell).floor() as i32)
    }

    fn cell(&self, cx: i32, cz: i32) -> Option<usize> {
        (cx >= 0 && cz >= 0 && cx < self.w && cz < self.h).then(|| (cz * self.w + cx) as usize)
    }

    /// Nächster Standplatz auf derselben Etage, notfalls in einer Nachbarzelle.
    fn nearest(&self, p: V3) -> Option<usize> {
        let (cx, cz) = self.index(p.x, p.z);
        let dist = |k: &u32| {
            let d = self.nodes[*k as usize].sub(p);
            d.len_xz() + d.y.abs() * 3.0
        };
        let around = (-1..=1).flat_map(|dz| (-1..=1).map(move |dx| (dx, dz)));
        around
            .filter_map(|(dx, dz)| self.cell(cx + dx, cz + dz))
            .flat_map(|c| self.cells[c].iter())
            .min_by(|a, b| dist(a).total_cmp(&dist(b)))
            .map(|k| *k as usize)
    }

    /// Nimmt die Lücken auf, die `gone` hinterlässt: (betroffene Knoten, sind Standplätze weggefallen).
    fn open(&mut self, l: &Level, gone: &[Block]) -> (Vec<usize>, bool) {
        let mut area: Vec<i32> = vec![];
        for b in gone {
            let ((x0, z0), (x1, z1)) = (self.index(b.min.x - 1.0, b.min.z - 1.0), self.index(b.max.x + 1.0, b.max.z + 1.0));
            area.extend((z0..=z1).flat_map(|z| (x0..=x1).map(move |x| (x, z))).filter_map(|(x, z)| self.cell(x, z)).map(|c| c as i32));
        }
        area.sort_unstable();
        area.dedup();
        let mut lost = false;
        for &c in &area {
            let (x, z) = self.middle(c);
            let floors = l.floors_at(x, z);
            for n in self.cells[c as usize].clone() {
                if !floors.iter().any(|y| (y - self.nodes[n as usize].y).abs() < 0.01) {
                    lost = true;
                    self.cells[c as usize].retain(|k| *k != n);
                    for (m, _) in std::mem::take(&mut self.edges[n as usize]) {
                        self.edges[m as usize].retain(|e| e.0 != n);
                    }
                }
            }
            for y in floors {
                if !self.cells[c as usize].iter().any(|n| (self.nodes[*n as usize].y - y).abs() < 0.01) {
                    self.cells[c as usize].push(self.nodes.len() as u32);
                    self.nodes.push(v3(x, y, z));
                    self.edges.push(vec![]);
                }
            }
        }
        for &c in &area {
            for (dx, dz, cost) in [(1, 0, 10), (0, 1, 10), (1, 1, 14), (-1, 1, 14), (-1, 0, 10), (0, -1, 10), (-1, -1, 14), (1, -1, 14)] {
                if let Some(n) = self.cell(c % self.w + dx, c / self.w + dz) {
                    self.connect(l, c as usize, n, cost);
                }
            }
        }
        (area.iter().flat_map(|c| self.cells[*c as usize].iter().map(|n| *n as usize)).collect(), lost)
    }

    fn field(&self, goal: V3) -> Vec<u32> {
        let mut dist = vec![UNREACHED; self.nodes.len()];
        let Some(goal) = self.nearest(goal) else { return dist };
        let mut heap = BinaryHeap::new();
        dist[goal] = 0;
        heap.push(Reverse((0u32, goal)));
        while let Some(Reverse((d, c))) = heap.pop() {
            if d > dist[c] {
                continue;
            }
            for (n, cost) in &self.edges[c] {
                let (n, nd) = (*n as usize, d + cost);
                if nd < dist[n] {
                    dist[n] = nd;
                    heap.push(Reverse((nd, n)));
                }
            }
        }
        dist
    }

    fn next_step(&self, field: &[u32], p: V3) -> V3 {
        let Some(here) = self.nearest(p) else { return p };
        // Erst auf den eigenen Standplatz, dann weiter: so schneidet niemand Türrahmen.
        let at = self.nodes[here];
        if at.sub(p).len_xz() > 0.75 * self.cell {
            return at;
        }
        let best = self.edges[here].iter().map(|e| e.0 as usize).filter(|n| field[*n] < field[here]).min_by_key(|n| field[*n]);
        best.map_or(at, |n| self.nodes[n])
    }
}

/// An Deck eines schräg liegenden Trägers halten Bots so viel Abstand zur Kante: Die Zellen liegen dort als Treppe an der Bordwand,
/// und der Weg von einer zur nächsten führte sonst über Bord.
const EDGE: f32 = 1.0;

/// Wohin Bots für ein Fahrzeug gehen: zu ihm selbst, für ein Boot neben einem Schiff an die Deckkante davor, für einen Kreuzer an dessen Steuer.
fn berth(l: &Level, v: &crate::level::VehicleSpot) -> Option<V3> {
    use crate::sim::vehicles::{KIND_BOAT, KIND_CRUISER};
    if for_bots(v) {
        return Some(v3(v.x, v.floor.unwrap_or(l.height(v.x, v.z)), v.z));
    }
    if v.kind == KIND_CRUISER {
        // Zum Steuerstand an Deck
        let (at, s, c) = (crate::sim::vehicles::CRUISER_HELM, v.yaw.sin(), v.yaw.cos());
        let (x, z) = (v.x + c * at.x + s * at.z, v.z - s * at.x + c * at.z);
        return Some(v3(x, l.height(x, z), z));
    }
    if v.kind != KIND_BOAT {
        return None;
    }
    // Zellenmitten im 2-m-Gitter an Deck
    let cells = (-4..=4).flat_map(|a| (-4..=4).map(move |b| (a as f32, b as f32))).map(|(a, b)| {
        (l.xmin + (((v.x - l.xmin) / CELL).floor() + a + 0.5) * CELL, l.zmin + (((v.z - l.zmin) / CELL).floor() + b + 0.5) * CELL)
    });
    cells.filter(|(x, z)| l.decks.iter().any(|d| d.hull && d.contains(*x, *z, if d.bow == 0.0 && d.slanted() { -EDGE } else { -0.1 })) && !l.overlaps_block(*x, *z, 0.6))
        .min_by(|a, b| (a.0 - v.x).hypot(a.1 - v.z).total_cmp(&(b.0 - v.x).hypot(b.1 - v.z)))
        .map(|(x, z)| v3(x, l.height(x, z), z))
}

/// Kommt das Fahrzeug je für Bots in Frage?
fn for_bots(v: &crate::level::VehicleSpot) -> bool {
    use crate::sim::vehicles::{KIND_BOAT, KIND_CRUISER};
    !matches!(v.kind, KIND_BOAT | KIND_CRUISER)
}

impl Nav {
    pub fn build(l: &Level) -> Nav {
        let w = ((l.xmax - l.xmin) / CELL) as usize;
        let h = ((l.zmax - l.zmin) / CELL) as usize;
        let mut nav = Nav { w, h, xmin: l.xmin, zmin: l.zmin, fields: vec![], berths: vec![], driving: vec![], heights: vec![], floors: None,
            blocked: vec![], gaps: HashMap::new(), severed: HashSet::new(), goals: vec![], news: VecDeque::new(), altered: false };
        nav.goals = l.guards.iter().map(|g| Some(v3(g.x, g.y, g.z)))
            .chain(l.vehicles.iter().map(|v| berth(l, v))).collect();
        if !l.solids.boxes.is_empty() {
            let floors = Floors::build(l);
            nav.fields = l.guards.iter().map(|g| floors.field(v3(g.x, g.y, g.z))).collect();
            nav.berths = l.vehicles.iter().map(|v| for_bots(v).then(|| floors.field(v3(v.x, v.floor.unwrap_or(l.height(v.x, v.z)), v.z)))).collect();
            nav.floors = Some(floors);
            nav.plan_drives(l);
            return nav;
        }
        nav.heights = nav.surface(l);
        let blocked: Vec<bool> = (0..w * h)
            .map(|c| {
                let (x, z) = nav.center(c);
                l.too_deep(x, z) || l.steep_cell(x, z) || l.overlaps_block(x, z, 0.6) || l.near_vault(x, z, 1.0)
                    || l.decks.iter().any(|d| d.hull && d.bow == 0.0 && d.slanted() && d.contains(x, z, 0.0) && !d.contains(x, z, -EDGE))
            })
            .collect();
        for g in &l.guards {
            nav.fields.push(nav.field(&blocked, nav.cell(g.x, g.z)));
        }
        nav.blocked = blocked.clone();
        nav.berths = l.vehicles.iter().map(|v| {
            berth(l, v).map(|p| nav.field(&blocked, nav.cell(p.x, p.z)))
        }).collect();
        nav.plan_drives(l);
        nav
    }

    fn surface(&self, l: &Level) -> Vec<f32> {
        (0..self.w * self.h).map(|c| self.center(c)).map(|(x, z)| l.height(x, z)).collect()
    }

    /// Fahrwege der Bot-Panzer zu jedem Ziel, auch auf Maps mit Etagen immer am Boden im 2-m-Gitter.
    fn plan_drives(&mut self, l: &Level) {
        if !l.vehicles.iter().any(|v| v.kind == 1) {
            return;
        }
        if self.heights.is_empty() {
            self.heights = self.surface(l);
        }
        let cells = self.w * self.h;
        // Feste Geschütze am Boden halten Panzer auf; Platz für den Panzer in jeder Richtung außer genau diagonal.
        let guns: Vec<(f32, f32, f32)> = l.vehicles.iter()
            .filter(|v| crate::sim::vehicles::fixed_gun(v.kind) && v.floor.is_none_or(|y| y < l.height(v.x, v.z) + 2.0))
            .map(|v| (v.x, v.z, crate::level::footprint_parts(v.kind)[0][2] + 2.6)).collect();
        let blocked: Vec<bool> = (0..cells).map(|c| {
            let (x, z) = self.center(c);
            guns.iter().any(|g| (x - g.0).abs() < g.2 && (z - g.1).abs() < g.2) || l.footprint_deep(x, z, 2.0) || l.footprint_ledge(x, z, 2.0) || l.overlaps_block(x, z, 2.25)
        }).collect();
        // Am Ziel endet der Weg auf Land, das die Panzer von ihrem Platz aus erreichen, nicht etwa im Rumpf eines Schiffs.
        let mut reach = vec![false; cells];
        for v in l.vehicles.iter().filter(|v| v.kind == 1) {
            let from = self.field(&blocked, self.cell(v.x, v.z));
            from.iter().zip(&mut reach).for_each(|(d, r)| *r |= *d != UNREACHED);
        }
        for o in &l.objectives {
            let distance = |c: usize| {
                let (x, z) = self.center(c);
                (x - o.x).hypot(z - o.z)
            };
            let nearest = (0..cells).filter(|c| !blocked[*c] && reach[*c]).min_by(|a, b| distance(*a).total_cmp(&distance(*b)));
            let field = nearest.map_or_else(|| vec![UNREACHED; cells], |goal| self.field(&blocked, goal));
            self.driving.push(field);
        }
    }

    fn cell(&self, x: f32, z: f32) -> usize {
        let cx = (((x - self.xmin) / CELL) as isize).clamp(0, self.w as isize - 1) as usize;
        let cz = (((z - self.zmin) / CELL) as isize).clamp(0, self.h as isize - 1) as usize;
        cz * self.w + cx
    }

    /// Wo man in dieser Zelle steht: in ihrer Mitte oder im Durchgang einer gesprengten Wand.
    fn center(&self, c: usize) -> (f32, f32) {
        self.gaps.get(&c).copied().unwrap_or_else(|| self.middle(c))
    }

    fn middle(&self, c: usize) -> (f32, f32) {
        (self.xmin + ((c % self.w) as f32 + 0.5) * CELL, self.zmin + ((c / self.w) as f32 + 0.5) * CELL)
    }

    /// Nachbarzellen; diagonal nur, wenn beide Kanten frei sind. Über einen Brückenrand führt kein Weg.
    fn neighbours(&self, c: usize, mut f: impl FnMut(usize, u32, usize, usize)) {
        let (x, z) = ((c % self.w) as isize, (c / self.w) as isize);
        for (dx, dz) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)] {
            let (nx, nz) = (x + dx, z + dz);
            if nx < 0 || nz < 0 || nx >= self.w as isize || nz >= self.h as isize {
                continue;
            }
            let n = nz as usize * self.w + nx as usize;
            if (self.heights[n] - self.heights[c]).abs() > LEDGE || !self.severed.is_empty() && self.severed.contains(&(c, n)) {
                continue;
            }
            if dx != 0 && dz != 0 {
                let (a, b) = (z as usize * self.w + nx as usize, nz as usize * self.w + x as usize);
                // Liegt eine Ecke auf anderer Höhe, führt von dort ein anderer Weg weiter, und wer sie streift, pendelt.
                let level = |k: usize| (self.heights[k] - self.heights[c]).abs().max((self.heights[k] - self.heights[n]).abs()) <= LEDGE;
                if level(a) && level(b) {
                    f(n, 14, a, b);
                }
            } else {
                // Gerade Schritte haben keine Ecken zu prüfen.
                f(n, 10, n, n);
            }
        }
    }

    fn field(&self, blocked: &[bool], goal: usize) -> Vec<u32> {
        let mut dist = vec![UNREACHED; self.w * self.h];
        let mut heap = BinaryHeap::new();
        dist[goal] = 0;
        heap.push(Reverse((0u32, goal)));
        while let Some(Reverse((d, c))) = heap.pop() {
            if d > dist[c] {
                continue;
            }
            self.neighbours(c, |n, cost, a, b| {
                if blocked[n] || blocked[a] || blocked[b] {
                    return;
                }
                let nd = d + cost;
                if nd < dist[n] {
                    dist[n] = nd;
                    heap.push(Reverse((nd, n)));
                }
            });
        }
        dist
    }

    /// Alle Schritte von einem Knoten aus, (Nachbar, Kosten).
    fn links(&self, c: usize, mut f: impl FnMut(usize, u32)) {
        if let Some(floors) = &self.floors {
            return floors.edges[c].iter().for_each(|(n, cost)| f(*n as usize, *cost));
        }
        self.neighbours(c, |n, cost, a, b| {
            if !(self.blocked[n] || self.blocked[a] || self.blocked[b]) {
                f(n, cost);
            }
        });
    }

    pub fn nodes(&self) -> usize {
        self.size()
    }

    fn size(&self) -> usize {
        self.floors.as_ref().map_or(self.w * self.h, |f| f.nodes.len())
    }

    /// Nimmt gefallene Wände ins Wegenetz auf. Die Distanzfelder lernen sie erst nach und nach, siehe `learn`.
    pub fn open(&mut self, l: &Level, gone: &[Block]) {
        if gone.is_empty() {
            return;
        }
        self.altered = true;
        if let Some(floors) = &mut self.floors {
            let (nodes, full) = floors.open(l, gone);
            let size = floors.nodes.len();
            for f in self.fields.iter_mut().chain(self.berths.iter_mut().flatten()) {
                f.resize(size, UNREACHED);
            }
            self.news.push_back(News { nodes, full, next: 0 });
            return;
        }
        let mut nodes = vec![];
        for b in gone {
            let (from, to) = (self.cell(b.min.x - 1.0, b.min.z - 1.0), self.cell(b.max.x + 1.0, b.max.z + 1.0));
            for cz in from / self.w..=to / self.w {
                for cx in from % self.w..=to % self.w {
                    let c = cz * self.w + cx;
                    if self.blocked[c] && self.unblock(l, c) {
                        nodes.push(c);
                    }
                }
            }
        }
        for &c in &nodes {
            let mut shut = vec![];
            self.neighbours(c, |n, _, _, _| {
                if (self.gaps.contains_key(&c) || self.gaps.contains_key(&n)) && !self.passable(l, c, n) {
                    shut.push(n);
                }
            });
            self.severed.extend(shut.iter().flat_map(|n| [(c, *n), (*n, c)]));
        }
        if !nodes.is_empty() {
            self.news.push_back(News { nodes, full: false, next: 0 });
        }
    }

    /// Gibt eine Zelle frei, wenn man jetzt in ihr stehen kann, notfalls neben der Mitte.
    fn unblock(&mut self, l: &Level, c: usize) -> bool {
        let (x, z) = self.middle(c);
        let closed = |x: f32, z: f32, half: f32, vault: f32| l.too_deep(x, z) || l.steep_cell(x, z) || l.overlaps_block(x, z, half) || l.near_vault(x, z, vault);
        if !closed(x, z, 0.6, 1.0) {
            self.blocked[c] = false;
            return true;
        }
        let mut spots: Vec<(f32, f32)> = (-3..=3).flat_map(|a| (-3..=3).map(move |b| (a as f32 * 0.3, b as f32 * 0.3))).collect();
        spots.sort_by(|a, b| a.0.hypot(a.1).total_cmp(&b.0.hypot(b.1)));
        let Some((dx, dz)) = spots.into_iter().find(|(dx, dz)| !closed(x + dx, z + dz, BODY_HALF + 0.1, BODY_HALF + 0.1)) else { return false };
        self.gaps.insert(c, (x + dx, z + dz));
        self.blocked[c] = false;
        true
    }

    fn passable(&self, l: &Level, a: usize, b: usize) -> bool {
        let ((ax, az), (bx, bz)) = (self.center(a), self.center(b));
        let n = ((bx - ax).hypot(bz - az) / 0.2).ceil().max(1.0);
        (0..=n as usize).all(|k| {
            let t = k as f32 / n;
            !l.overlaps_block(ax + (bx - ax) * t, az + (bz - az) * t, BODY_HALF)
        })
    }

    /// Trägt neue Öffnungen in die nächsten Distanzfelder ein, je Tick nur in wenige.
    pub fn learn(&mut self) {
        for _ in 0..LEARN_PER_TICK {
            let Some(news) = self.news.front_mut() else { return };
            let k = news.next;
            news.next += 1;
            if k >= self.goals.len() {
                self.news.pop_front();
                continue;
            }
            let Some(goal) = self.goals[k] else { continue };
            let guards = self.fields.len();
            let slot = |nav: &mut Nav| std::mem::take(if k < guards { &mut nav.fields[k] } else { nav.berths[k - guards].as_mut().unwrap() });
            let mut field = slot(self);
            let news = &self.news[0];
            if let (true, Some(floors)) = (news.full, &self.floors) {
                field = floors.field(goal);
            } else {
                self.improve(&mut field, &news.nodes);
            }
            let full = news.full;
            *(if k < guards { &mut self.fields[k] } else { self.berths[k - guards].as_mut().unwrap() }) = field;
            if full {
                return; // ganze Felder sind teuer, davon nur eines je Tick
            }
        }
    }

    /// Verkürzt ein Distanzfeld um alles, was über die neuen Knoten jetzt näher liegt.
    fn improve(&self, field: &mut [u32], nodes: &[usize]) {
        let mut seeds = nodes.to_vec();
        for &n in nodes {
            self.links(n, |m, _| seeds.push(m));
        }
        seeds.sort_unstable();
        seeds.dedup();
        let mut heap = BinaryHeap::new();
        for c in seeds {
            let mut best = field[c];
            self.links(c, |n, cost| best = best.min(field[n].saturating_add(cost)));
            if best < field[c] {
                field[c] = best;
            }
            if best != UNREACHED {
                heap.push(Reverse((best, c)));
            }
        }
        while let Some(Reverse((d, c))) = heap.pop() {
            if d > field[c] {
                continue;
            }
            self.links(c, |n, cost| {
                if d + cost < field[n] {
                    field[n] = d + cost;
                    heap.push(Reverse((d + cost, n)));
                }
            });
        }
    }

    /// Knoten, auf dem jemand hier steht; direkt neben Deckung der nächste freie.
    pub fn node(&self, p: V3) -> Option<usize> {
        if let Some(floors) = &self.floors {
            return floors.nearest(p);
        }
        let c = self.cell(p.x, p.z);
        let mut found = (!self.blocked[c]).then_some(c);
        if found.is_none() {
            self.neighbours(c, |n, _, _, _| found = found.or((!self.blocked[n]).then_some(n)));
        }
        found
    }

    pub fn place(&self, node: usize) -> V3 {
        if let Some(floors) = &self.floors {
            return floors.nodes[node];
        }
        let (x, z) = self.center(node);
        v3(x, self.heights[node], z)
    }

    fn metres(&self, d: u32) -> f32 {
        d as f32 / 10.0 * self.floors.as_ref().map_or(CELL, |f| f.cell)
    }

    /// Alle Knoten mit ihrem Fußweg zum Posten `field` in Metern, sofern er in `range` liegt.
    pub fn ring(&self, field: usize, range: std::ops::Range<f32>) -> Vec<(usize, f32)> {
        self.fields[field].iter().enumerate().filter(|(_, d)| **d != UNREACHED).map(|(n, d)| (n, self.metres(*d))).filter(|(_, d)| range.contains(d)).collect()
    }

    /// Knoten im Umkreis von `r` Metern, auf Etagen nur die etwa auf derselben Höhe.
    pub fn around(&self, p: V3, r: f32) -> Vec<usize> {
        let near = |n: &usize| {
            let d = self.place(*n).sub(p);
            d.len_xz() <= r && d.y.abs() < 2.5
        };
        if let Some(f) = &self.floors {
            let ((cx, cz), k) = (f.index(p.x, p.z), (r / f.cell).ceil() as i32);
            return (-k..=k).flat_map(|dz| (-k..=k).map(move |dx| (dx, dz))).filter_map(|(dx, dz)| f.cell(cx + dx, cz + dz))
                .flat_map(|c| f.cells[c].iter().map(|n| *n as usize)).filter(near).collect();
        }
        let (from, to) = (self.cell(p.x - r, p.z - r), self.cell(p.x + r, p.z + r));
        (from / self.w..=to / self.w).flat_map(|z| (from % self.w..=to % self.w).map(move |x| (x, z))).map(|(x, z)| z * self.w + x).filter(near).collect()
    }

    /// Bester Weg zu `goal`, wenn jede Zelle so schwer zählt wie in `weights` (`PLAIN` ist normal).
    /// Gerechnet wird nur, bis alle `starts` angebunden sind, und ein Stück darüber hinaus.
    pub fn route(&self, goal: usize, weights: &[u32], starts: &[usize]) -> Route {
        let mut route = Route { cost: vec![UNREACHED; self.size()], length: vec![UNREACHED; self.size()] };
        let mut heap = BinaryHeap::new();
        let mut open: Vec<usize> = starts.to_vec();
        let mut stop = u32::MAX;
        (route.cost[goal], route.length[goal]) = (0, 0);
        heap.push(Reverse((0u32, goal)));
        while let Some(Reverse((d, c))) = heap.pop() {
            if d > stop {
                break;
            }
            if d > route.cost[c] {
                continue;
            }
            if !open.is_empty() {
                open.retain(|s| *s != c);
                if open.is_empty() {
                    stop = d + 150 * PLAIN;
                }
            }
            let length = route.length[c];
            self.links(c, |n, step| {
                let nd = d + step * weights[n];
                if nd < route.cost[n] {
                    (route.cost[n], route.length[n]) = (nd, length + step);
                    heap.push(Reverse((nd, n)));
                }
            });
        }
        route
    }

    /// Wie `next_step`, aber auf dem Weg des Trupps.
    pub fn route_step(&self, route: &Route, p: V3) -> V3 {
        if let Some(floors) = &self.floors {
            return floors.next_step(&route.cost, p);
        }
        self.follow_from(&route.cost, p)
    }

    /// Restlicher Weg auf der Route in Metern; None abseits davon.
    pub fn route_left(&self, route: &Route, p: V3) -> Option<f32> {
        self.node(p).map(|n| route.length[n]).filter(|d| *d != UNREACHED).map(|d| self.metres(d))
    }

    /// Die Knoten der Route von `from` bis zum Ziel.
    pub fn trail(&self, route: &Route, from: usize) -> Vec<usize> {
        self.descend(&route.cost, from)
    }

    /// Der übliche, kürzeste Weg zum Posten `field`.
    pub fn usual_way(&self, field: usize, from: usize) -> Vec<usize> {
        self.descend(&self.fields[field], from)
    }

    fn descend(&self, field: &[u32], from: usize) -> Vec<usize> {
        let mut way = vec![from];
        loop {
            let c = way[way.len() - 1];
            let mut next = c;
            self.links(c, |n, _| next = if field[n] < field[next] { n } else { next });
            if next == c {
                return way;
            }
            way.push(next);
        }
    }

    /// Fallen Wände, wachsen auf Maps mit Etagen die Knoten; laufende Routen kennen die neuen nicht.
    pub fn fit(&self, route: &mut Route) {
        route.cost.resize(self.size(), UNREACHED);
        route.length.resize(self.size(), UNREACHED);
    }

    /// Mitte der nächsten Zelle auf dem Weg zum Wachposten `field`. Die Höhe stimmt nur auf
    /// Maps mit Etagen, sonst bleibt sie unverändert.
    pub fn next_step(&self, field: usize, p: V3) -> V3 {
        if let Some(floors) = &self.floors {
            return floors.next_step(&self.fields[field], p);
        }
        self.follow_from(&self.fields[field], p)
    }

    /// Führt von hier ein Weg weiter? In Fensteröffnungen etwa kann man stehen, aber kein Bot käme weg.
    pub fn has_node(&self, p: V3) -> bool {
        self.floors.as_ref().is_none_or(|f| {
            let (cx, cz) = f.index(p.x, p.z);
            let cell = f.cell(cx, cz);
            cell.is_some_and(|c| f.cells[c].iter().any(|n| (f.nodes[*n as usize].y - p.y).abs() < STEP_UP))
        })
    }

    /// Nächster Schritt zum Fahrzeug; die Höhe gilt wie bei `next_step`.
    pub fn to_berth(&self, vehicle: usize, p: V3) -> Option<V3> {
        let field = self.berths.get(vehicle)?.as_ref()?;
        if let Some(floors) = &self.floors {
            return (field[floors.nearest(p)?] != UNREACHED).then(|| floors.next_step(field, p));
        }
        // Am Bug eines Schiffs liegt die Mitte der eigenen Zelle womöglich schon über dem Wasser, siehe `follow_from`.
        let here = self.cell(p.x, p.z);
        let next = self.follow_from(field, p);
        (field[here] != UNREACHED || (next.x, next.z) != self.center(here)).then_some(next)
    }

    pub fn drive_to(&self, objective: usize, x: f32, z: f32) -> Option<(f32, f32)> {
        let field = self.driving.get(objective)?;
        let here = self.cell(x, z);
        self.reachable_or_adjacent(field, here).then(|| self.follow(field, here))
    }

    /// Steht der Panzer schon am Ende seines Fahrwegs? Näher kommt er an ein verbautes Ziel nicht heran.
    pub fn drive_done(&self, objective: usize, x: f32, z: f32) -> bool {
        self.driving.get(objective).is_some_and(|field| field[self.cell(x, z)] <= 14)
    }

    fn reachable_or_adjacent(&self, f: &[u32], here: usize) -> bool {
        let mut reachable = f[here] != UNREACHED;
        self.neighbours(here, |n, _, _, _| reachable |= f[n] != UNREACHED);
        reachable
    }

    /// Wie `follow` für jemanden, der bei `p` steht. Am Rand einer Brücke liegt die Mitte seiner Zelle womöglich über dem Fluss
    /// und alle Nachbarn höher als sie: Dann geht es zurück auf die nächste Zelle in seiner eigenen Höhe.
    fn follow_from(&self, f: &[u32], p: V3) -> V3 {
        let here = self.cell(p.x, p.z);
        let (cx, cz) = ((here % self.w) as isize, (here / self.w) as isize);
        let mut at = self.follow(f, here);
        if f[here] == UNREACHED && at == self.center(here) {
            let near = (-1..=1).flat_map(|dz| (-1..=1).map(move |dx| (cx + dx, cz + dz)))
                .filter(|(x, z)| *x >= 0 && *z >= 0 && *x < self.w as isize && *z < self.h as isize)
                .map(|(x, z)| z as usize * self.w + x as usize)
                .filter(|n| f[*n] != UNREACHED && (self.heights[*n] - p.y).abs() <= LEDGE)
                .map(|n| (self.center(n), f[n] as f32 / 10.0 * CELL));
            // Der restliche Weg zählt mit: Die nächste Zelle allein kann hinter einem Aufbau an Deck liegen.
            let total = |((x, z), left): ((f32, f32), f32)| (x - p.x).hypot(z - p.z) + left;
            at = near.min_by(|a, b| total(*a).total_cmp(&total(*b))).map_or(at, |n| n.0);
        }
        v3(at.0, p.y, at.1)
    }

    fn follow(&self, f: &[u32], here: usize) -> (f32, f32) {
        let mut best = here;
        let mut best_d = f[here];
        self.neighbours(here, |n, _, a, b| {
            // Aus einer blockierten Zelle heraus zählt jeder erreichbare Nachbar.
            let open = best_d == UNREACHED || (f[a] != UNREACHED && f[b] != UNREACHED);
            if f[n] < best_d && open {
                best = n;
                best_d = f[n];
            }
        });
        self.center(best)
    }

    /// Steht hier jemand auf dem Wegenetz? Simse und Trümmerkanten ohne Rückweg gehören nicht dazu.
    pub fn on_net(&self, p: V3) -> bool {
        self.floors.as_ref().is_none_or(|f| f.nearest(p).is_some_and(|n| (f.nodes[n].y - p.y).abs() < 1.0))
    }

    /// Länge des Fußwegs in Metern zum Wachposten `field`; None ohne Weg.
    pub fn distance(&self, field: usize, p: V3) -> Option<f32> {
        let f = &self.fields[field];
        if let Some(floors) = &self.floors {
            return floors.nearest(p).map(|n| f[n]).filter(|d| *d != UNREACHED).map(|d| self.metres(d));
        }
        // Direkt neben Deckung zählt die Nachbarzelle.
        let here = self.cell(p.x, p.z);
        let mut best = f[here];
        if best == UNREACHED {
            self.neighbours(here, |n, _, _, _| best = best.min(f[n]));
        }
        (best != UNREACHED).then(|| best as f32 / 10.0 * CELL)
    }

    pub fn reachable(&self, field: usize, p: V3) -> bool {
        if let Some(floors) = &self.floors {
            return floors.nearest(p).is_some_and(|n| self.fields[field][n] != UNREACHED);
        }
        self.fields[field][self.cell(p.x, p.z)] != UNREACHED
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::level::MAPS;

    #[test]
    fn every_bot_spawn_reaches_its_guard_posts() {
        for (map, reversed) in (0..MAPS.len()).flat_map(|map| [(map, false), (map, true)]) {
            let l = Level::load(map, reversed);
            let nav = Nav::build(&l);
            for (g, guard) in l.guards.iter().enumerate() {
                // Bei freier Reihenfolge ist jeder Weg zwischen allen Orten möglich.
                for s in l.bot_spawns.iter().chain(&l.guards).chain(l.bot_base.iter().filter(|_| l.mode == crate::level::Mode::Battle)) {
                    // Direkt neben Deckung zählt die Nachbarzelle, über die Bots losgehen.
                    let next = nav.next_step(g, v3(s.x, s.y, s.z));
                    assert!(nav.reachable(g, next), "{}: Posten {} {} unerreichbar von {} {}", MAPS[map].id, guard.x, guard.z, s.x, s.z);
                }
            }
        }
    }

    /// Am Ende des Hafens soll es viele Wege geben: Jeder Aufgang ist für sich offen, nicht nur einer für alle.
    #[test]
    fn many_ways_lead_onto_the_freighter_and_up_to_its_bridge() {
        for reversed in [false, true] {
            let l = Level::named("hafen").map(|_| Level::load(MAPS.iter().position(|m| m.id == "hafen").unwrap(), reversed)).unwrap();
            let nav = Nav::build(&l);
            let floors = nav.floors.as_ref().unwrap();
            // (Name, von, nach, höchstens so viele Meter Fußweg)
            let ways = [
                ("Landgang West", v3(-43.0, 3.0, -58.5), v3(-50.0, 6.0, -64.5), 20.0),
                ("Landgang Mitte", v3(-5.0, 3.0, -58.5), v3(2.0, 6.0, -64.5), 20.0),
                ("Landgang Ost", v3(37.0, 3.0, -58.5), v3(44.0, 6.0, -64.5), 20.0),
                ("Pforte Maschinenraum", v3(-74.5, 3.0, -56.5), v3(-74.5, 3.25, -67.5), 14.0),
                ("Pforte Laderaum", v3(-31.5, 3.0, -56.5), v3(-31.5, 3.25, -67.5), 14.0),
                ("Laderaum 2 zum Maschinenraum", v3(20.0, 1.0, -91.0), v3(-58.0, 1.0, -91.0), 95.0),
                ("Maschinenraum zum Achterdeck", v3(-88.5, 1.0, -76.5), v3(-88.5, 6.0, -86.0), 13.0),
                ("Maschinenraum in den Aufbau", v3(-76.5, 3.25, -91.5), v3(-82.5, 6.0, -91.5), 9.0),
                ("Laderaum 1 an Deck", v3(-33.5, 1.0, -77.5), v3(-43.0, 6.0, -77.5), 13.0),
                ("Laderaum 2 an Deck", v3(10.5, 1.0, -81.5), v3(20.5, 6.0, -81.5), 14.0),
                ("Treppenhaus Süd", v3(-82.0, 6.0, -71.0), v3(-82.0, 9.25, -78.0), 10.0),
                ("Treppenhaus Nord", v3(-68.0, 6.0, -91.5), v3(-68.0, 9.25, -84.0), 11.0),
                ("Treppenhaus Süd zur Brücke", v3(-82.0, 9.25, -91.5), v3(-82.0, 12.5, -84.0), 11.0),
                ("Treppenhaus Nord zur Brücke", v3(-68.0, 9.25, -70.5), v3(-68.0, 12.5, -78.0), 11.0),
                ("Außentreppe achtern", v3(-85.5, 6.0, -93.5), v3(-85.5, 9.25, -87.0), 10.0),
                ("Außentreppe zur Nock", v3(-85.5, 9.25, -75.0), v3(-85.5, 12.5, -67.5), 11.0),
                ("Außentreppe vorn", v3(-64.5, 6.0, -65.5), v3(-64.5, 9.25, -72.5), 10.0),
                ("Containerdächer", v3(-43.5, 6.0, -79.5), v3(-64.5, 9.25, -81.0), 30.0),
            ];
            let goal = l.guards.iter().find(|g| g.stage == 4 && g.y == 12.5).unwrap();
            let up = floors.field(v3(goal.x, goal.y, goal.z));
            for (name, from, to, most) in ways {
                let at = floors.nearest(from).filter(|n| floors.nodes[*n].sub(from).len() < 1.5).unwrap_or_else(|| panic!("{name}: kein Stand bei {from:?}"));
                assert!(floors.nearest(to).is_some_and(|n| floors.nodes[n].sub(to).len() < 1.5), "{name}: kein Stand bei {to:?}");
                let way = floors.field(to)[at];
                assert!(way != UNREACHED && way as f32 / 10.0 <= most, "{name}: Weg {} m", way / 10);
                assert_ne!(up[at], UNREACHED, "{name}: von hier führt nichts auf die Brücke");
            }
            // Wasser ist kein Weg.
            assert!(floors.nodes.iter().all(|n| n.y > crate::level::DEEP));
        }
    }
}
