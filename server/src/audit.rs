//! Prüft Plätze auf Maps: Schränke an den Zielen und Einstiegspunkte. Genutzt vom Beispiel `spots` und den Tests.

use crate::level::{Level, Locker, Spot, BODY_HALF, LOCKER_SIZE, MAPS};
use crate::math::{v3, V3};
use crate::nav::{Nav, PLAIN};
use crate::rotation::{Stop, Weather};
use crate::sim::{vehicles, Class, Config, World, MAX_SOLDIERS};

/// So weit neben dem Kreis des Ziels darf man noch stehen.
const BESIDE: f32 = 4.0;
/// So weit vom Ziel darf ein Schrank stehen, wenn er unter einem Dach steht.
const INDOORS: f32 = 65.0;
/// Freier Platz vor den Türen, gemessen ab der Mitte.
const APRON: [f32; 4] = [0.75, 1.1, 1.6, 2.1];

/// Mitte und Ecken des Grundrisses, etwas eingerückt.
fn corners(l: &Locker) -> [(f32, f32); 5] {
    let across = l.yaw.sin().abs() >= 0.7;
    let (w, d) = if across { (LOCKER_SIZE.1, LOCKER_SIZE.0) } else { (LOCKER_SIZE.0, LOCKER_SIZE.1) };
    let (w, d) = (w / 2.0 - 0.03, d / 2.0 - 0.03);
    [(0.0, 0.0), (-w, -d), (w, -d), (-w, d), (w, d)].map(|(x, z)| (l.pos.x + x, l.pos.z + z))
}

/// Was gegen diesen Platz spricht. `l` und `nav` sind die Map ohne den Schrank, `l.pos.y` ist gesetzt.
pub fn locker_faults(l: &Level, nav: &Nav, k: &Locker) -> Vec<&'static str> {
    let mut out = vec![];
    let o = &l.objectives[k.goal];
    let (fx, fz) = k.front();
    let front = v3(fx, k.pos.y, fz);
    // In einem Gebäude darf er weiter weg stehen, im Hauptquartier überall.
    let indoors = l.raycast(v3(fx, k.pos.y + 0.5, fz), v3(0.0, 1.0, 0.0), 40.0) < 40.0;
    let far = (fx - o.x).hypot(fz - o.z);
    if k.hq.is_none() && !(indoors && far < INDOORS) && (far > o.radius + BESIDE || !l.at_goal_height(o, front)) {
        out.push("zu weit vom Ziel");
    }
    let c = corners(k);
    let (min, max) = (v3(c[1].0, k.pos.y + 0.1, c[1].1), v3(c[4].0, k.pos.y + LOCKER_SIZE.2 - 0.03, c[4].1));
    if l.blocks.iter().chain(&l.solids.boxes).any(|b| b.min.x < max.x && b.max.x > min.x && b.min.y < max.y && b.max.y > min.y && b.min.z < max.z && b.max.z > min.z) {
        out.push("steckt in einem Bauteil");
    }
    if c.iter().any(|(x, z)| (l.raycast(v3(*x, k.pos.y + 0.4, *z), v3(0.0, -1.0, 0.0), 2.0) - 0.4).abs() > 0.15) {
        out.push("steht nicht eben auf dem Boden");
    }
    let (s, t) = k.yaw.sin_cos();
    if APRON.iter().any(|d| {
        let (x, z) = (k.pos.x - s * d, k.pos.z - t * d);
        let y = l.floor_at(x, z, k.pos.y);
        l.overlaps_at(x, z, y, if *d < 1.0 { 0.3 } else { BODY_HALF }) || (y - k.pos.y).abs() > 0.45 || l.cramped(v3(x, y, z))
    }) {
        out.push("davor ist kein Platz");
    }
    // Auf Schiffen haben die Bots kein Wegenetz.
    let aboard = l.decks.iter().any(|d| d.contains(fx, fz, 0.0));
    if !aboard && (!nav.on_net(front) || nav.node(front).is_none() || !(0..l.objectives.len()).any(|f| nav.reachable(f, nav.node(front).map_or(front, |n| nav.place(n))))) {
        out.push("nicht zu Fuß erreichbar");
    }
    let near = |x: f32, z: f32, y: f32, gap: f32| (x - k.pos.x).hypot(z - k.pos.z) < gap && (y - k.pos.y).abs() < 2.0;
    if l.guards.iter().chain(&l.spawns).chain(&l.bot_base).chain(&l.bot_spawns).chain(&l.ally_spawns).any(|p| near(p.x, p.z, p.y, 1.1)) {
        out.push("steht auf einem Posten oder Startplatz");
    }
    // Sonst besteigt die Benutzen-Taste das Fahrzeug, statt den Schrank zu öffnen.
    if l.vehicles.iter().any(|v| (v.x - fx).hypot(v.z - fz) < vehicles::spec(v.kind).radius + 3.0) {
        out.push("zu nah an einem Fahrzeug");
    }
    // Der Fahnenmast steht genau in der Mitte des Ziels.
    if near(o.x, o.z, k.pos.y, 1.5) {
        out.push("steht an der Fahne");
    }
    out
}

/// Was die Rückseite deckt.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Back {
    Open,
    /// Nur unten, etwa Sandsäcke
    Low,
    /// Wand, die gesprengt werden kann
    Frail,
    Firm,
}

pub fn backing(l: &Level, k: &Locker) -> Back {
    let (s, t) = k.yaw.sin_cos();
    let mut frail = false;
    for h in [0.4, 1.5] {
        for side in [-0.4, 0.4] {
            let from = v3(k.pos.x + s * 0.2 + t * side, k.pos.y + h, k.pos.z + t * 0.2 - s * side);
            let d = l.raycast(from, v3(s, 0.0, t), 0.6);
            if d >= 0.4 {
                return if h > 1.0 { Back::Low } else { Back::Open };
            }
            let hit = from.add(v3(s, 0.0, t).scale(d + 0.02));
            frail |= l.walls.iter().any(|w| !w.frame && inside(&w.standing, hit));
        }
    }
    if frail { Back::Frail } else { Back::Firm }
}

fn inside(b: &crate::level::Block, p: V3) -> bool {
    p.x >= b.min.x && p.x <= b.max.x && p.y >= b.min.y && p.y <= b.max.y && p.z >= b.min.z && p.z <= b.max.z
}

/// Anteil der begehbaren Punkte zwischen `from` und `to` Metern, die auf diese Stelle sehen, und der nächste davon.
pub fn exposure(l: &Level, spots: &[V3], stands: &[V3], from: f32, to: f32) -> (f32, f32) {
    let (mut all, mut seen, mut nearest) = (0u32, 0u32, f32::INFINITY);
    for q in stands {
        let near = spots.iter().map(|p| p.sub(*q).len_xz()).fold(f32::INFINITY, f32::min);
        if near < from || near > to {
            continue;
        }
        all += 1;
        let eye = q.add(v3(0.0, 1.6, 0.0));
        if spots.iter().any(|p| p.sub(*q).len_xz() <= to && l.line_of_sight(eye, p.add(v3(0.0, 1.2, 0.0)))) {
            seen += 1;
            nearest = nearest.min(near);
        }
    }
    (seen as f32 / all.max(1) as f32, nearest)
}

pub fn at(s: &Spot) -> V3 {
    v3(s.x, s.y, s.z)
}

/// Höchstens so viel der Umgebung darf einen Einstiegsplatz an der Basis sehen.
pub const SHELTERED: f32 = 0.02;
/// Auf den Trägern vor Küste und Insel stehen keine Container neben dem Turm: Vom Rand der Map und vom Vulkan sieht man
/// schräg dahinter, das ist so gewollt. Gegner zählen dort deshalb nur innerhalb von `WATCH`.
const OPEN_CARRIERS: [&str; 3] = ["coast", "insel", "insel_konzept"];
const OPEN_CARRIER: f32 = 0.12;
/// Aus dieser Entfernung zählt ein Blick auf die Basis.
const WATCH: std::ops::Range<f32> = 30.0..250.0;
/// So weit von der Mitte der Basis gilt jemand als draußen.
const AWAY: f32 = 32.0;

/// Wie geschützt eine Basis ist, wenn ein ganzes volles Spiel (MAX_SOLDIERS) auf einmal dort einsteigt.
pub struct Shelter {
    /// Je Platz der Anteil der begehbaren Stellen außerhalb der Sperrzone, die ihn sehen; der offenste zuerst.
    pub places: Vec<(V3, f32)>,
    /// Posten der Ziele und Startplätze der Gegner mit Sicht auf mindestens einen Platz.
    pub watchers: Vec<V3>,
    /// Engstelle, durch die jeder hinausmuss; keine heißt: Es gibt mindestens zwei Ausgänge.
    pub choke: Option<V3>,
    /// An Deck gibt es keine Ausgänge zu prüfen.
    pub afloat: bool,
    /// So viel der Umgebung darf einen Platz sehen.
    pub limit: f32,
}

impl Shelter {
    pub fn worst(&self) -> f32 {
        self.places.first().map_or(1.0, |p| p.1)
    }

    pub fn faults(&self) -> Vec<String> {
        let mut out = vec![];
        let open: Vec<_> = self.places.iter().filter(|p| p.1 > self.limit).collect();
        if !open.is_empty() {
            let (p, share) = open[0];
            out.push(format!("{} von {} Plätzen zu offen, am meisten ({:.0}, {:.0}) mit {:.1} %", open.len(), self.places.len(), p.x, p.z, 100.0 * share));
        }
        if !self.watchers.is_empty() {
            out.push(format!("Gegner sehen hinein von {}", self.watchers.iter().map(|p| format!("({:.0}, {:.0})", p.x, p.z)).collect::<Vec<_>>().join(" ")));
        }
        if let Some(p) = self.choke {
            out.push(format!("nur ein Ausgang, Engstelle bei ({:.0}, {:.0})", p.x, p.z));
        }
        out
    }
}

/// `map` ist der Index in `MAPS`, `team` 0 oder 1.
pub fn shelter(map: usize, back: bool, team: u8) -> Shelter {
    let stop = Stop { map, back, both: false, night: false, weather: Weather::Clear };
    let mut w = World::new(Config { players: MAX_SOLDIERS, bots: false, rotation: vec![stop], ..Config::default() });
    let ids: Vec<u8> = (0..MAX_SOLDIERS).filter_map(|_| w.add_human_to("x", Class::Rifle, team)).collect();
    w.soldiers.iter_mut().for_each(|s| s.alive = false);
    // Der Kreuzer ist eine eigene Wahl beim Einstieg, die Basis ist der Träger.
    let base: Vec<Spot> = w.level.base(team).iter().copied().filter(|p| !p.second_base).collect();
    for id in &ids {
        let i = w.index_of(*id).unwrap();
        w.spawn_at(i, base.clone());
    }
    let (l, nav) = (&w.level, &w.nav);
    let spots: Vec<V3> = ids.iter().map(|id| w.soldiers[w.index_of(*id).unwrap()].pos).collect();
    let mid = spots.iter().fold(v3(0.0, 0.0, 0.0), |a, p| a.add(*p)).scale(1.0 / spots.len() as f32);
    let sees = |from: V3, p: V3| l.line_of_sight(from.add(v3(0.0, 1.6, 0.0)), p.add(v3(0.0, 1.2, 0.0)));
    let zone = l.hqs.iter().find(|h| h.team == team);
    let eyes: Vec<V3> = (0..nav.nodes()).map(|n| nav.place(n))
        .filter(|p| WATCH.contains(&p.sub(mid).len_xz()) && !zone.is_some_and(|h| h.contains(p.x, p.z)))
        .filter(|p| (0..l.objectives.len()).any(|f| nav.reachable(f, *p))).collect();
    let eyes: Vec<V3> = eyes.iter().copied().step_by(eyes.len().div_ceil(1500).max(1)).collect();
    let mut places: Vec<(V3, f32)> = spots.iter().map(|p| (*p, eyes.iter().filter(|e| sees(**e, *p)).count() as f32 / eyes.len().max(1) as f32)).collect();
    places.sort_by(|a, b| b.1.total_cmp(&a.1));
    let afloat = spots.iter().any(|p| l.decks.iter().any(|d| d.hull && d.contains(p.x, p.z, 0.0)));
    let open = afloat && OPEN_CARRIERS.contains(&MAPS[map].id);
    let limit = if open { OPEN_CARRIER } else { SHELTERED };
    let watchers = l.guards.iter().chain(l.base(1 - team)).map(at)
        .filter(|e| !open || e.sub(mid).len_xz() < WATCH.end)
        .filter(|e| spots.iter().any(|p| sees(*e, *p))).collect();
    Shelter { places, watchers, choke: if afloat { None } else { choke(l, &spots, mid) }, afloat, limit }
}

/// Stelle, deren Sperrung mit 3 m Radius alle in der Basis einschlösse.
fn choke(l: &Level, spots: &[V3], mid: V3) -> Option<V3> {
    let near = |a: V3, b: V3, r: f32| a.sub(b).len_xz() < r;
    // Kürzester Weg nach draußen auf einem Raster von einem Meter, an `shut` vorbei
    let way = |shut: Option<V3>| -> Option<Vec<V3>> {
        let free = |p: V3| !shut.is_some_and(|s| near(s, p, 3.0));
        let key = |p: V3| (p.x.round() as i32, p.z.round() as i32);
        let mut from = std::collections::HashMap::new();
        let mut todo: std::collections::VecDeque<V3> = spots.iter().copied().filter(|p| free(*p)).collect();
        todo.iter().for_each(|p| { from.insert(key(*p), None); });
        while let Some(p) = todo.pop_front() {
            if p.sub(mid).len_xz() > AWAY {
                let mut path = vec![p];
                while let Some(Some(q)) = from.get(&key(path[path.len() - 1])) {
                    path.push(*q);
                }
                return Some(path);
            }
            for (dx, dz) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let k = (key(p).0 + dx, key(p).1 + dz);
                if from.contains_key(&k) {
                    continue;
                }
                let (x, z) = (k.0 as f32, k.1 as f32);
                if let Some(y) = l.walk_clear(p, x, z).filter(|y| free(v3(x, *y, z)) && !l.too_deep_at(x, z, *y)) {
                    from.insert(k, Some(p));
                    todo.push_back(v3(x, y, z));
                }
            }
        }
        None
    };
    let Some(path) = way(None) else { return Some(mid) };
    path.into_iter().step_by(2).find(|p| way(Some(*p)).is_none())
}

/// Fußweg in Metern von der Basis jeder Seite bis an den Rand jedes Zielkreises, im Mittel über die Startplätze.
/// Erst alle Ziele für Team 1, dann für Team 2; NAN ohne Weg.
pub fn ways(l: &Level, nav: &Nav) -> [Vec<f32>; 2] {
    let plain = vec![PLAIN; nav.nodes()];
    [0, 1].map(|team| {
        let routes: Vec<_> = l.base(team).iter().filter_map(|s| nav.node(at(s))).map(|n| nav.route(n, &plain, &[])).collect();
        l.objectives.iter().map(|o| {
            let near = l.guards.iter().filter(|g| (g.x - o.x).hypot(g.z - o.z) < o.radius + 12.0);
            let mut ring: Vec<usize> = near.flat_map(|g| nav.around(v3(o.x, at(g).y, o.z), o.radius)).collect();
            ring.sort_unstable();
            ring.dedup();
            let left = |r| ring.iter().filter_map(|n| nav.route_left(r, nav.place(*n))).min_by(f32::total_cmp);
            let mut all: Vec<f32> = routes.iter().filter_map(left).collect();
            all.sort_by(f32::total_cmp);
            all.get(all.len() / 2).copied().unwrap_or(f32::NAN)
        }).collect()
    })
}
