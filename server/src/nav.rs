//! 2-m-Gitter mit vorberechnetem Distanzfeld je Wachposten. Maps mit Etagen bekommen
//! stattdessen ein 1-m-Gitter, in dem jede Zelle mehrere Böden übereinander haben kann.

use std::cmp::Reverse;
use std::collections::BinaryHeap;

use crate::level::{Level, STEP_UP};
use crate::math::{v3, V3};

const CELL: f32 = 2.0;
const UNREACHED: u32 = u32::MAX;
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
}

/// Wegenetz über Etagen: Knoten sind Standplätze, Kanten sind mit der Fußbewegung geprüft.
struct Floors {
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
        let (w, h) = ((l.xmax - l.xmin) as i32, (l.zmax - l.zmin) as i32);
        let mut f = Floors { w, h, xmin: l.xmin, zmin: l.zmin, nodes: vec![], cells: vec![vec![]; (w * h) as usize], edges: vec![] };
        for c in 0..(w * h) {
            let (x, z) = (l.xmin + (c % w) as f32 + 0.5, l.zmin + (c / w) as f32 + 0.5);
            for y in l.floors_at(x, z) {
                f.cells[c as usize].push(f.nodes.len() as u32);
                f.nodes.push(v3(x, y, z));
            }
        }
        f.edges = vec![vec![]; f.nodes.len()];
        for c in 0..(w * h) {
            for (dx, dz, cost) in [(1, 0, 10), (0, 1, 10), (1, 1, 14), (-1, 1, 14)] {
                let Some(n) = f.cell(c % w + dx, c / w + dz) else { continue };
                for a in f.cells[c as usize].clone() {
                    let from = f.nodes[a as usize];
                    for b in f.cells[n].clone() {
                        let to = f.nodes[b as usize];
                        // Steiler als eine Treppe geht es zu Fuß nicht.
                        if (to.y - from.y).abs() > 1.5 || !l.walk_clear(from, to.x, to.z).is_some_and(|y| (y - to.y).abs() < 0.01) {
                            continue;
                        }
                        f.edges[a as usize].push((b, cost));
                        f.edges[b as usize].push((a, cost));
                    }
                }
            }
        }
        f
    }

    fn cell(&self, cx: i32, cz: i32) -> Option<usize> {
        (cx >= 0 && cz >= 0 && cx < self.w && cz < self.h).then(|| (cz * self.w + cx) as usize)
    }

    /// Nächster Standplatz auf derselben Etage, notfalls in einer Nachbarzelle.
    fn nearest(&self, p: V3) -> Option<usize> {
        let (cx, cz) = ((p.x - self.xmin).floor() as i32, (p.z - self.zmin).floor() as i32);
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
        if at.sub(p).len_xz() > 0.75 {
            return at;
        }
        let best = self.edges[here].iter().map(|e| e.0 as usize).filter(|n| field[*n] < field[here]).min_by_key(|n| field[*n]);
        best.map_or(at, |n| self.nodes[n])
    }
}

/// Kommt das Fahrzeug je für Bots in Frage?
fn for_bots(v: &crate::level::VehicleSpot) -> bool {
    use crate::sim::vehicles::{KIND_BOAT, KIND_CRUISER};
    !matches!(v.kind, KIND_BOAT | KIND_CRUISER) && (v.defender || v.holder.is_some() || v.needs.is_some())
}

impl Nav {
    pub fn build(l: &Level) -> Nav {
        let w = ((l.xmax - l.xmin) / CELL) as usize;
        let h = ((l.zmax - l.zmin) / CELL) as usize;
        let mut nav = Nav { w, h, xmin: l.xmin, zmin: l.zmin, fields: vec![], berths: vec![], driving: vec![], heights: vec![], floors: None };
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
            })
            .collect();
        for g in &l.guards {
            nav.fields.push(nav.field(&blocked, nav.cell(g.x, g.z)));
        }
        nav.berths = l.vehicles.iter().map(|v| {
            for_bots(v).then(|| nav.field(&blocked, nav.cell(v.x, v.z)))
        }).collect();
        nav.plan_drives(l);
        nav
    }

    fn surface(&self, l: &Level) -> Vec<f32> {
        (0..self.w * self.h).map(|c| self.center(c)).map(|(x, z)| l.height(x, z)).collect()
    }

    /// Fahrwege der Bot-Panzer zu jedem Ziel, auch auf Maps mit Etagen immer am Boden im 2-m-Gitter.
    fn plan_drives(&mut self, l: &Level) {
        if !l.vehicles.iter().any(|v| v.defender && v.kind == 1) {
            return;
        }
        if self.heights.is_empty() {
            self.heights = self.surface(l);
        }
        let cells = self.w * self.h;
        let blocked: Vec<bool> = (0..cells).map(|c| {
            let (x, z) = self.center(c);
            l.footprint_deep(x, z, 2.0) || l.footprint_ledge(x, z, 2.0) || l.overlaps_block(x, z, 2.25)
        }).collect();
        // Am Ziel endet der Weg auf Land, das die Panzer von ihrem Platz aus erreichen, nicht etwa im Rumpf eines Schiffs.
        let mut reach = vec![false; cells];
        for v in l.vehicles.iter().filter(|v| v.defender && v.kind == 1) {
            let from = self.field(&blocked, self.cell(v.x, v.z));
            from.iter().zip(&mut reach).for_each(|(d, r)| *r |= *d != UNREACHED);
        }
        for o in &l.objectives {
            let distance = |c: usize| {
                let (x, z) = self.center(c);
                (x - o.x).hypot(z - o.z)
            };
            let nearest = (0..cells).filter(|c| !blocked[*c] && (self.floors.is_none() || reach[*c])).min_by(|a, b| distance(*a).total_cmp(&distance(*b)));
            let field = nearest.map_or_else(|| vec![UNREACHED; cells], |goal| self.field(&blocked, goal));
            self.driving.push(field);
        }
    }

    fn cell(&self, x: f32, z: f32) -> usize {
        let cx = (((x - self.xmin) / CELL) as isize).clamp(0, self.w as isize - 1) as usize;
        let cz = (((z - self.zmin) / CELL) as isize).clamp(0, self.h as isize - 1) as usize;
        cz * self.w + cx
    }

    fn center(&self, c: usize) -> (f32, f32) {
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
            if (self.heights[n] - self.heights[c]).abs() > LEDGE {
                continue;
            }
            if dx != 0 && dz != 0 {
                f(n, 14, z as usize * self.w + nx as usize, nz as usize * self.w + x as usize);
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

    /// Mitte der nächsten Zelle auf dem Weg zum Wachposten `field`. Die Höhe stimmt nur auf
    /// Maps mit Etagen, sonst bleibt sie unverändert.
    pub fn next_step(&self, field: usize, p: V3) -> V3 {
        if let Some(floors) = &self.floors {
            return floors.next_step(&self.fields[field], p);
        }
        let (x, z) = self.follow(&self.fields[field], p.x, p.z);
        v3(x, p.y, z)
    }

    /// Führt von hier ein Weg weiter? In Fensteröffnungen etwa kann man stehen, aber kein Bot käme weg.
    pub fn has_node(&self, p: V3) -> bool {
        self.floors.as_ref().is_none_or(|f| {
            let cell = f.cell((p.x - f.xmin).floor() as i32, (p.z - f.zmin).floor() as i32);
            cell.is_some_and(|c| f.cells[c].iter().any(|n| (f.nodes[*n as usize].y - p.y).abs() < STEP_UP))
        })
    }

    /// Nächster Schritt zum Fahrzeug; die Höhe gilt wie bei `next_step`.
    pub fn to_berth(&self, vehicle: usize, p: V3) -> Option<V3> {
        let field = self.berths.get(vehicle)?.as_ref()?;
        if let Some(floors) = &self.floors {
            return (field[floors.nearest(p)?] != UNREACHED).then(|| floors.next_step(field, p));
        }
        self.reachable_or_adjacent(field, p.x, p.z).then(|| {
            let (x, z) = self.follow(field, p.x, p.z);
            v3(x, p.y, z)
        })
    }

    pub fn drive_to(&self, objective: usize, x: f32, z: f32) -> Option<(f32, f32)> {
        let field = self.driving.get(objective)?;
        self.reachable_or_adjacent(field, x, z).then(|| self.follow(field, x, z))
    }

    fn reachable_or_adjacent(&self, f: &[u32], x: f32, z: f32) -> bool {
        let here = self.cell(x, z);
        let mut reachable = f[here] != UNREACHED;
        self.neighbours(here, |n, _, _, _| reachable |= f[n] != UNREACHED);
        reachable
    }

    fn follow(&self, f: &[u32], x: f32, z: f32) -> (f32, f32) {
        let here = self.cell(x, z);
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
            return floors.nearest(p).map(|n| f[n]).filter(|d| *d != UNREACHED).map(|d| d as f32 / 10.0);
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
        let (x, z) = (p.x, p.z);
        self.fields[field][self.cell(x, z)] != UNREACHED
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
