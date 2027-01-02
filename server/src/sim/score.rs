//! Rangliste: zählt Abschüsse, Hilfen, Fahrzeuge, Versorgung und Eroberungen einzeln und errechnet daraus Punkte.
//! Versorgung zählt nach dem, was sie gebracht hat, nicht nach Tastendrücken.
use super::*;

pub const KILL: u32 = 100;
pub const ASSIST: u32 = 50;
/// Eine Versorgung: `HEAL_STEP` geheilte oder `REPAIR_STEP` reparierte Trefferpunkte.
pub const SUPPORT: u32 = 50;
/// Eine Wiederbelebung zählt als Versorgung und bringt dies obendrauf.
pub const REVIVE_EXTRA: u32 = 50;
pub const CAPTURE: u32 = 200;
/// So viel kostet ein Ausfall; unter null fällt niemand.
pub const DEATH: u32 = 25;

/// Geheilte Trefferpunkte anderer je Versorgung.
const HEAL_STEP: f32 = 50.0;
/// Anteil der vollen Trefferpunkte eines Fahrzeugs je Versorgung.
const REPAIR_STEP: f32 = 0.2;
/// So viel Schaden an einer Person, als Anteil an vollen Trefferpunkten auch am Fahrzeug, gilt als Hilfe beim Abschuss.
const ASSIST_SHARE: f32 = 0.25;
/// So weit muss jemand die Leiste eines Ziels mitbewegt haben, damit ihm die Eroberung zählt.
const CAPTURE_SHARE: f32 = 0.1;

/// Punkte für ein zerstörtes Fahrzeug; wer geholfen hat, bekommt die Hälfte.
pub fn vehicle_worth(kind: u8) -> u32 {
    match kind {
        vehicles::KIND_CRUISER => 500,
        vehicles::KIND_TANK | vehicles::KIND_HELI | vehicles::KIND_PLANE => 300,
        vehicles::KIND_BOAT => 200,
        _ => 150, // feste Geschütze
    }
}

/// Was ein Soldat in dieser Runde neben Abschüssen und Ausfällen beigetragen hat.
#[derive(Clone, Default, Debug)]
pub struct Score {
    pub assists: u16,
    pub vehicles: u16,
    pub support: u16,
    pub captures: u16,
    /// Punkte, die nicht aus den Zahlen allein folgen: Art der Fahrzeuge und Wiederbelebungen.
    extra: u32,
    /// Angefangene Versorgung, 1 = eine ganze.
    aid: f32,
    /// Selbst mitbewegter Teil der Leiste je Ziel seit deren letztem Stillstand am Ende.
    push: [f32; MAX_OBJECTIVES],
}

impl Score {
    fn help(&mut self, share: f32) {
        self.aid += share;
        // Rundungsreste vieler kleiner Schweißpunkte sollen keine ganze Versorgung kosten.
        while self.aid >= 0.999 {
            self.aid = (self.aid - 1.0).max(0.0);
            self.support = self.support.saturating_add(1);
        }
    }

    pub(super) fn forget_pushes(&mut self) {
        self.push = [0.0; MAX_OBJECTIVES];
    }
}

/// Schaden eines Gegners, der noch nicht repariert oder ausgeheilt ist.
#[derive(Clone, Copy, Debug)]
pub struct Wound {
    /// 0, wenn es den Schützen nicht mehr gibt.
    by: u8,
    team: u8,
    amount: f32,
}

fn add_wound(wounds: &mut Vec<Wound>, by: u8, team: u8, amount: f32) {
    match wounds.iter_mut().find(|w| w.by == by && w.team == team) {
        Some(w) => w.amount += amount,
        None => wounds.push(Wound { by, team, amount }),
    }
}

impl Soldier {
    pub fn points(&self) -> u16 {
        let s = &self.score;
        let earned = self.kills as u32 * KILL + s.assists as u32 * ASSIST + s.support as u32 * SUPPORT + s.captures as u32 * CAPTURE + s.extra;
        earned.saturating_sub(self.deaths as u32 * DEATH).min(u16::MAX as u32) as u16
    }
}

impl World {
    /// Merkt sich vor einem Treffer, wer wie viel Schaden macht.
    pub(super) fn note_wound(&mut self, i: usize, attacker: u8, dmg: f32) {
        let team = self.index_of(attacker).map(|a| self.soldiers[a].team);
        let s = &mut self.soldiers[i];
        if s.hp >= 100.0 {
            s.wounds.clear();
        }
        if let Some(team) = team.filter(|t| *t != s.team) {
            add_wound(&mut s.wounds, attacker, team, dmg.min(s.hp));
        }
    }

    /// Abschuss und Hilfen, wenn Soldat `i` fällt.
    pub(super) fn credit_kill(&mut self, i: usize, attacker: u8) {
        let team = self.soldiers[i].team;
        let wounds = std::mem::take(&mut self.soldiers[i].wounds);
        if let Some(a) = self.index_of(attacker).filter(|a| self.soldiers[*a].team != team) {
            self.soldiers[a].kills = self.soldiers[a].kills.saturating_add(1);
        }
        for a in self.assistants(&wounds, attacker, 100.0 * ASSIST_SHARE) {
            if self.soldiers[a].team != team {
                self.soldiers[a].score.assists = self.soldiers[a].score.assists.saturating_add(1);
            }
        }
    }

    fn assistants(&self, wounds: &[Wound], attacker: u8, least: f32) -> Vec<usize> {
        wounds.iter().filter(|w| w.by != attacker && w.amount >= least)
            .filter_map(|w| self.index_of(w.by).filter(|a| self.soldiers[*a].team == w.team)).collect()
    }

    /// Wie `note_wound` für ein Fahrzeug.
    pub(super) fn note_vehicle_wound(&mut self, k: usize, attacker: u8, dmg: f32) {
        let team = self.index_of(attacker).map(|a| self.soldiers[a].team);
        let v = &mut self.vehicles[k];
        if v.hp >= vehicles::spec(v.kind).hp {
            v.wounds.clear();
        }
        if let Some(team) = team {
            add_wound(&mut v.wounds, attacker, team, dmg.min(v.hp));
        }
    }

    /// Fahrzeug zerstört; `attacker` 0, wenn es ohne letzten Treffer verloren ging, etwa beim Absturz.
    /// Das noch unbenutzte Fahrzeug der eigenen Seite zu zerstören ist erlaubt, bringt aber nichts.
    pub(super) fn credit_vehicle(&mut self, k: usize, attacker: u8) {
        let side = self.vehicle_side(k);
        let (kind, hp) = (self.vehicles[k].kind, self.vehicles[k].hp);
        let full = vehicles::spec(kind).hp;
        let wounds = std::mem::take(&mut self.vehicles[k].wounds);
        let worth = vehicle_worth(kind);
        if let Some(a) = self.index_of(attacker).filter(|a| self.soldiers[*a].team != side) {
            let s = &mut self.soldiers[a].score;
            s.vehicles = s.vehicles.saturating_add(1);
            s.extra += worth;
        }
        // Längst vollständig instand gesetzt: Die alten Treffer haben zum Verlust nichts beigetragen.
        if attacker == 0 && hp >= full {
            return;
        }
        for a in self.assistants(&wounds, attacker, full * ASSIST_SHARE) {
            if self.soldiers[a].team != side {
                let s = &mut self.soldiers[a].score;
                s.assists = s.assists.saturating_add(1);
                s.extra += worth / 2 - ASSIST;
            }
        }
    }

    /// Geheilte Trefferpunkte an anderen.
    pub(super) fn credit_heal(&mut self, i: usize, healed: f32) {
        self.soldiers[i].score.help(healed / HEAL_STEP);
    }

    pub(super) fn credit_revive(&mut self, medic: u8) {
        if let Some(i) = self.index_of(medic) {
            let s = &mut self.soldiers[i].score;
            s.support = s.support.saturating_add(1);
            s.extra += REVIVE_EXTRA;
        }
    }

    /// Reparierte Trefferpunkte. Es zählt nur Schaden der Gegenseite, sonst ließe sich ein unbenutztes eigenes
    /// Fahrzeug immer wieder beschießen und reparieren.
    pub(super) fn credit_repair(&mut self, i: usize, k: usize, restored: f32) {
        let team = self.soldiers[i].team;
        let v = &mut self.vehicles[k];
        let mut left = restored;
        for w in v.wounds.iter_mut().filter(|w| w.team != team) {
            let part = w.amount.min(left);
            w.amount -= part;
            left -= part;
        }
        v.wounds.retain(|w| w.amount > 0.0);
        let full = vehicles::spec(v.kind).hp;
        self.soldiers[i].score.help((restored - left) / (full * REPAIR_STEP));
    }

    /// Die Leiste von Ziel `k` hat sich um `step` bewegt, weil `team` dort in der Überzahl ist.
    pub(super) fn credit_push(&mut self, k: usize, team: u8, step: f32) {
        let obj = &self.level.objectives[k];
        let there: Vec<usize> = (0..self.soldiers.len()).filter(|i| self.soldiers[*i].team == team && self.on_objective(&self.soldiers[*i], obj)).collect();
        for i in there {
            self.soldiers[i].score.push[k] += step;
        }
    }

    /// Ziel `k` gehört jetzt `team`: Es zählt allen, die spürbar mitgeholfen haben, auch wer dabei gefallen ist.
    pub(super) fn credit_capture(&mut self, k: usize, team: u8) {
        for s in self.soldiers.iter_mut().filter(|s| s.team == team && s.score.push[k] >= CAPTURE_SHARE) {
            s.score.captures = s.score.captures.saturating_add(1);
        }
    }

    /// Die Leiste ruht wieder an einem Ende: Der nächste Angriff beginnt von vorn.
    pub(super) fn settle_pushes(&mut self, k: usize) {
        for s in &mut self.soldiers {
            s.score.push[k] = 0.0;
        }
    }

    /// Die Kennung wird neu vergeben: Ihr Schaden bleibt stehen, zählt aber niemandem mehr als Hilfe.
    pub(super) fn forget_wounds(&mut self, id: u8) {
        let wounds = self.soldiers.iter_mut().flat_map(|s| &mut s.wounds).chain(self.vehicles.iter_mut().flat_map(|v| &mut v.wounds));
        for w in wounds.filter(|w| w.by == id) {
            w.by = 0;
        }
    }
}
