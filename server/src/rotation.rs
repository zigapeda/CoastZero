//! Mapreihenfolge: welche Map wann von welcher Seite angegriffen wird.

use crate::level::MAPS;
use crate::math::Rng;

/// Wetter einer Runde; die Zahlen stehen so im Protokoll (WEATHER in level_data.gd).
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Weather {
    Clear = 0,
    Fog = 1,
    Rain = 2,
    /// Wird bei jedem Start der Map ausgewürfelt. Während einer Runde steht das Wetter fest.
    Random = 3,
}

impl Weather {
    pub const ALL: [Weather; 4] = [Weather::Clear, Weather::Fog, Weather::Rain, Weather::Random];

    /// Wort für `--map`.
    pub fn id(self) -> &'static str {
        ["clear", "fog", "rain", "random"][self as usize]
    }

    /// Zusatz für Ausgaben, etwa „coast bei Regen“; bei klarem Himmel leer.
    pub fn note(self) -> &'static str {
        ["", " bei Nebel", " bei Regen", " bei zufälligem Wetter"][self as usize]
    }

    /// Das Wetter einer beginnenden Runde.
    pub fn roll(self, rng: &mut Rng) -> Weather {
        if self == Weather::Random { Weather::ALL[(rng.unit() * 3.0) as usize] } else { self }
    }
}

/// Ein Eintrag der Reihenfolge, wie ihn der Host einstellt.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Stop {
    /// Index in `MAPS`.
    pub map: usize,
    /// Die Menschen beginnen auf der Gegenseite.
    pub back: bool,
    /// Danach folgt eine Runde in der anderen Richtung.
    pub both: bool,
    /// Gespielt wird bei Nacht.
    pub night: bool,
    pub weather: Weather,
}

/// Eine einzelne Runde der Reihenfolge.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Leg {
    pub map: usize,
    pub reversed: bool,
    pub night: bool,
    pub weather: Weather,
}

impl Leg {
    pub fn id(&self) -> &'static str {
        MAPS[self.map].id
    }

    /// Name der Seite, auf der die Menschen starten.
    pub fn side(&self) -> &'static str {
        MAPS[self.map].sides[self.reversed as usize]
    }
}

/// Auf diesen Maps gibt es Lampen und damit eine Nacht (NIGHT_MAPS in level_data.gd).
const NIGHT_MAPS: [&str; 2] = ["flugplatz", "bunker"];

pub fn has_night(map: usize) -> bool {
    NIGHT_MAPS.contains(&MAPS[map].id)
}

/// `MAP[:front|back][:both|once][:day|night][:clear|fog|rain|random]`, mehrere durch Komma getrennt.
/// Ohne Angabe: front, both, day und clear.
pub fn parse(text: &str) -> Result<Vec<Stop>, String> {
    text.split(',')
        .map(|entry| {
            let mut parts = entry.trim().split(':');
            let id = parts.next().unwrap_or_default();
            let map = MAPS.iter().position(|m| m.id == id).ok_or_else(|| {
                let known: Vec<&str> = MAPS.iter().map(|m| m.id).collect();
                format!("unbekannte Map '{id}', möglich: {}", known.join(", "))
            })?;
            let mut stop = Stop { map, back: false, both: true, night: false, weather: Weather::Clear };
            for part in parts {
                match part {
                    "front" => stop.back = false,
                    "back" => stop.back = true,
                    "both" => stop.both = true,
                    "once" => stop.both = false,
                    "day" => stop.night = false,
                    "night" if has_night(map) => stop.night = true,
                    "night" => return Err(format!("{id} gibt es nur bei Tag, bei Nacht: {}", NIGHT_MAPS.join(", "))),
                    _ => match Weather::ALL.into_iter().find(|w| w.id() == part) {
                        Some(weather) => stop.weather = weather,
                        None => return Err(format!("unbekannter Zusatz '{part}' bei {id}, möglich: front, back, both, once, day, night, clear, fog, rain, random")),
                    },
                }
            }
            Ok(stop)
        })
        .collect()
}

pub fn legs(stops: &[Stop]) -> Vec<Leg> {
    stops
        .iter()
        .flat_map(|s| {
            let first = Leg { map: s.map, reversed: s.back, night: s.night, weather: s.weather };
            let second = Leg { reversed: !s.back, ..first };
            std::iter::once(first).chain(s.both.then_some(second))
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_list_becomes_single_rounds_in_order() {
        let stops = parse("flusstal:back, coast:once,coast:back:once").unwrap();
        let rounds: Vec<_> = legs(&stops).iter().map(|l| (l.id(), l.reversed)).collect();
        assert_eq!(rounds, [("flusstal", true), ("flusstal", false), ("coast", false), ("coast", true)]);
    }

    #[test]
    fn night_covers_both_directions_but_only_where_there_are_lamps() {
        let rounds: Vec<_> = legs(&parse("flugplatz:front:both:night,flugplatz:once").unwrap()).iter().map(|l| (l.reversed, l.night)).collect();
        assert_eq!(rounds, [(false, true), (true, true), (false, false)]);
        for (k, m) in MAPS.iter().enumerate() {
            assert_eq!(has_night(k), !crate::level::Level::load(k, false).lamps.is_empty(), "{}", m.id);
        }
    }

    #[test]
    fn weather_fits_every_map_and_goes_with_the_night() {
        let rounds: Vec<_> = legs(&parse("flugplatz:night:rain,insel:once:random,coast:once").unwrap()).iter().map(|l| (l.night, l.weather)).collect();
        assert_eq!(rounds, [(true, Weather::Rain), (true, Weather::Rain), (false, Weather::Random), (false, Weather::Clear)]);
        for (k, w) in Weather::ALL.into_iter().enumerate() {
            assert_eq!(w as usize, k);
        }
    }

    #[test]
    fn mistakes_are_reported() {
        for text in ["", "mond", "coast,", "coast:links", "coast:night"] {
            assert!(parse(text).is_err(), "{text}");
        }
    }
}
