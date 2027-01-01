//! Anbauteile der Hauptwaffen. Die Werte stehen in client/kit/parts.txt, die auch der Client liest.

use super::*;
use std::sync::OnceLock;

/// Plätze in der Reihenfolge ihrer Bits in `Kit`: (Name, erstes Bit, Zahl der Bits).
/// `modell` ist die Waffe selbst, mit eigenen Werten gegenüber `weapon`; ein Magazin als Anbauteil geht vor.
const PLACES: [(&str, u16, u16); 6] = [("visier", 0, 3), ("muendung", 3, 3), ("unterlauf", 6, 2), ("magazin", 8, 2), ("seite", 10, 2), ("modell", 12, 2)];

/// Bit im gewünschten Loadout: damit gleich neu einsteigen, auch in derselben Klasse.
pub const KIT_NOW: u16 = 1 << 15;

/// Gewählte Teile einer Hauptwaffe, je Platz eine Nummer; 0 = Standard.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Kit(pub u16);

/// Wirkung aller Teile zusammen.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Effect {
    pub damage: f32,
    pub rate: f32,
    pub aim: f32,
    pub hip: f32,
    pub prone: f32,
    pub reload: f32,
    pub reach: f32,
    pub magazine: Option<u16>,
    pub heavy: bool,
    pub quiet: bool,
}

impl Effect {
    const NONE: Effect = Effect { damage: 1.0, rate: 1.0, aim: 1.0, hip: 1.0, prone: 1.0, reload: 1.0, reach: 1.0, magazine: None, heavy: false, quiet: false };

    fn with(self, o: &Effect) -> Effect {
        Effect {
            damage: self.damage * o.damage,
            rate: self.rate * o.rate,
            aim: self.aim * o.aim,
            hip: self.hip * o.hip,
            prone: self.prone * o.prone,
            reload: self.reload * o.reload,
            reach: self.reach * o.reach,
            magazine: o.magazine.or(self.magazine),
            heavy: self.heavy || o.heavy,
            quiet: self.quiet || o.quiet,
        }
    }
}

struct Part {
    place: usize,
    number: u16,
    classes: [bool; 4],
    effect: Effect,
}

fn parts() -> &'static [Part] {
    static PARTS: OnceLock<Vec<Part>> = OnceLock::new();
    PARTS.get_or_init(|| include_str!("../../../client/kit/parts.txt").lines().filter(|l| !l.starts_with('#') && !l.trim().is_empty()).map(read).collect())
}

fn read(line: &str) -> Part {
    let mut words = line.split_whitespace();
    let mut next = || words.next().unwrap_or_else(|| panic!("Anbauteil unvollständig: {line}"));
    let (place, number, _model, classes, _name) = (next(), next(), next(), next(), next());
    let place = PLACES.iter().position(|p| p.0 == place).unwrap_or_else(|| panic!("Platz unbekannt: {line}"));
    let mut effect = Effect::NONE;
    for word in words {
        let (key, value) = word.split_once('=').unwrap_or_else(|| panic!("Wert fehlt: {line}"));
        let value: f32 = value.parse().unwrap_or_else(|_| panic!("Zahl erwartet: {line}"));
        match key {
            "dmg" => effect.damage = value,
            "rate" => effect.rate = value,
            "aim" => effect.aim = value,
            "hip" => effect.hip = value,
            "prone" => effect.prone = value,
            "reload" => effect.reload = value,
            "reach" => effect.reach = value,
            "mag" => effect.magazine = Some(value as u16),
            "heavy" => effect.heavy = value != 0.0,
            "quiet" => effect.quiet = value != 0.0,
            "fov" | "kick" | "ads" => {} // nur im Client
            _ => panic!("Wert unbekannt: {line}"),
        }
    }
    Part { place, number: number.parse().unwrap_or_else(|_| panic!("Nummer erwartet: {line}")), classes: std::array::from_fn(|c| classes.contains((b'0' + c as u8) as char)), effect }
}

impl Kit {
    /// Standardteile, aber je Bot eine andere Waffe.
    pub fn look(id: u8) -> Kit {
        Kit(u16::from(id / 4 % 4) << 12)
    }

    fn number(self, place: usize) -> u16 {
        let (_, shift, bits) = PLACES[place];
        self.0 >> shift & ((1 << bits) - 1)
    }

    fn part(self, class: Class, place: usize) -> Option<&'static Part> {
        parts().iter().find(|p| p.place == place && p.number == self.number(place) && p.classes[class as usize])
    }

    /// Nur Teile, die an diese Waffe passen; alles andere wird zum Standard.
    pub fn fitting(self, class: Class) -> Kit {
        Kit((0..PLACES.len()).filter(|p| self.part(class, *p).is_some()).map(|p| self.number(p) << PLACES[p].1).sum())
    }

    pub fn effect(self, class: Class) -> Effect {
        (0..PLACES.len()).rev().filter_map(|p| self.part(class, p)).fold(Effect::NONE, |e, p| e.with(&p.effect))
    }
}

/// Hauptwaffe `class` samt Anbauteilen (Slot 0), sonst die Pistole.
pub fn fitted(class: Class, slot: u8, kit: Kit) -> Weapon {
    let w = gun(class, slot);
    if slot != 0 {
        return w;
    }
    let e = kit.effect(class);
    Weapon {
        damage: w.damage * e.damage,
        interval: w.interval / e.rate,
        magazine: e.magazine.unwrap_or(w.magazine),
        reload: w.reload * e.reload,
        spread_hip: w.spread_hip * e.hip,
        spread_aim: w.spread_aim * e.aim,
        range: w.range * e.reach,
        sweet: (w.sweet.0.min(w.sweet.1 * e.reach), w.sweet.1 * e.reach),
        ..w
    }
}

impl Soldier {
    /// Waffe im Slot mit den Teilen, die an ihr stecken.
    pub fn weapon_in(&self, slot: u8) -> Weapon {
        fitted(self.primary, slot, self.kit)
    }

    /// Schießt gerade mit Schalldämpfer.
    pub fn quiet(&self) -> bool {
        self.slot == 0 && self.kit.effect(self.primary).quiet
    }

    /// Zielt durch ein schweres Zielfernrohr: geht langsam und springt nicht.
    pub fn heavy_scope(&self) -> bool {
        self.slot == 0 && self.buttons & BTN_UP != 0 && self.kit.effect(self.primary).heavy
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const ALL: [Class; 4] = [Class::Rifle, Class::Sniper, Class::Medic, Class::Engineer];

    #[test]
    fn the_standard_kit_changes_nothing() {
        for class in ALL {
            let e = Kit::default().effect(class);
            assert_eq!(e, Effect { heavy: class == Class::Sniper, ..Effect::NONE }, "{class:?}");
            for place in 0..PLACES.len() {
                assert_eq!(parts().iter().filter(|p| p.place == place && p.number == 0 && p.classes[class as usize]).count(), 1, "{class:?} {place}");
            }
        }
    }

    #[test]
    fn every_number_fits_its_bits_and_is_unique() {
        for p in parts() {
            assert!(p.number < 1 << PLACES[p.place].2);
            for c in 0..4 {
                assert!(!p.classes[c] || parts().iter().filter(|o| o.place == p.place && o.number == p.number && o.classes[c]).count() == 1);
            }
        }
    }

    #[test]
    fn parts_that_do_not_fit_are_dropped() {
        // Trommel und Zweibein gibt es nicht am Scharfschützengewehr, der Schalldämpfer schon.
        let wild = Kit(1 << 3 | 3 << 6 | 2 << 8);
        assert_eq!(wild.fitting(Class::Sniper), Kit(1 << 3));
        assert_eq!(wild.fitting(Class::Rifle), wild);
        for raw in 0..=u16::MAX {
            for class in ALL {
                let w = fitted(class, 0, Kit(raw).fitting(class));
                let plain = fitted(class, 0, Kit(raw & 3 << 12).fitting(class));
                assert!(w.magazine <= 60 && w.range <= plain.range && w.reload >= plain.reload);
                assert_eq!((w.damage, w.interval), (plain.damage, plain.interval));
            }
        }
    }

    #[test]
    fn every_gun_is_its_own_and_none_outclasses_the_others() {
        for class in ALL {
            let guns: Vec<Weapon> = (0..4).map(|n| Kit(n << 12)).filter(|k| k.fitting(class) == *k).map(|k| fitted(class, 0, k)).collect();
            assert!(guns.len() >= 3);
            // Sekunden vom ersten Treffer bis zum Ausschalten bei vollem Schaden
            let secs: Vec<f32> = guns.iter().map(|g| ((100.0 / g.damage).ceil() - 1.0) * g.interval).collect();
            for (i, g) in guns.iter().enumerate() {
                assert!(guns[..i].iter().all(|o| o.damage != g.damage && o.interval != g.interval || class == Class::Rifle && o.damage != g.damage), "{class:?} {i}");
                assert!(class == Class::Sniper || secs.iter().all(|s| secs[i] < s * 1.25), "{class:?} {secs:?}");
            }
        }
        // Ein Magazin als Anbauteil geht vor dem der Waffe.
        assert_eq!(fitted(Class::Rifle, 0, Kit(1 << 12)).magazine, 20);
        assert_eq!(fitted(Class::Rifle, 0, Kit(1 << 12 | 1 << 8)).magazine, 40);
    }
}
