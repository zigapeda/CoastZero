//! 2-m-Gitter mit vorberechnetem Distanzfeld je Wachposten.

use std::cmp::Reverse;
use std::collections::BinaryHeap;

use crate::level::Level;

const CELL: f32 = 2.0;
const UNREACHED: u32 = u32::MAX;

pub struct Nav {
    w: usize,
    h: usize,
    xmin: f32,
    zmin: f32,
    fields: Vec<Vec<u32>>,
    berths: Vec<Option<Vec<u32>>>,
    driving: Vec<Vec<u32>>,
}

impl Nav {
    pub fn build(l: &Level) -> Nav {
        let w = ((l.xmax - l.xmin) / CELL) as usize;
        let h = ((l.zmax - l.zmin) / CELL) as usize;
        let mut nav = Nav { w, h, xmin: l.xmin, zmin: l.zmin, fields: vec![], berths: vec![], driving: vec![] };
        let blocked: Vec<bool> = (0..w * h)
            .map(|c| {
                let (x, z) = nav.center(c);
                l.too_deep(x, z) || l.overlaps_block(x, z, 0.6)
            })
            .collect();
        for g in &l.guards {
            nav.fields.push(nav.field(&blocked, nav.cell(g.x, g.z)));
        }
        nav.berths = l.vehicles.iter().map(|v| {
            v.defender.then(|| nav.field(&blocked, nav.cell(v.x, v.z)))
        }).collect();
        if l.vehicles.iter().any(|v| v.defender && v.kind == 1) {
            let blocked: Vec<bool> = (0..w * h).map(|c| {
                let (x, z) = nav.center(c);
                l.footprint_deep(x, z, 2.0) || l.overlaps_block(x, z, 2.25)
            }).collect();
            for o in &l.objectives {
                let nearest = (0..w * h).filter(|c| !blocked[*c]).min_by(|a, b| {
                    let distance = |c| {
                        let (x, z) = nav.center(c);
                        (x - o.x).hypot(z - o.z)
                    };
                    distance(*a).total_cmp(&distance(*b))
                });
                nav.driving.push(nearest.map_or_else(|| vec![UNREACHED; w * h], |goal| nav.field(&blocked, goal)));
            }
        }
        nav
    }

    fn cell(&self, x: f32, z: f32) -> usize {
        let cx = (((x - self.xmin) / CELL) as isize).clamp(0, self.w as isize - 1) as usize;
        let cz = (((z - self.zmin) / CELL) as isize).clamp(0, self.h as isize - 1) as usize;
        cz * self.w + cx
    }

    fn center(&self, c: usize) -> (f32, f32) {
        (self.xmin + ((c % self.w) as f32 + 0.5) * CELL, self.zmin + ((c / self.w) as f32 + 0.5) * CELL)
    }

    /// Nachbarzellen; diagonal nur, wenn beide Kanten frei sind.
    fn neighbours(&self, c: usize, mut f: impl FnMut(usize, u32, usize, usize)) {
        let (x, z) = ((c % self.w) as isize, (c / self.w) as isize);
        for (dx, dz) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)] {
            let (nx, nz) = (x + dx, z + dz);
            if nx < 0 || nz < 0 || nx >= self.w as isize || nz >= self.h as isize {
                continue;
            }
            let n = nz as usize * self.w + nx as usize;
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

    /// Mitte der nächsten Zelle auf dem Weg zum Wachposten `field`.
    pub fn next_step(&self, field: usize, x: f32, z: f32) -> (f32, f32) {
        self.follow(&self.fields[field], x, z)
    }

    pub fn to_berth(&self, vehicle: usize, x: f32, z: f32) -> Option<(f32, f32)> {
        let field = self.berths.get(vehicle)?.as_ref()?;
        self.reachable_or_adjacent(field, x, z).then(|| self.follow(field, x, z))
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

    pub fn reachable(&self, field: usize, x: f32, z: f32) -> bool {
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
                for s in l.bot_spawns.iter().chain(&l.guards) {
                    // Direkt neben Deckung zählt die Nachbarzelle, über die Bots losgehen.
                    let (nx, nz) = nav.next_step(g, s.x, s.z);
                    assert!(nav.reachable(g, nx, nz), "{}: Posten {} {} unerreichbar von {} {}", MAPS[map].id, guard.x, guard.z, s.x, s.z);
                }
            }
        }
    }
}
