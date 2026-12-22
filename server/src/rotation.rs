//! Mapreihenfolge: welche Map wann von welcher Seite angegriffen wird.

use crate::level::MAPS;

/// Ein Eintrag der Reihenfolge, wie ihn der Host einstellt.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Stop {
    /// Index in `MAPS`.
    pub map: usize,
    /// Die Menschen beginnen auf der Gegenseite.
    pub back: bool,
    /// Danach folgt eine Runde in der anderen Richtung.
    pub both: bool,
}

/// Eine einzelne Runde der Reihenfolge.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Leg {
    pub map: usize,
    pub reversed: bool,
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

/// `MAP[:front|back][:both|once]`, mehrere durch Komma getrennt. Ohne Angabe: front und both.
pub fn parse(text: &str) -> Result<Vec<Stop>, String> {
    text.split(',')
        .map(|entry| {
            let mut parts = entry.trim().split(':');
            let id = parts.next().unwrap_or_default();
            let map = MAPS.iter().position(|m| m.id == id).ok_or_else(|| {
                let known: Vec<&str> = MAPS.iter().map(|m| m.id).collect();
                format!("unbekannte Map '{id}', möglich: {}", known.join(", "))
            })?;
            let mut stop = Stop { map, back: false, both: true };
            for part in parts {
                match part {
                    "front" => stop.back = false,
                    "back" => stop.back = true,
                    "both" => stop.both = true,
                    "once" => stop.both = false,
                    _ => return Err(format!("unbekannter Zusatz '{part}' bei {id}, möglich: front, back, both, once")),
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
            let first = Leg { map: s.map, reversed: s.back };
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
    fn mistakes_are_reported() {
        for text in ["", "mond", "coast,", "coast:links"] {
            assert!(parse(text).is_err(), "{text}");
        }
    }
}
