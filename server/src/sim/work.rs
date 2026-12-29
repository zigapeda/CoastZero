//! Tätigkeiten, die Zeit kosten: Schränke benutzen, Teamheilung und Wiederbeleben. Ein Tastendruck beginnt sie,
//! gehen kann man dabei. Schießen bricht ab, ebenso wer sich vom Schrank oder vom Gefallenen entfernt.
//! Läuft gerade das Nachladen, geht die Zeit erst danach weiter.
use super::*;

/// So lange dauert jede Tätigkeit.
pub const WORK_SECS: f32 = 2.5;

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Work {
    /// Nummer in `Level::lockers`
    Locker(usize),
    Heal,
    /// Nummer des Gefallenen
    Revive(u8),
}

/// Kennung im Snapshot für den, der gerade wiederbelebt wird. Gegenstück: `WORK_*` in client/scripts/game.gd
const BEING_REVIVED: u8 = 5;

impl World {
    /// Beginnt eine Tätigkeit. Eine laufende geht vor.
    pub(super) fn start_work(&mut self, i: usize, work: Work) {
        let s = &mut self.soldiers[i];
        if s.work.is_none() {
            s.work = Some((work, WORK_SECS));
        }
    }

    /// Schuss oder Wurf: Die Hände sind nicht mehr frei. Der Klick mit dem Defibrillator gehört dagegen zum Wiederbeleben.
    pub(super) fn drop_work(&mut self, i: usize) {
        let s = &mut self.soldiers[i];
        if !matches!(s.work, Some((Work::Revive(_), _))) {
            s.work = None;
        }
    }

    /// Kann die Tätigkeit weitergehen?
    fn can_work(&self, i: usize, work: Work) -> bool {
        let s = &self.soldiers[i];
        s.alive && match work {
            Work::Locker(k) => self.locker_serves(i, k),
            Work::Heal => s.class == Class::Medic,
            Work::Revive(id) => s.vehicle.is_none() && s.slot == 2 && self.index_of(id).is_some_and(|k| self.revivable(s.team, s.pos, k)),
        }
    }

    pub(super) fn step_work(&mut self) {
        for i in 0..self.soldiers.len() {
            let Some((work, left)) = self.soldiers[i].work else { continue };
            if !self.round.playing() || !self.can_work(i, work) {
                self.soldiers[i].work = None;
                continue;
            }
            if let Work::Revive(id) = work {
                // Solange jemand hilft, läuft die Liegezeit nicht ab.
                let k = self.index_of(id).unwrap();
                let o = &mut self.soldiers[k];
                if o.down_t > 0.0 {
                    o.down_t += DT;
                    if o.bot.is_some() {
                        o.respawn_t += DT;
                    }
                }
            }
            if self.soldiers[i].reload_t > 0.0 {
                continue;
            }
            if left > DT {
                self.soldiers[i].work = Some((work, left - DT));
                continue;
            }
            self.soldiers[i].work = None;
            match work {
                Work::Locker(k) => self.open_locker(i, k),
                Work::Heal => self.heal_pulse(i),
                Work::Revive(id) => self.revive(self.soldiers[i].id, self.index_of(id).unwrap()),
            }
        }
    }

    /// Für den Balken im HUD: Kennung (Bit 5–7) und Restzeit in Zehntelsekunden (Bit 0–4), 0 ohne Tätigkeit.
    pub(super) fn work_byte(&self, i: usize) -> u8 {
        let me = &self.soldiers[i];
        let helper = || self.soldiers.iter().filter_map(|s| s.work).filter(|(w, _)| *w == Work::Revive(me.id)).map(|(_, left)| left).min_by(f32::total_cmp);
        let (kind, left) = match me.work {
            Some((Work::Locker(k), left)) => (1 + self.level.lockers[k].medical as u8, left),
            Some((Work::Heal, left)) => (3, left),
            Some((Work::Revive(_), left)) => (4, left),
            None if !me.alive => match helper() {
                Some(left) => (BEING_REVIVED, left),
                None => return 0,
            },
            None => return 0,
        };
        kind << 5 | (left * 10.0).ceil().clamp(0.0, 31.0) as u8
    }
}
