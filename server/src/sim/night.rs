//! Nacht und Wetter: Taschenlampen, Leuchtraketen und wie weit jemand im Dunkeln, Nebel oder Regen auffällt.

use super::*;

/// Leuchtraketen je Einsatz; eine Munitionskiste füllt sie wieder auf.
pub const FLARES: u8 = 2;
const FLARE_WAIT: f32 = 1.5;
const FLARE_SECS: f32 = 26.0;
/// Ab dann brennt sie hell (FLARE_LIT in game.gd).
const FLARE_LIT: f32 = 1.0;
/// So weit reicht ihr Licht am Boden, waagerecht (FLARE_RADIUS in game.gd).
pub const FLARE_RADIUS: f32 = 40.0;
const FLARE_SINK: f32 = -1.1;
/// Lichtkreis einer Lampe der Map (LAMP_RADIUS in level_view.gd)
pub const LAMP_RADIUS: f32 = 14.0;
/// Im Dunkeln fällt jemand nur auf diesen Teil der üblichen Entfernung auf, mit Lampe und im Fahrzeug weiter.
const DARK: f32 = 0.4;
const WITH_LAMP: f32 = 0.8;
const ENGINE: f32 = 0.55;
/// Weiter sieht bei Nebel niemand, auch kein Licht; passt zur Dichte FOG in level_view.gd.
const FOG_SIGHT: f32 = 55.0;
/// Regen nimmt einen Teil der Sicht.
const RAIN: f32 = 0.75;
/// So lange verrät das Mündungsfeuer den Schützen.
const FLASH_SECS: f32 = 1.5;

impl World {
    /// Bots leuchten nur auf dem Posten und unterwegs, und auch da nur jeder zweite.
    pub(super) fn lamp_on(&self, s: &Soldier) -> bool {
        self.leg().night && s.alive
            && s.bot.as_ref().map_or(s.lamp, |b| s.vehicle.is_none() && s.id % 2 == 0 && matches!(b.mode, bots::Mode::Guard | bots::Mode::Move))
    }

    /// Liegt die Stelle im Licht einer Lampe oder Leuchtrakete?
    pub(super) fn lit(&self, at: V3) -> bool {
        // Im Bunker brennt immer Licht, und die Lampen auf dem Hof darüber reichen nicht hinunter.
        if self.level.underground(at.x, at.z) && at.y < self.level.surface(at.x, at.z, BODY_HALF) - 2.0 {
            return true;
        }
        // Eine Hangarlampe geht mit dem eingestürzten Dach aus.
        let broken = |x: f32, z: f32| self.level.houses.iter().any(|h| h.fallen && x > h.roof.min.x && x < h.roof.max.x && z > h.roof.min.z && z < h.roof.max.z);
        self.level.lamps.iter().any(|(x, z)| (x - at.x).hypot(z - at.z) < LAMP_RADIUS && !broken(*x, *z))
            || self.devices.iter().any(|d| d.kind == gear::DEV_FLARE && d.age > FLARE_LIT && d.pos.sub(at).len_xz() < FLARE_RADIUS)
    }

    /// So viel bleibt bei diesem Wetter von `full` Metern Sicht.
    fn through_weather(&self, full: f32) -> f32 {
        match self.leg().weather {
            Weather::Fog => full.min(FOG_SIGHT),
            Weather::Rain => full * RAIN,
            _ => full,
        }
    }

    /// Auf welche Entfernung ein Bot jemanden bemerkt, den er bei Tag und klarer Luft auf `full` Meter sieht.
    pub(super) fn seen_at_night(&self, full: f32, at: V3, lamp: bool, fired_t: f32) -> f32 {
        let full = self.through_weather(full);
        if !self.leg().night || fired_t < FLASH_SECS || self.lit(at) {
            full
        } else {
            full * if lamp { WITH_LAMP } else { DARK }
        }
    }

    pub(super) fn vehicle_seen_at_night(&self, k: usize, full: f32) -> f32 {
        let full = self.through_weather(full);
        let v = &self.vehicles[k];
        let crew = || v.seats.iter().flatten().filter_map(|id| self.index_of(*id)).map(|i| &self.soldiers[i]);
        let fired = crew().any(|s| s.fired_t < FLASH_SECS);
        let dark = if crew().any(|s| self.lamp_on(s)) { WITH_LAMP } else { ENGINE };
        // In der Luft leuchten Lampen am Boden nicht hinauf.
        let low = v.pos.y - self.level.height(v.pos.x, v.pos.z) < 6.0;
        if !self.leg().night || fired || low && self.lit(v.pos) { full } else { full * dark }
    }

    pub(super) fn fire_flare(&mut self, i: usize) {
        let s = &self.soldiers[i];
        if !self.leg().night || s.vehicle.is_some() || s.flares == 0 || s.flare_cd > 0.0 {
            return;
        }
        let hand = s.pos.add(v3(0.0, EYE - s.stance_drop(), 0.0));
        let (id, ahead) = (s.id, dir_from(s.yaw, 0.0).scale(8.0));
        self.spawn_device(gear::DEV_FLARE, id, hand, v3(ahead.x, 25.0, ahead.z));
        let s = &mut self.soldiers[i];
        s.flares -= 1;
        s.flare_cd = FLARE_WAIT;
    }

    /// false, wenn sie ausgebrannt ist. Unter einem Dach bleibt sie hängen und brennt dort weiter.
    pub(super) fn step_flare(&mut self, n: usize) -> bool {
        let (pos, vel) = (self.devices[n].pos, self.devices[n].vel);
        let (len, dir) = (vel.len() * DT, vel.norm());
        let free = len < 0.0001 || self.level.raycast(pos, dir, len + 0.2) >= len + 0.2;
        let d = &mut self.devices[n];
        if free {
            d.pos = pos.add(vel.scale(DT));
            let drag = if vel.y > 0.0 { 1.0 } else { 0.97 };
            d.vel = v3(vel.x * drag, (vel.y - 13.0 * DT).max(FLARE_SINK), vel.z * drag);
        } else {
            d.vel = V3::default();
        }
        d.age < FLARE_SECS
    }
}

#[cfg(test)]
mod tests {
    use super::super::tests::{add_bot_at, on, quiet, world, Pilot};
    use super::*;

    fn night() -> World {
        let mut rotation = on("flugplatz", false);
        rotation[0].night = true;
        world(Config { rotation, ..quiet() })
    }

    /// Ein Bot und ein Mensch auf dem freien Rollfeld; meldet, ob der Bot ihn auf `d` Meter bemerkt.
    fn noticed(w: &mut World, p: &mut Pilot, bot: usize, d: f32) -> bool {
        // Rollbahn: eben, ohne Deckung und ohne Lampe in der Nähe
        let (x, z) = (25.0, -10.0);
        let y = w.level.height(x, z);
        w.soldiers[bot].pos = v3(x, y, z);
        p.place(w, x, z + d);
        let (i, me) = (p.i(w), p.me(w).pos);
        w.soldiers[bot].yaw = yaw_pitch_to(v3(x, y, z), me).0;
        assert!(w.level.line_of_sight(v3(x, y + EYE, z), w.soldiers[i].chest()), "freie Sicht auf {d} m");
        !w.sense(bot).is_empty()
    }

    #[test]
    fn bots_see_less_in_the_dark_but_notice_light_and_shots() {
        for dark in [false, true] {
            let mut w = night();
            w.current.night = dark;
            let mut p = Pilot::join(&mut w, "A", Class::Rifle);
            let bot = add_bot_at(&mut w, 25.0, -10.0);
            w.soldiers[bot].class = Class::Rifle;
            let i = p.i(&w);
            w.soldiers[i].fired_t = 10.0;
            assert!(noticed(&mut w, &mut p, bot, 20.0));
            assert_eq!(noticed(&mut w, &mut p, bot, 45.0), !dark, "dunkel: {dark}");
            w.soldiers[i].lamp = true;
            assert!(noticed(&mut w, &mut p, bot, 45.0), "Lampe verrät");
            w.soldiers[i].lamp = false;
            w.soldiers[i].fired_t = 0.2;
            assert!(noticed(&mut w, &mut p, bot, 60.0), "Mündungsfeuer verrät");
            w.soldiers[i].fired_t = 10.0;
            w.spawn_device(gear::DEV_FLARE, p.id, v3(25.0, 30.0, 50.0), V3::default());
            w.devices[0].age = 2.0;
            assert!(noticed(&mut w, &mut p, bot, 60.0), "Leuchtrakete verrät");
        }
    }

    #[test]
    fn fog_and_rain_shorten_the_sight_of_bots_by_day_and_night() {
        // Bei Tag sieht ein Schütze 100 m weit, im Dunkeln 40 m.
        for (weather, dark, sees, misses) in [
            (Weather::Clear, false, 95.0, 105.0),
            (Weather::Rain, false, 70.0, 80.0),
            (Weather::Fog, false, 50.0, 60.0),
            (Weather::Clear, true, 37.0, 43.0),
            (Weather::Rain, true, 27.0, 33.0),
            (Weather::Fog, true, 20.0, 24.0),
        ] {
            let mut w = night();
            (w.current.night, w.current.weather) = (dark, weather);
            let mut p = Pilot::join(&mut w, "A", Class::Rifle);
            let bot = add_bot_at(&mut w, 25.0, -10.0);
            w.soldiers[bot].class = Class::Rifle;
            let i = p.i(&w);
            w.soldiers[i].fired_t = 10.0;
            assert!(noticed(&mut w, &mut p, bot, sees), "{weather:?}, dunkel: {dark}, {sees} m");
            assert!(!noticed(&mut w, &mut p, bot, misses), "{weather:?}, dunkel: {dark}, {misses} m");
            // Mündungsfeuer und Lampe leuchten nicht durch den Nebel.
            (w.soldiers[i].fired_t, w.soldiers[i].lamp) = (0.2, true);
            assert_eq!(noticed(&mut w, &mut p, bot, 80.0), weather == Weather::Clear, "{weather:?}, dunkel: {dark}");
        }
    }

    #[test]
    fn random_weather_is_rolled_at_every_start_and_then_stays() {
        let mut rotation = on("insel", false);
        rotation[0].weather = Weather::Random;
        let mut w = world(Config { rotation, ..quiet() });
        let mut seen = [0; 3];
        for _ in 0..40 {
            let now = w.leg().weather;
            assert_ne!(now, Weather::Random);
            seen[now as usize] += 1;
            for _ in 0..5 {
                w.step();
            }
            assert_eq!(w.leg().weather, now);
            assert_eq!(w.next_leg().weather, Weather::Random, "angekündigt wird nur, dass gewürfelt wird");
            w.next_round();
        }
        assert!(seen.iter().all(|n| *n > 3), "{seen:?}");
        // Auch beim Wechsel aus der Verwaltung; die Reihenfolge geht danach normal weiter.
        w.change_map(Leg { weather: Weather::Fog, ..w.next_leg() });
        assert_eq!(w.leg().weather, Weather::Fog);
        w.change_map(Leg { weather: Weather::Random, ..w.next_leg() });
        assert_ne!(w.leg().weather, Weather::Random);
    }

    #[test]
    fn flares_rise_light_up_and_run_out() {
        let mut w = night();
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        p.place(&mut w, 25.0, 20.0);
        let at = p.me(&w).pos;
        assert!(!w.lit(at) && p.me(&w).flares == FLARES);
        let (mut top, mut ticks) = (0.0f32, 0);
        p.cmd.flare = 1;
        p.run(&mut w, 1);
        assert_eq!((w.devices.len(), p.me(&w).flares), (1, 1));
        p.cmd.flare = 2; // zu schnell hintereinander
        p.run(&mut w, 2);
        assert_eq!(w.devices.len(), 1);
        while let Some(d) = w.devices.first() {
            top = top.max(d.pos.y - at.y);
            assert_eq!(w.lit(at), d.age > FLARE_LIT);
            p.run(&mut w, 1);
            ticks += 1;
        }
        assert!((18.0..40.0).contains(&top), "{top} m hoch");
        assert!((24.0..28.0).contains(&(ticks as f32 * DT)), "{} s", ticks as f32 * DT);
        for k in 3..6 {
            p.cmd.flare = k;
            p.run(&mut w, 60);
        }
        assert_eq!((w.devices.len(), p.me(&w).flares), (1, 0), "Vorrat leer");
        let (id, at) = (p.id, p.me(&w).pos);
        w.spawn_device(gear::DEV_AMMO, id, at, V3::default());
        p.run(&mut w, 30 * 20);
        assert_eq!(p.me(&w).flares, FLARES, "Die Munitionskiste füllt sie auf");
    }

    #[test]
    fn hangar_lamps_go_out_with_the_roof() {
        let mut w = night();
        let me = Pilot::join(&mut w, "A", Class::Rifle).id;
        let mut hangars = 0;
        for h in 0..w.level.houses.len() {
            let roof = w.level.houses[h].roof.clone();
            let (x, z) = ((roof.min.x + roof.max.x) / 2.0, (roof.min.z + roof.max.z) / 2.0);
            if roof.max.x - roof.min.x < 42.0 {
                continue;
            }
            hangars += 1;
            let at = v3(x, w.level.height(x, z), z);
            assert!(w.lit(at), "Licht im Hangar");
            for _ in 0..3 {
                w.explode(v3(x, at.y + 12.95, z), gear::BOMB_RADIUS, 220.0, TEAM_PLAYERS, me, None);
            }
            assert!(w.level.houses[h].fallen && !w.lit(at), "Trümmer sind dunkel");
            w.level.rebuild();
            assert!(w.lit(at));
        }
        assert_eq!(hangars, 2);
    }

    #[test]
    fn by_day_there_is_neither_lamp_nor_flare() {
        let mut w = night();
        w.current.night = false;
        let mut p = Pilot::join(&mut w, "A", Class::Rifle);
        (p.cmd.lamp, p.cmd.flare) = (1, 1);
        p.run(&mut w, 2);
        assert!(w.devices.is_empty() && !w.lamp_on(p.me(&w)));
        w.current.night = true;
        assert!(w.lamp_on(p.me(&w)));
    }

    #[test]
    fn lamps_stand_free_and_light_every_goal() {
        let w = night();
        for (x, z) in &w.level.lamps {
            assert!(!w.level.overlaps_block(*x, *z, 0.3), "Lampe {x} {z} steckt in einer Wand");
        }
        for o in &w.level.objectives {
            assert!(w.level.lamps.iter().any(|(x, z)| (x - o.x).hypot(z - o.z) < LAMP_RADIUS + o.radius), "Ziel {} {} ist dunkel", o.x, o.z);
        }
    }
}
