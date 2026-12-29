//! Angriffspläne der Sturmtrupps: von vorn, über die Flanke, in den Rücken oder aus dem Hinterhalt.
//! Jeder Plan hat einen Sammelpunkt vor dem Ziel und einen eigenen Weg dorthin, der volle Stellen meidet.
//! Erst vom Sammelpunkt aus stürmt der Trupp auf dem kürzesten Weg, siehe `goals`.

use super::goals::Goal;
use super::*;
use crate::nav::{Route, PLAIN};

/// Fußweg vom Sammelpunkt zum Ziel.
const ENTRY: std::ops::Range<f32> = 24.0..36.0;
/// Wer näher am Ziel aufbricht, geht ohne Plan los.
const TOO_CLOSE: f32 = 46.0;
/// So viele Bots in `CROWD_RADIUS` machen eine Stelle voll; andere Trupps meiden sie dann.
pub const CROWD: usize = 6;
const CROWD_RADIUS: f32 = 8.0;
/// Wie viel weiter eine volle Stelle zählt. Endlich, damit an einem einzigen Übergang niemand für immer festsitzt.
const TABOO: u32 = 14;
/// So weit voraus achtet ein Trupp auf volle Stellen, und so lange bleibt er dann bei seinem neuen Weg.
const LOOK_AHEAD: f32 = 45.0;
const REPLAN: f32 = 8.0;
/// Auf Schleichwegen beachten Bots Gegner nur aus der Nähe, solange niemand auf sie schießt.
const SNEAK_VIEW: f32 = 28.0;
const AMBUSH_VIEW: f32 = 16.0;
/// So lange lauert ein Trupp höchstens, bis andere das Ziel angreifen.
const AMBUSH_WAIT: f32 = 16.0;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Style {
    /// Frontalangriff auf dem üblichen Weg, sofern dort noch Platz ist.
    Front,
    /// Von der Seite.
    Flank,
    /// In den Rücken, auch wenn das ein weiter Umweg ist.
    Rear,
    /// Seitlich in Deckung lauern, bis das Ziel anderswo angegriffen wird.
    Ambush,
}

pub struct Plan {
    pub team: u8,
    pub squad: u32,
    pub goal: usize,
    pub style: Style,
    /// Posten im Ziel, zu dem die Fußwege gemessen werden.
    gate: usize,
    /// Knoten des Sammelpunkts, sobald er gewählt ist.
    entry: Option<usize>,
    route: Option<Route>,
    /// Knoten des Wegs, den andere Trupps meiden.
    way: Vec<usize>,
    /// Neu zu rechnen; bis dahin gilt der alte Weg.
    stale: bool,
    checked: f32,
    /// Ab hier gilt der Umweg als gescheitert, und der Trupp stürmt direkt.
    pub limit: f32,
}

impl World {
    /// Der Plan, dem dieser Bot noch folgt: bis zum Sturm.
    pub fn plan_of(&self, i: usize) -> Option<&Plan> {
        let b = self.soldiers[i].bot.as_ref()?;
        let Goal::Capture(k) = b.goal else { return None };
        if b.storm || b.rally {
            return None;
        }
        self.plans.iter().find(|p| p.squad == b.squad && p.goal == k)
    }

    /// Nächster Schritt zum Auftrag: auf dem Weg des Trupps, sonst auf dem kürzesten.
    pub fn way_on(&self, i: usize) -> V3 {
        let (pos, guard) = (self.soldiers[i].pos, self.soldiers[i].bot.as_ref().unwrap().spot.0);
        match self.plan_of(i).and_then(|p| p.route.as_ref()).filter(|r| self.nav.route_left(r, pos).is_some()) {
            Some(route) => self.nav.route_step(route, pos),
            None => self.nav.next_step(guard, pos),
        }
    }

    /// Restlicher Weg zum Sammelpunkt; None, solange der Weg nicht feststeht oder der Bot abseits davon ist.
    pub fn way_left(&self, i: usize) -> Option<f32> {
        self.nav.route_left(self.plan_of(i)?.route.as_ref()?, self.soldiers[i].pos)
    }

    /// So weit sieht ein Bot, der gerade schleicht oder lauert.
    pub fn sneaks(&self, i: usize) -> Option<f32> {
        let b = self.soldiers[i].bot.as_ref()?;
        let plan = self.plan_of(i).filter(|p| p.style != Style::Front && b.startled <= 0.0)?;
        Some(if plan.style == Style::Ambush && b.arrived { AMBUSH_VIEW } else { SNEAK_VIEW })
    }

    /// Lauert der Trupp noch? Los geht es, wenn andere das Ziel stürmen, er entdeckt ist oder die Zeit um ist.
    pub fn lurks(&self, squad: &[usize], k: usize) -> bool {
        let Some(plan) = self.plan_of(squad[0]).filter(|p| p.style == Style::Ambush) else { return false };
        let brains = || squad.iter().filter_map(|i| self.soldiers[*i].bot.as_ref());
        let others = self.soldiers.iter().any(|s| {
            s.alive && s.team == plan.team && s.bot.as_ref().is_some_and(|b| b.goal == Goal::Capture(k) && b.storm && b.squad != plan.squad)
        });
        !others && brains().all(|b| b.startled <= 0.0 && b.wait_t < AMBUSH_WAIT)
    }

    /// Gibt einem aufbrechenden Trupp einen Plan; der Weg folgt in den nächsten Ticks.
    pub fn plan_attack(&mut self, squad: &[usize], k: usize) {
        let gate = self.soldiers[squad[0]].bot.as_ref().unwrap().spot.0;
        let id = self.soldiers[squad[0]].bot.as_ref().unwrap().squad;
        let near = |i: &usize| self.nav.distance(gate, self.soldiers[*i].pos).is_none_or(|d| d < TOO_CLOSE);
        if squad.iter().any(near) {
            return;
        }
        let team = self.soldiers[squad[0]].team;
        let used = |style: Style| self.plans.iter().filter(|p| p.team == team && p.goal == k && p.style == style).count() as f32;
        // Was gegen dieses Ziel schon läuft, wird unwahrscheinlicher: So kommen die Trupps aus mehreren Richtungen.
        let odds = [(Style::Front, 0.34), (Style::Flank, 0.24), (Style::Rear, 0.24), (Style::Ambush, 0.18)]
            .map(|(style, share)| (style, share / (1.0 + 2.0 * used(style))));
        let mut pick = self.rng.unit() * odds.iter().map(|o| o.1).sum::<f32>();
        let style = odds.iter().find(|o| { pick -= o.1; pick <= 0.0 }).map_or(Style::Front, |o| o.0);
        self.plans.push(Plan { team, squad: id, goal: k, style, gate, entry: None, route: None, way: vec![], stale: true, checked: 0.0, limit: 60.0 });
    }

    fn followers(&self, p: &Plan) -> Vec<usize> {
        (0..self.soldiers.len()).filter(|i| {
            let s = &self.soldiers[*i];
            s.alive && s.vehicle.is_none() && s.bot.as_ref().is_some_and(|b| b.squad == p.squad && b.goal == Goal::Capture(p.goal) && !b.storm)
        }).collect()
    }

    /// Führt die Pläne nach und rechnet je Tick höchstens einen Weg.
    pub fn step_plans(&mut self) {
        let mut plans = std::mem::take(&mut self.plans);
        if self.tick % (TICK_RATE / 2) == 0 {
            plans.retain(|p| !self.followers(p).is_empty());
            let crowds = [TEAM_PLAYERS, TEAM_BOTS].map(|team| self.crowds(team, None));
            for p in &mut plans {
                p.checked -= 0.5;
                if !p.stale && p.checked <= 0.0 && self.jammed(p, &crowds[p.team as usize]) {
                    p.stale = true;
                }
            }
        }
        if let Some(n) = plans.iter().position(|p| p.stale) {
            let mut plan = plans.swap_remove(n);
            if self.solve(&mut plan, &plans) {
                plans.push(plan);
            }
        }
        self.plans = plans;
    }

    /// Volle Stellen: Bots, um die herum genug andere derselben Seite stehen. Die eigenen Leute zählen nicht mit.
    fn crowds(&self, team: u8, squad: Option<u32>) -> Vec<V3> {
        let on_foot: Vec<V3> = self.soldiers.iter().filter(|s| s.team == team && s.alive && s.vehicle.is_none())
            .filter(|s| s.bot.as_ref().is_some_and(|b| squad.is_none_or(|n| b.squad != n))).map(|s| s.pos).collect();
        on_foot.iter().copied().filter(|a| on_foot.iter().filter(|b| b.sub(*a).len() < CROWD_RADIUS).count() >= CROWD).collect()
    }

    /// Führt der Weg gleich durch eine volle Stelle, die nicht schon um den Trupp herum liegt?
    fn jammed(&self, p: &Plan, crowds: &[V3]) -> bool {
        let Some(route) = p.route.as_ref().filter(|_| !crowds.is_empty()) else { return false };
        let squad = self.followers(p);
        let Some(from) = squad.first().and_then(|i| self.nav.node(self.soldiers[*i].pos)) else { return false };
        let at = self.nav.place(from);
        self.nav.trail(route, from).into_iter().map(|n| self.nav.place(n)).filter(|n| n.sub(at).len() > CROWD_RADIUS)
            .take_while(|n| n.sub(at).len() < LOOK_AHEAD).any(|n| crowds.iter().any(|c| c.sub(n).len() < 4.0))
    }

    /// Wählt Sammelpunkt und Weg. Geht es so nicht, bekommt der Plan eine einfachere Angriffsart und kommt im
    /// nächsten Tick wieder an die Reihe. False, wenn es ohne Plan weitergehen soll.
    fn solve(&mut self, p: &mut Plan, others: &[Plan]) -> bool {
        let squad = self.followers(p);
        let starts: Vec<usize> = squad.iter().filter_map(|i| self.nav.node(self.soldiers[*i].pos)).collect();
        let Some(&start) = starts.last() else { return false };
        let from = self.nav.place(start);
        let Some(direct) = self.nav.distance(p.gate, from) else { return false };
        let o = &self.level.objectives[p.goal];
        let centre = v3(o.x, self.level.guards[p.gate].y, o.z);
        let usual = self.nav.usual_way(p.gate, start);
        let front = usual.iter().copied().find(|n| self.nav.distance(p.gate, self.nav.place(*n)).is_some_and(|d| d < 30.0));
        let Some(front) = front.filter(|_| direct > TOO_CLOSE || p.route.is_some()) else { return false };
        let bearing = |n: usize| {
            let d = self.nav.place(n).sub(centre);
            d.x.atan2(d.z)
        };
        let crowds = self.crowds(p.team, Some(p.squad));
        if p.entry.is_none() {
            let expected = bearing(front);
            let fits = |n: usize| {
                let at = self.nav.place(n);
                let off = wrap_angle(bearing(n) - expected).abs();
                at.sub(centre).len_xz() > o.radius + 3.0 && (at.y - centre.y).abs() < 6.0 && match p.style {
                    Style::Front => false,
                    Style::Flank | Style::Ambush => (0.9..2.0).contains(&off),
                    Style::Rear => off > 2.3,
                }
            };
            let ring: Vec<usize> = if p.style == Style::Front { vec![] } else { self.nav.ring(p.gate, ENTRY).into_iter().map(|c| c.0).filter(|n| fits(*n)).collect() };
            let tries: Vec<usize> = (0..ring.len().min(24)).map(|_| ring[(self.rng.next_u64() % ring.len() as u64) as usize]).collect();
            let look = centre.add(v3(0.0, EYE, 0.0));
            let score = |n: &usize| {
                let at = self.nav.place(*n);
                let seen = self.level.line_of_sight(look, at.add(v3(0.0, 0.8, 0.0)));
                seen as u32 + 4 * crowds.iter().any(|c| c.sub(at).len() < CROWD_RADIUS) as u32
            };
            p.entry = if p.style == Style::Front { Some(front) } else { tries.into_iter().min_by_key(score) };
        }
        let easier = match p.style {
            Style::Rear => Some(Style::Flank),
            Style::Flank | Style::Ambush => Some(Style::Front),
            Style::Front => None,
        };
        let Some(entry) = p.entry else {
            return easier.is_some_and(|style| { p.style = style; true });
        };
        let goal_at = self.nav.place(entry);
        let mut weights = vec![PLAIN; self.nav.nodes()];
        if p.style != Style::Front {
            // Um das Ziel herum statt hindurch.
            for (n, _) in self.nav.ring(p.gate, 0.0..ENTRY.end + 4.0) {
                if self.nav.place(n).sub(goal_at).len() > 10.0 {
                    weights[n] = PLAIN * 5;
                }
            }
        }
        // Andere Trupps nehmen möglichst andere Wege, außer dort, wo alle herkommen.
        for n in others.iter().filter(|q| q.team == p.team && q.route.is_some()).flat_map(|q| &q.way) {
            let at = self.nav.place(*n);
            if at.sub(from).len() > 15.0 {
                for m in self.nav.around(at, 2.1) {
                    weights[m] = (weights[m] + 1).min(PLAIN * 8);
                }
            }
        }
        for c in crowds {
            for n in self.nav.around(c, 5.0) {
                if self.nav.place(n).sub(from).len() > CROWD_RADIUS {
                    weights[n] = weights[n].max(PLAIN * TABOO);
                }
            }
        }
        let route = self.nav.route(entry, &weights, &starts);
        let length = self.nav.route_left(&route, from);
        // Für den Rücken darf der Weg weit sein, aber nicht endlos.
        let allowed = if p.style == Style::Front { f32::MAX } else { direct * 2.5 + 60.0 };
        let Some(length) = length.filter(|l| *l < allowed) else {
            p.entry = None;
            return easier.is_some_and(|style| { p.style = style; true });
        };
        p.way = self.nav.trail(&route, start);
        p.route = Some(route);
        p.stale = false;
        p.checked = REPLAN;
        p.limit = self.soldiers[squad[0]].bot.as_ref().unwrap().raid_t + length / 3.0 + 25.0;
        true
    }

    /// Ist der Bot am Sammelpunkt? Jeder im Trupp hält etwas früher als der vor ihm.
    pub fn check_arrival(&mut self, i: usize) {
        let Some(plan) = self.plan_of(i) else { return };
        let (Some(entry), Some(left)) = (plan.entry, self.way_left(i)) else { return };
        let b = self.soldiers[i].bot.as_ref().unwrap();
        let rank = self.followers(plan).iter().position(|n| *n == i).unwrap_or(0) as f32;
        if !b.arrived && left < 2.0 + 2.0 * rank && (self.nav.place(entry).y - self.soldiers[i].pos.y).abs() < 2.5 {
            let b = self.soldiers[i].bot.as_mut().unwrap();
            b.arrived = true;
            b.wait_t = 0.0;
        }
    }

    /// Gefallene Wände ins Wegenetz aufnehmen, auch für Trupps, die schon unterwegs sind.
    pub fn open_ways(&mut self, gone: &[crate::level::Block]) {
        self.nav.open(&self.level, gone);
        for route in self.plans.iter_mut().filter_map(|p| p.route.as_mut()) {
            self.nav.fit(route);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::rotation::{Stop, Weather};

    fn world(map: &str, bots: usize) -> World {
        let map = crate::level::MAPS.iter().position(|m| m.id == map).unwrap();
        World::new(Config { players: bots, team_one: 0, rotation: vec![Stop { map, back: false, both: false, night: false, weather: Weather::Clear }], ..Config::default() })
    }

    /// Ein Wandstück, hinter dem es ohne Loch weit herum geht: (Mitte, nahe Seite, ferne Seite).
    fn longest_way_round(w: &World) -> (V3, V3, V3) {
        let mut best: Option<(f32, (V3, V3, V3))> = None;
        for b in w.level.walls.iter().filter(|n| !n.frame).map(|n| n.standing) {
            let mid = b.min.add(b.max).scale(0.5);
            let thin_x = b.max.x - b.min.x < b.max.z - b.min.z;
            let side = |d: f32| {
                let (x, z) = if thin_x { (mid.x + d, mid.z) } else { (mid.x, mid.z + d) };
                // Auf Rasterkarten reichen die Wände in den Boden.
                let foot = if w.level.solids.boxes.is_empty() { w.level.height(x, z) } else { b.min.y };
                v3(x, w.level.floor_at(x, z, foot + 0.1), z)
            };
            let (p, q) = (side(1.8), side(-1.8));
            // Nur Wandstücke am Boden, mit Platz auf beiden Seiten.
            if (p.y - q.y).abs() > 0.3 || b.min.y > p.y + 0.3 || b.max.y < p.y + 1.0 || [p, q].iter().any(|s| w.level.overlaps_at(s.x, s.z, s.y, 0.7) || !w.nav.reachable(0, *s)) {
                continue;
            }
            let (Some(a), Some(c)) = (w.nav.distance(0, p), w.nav.distance(0, q)) else { continue };
            if best.is_none_or(|(d, _)| (a - c).abs() > d) {
                best = Some(((a - c).abs(), if a < c { (mid, p, q) } else { (mid, q, p) }));
            }
        }
        best.expect("keine Hauswand gefunden").1
    }

    #[test]
    fn bots_take_the_hole_in_a_house_until_the_next_round() {
        // Ein Raster und eine Map mit Etagen: Beide Wegenetze lernen Löcher auf eigene Art.
        for map in ["flusstal", "stadt"] {
            let mut w = world(map, 1);
            let (mid, near, far) = longest_way_round(&w);
            let (short, long) = (w.nav.distance(0, near).unwrap(), w.nav.distance(0, far).unwrap());
            assert!(long > short + 8.0, "{map}: kein Umweg um die Wand, {short} {long}");
            // Brusthoch: Ein Loch knapp über dem Boden wäre in Stadt zu niedrig für einen Stehenden.
            w.explode(v3(mid.x, near.y + 1.0, mid.z), 3.0, 45.0, TEAM_BOTS, 0, None);
            (0..200).for_each(|_| w.nav.learn());
            let through = w.nav.distance(0, far).unwrap();
            assert!(through < short + 8.0, "{map}: {long} -> {through}, davor {short}");

            // Und er kommt wirklich hindurch, statt an der Kante des Lochs zu hängen.
            let i = w.soldiers.iter().position(|s| s.bot.is_some()).unwrap();
            w.soldiers[i].pos = far;
            let mut walked = 0.0;
            for _ in 0..TICK_RATE * 8 {
                let from = w.soldiers[i].pos;
                if w.nav.distance(0, from).unwrap() <= short {
                    break;
                }
                let to = w.nav.next_step(0, from);
                w.bot_walk(i, to.x, to.z, 0.1);
                walked += w.soldiers[i].pos.sub(from).len_xz();
            }
            let at = w.soldiers[i].pos;
            assert!(w.nav.distance(0, at).unwrap() <= short, "{map}: hängt bei {at:?} auf dem Weg von {far:?} nach {near:?}");
            assert!(walked < 12.0, "{map}: {walked} m gelaufen");

            w.restart_round();
            assert_eq!(w.nav.distance(0, far), Some(long), "{map}: neue Runde, die Wand steht wieder");
        }
    }

    /// Ein Trupp mit Auftrag, weit weg vom Ziel; alle anderen Bots sind aus dem Weg.
    fn squad_far_out(w: &mut World, k: usize) -> Vec<usize> {
        let gate = w.level.guards.iter().position(|g| g.stage == k).unwrap();
        let start = w.nav.ring(gate, 110.0..160.0)[0].0;
        let at = w.nav.place(start);
        for s in &mut w.soldiers {
            s.alive = false;
        }
        for i in 0..3 {
            let s = &mut w.soldiers[i];
            (s.alive, s.pos, s.vehicle) = (true, at, None);
            let b = s.bot.as_mut().unwrap();
            (b.goal, b.squad, b.storm, b.rally, b.spot.0) = (Goal::Capture(k), 7, false, false, gate);
        }
        vec![0, 1, 2]
    }

    fn plan(w: &World, style: Style) -> Plan {
        let b = w.soldiers[0].bot.as_ref().unwrap();
        let Goal::Capture(goal) = b.goal else { unreachable!() };
        Plan { team: TEAM_BOTS, squad: b.squad, goal, style, gate: b.spot.0, entry: None, route: None, way: vec![], stale: true, checked: 0.0, limit: 60.0 }
    }

    #[test]
    fn a_rear_attack_goes_around_the_objective() {
        let mut w = world("flusstal", 12);
        let squad = squad_far_out(&mut w, 1);
        let mut front = plan(&w, Style::Front);
        let mut rear = plan(&w, Style::Rear);
        assert!(w.solve(&mut front, &[]) && w.solve(&mut rear, &[]));
        assert_eq!(rear.style, Style::Rear, "hier führt ein Weg hinten herum");
        let o = &w.level.objectives[1];
        let bearing = |n: usize| {
            let p = w.nav.place(n);
            (p.x - o.x).atan2(p.z - o.z)
        };
        assert!(wrap_angle(bearing(rear.entry.unwrap()) - bearing(front.entry.unwrap())).abs() > 2.0);
        let length = |p: &Plan| w.nav.route_left(p.route.as_ref().unwrap(), w.soldiers[squad[0]].pos).unwrap();
        assert!(length(&rear) > length(&front) + 15.0, "{} {}", length(&rear), length(&front));
    }

    #[test]
    fn a_crowded_spot_is_avoided_but_never_closed() {
        let mut w = world("flusstal", 12);
        squad_far_out(&mut w, 1);
        let mut free = plan(&w, Style::Front);
        assert!(w.solve(&mut free, &[]));
        let mut detours = 0;
        for share in [3, 4, 5, 6] {
            let jam = w.nav.place(free.way[free.way.len() * share / 10]);
            let through = |w: &World, p: &Plan| p.way.iter().filter(|n| w.nav.place(**n).sub(jam).len() < 4.0).count();
            assert!(through(&w, &free) > 0);
            for (crowd, avoided) in [(CROWD - 1, false), (CROWD, true)] {
                for i in 3..12 {
                    (w.soldiers[i].alive, w.soldiers[i].pos, w.soldiers[i].vehicle) = (i < 3 + crowd, jam, None);
                    w.soldiers[i].bot.as_mut().unwrap().squad = 9;
                }
                let mut p = plan(&w, Style::Front);
                assert!(w.solve(&mut p, &[]), "ein Weg bleibt immer");
                if avoided {
                    detours += (through(&w, &p) == 0) as u32;
                    assert_eq!(w.jammed(&free, &w.crowds(TEAM_BOTS, None)), w.nav.place(free.way[0]).sub(jam).len() < LOOK_AHEAD - 4.0, "unterwegs bemerkt");
                } else {
                    assert_eq!(p.way, free.way, "fünf Bots stören noch nicht");
                }
            }
        }
        assert!(detours >= 3, "nur {detours} von 4 vollen Stellen umgangen");
    }

    #[test]
    fn squads_attack_in_every_style_and_arrive() {
        let mut seen = std::collections::HashSet::new();
        let mut there = std::collections::HashSet::new();
        let mut w = world("flusstal", 48);
        w.add_human("A", Class::Rifle).unwrap();
        for t in 0..TICK_RATE * 240 {
            if t % (TICK_RATE * 120) == 0 {
                // Die Menschen halten wieder alles, die Bots müssen von vorn angreifen.
                for k in 0..w.round.stages {
                    (w.round.owner[k], w.round.progress[k]) = (TEAM_PLAYERS, 1.0);
                }
                w.spawn_all_bots();
            }
            w.step();
            for i in 0..w.soldiers.len() {
                if let Some(p) = w.plan_of(i) {
                    seen.insert(format!("{:?}", p.style));
                    if w.soldiers[i].bot.as_ref().unwrap().arrived {
                        there.insert(format!("{:?}", p.style));
                    }
                }
            }
        }
        assert_eq!((seen.len(), there.len()), (4, 4), "{seen:?} {there:?}");
    }
}
