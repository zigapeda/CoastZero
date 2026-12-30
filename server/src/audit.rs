//! Prüft Plätze auf Maps: Schränke an den Zielen und Einstiegspunkte. Genutzt vom Beispiel `spots` und den Tests.

use crate::level::{Level, Locker, Spot, BODY_HALF, LOCKER_SIZE};
use crate::math::{v3, V3};
use crate::nav::Nav;
use crate::sim::vehicles;

/// So weit neben dem Kreis des Ziels darf man noch stehen.
const BESIDE: f32 = 4.0;
/// So weit vom Ziel darf ein Schrank stehen, wenn er unter einem Dach steht.
const INDOORS: f32 = 65.0;
/// Freier Platz vor den Türen, gemessen ab der Mitte.
const APRON: [f32; 4] = [0.75, 1.1, 1.6, 2.1];

/// Mitte und Ecken des Grundrisses, etwas eingerückt.
fn corners(l: &Locker) -> [(f32, f32); 5] {
    let across = l.yaw.sin().abs() > 0.5;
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
