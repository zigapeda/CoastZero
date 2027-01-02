//! Autoritative Spielsimulation mit festem Takt. Kennt kein Netzwerk.

pub mod assault;
pub mod bots;
pub mod combat;
pub mod cover;
pub mod ferry;
pub mod fleet;
pub mod gear;
pub mod kit;
pub mod mortar;
mod night;
pub mod pings;
pub mod goals;
pub mod round;
pub mod routes;
pub mod score;
mod senses;
pub mod service;
pub mod snapshot;
pub mod tactics;
pub mod transport;
pub mod vehicles;
pub mod work;

#[cfg(test)]
mod tests;

use std::collections::VecDeque;

use crate::level::*;
use crate::math::*;
use crate::nav::Nav;
use work::{Work, WORK_SECS};
use crate::rotation::{self, Leg, Stop, Weather};

pub const TICK_RATE: u32 = 30;
pub const DT: f32 = 1.0 / TICK_RATE as f32;
/// Team 1 und Team 2, Menschen und Bots gemischt. Die Namen stammen aus der Zeit, als es nur Menschen gegen Bots gab.
/// `Level`, `Round::mode` und `Round::progress` beschreiben die Lage aus Sicht von Team 1.
pub const TEAM_PLAYERS: u8 = 0;
pub const TEAM_BOTS: u8 = 1;
/// Bis zu dieser Höhe über Grund zählt das gegnerische Hauptquartier; darüber fliegt man nur vorbei.
const HQ_CEILING: f32 = 15.0;
/// Keiner Seite: ein Flugzeug, dessen Stützpunkt gerade neutral ist. Beide Seiten können es beschädigen.
pub const TEAM_NONE: u8 = 255;
/// So viele Figuren passen in einen Snapshot, Menschen und Bots zusammen.
pub const MAX_SOLDIERS: usize = 64;
pub const MIN_PLAYERS: usize = 2;
/// Schwierigkeitsgrade: Attrappen bleiben auf ihren Posten, in der Übung spielt die volle KI ohne Schaden.
pub const DUMMY: u8 = 0;
pub const PRACTICE: u8 = 1;
pub const EASY: u8 = 2;
pub const NORMAL: u8 = 3;
pub const HARD: u8 = 4;
pub const EXTREME: u8 = 5;
pub const MAX_DIFFICULTY: u8 = EXTREME;
/// Gefallene Bots kommen frühestens danach zurück; so lange kann ein Bot-Sanitäter sie retten.
pub const BOT_DOWN_SECS: f32 = 12.0;
/// Menschen haben die Kennungen 1 bis `MAX_SOLDIERS`, dann kommen die Bots von Team 2 und die von Team 1.
pub const FIRST_BOT_ID: u8 = 68;
pub const FIRST_ALLY_ID: u8 = FIRST_BOT_ID + MAX_SOLDIERS as u8;

pub fn enemy_of(team: u8) -> u8 {
    if team == TEAM_BOTS { TEAM_PLAYERS } else { TEAM_BOTS }
}

pub fn first_bot(team: u8) -> u8 {
    if team == TEAM_BOTS { FIRST_BOT_ID } else { FIRST_ALLY_ID }
}
/// Positionshistorie für die Lag-Kompensation.
pub const HISTORY: usize = 16;
pub const MAX_REWIND_TICKS: f32 = 8.0;
pub const EYE: f32 = 1.6;
pub const CROUCH_DROP: f32 = 0.55;
pub const PRONE_DROP: f32 = 1.15;
/// Kriechtempo im Liegen; Gegenstücke in client/scripts/game.gd
pub const PRONE_PACE: f32 = 0.25;
/// Tiefer im Wasser kann man nicht liegen.
pub const PRONE_MIN: f32 = -0.15;
/// Höhe der Trefferbox im Stehen.
pub const BODY_HEIGHT: f32 = 1.85;
pub const STANCE_JUMP: u8 = 1;
pub const STANCE_CROUCH: u8 = 2;
pub const STANCE_PRONE: u8 = 4;
/// Am Steuer eines Flugzeugs: Schräglage halten, statt nach der Kurve von selbst waagerecht zu gehen.
pub const STANCE_BANK: u8 = 8;
/// Im Fahrzeug steht in den oberen vier Bits der gewünschte Platz (1 bis 8, 0 keiner).
const STANCE_SEAT_SHIFT: u8 = 4;
/// So lange bleibt ein zu früher Klick vorgemerkt.
pub const CLICK_BUFFER: f32 = 0.3;
/// Sinkgeschwindigkeit am Fallschirm; Gegenstück: CHUTE_SINK in client/scripts/game.gd
pub const CHUTE_SINK: f32 = 6.0;
/// Erst so nah über dem Boden geht der Schirm auf, darüber fällt der Springer frei und ist ein schlechtes Ziel.
/// Gegenstücke: CHUTE_OPEN und die drei folgenden in client/scripts/game.gd
pub const CHUTE_OPEN: f32 = 24.0;
const CHUTE_BRAKE: f32 = 60.0;
const DIVE_MAX: f32 = 38.0;
/// Im freien Fall lenkt er so viel schneller als zu Fuß.
const DIVE_PACE: f32 = 2.4;
/// So lange liegt ein Gefallener und kann wiederbelebt werden.
pub const DOWN_SECS: f32 = 20.0;
/// Wartezeit bis zum Wiedereinstieg, sobald der Ausfall bestätigt oder die Liegezeit um ist.
pub const RESPAWN_SECS: f32 = 6.0;
/// So nah müssen Gegner sein, damit ihr Blick beim Einstieg zählt.
const SPAWN_WATCH: f32 = 100.0;
/// So lange nach dem Einstieg gilt eine neue Klasse sofort.
const FRESH_TICKS: u32 = TICK_RATE / 2;
/// `Cmd::spawn`: 1 = Basis, 2 = zweite Basis, falls die Map eine hat, danach
/// die eigenen Ziele (siehe `World::goal_spawn`), 0 = noch nichts gewählt.
pub const SPAWN_BASE: u8 = 1;
pub const SPAWN_SECOND_BASE: u8 = 2;
/// Der Server wählt den Platz wie zu Rundenbeginn (`World::rally_for`); für Testclients ohne Karte.
pub const SPAWN_ANY: u8 = 255;

#[derive(Clone, Debug)]
pub struct Config {
    /// Plätze für Menschen und Bots zusammen, höchstens `MAX_SOLDIERS`.
    pub players: usize,
    /// Füllen Bots die freien Plätze?
    pub bots: bool,
    /// So viele der Plätze gehören Team 1, der Rest Team 2. Daran halten sich nur die Bots; Menschen wählen frei.
    pub team_one: usize,
    /// 0 = Bots richten keinen Schaden an, 1 = normal, 2 = schwer, 3 = extrem (siehe `tactics::skill`).
    pub difficulty: u8,
    /// Nachschub der Angreifer je Kopf bei gleich großen Teams, siehe `Round::issue`.
    pub supply: u32,
    /// Zeitlimit je Runde in Sekunden, für alle Modi gleich.
    pub time_s: u32,
    /// Sekunden, die eine einzelne Person zum Einnehmen braucht.
    pub capture_secs: f32,
    pub seed: u64,
    /// Eigener Startwert für ausgewürfeltes Wetter; der echte Server nimmt die Uhrzeit, sonst begänne er immer gleich.
    pub weather_seed: u64,
    /// Mapreihenfolge; nach dem letzten Eintrag beginnt sie von vorn.
    pub rotation: Vec<Stop>,
}

impl Default for Config {
    fn default() -> Self {
        Config {
            players: 32,
            bots: true,
            team_one: 16,
            difficulty: NORMAL,
            supply: 5,
            time_s: 15 * 60,
            capture_secs: 24.0,
            seed: 1944,
            weather_seed: 1944,
            rotation: vec![Stop { map: 0, back: false, both: true, night: false, weather: Weather::Clear }],
        }
    }
}

impl Config {
    /// Für Protokoll und Serverstart.
    pub fn crew_text(&self) -> String {
        let bots = if self.bots { format!("Bots im Verhältnis {}:{}", self.team_one, self.players - self.team_one) } else { "keine Bots".to_string() };
        format!("{} Plätze, {bots}", self.players)
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Class {
    Rifle = 0,
    Sniper = 1,
    Medic = 2,
    Engineer = 3,
}

impl Class {
    pub fn from_u8(v: u8) -> Class {
        match v {
            1 => Class::Sniper,
            2 => Class::Medic,
            3 => Class::Engineer,
            _ => Class::Rifle,
        }
    }
}

/// Ein Eingabekommando entspricht genau einem 30-Hz-Schritt des Clients.
#[derive(Clone, Copy, Debug, Default)]
pub struct Cmd {
    pub seq: u32,
    pub buttons: u8,
    pub yaw: f32,
    pub pitch: f32,
    /// Server-Tick, den der Client beim Zielen darstellt.
    pub view_tick: f32,
    pub shot: u8,
    pub use_: u8,
    pub ability: u8,
    pub reload: u8,
    pub restart: u8,
    pub class: u8,
    pub stance: u8,
    /// Gewünschter Slot: 0 Hauptwaffe, 1 Pistole, 2 und 3 Ausrüstung.
    pub slot: u8,
    /// Zähler: Ausfall bestätigen, nicht länger auf Hilfe warten.
    pub confirm: u8,
    /// Gewünschter Einstiegspunkt, siehe `SPAWN_BASE`.
    pub spawn: u8,
    /// Gewünschtes Team: 1 oder 2, 0 = noch keins gewählt.
    pub team: u8,
    /// Taschenlampe an (1) oder aus.
    pub lamp: u8,
    /// Zähler: Leuchtrakete abschießen.
    pub flare: u8,
    /// Gewünschte Anbauteile der Hauptwaffe, siehe `kit::Kit`; gelten ab dem nächsten Einstieg.
    pub kit: u16,
    /// Zähler: Marke der Art `ping_kind` bei `ping_at` setzen, siehe `pings`.
    pub ping: u8,
    pub ping_kind: u8,
    pub ping_at: V3,
}

#[derive(Default)]
pub struct Human {
    pub queue: VecDeque<Cmd>,
    pub newest_seq: u32,
    pub ack_seq: u32,
    pub credit: f32,
    /// Zählerstände (shot, use, ability, reload, restart, confirm, flare, ping); None bis zum ersten Kommando.
    pub counters: Option<[u8; 8]>,
    pub wanted_class: u8,
    pub wanted_kit: u16,
    pub wanted_spawn: u8,
    pub wanted_team: u8,
    /// Noch nie eingestiegen: Der erste Einstieg kostet keinen Nachschub.
    pub fresh: bool,
    /// Ticks in Folge mit mehr als einem wartenden Kommando.
    pub backlog: u32,
    /// Ticks in Folge mit mehr als drei wartenden Kommandos.
    pub stuck: u32,
    pub sent: snapshot::Sent,
}

pub struct Soldier {
    pub id: u8,
    pub team: u8,
    pub class: Class,
    pub name: String,
    pub pos: V3,
    pub yaw: f32,
    pub pitch: f32,
    pub buttons: u8,
    pub vy: f32,
    /// Hängt am Fallschirm, bis Boden oder Wasser erreicht sind.
    pub chute: bool,
    /// In diesem Sprung den Schirm von Hand geöffnet, schon über CHUTE_OPEN.
    pub canopy: bool,
    pub crouching: bool,
    pub prone: bool,
    pub hp: f32,
    pub alive: bool,
    pub respawn_t: f32,
    /// Tick des letzten Einstiegs.
    pub spawned: u32,
    /// Restliche Liegezeit, in der ein Sanitäter des eigenen Teams helfen kann.
    pub down_t: f32,
    /// Sekunden im gegnerischen Hauptquartier; nach OUTSIDE_SECS ist man tot.
    pub hq_t: f32,
    pub slot: u8,
    /// Magazine von Hauptwaffe und Pistole.
    pub ammo: [u16; 2],
    /// Ersatzmunition dazu; Bots laden unbegrenzt nach.
    pub reserve: [u16; 2],
    /// Hauptwaffe in der Hand: anfangs die der Klasse, nach dem Aufheben die eines Gefallenen.
    pub primary: Class,
    /// Anbauteile der Hauptwaffe in der Hand.
    pub kit: kit::Kit,
    /// Hat beim Fallen seine Hauptwaffe liegen lassen.
    pub dropped: bool,
    /// Vorrat der Ausrüstung und Sekunden bis zum nächsten Stück.
    pub charges: [u8; gear::GADGETS],
    pub recharge: [f32; gear::GADGETS],
    /// Übrige Leuchtraketen und die Zeit bis zur nächsten.
    pub flares: u8,
    pub flare_cd: f32,
    pub lamp: bool,
    /// Restliche Kadenzzeit der weggesteckten Hauptwaffe.
    pub stowed_cd: f32,
    /// So lange lädt der Mörser noch, auch weggesteckt.
    pub mortar_cd: f32,
    /// So lange gibt der Munitionsschrank noch keine weiteren Geräte aus.
    pub locker_cd: f32,
    /// Von einem Sensor der Gegner erfasst: Bots spüren ihn auf, Menschen sehen ihn markiert.
    pub spotted: bool,
    pub reload_t: f32,
    pub cooldown: f32,
    pub ability_cd: f32,
    /// Laufende Tätigkeit und ihre Restzeit, siehe work.rs.
    pub work: Option<(Work, f32)>,
    pub fired_t: f32,
    /// Der letzte Schuss kam aus einem Schalldämpfer: kein Mündungsfeuer.
    pub fired_quiet: bool,
    pub queued_shot: f32,
    /// So lange holt ein Mensch schon zum Granatenwurf aus.
    pub throw_t: Option<f32>,
    /// (Fahrzeugindex, Sitz)
    pub vehicle: Option<(usize, usize)>,
    pub kills: u16,
    pub deaths: u16,
    /// Übrige Beiträge zur Rangliste, siehe score.rs.
    pub score: score::Score,
    /// Wer ihn seit der letzten vollen Gesundheit verletzt hat.
    pub wounds: Vec<score::Wound>,
    pub history: [V3; HISTORY],
    pub human: Option<Human>,
    pub bot: Option<bots::Bot>,
}

impl Soldier {
    fn move_on_foot(&mut self, level: &Level, boats: &[Footprint], stance: u8) {
        let swimming = self.swimming(level);
        let scoped = !swimming && self.heavy_scope();
        self.prone = !self.chute && self.vy == 0.0 && self.pos.y > level.water(self.pos.x, self.pos.z) + PRONE_MIN && stance & STANCE_PRONE != 0 && stance & STANCE_JUMP == 0;
        self.crouching = !swimming && !self.chute && !self.prone && stance & STANCE_CROUCH != 0;
        if self.chute {
            return self.glide(level, boats, self.buttons, scoped);
        }
        let (buttons, pace) = if self.prone {
            (self.buttons & !BTN_SPRINT, PRONE_PACE)
        } else if self.crouching {
            (self.buttons & !BTN_SPRINT, 0.5)
        } else {
            (self.buttons, 1.0)
        };
        let pace = if scoped { pace * SCOPE_PACE } else { pace };
        (self.pos, self.vy) = level.step_foot(self.pos, self.vy, self.yaw, buttons, DT, pace, stance & STANCE_JUMP != 0 && !scoped);
        self.pos = level.push_from_vehicles(boats, self.pos);
        // Im Fenster hockt man, auch ohne die Ducken-Taste.
        if level.cramped(self.pos) {
            self.crouching = true;
            self.prone = false;
        }
    }

    /// Im freien Fall, weil der Schirm weder von Hand noch von selbst offen ist?
    fn diving(&self, level: &Level) -> bool {
        let ground = level.floor_at(self.pos.x, self.pos.z, self.pos.y).max(level.water(self.pos.x, self.pos.z));
        self.chute && !self.canopy && self.pos.y - ground > CHUTE_OPEN
    }

    /// Ein Schritt am Fallschirm bis zu Boden oder Wasser: hoch oben im freien Fall, unten am offenen Schirm im Gehtempo.
    fn glide(&mut self, level: &Level, boats: &[Footprint], buttons: u8, scoped: bool) {
        let dives = self.diving(level);
        let vy = if dives { self.vy.max(GRAVITY * DT - DIVE_MAX) } else { (self.vy + CHUTE_BRAKE * DT).min(GRAVITY * DT - CHUTE_SINK).max(self.vy) };
        (self.pos, self.vy) = level.step_foot(self.pos, vy, self.yaw, buttons & !BTN_SPRINT, DT, if scoped { SCOPE_PACE } else if dives { DIVE_PACE } else { 1.0 }, false);
        self.pos = level.push_from_vehicles(boats, self.pos);
        self.chute = self.vy != 0.0;
    }

    /// Im tiefen Wasser: langsamer, ohne Waffen, Ducken und Springen.
    pub fn swimming(&self, level: &Level) -> bool {
        self.vehicle.is_none() && level.swims(self.pos)
    }

    fn stance_drop(&self) -> f32 {
        if self.prone { PRONE_DROP } else if self.crouching { CROUCH_DROP } else { 0.0 }
    }

    /// Augenhöhe: Darüber sieht jemand hinweg, dort ragt er selbst über niedrige Deckung.
    fn head(&self) -> V3 {
        self.pos.add(v3(0.0, EYE - self.stance_drop(), 0.0))
    }

    fn chest(&self) -> V3 {
        self.pos.add(v3(0.0, if self.prone { 0.3 } else if self.crouching { 0.75 } else { 1.1 }, 0.0))
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Event {
    pub id: u16,
    pub tick: u32,
    pub kind: u8,
    pub a: u8,
    pub b: u8,
    /// Bei EV_HIT der Schaden, Bit 7 für Kopftreffer; sonst 0.
    pub value: u8,
    pub from: V3,
    pub to: V3,
}

pub const EV_SHOT: u8 = 1;
pub const EV_HIT: u8 = 2;
pub const EV_DEATH: u8 = 3;
pub const EV_EXPLOSION: u8 = 4;
pub const EV_HEAL: u8 = 5;
pub const EV_CAPTURE: u8 = 6;
pub const EV_MESSAGE: u8 = 7;
pub const EV_REVIVE: u8 = 8;
pub const EV_REPAIR: u8 = 9;
/// Treffer an einem Fahrzeug: a Fahrzeug, b Schütze, `value` der Schaden (0 = prallt ab).
pub const EV_VEHICLE_HIT: u8 = 10;
/// Schrank benutzt: `b` 0 = Munition, 1 = Heilung.
pub const EV_LOCKER: u8 = 11;

pub const MSG_TOO_DEEP: u8 = 1;
pub const MSG_NO_TICKETS: u8 = 2;
pub const MSG_SEAT_FULL: u8 = 3;
pub const MSG_LOCKED: u8 = 4;

pub struct Weapon {
    pub interval: f32,
    pub damage: f32,
    pub magazine: u16,
    pub reload: f32,
    pub spread_hip: f32,
    pub spread_aim: f32,
    pub range: f32,
    pub auto: bool,
    /// Entfernungen mit vollem Schaden; die Anzeige im Client (GUN_SWEET in game.gd) nennt dieselben.
    pub sweet: (f32, f32),
    /// Anteil des Schadens direkt vor der Mündung und am Ende der Reichweite.
    pub close: f32,
    pub far: f32,
    /// Anteil des Schadens, der hinter einer getroffenen Person noch ankommt; 0 = kein Durchschlag.
    pub through: f32,
}

impl Weapon {
    /// Anteil des Schadens in dieser Entfernung.
    pub fn power_at(&self, dist: f32) -> f32 {
        let (from, to) = self.sweet;
        if dist < from {
            self.close + (1.0 - self.close) * dist / from
        } else if dist > to {
            1.0 + (self.far - 1.0) * ((dist - to) / (self.range - to)).min(1.0)
        } else {
            1.0
        }
    }
}

pub fn weapon(class: Class) -> Weapon {
    match class {
        Class::Rifle => Weapon { interval: 0.13, damage: 26.0, magazine: 30, reload: 2.0, spread_hip: 0.014, spread_aim: 0.0035, range: 150.0, auto: true, sweet: (10.0, 55.0), close: 0.9, far: 0.5, through: 0.35 },
        Class::Sniper => Weapon { interval: 1.2, damage: 80.0, magazine: 5, reload: 2.6, spread_hip: 0.05, spread_aim: 0.0005, range: 300.0, auto: false, sweet: (0.0, 140.0), close: 1.0, far: 0.35, through: 0.6 },
        Class::Medic => Weapon { interval: 0.1, damage: 20.0, magazine: 32, reload: 1.8, spread_hip: 0.022, spread_aim: 0.011, range: 80.0, auto: true, sweet: (0.0, 18.0), close: 1.0, far: 0.4, through: 0.0 },
        Class::Engineer => Weapon { interval: 0.115, damage: 20.0, magazine: 25, reload: 1.9, spread_hip: 0.02, spread_aim: 0.0018, range: 170.0, auto: true, sweet: (35.0, 90.0), close: 0.8, far: 0.65, through: 0.4 },
    }
}

/// Ersatzmagazine zu Beginn: Hauptwaffe und Pistole.
pub const SPARE_MAGAZINES: [u16; 2] = [4, 3];

/// Volle Ersatzmunition einer Waffe im Slot 0 (Hauptwaffe `class`) oder 1 (Pistole).
pub fn spare(class: Class, slot: u8) -> u16 {
    gun(class, slot).magazine * SPARE_MAGAZINES[(slot != 0) as usize]
}

/// Schusswaffe im Slot: 0 Hauptwaffe der Klasse, sonst die Pistole.
pub fn gun(class: Class, slot: u8) -> Weapon {
    if slot == 0 {
        return weapon(class);
    }
    Weapon { interval: 0.18, damage: 30.0, magazine: 12, reload: 1.3, spread_hip: 0.018, spread_aim: 0.007, range: 70.0, auto: false, sweet: (0.0, 15.0), close: 1.0, far: 0.4, through: 0.0 }
}

pub const HEAL_RADIUS: f32 = 9.0;
pub const HEAL_AMOUNT: f32 = 55.0;
pub const HEAL_COOLDOWN: f32 = 8.0;

pub struct World {
    pub cfg: Config,
    /// Alle Runden der Mapreihenfolge und die Stelle, an der sie steht.
    legs: Vec<Leg>,
    leg: usize,
    /// Die laufende Runde; nach einem Mapwechsel durch den Admin muss sie nicht in der Reihenfolge stehen.
    current: Leg,
    pub level: Level,
    pub nav: Nav,
    /// Seekarte, wo Angreifer von Schiffen aus kommen, siehe `ferry`.
    pub sea: Option<ferry::Sea>,
    pub rng: Rng,
    weather_rng: Rng,
    pub tick: u32,
    pub soldiers: Vec<Soldier>,
    /// Menschen mit abgerissener Verbindung: nicht im Spiel, aber Nummer und Platz bleiben bis zum Rundenende ihre.
    parked: Vec<Soldier>,
    pub vehicles: Vec<vehicles::Vehicle>,
    pub round: round::Round,
    pub events: VecDeque<Event>,
    next_event: u16,
    /// Neustart erst am Ende des Schritts: er baut die Soldatenliste um.
    restart_pending: bool,
    /// Wartezeit bis zum nächsten Bot-Nachschub je Ziel.
    pub reinforce_cd: [[f32; MAX_OBJECTIVES]; 2],
    /// Wartezeit bis zum nächsten Sturmtrupp, siehe `goals`.
    raid_cd: [f32; 2],
    /// Nummer des zuletzt gebildeten Sturmtrupps.
    last_squad: u32,
    /// Wege der Sturmtrupps, siehe `routes`.
    pub plans: Vec<routes::Plan>,
    /// Taktik der Angreifer, siehe `assault`.
    pub assault: assault::Assault,
    pub devices: Vec<gear::Device>,
    next_device: u8,
    pub pings: Vec<pings::Ping>,
    next_ping: u8,
    /// Je Fenster von `Level::fallen` der Tick der letzten Änderung; 0, solange dort alles steht wie am Anfang.
    fallen_at: Vec<u32>,
}

impl World {
    pub fn new(mut cfg: Config) -> World {
        cfg.players = cfg.players.clamp(MIN_PLAYERS, MAX_SOLDIERS);
        cfg.team_one = cfg.team_one.min(cfg.players);
        let legs = rotation::legs(&cfg.rotation);
        let level = Level::load(legs[0].map, legs[0].reversed);
        let nav = Nav::build(&level);
        let sea = ferry::Sea::chart(&level, &nav);
        let rng = Rng::new(cfg.seed);
        let mut weather_rng = Rng::new(cfg.weather_seed);
        let current = Leg { weather: legs[0].weather.roll(&mut weather_rng), ..legs[0] };
        let vehicles = vehicles::park(&level);
        let round = round::Round::new(&cfg, 0, &level);
        let mut w = World {
            cfg,
            current,
            legs,
            leg: 0,
            level,
            nav,
            sea,
            rng,
            weather_rng,
            tick: 0,
            soldiers: vec![],
            parked: vec![],
            vehicles,
            round,
            events: VecDeque::new(),
            next_event: 1,
            restart_pending: false,
            reinforce_cd: [[0.0; MAX_OBJECTIVES]; 2],
            raid_cd: [0.0; 2],
            last_squad: 0,
            plans: vec![],
            assault: Default::default(),
            devices: vec![],
            next_device: 0,
            pings: vec![],
            next_ping: 0,
            fallen_at: vec![],
        };
        w.spawn_all_bots();
        w
    }

    /// Die laufende Runde.
    pub fn leg(&self) -> Leg {
        self.current
    }

    fn next_index(&self) -> usize {
        (self.leg + 1) % self.legs.len()
    }

    pub fn next_leg(&self) -> Leg {
        self.legs[self.next_index()]
    }

    /// Nächste Runde der Reihenfolge, bei Bedarf auf einer anderen Map oder von der anderen Seite.
    pub fn next_round(&mut self) {
        self.leg = self.next_index();
        self.begin(self.legs[self.leg]);
    }

    /// Wechselt sofort. Steht die Runde in der Reihenfolge, geht es von dort weiter, sonst ist sie ein
    /// Abstecher, nach dem die Reihenfolge an der alten Stelle weiterläuft.
    pub fn change_map(&mut self, to: Leg) {
        let same = |l: &Leg| Leg { weather: to.weather, ..*l } == to;
        if let Some(k) = self.legs.iter().position(|l| *l == to).or_else(|| self.legs.iter().position(same)) {
            self.leg = k;
        }
        self.begin(to);
    }

    fn begin(&mut self, now: Leg) {
        self.restart_pending = false;
        let now = Leg { weather: now.weather.roll(&mut self.weather_rng), ..now };
        let before = std::mem::replace(&mut self.current, now);
        if now != before {
            self.level = Level::load(now.map, now.reversed);
            self.nav = Nav::build(&self.level);
            self.sea = ferry::Sea::chart(&self.level, &self.nav);
            self.vehicles = vehicles::park(&self.level);
            for s in &mut self.soldiers {
                s.vehicle = None;
            }
            if (now.map, now.reversed) != (before.map, before.reversed) {
                self.assault = Default::default(); // was hier half, sagt über die nächste Landung nichts
            }
        }
        self.restart_round();
    }

    pub fn humans(&self) -> usize {
        self.soldiers.iter().filter(|s| s.human.is_some()).count()
    }

    pub fn humans_in(&self, team: u8) -> usize {
        self.soldiers.iter().filter(|s| s.human.is_some() && s.team == team).count()
    }

    /// Plätze eines Teams, die Bots füllen, soweit Menschen sie frei lassen.
    pub fn share(&self, team: u8) -> usize {
        if team == TEAM_BOTS { self.cfg.players - self.cfg.team_one } else { self.cfg.team_one }
    }

    /// Stellt Plätze, Bots und Verhältnis ein; die Teams wachsen und schrumpfen danach nach und nach.
    /// False, wenn die Werte nicht passen oder schon mehr Menschen spielen.
    pub fn set_crew(&mut self, players: usize, bots: bool, team_one: usize) -> bool {
        if !(MIN_PLAYERS..=MAX_SOLDIERS).contains(&players) || team_one > players || self.humans() + self.parked.len() > players {
            return false;
        }
        (self.cfg.players, self.cfg.bots, self.cfg.team_one) = (players, bots, team_one);
        true
    }

    pub fn index_of(&self, id: u8) -> Option<usize> {
        self.soldiers.iter().position(|s| s.id == id)
    }

    pub fn event(&mut self, kind: u8, a: u8, b: u8, from: V3, to: V3) {
        let e = Event { id: self.next_event, tick: self.tick, kind, a, b, value: 0, from, to };
        self.next_event = self.next_event.wrapping_add(1);
        self.events.push_back(e);
    }

    fn blank_soldier(id: u8, team: u8, class: Class, name: String) -> Soldier {
        Soldier {
            id,
            team,
            class,
            name,
            pos: V3::default(),
            yaw: 0.0,
            pitch: 0.0,
            buttons: 0,
            vy: 0.0,
            chute: false,
            canopy: false,
            crouching: false,
            prone: false,
            hp: 100.0,
            alive: false,
            respawn_t: 0.0,
            down_t: 0.0,
            hq_t: 0.0,
            spawned: 0,
            slot: 0,
            ammo: [weapon(class).magazine, gun(class, 1).magazine],
            reserve: [spare(class, 0), spare(class, 1)],
            primary: class,
            kit: kit::Kit::default(),
            dropped: false,
            charges: [0; gear::GADGETS],
            recharge: [0.0; gear::GADGETS],
            flares: 0,
            flare_cd: 0.0,
            lamp: false,
            stowed_cd: 0.0,
            mortar_cd: 0.0,
            locker_cd: 0.0,
            spotted: false,
            reload_t: 0.0,
            cooldown: 0.0,
            ability_cd: 0.0,
            work: None,
            fired_t: 10.0,
            fired_quiet: false,
            queued_shot: 0.0,
            throw_t: None,
            vehicle: None,
            kills: 0,
            deaths: 0,
            score: score::Score::default(),
            wounds: vec![],
            history: [V3::default(); HISTORY],
            human: None,
            bot: None,
        }
    }

    pub fn add_human(&mut self, name: &str, class: Class) -> Option<u8> {
        self.add_human_to(name, class, TEAM_PLAYERS)
    }

    /// Wie `add_human_to`, aber der Spieler wählt seinen Einstiegspunkt erst noch auf der Karte.
    pub fn enlist(&mut self, name: &str, class: Class, team: u8) -> Option<u8> {
        let id = self.add_human_to(name, class, team)?;
        let i = self.index_of(id)?;
        self.soldiers[i].alive = false;
        self.soldiers[i].hp = 0.0;
        let h = self.soldiers[i].human.as_mut()?;
        h.fresh = true;
        h.wanted_team = team + 1;
        Some(id)
    }

    /// Nimmt einen Menschen in ein Team auf und lässt ihn sofort einsteigen. None, wenn alle Plätze von Menschen belegt sind.
    pub fn add_human_to(&mut self, name: &str, class: Class, team: u8) -> Option<u8> {
        if self.humans() + self.parked.len() >= self.cfg.players {
            return None;
        }
        // Solange jemand zurückkommen kann, läuft seine Runde weiter.
        let first = self.humans() == 0 && self.parked.is_empty();
        if first {
            self.restart_round();
        }
        let id = (1..=MAX_SOLDIERS as u8).find(|i| self.index_of(*i).is_none() && self.parked.iter().all(|s| s.id != *i))?;
        let mut s = Self::blank_soldier(id, team, class, name.chars().filter(|c| !c.is_control()).take(16).collect());
        s.human = Some(Human { wanted_class: class as u8, ..Human::default() });
        self.soldiers.push(s);
        let idx = self.soldiers.len() - 1;
        self.spawn_human(idx);
        if first {
            // Gleich ohne den Bot, dessen Platz er einnimmt.
            (self.round.heads, self.round.fighters) = ([0; 2], 0);
            self.spawn_all_bots();
        }
        self.make_room(team);
        self.count_heads();
        Some(id)
    }

    pub fn remove_human(&mut self, id: u8) {
        if let Some(i) = self.index_of(id) {
            if self.soldiers[i].human.is_none() {
                return;
            }
            self.vacate_seat(i);
            self.soldiers.remove(i);
            self.forget_pings(id);
            self.forget_wounds(id);
            // Die ID wird neu vergeben; liegengebliebene Geräte gingen sonst an Fremde.
            self.devices.retain(|d| d.owner != id);
        }
    }

    /// Verbindung abgerissen: nimmt einen Menschen aus dem Spiel und hebt ihn auf, wie er ist.
    pub fn park(&mut self, id: u8) {
        let Some(i) = self.index_of(id).filter(|i| self.soldiers[*i].human.is_some()) else { return };
        let s = &self.soldiers[i];
        // Wer fuhr, flog, schwamm oder an Deck stand, fände seinen Platz später nicht wieder: Er wählt auf der Karte neu.
        let adrift = s.vehicle.is_some() || s.chute || s.vy != 0.0 || s.swimming(&self.level) || self.vehicles.iter().any(|v| v.deck.is_some_and(|d| self.level.decks[d].active && self.level.decks[d].carries(s.pos)));
        self.vacate_seat(i);
        let mut s = self.soldiers.remove(i);
        if s.alive && adrift {
            (s.alive, s.hp, s.respawn_t, s.down_t) = (false, 0.0, 0.0, 0.0);
            if let Some(h) = &mut s.human {
                h.fresh = true; // kein Ausfall, also kostenlos
            }
        }
        self.parked.push(s);
    }

    /// Holt einen aufgehobenen Menschen mit Klasse, Punkten und Zustand zurück. False, wenn es ihn nicht mehr gibt.
    pub fn unpark(&mut self, id: u8) -> bool {
        let Some(k) = self.parked.iter().position(|s| s.id == id) else { return false };
        let mut s = self.parked.remove(k);
        s.buttons = 0;
        s.work = None;
        s.queued_shot = 0.0;
        s.spotted = false;
        s.score.forget_pushes();
        s.history = [s.pos; HISTORY];
        if let Some(h) = &mut s.human {
            h.queue.clear();
            h.sent = snapshot::Sent::default();
            (h.credit, h.backlog, h.stuck) = (0.0, 0, 0);
        }
        let team = s.team;
        self.soldiers.push(s);
        self.make_room(team);
        self.count_heads();
        true
    }

    /// Gibt den Platz eines aufgehobenen Menschen frei.
    pub fn forget_parked(&mut self, id: u8) {
        let before = self.parked.len();
        self.parked.retain(|s| s.id != id);
        if self.parked.len() < before {
            self.devices.retain(|d| d.owner != id);
            self.forget_pings(id);
            self.forget_wounds(id);
        }
    }

    /// Nimmt Kommandos an; doppelte und alte werden verworfen.
    pub fn push_cmd(&mut self, id: u8, cmd: Cmd) {
        let Some(i) = self.index_of(id) else { return };
        let Some(h) = self.soldiers[i].human.as_mut() else { return };
        if cmd.seq <= h.newest_seq || !cmd.yaw.is_finite() || !cmd.pitch.is_finite() || !cmd.view_tick.is_finite() {
            return;
        }
        h.newest_seq = cmd.seq;
        h.queue.push_back(cmd);
        while h.queue.len() > 8 {
            h.queue.pop_front();
        }
    }

    pub fn step(&mut self) {
        self.tick = self.tick.wrapping_add(1);
        while self.events.front().is_some_and(|e| self.tick.wrapping_sub(e.tick) > 3) {
            self.events.pop_front();
        }
        // Ohne Menschen ruht das Gefecht, statt einen leeren Server zu beschäftigen. Der erste beginnt eine neue Runde.
        if self.humans() == 0 {
            return;
        }
        for s in &mut self.soldiers {
            s.cooldown -= DT;
            s.ability_cd = (s.ability_cd - DT).max(0.0);
            s.fired_t += DT;
            s.flare_cd = (s.flare_cd - DT).max(0.0);
            s.queued_shot = (s.queued_shot - DT).max(0.0);
            if s.reload_t > 0.0 {
                s.reload_t -= DT;
                if s.reload_t <= 0.0 {
                    s.finish_reload();
                }
            }
            s.step_supply();
        }

        for cd in self.reinforce_cd.iter_mut().flatten() {
            *cd -= DT;
        }
        if self.tick % TICK_RATE == 0 && self.round.playing() {
            self.sync_bots();
        }
        self.nav.learn();
        self.step_orders();
        self.step_plans();
        for i in 0..self.soldiers.len() {
            if self.soldiers[i].human.is_some() {
                self.run_human(i);
            }
        }
        let boats = self.footprints(None);
        for i in 0..self.soldiers.len() {
            let s = &mut self.soldiers[i];
            let gliding = s.chute;
            // Bots und Gefallene sinken ohne eigene Steuerung.
            if gliding && (s.bot.is_some() || !s.alive) {
                s.glide(&self.level, &boats, 0, false);
            }
            if s.bot.is_some() && !(gliding && s.alive) {
                self.run_bot(i);
                let s = &mut self.soldiers[i];
                if s.alive && s.vehicle.is_none() && !boats.is_empty() {
                    // Bots schwimmen nicht: Lieber bleibt einer kurz im Boot stehen.
                    let at = self.level.push_from_vehicles(&boats, s.pos);
                    if !self.level.too_deep(at.x, at.z) {
                        s.pos = at;
                    }
                }
            }
        }
        self.step_work();
        self.step_vehicles();
        self.step_hq();
        self.step_devices();
        self.step_pings();
        self.step_round();
        if std::mem::take(&mut self.restart_pending) {
            self.next_round();
        }

        let slot = self.tick as usize % HISTORY;
        for s in &mut self.soldiers {
            s.history[slot] = s.pos;
        }
        self.note_changes();
    }

    /// Wer ins gegnerische Hauptquartier geht oder fährt, hat OUTSIDE_SECS Zeit umzukehren, wie ein Flugzeug
    /// außerhalb des Kampfgebiets. Was hoch darüber fliegt, zählt nicht.
    fn step_hq(&mut self) {
        for i in 0..self.soldiers.len() {
            let s = &self.soldiers[i];
            let low = s.pos.y < self.level.height(s.pos.x, s.pos.z).max(0.0) + HQ_CEILING;
            let inside = s.alive && low && self.level.hqs.iter().any(|hq| s.team != hq.team && hq.encloses(s.pos));
            let s = &mut self.soldiers[i];
            s.hq_t = if inside { s.hq_t + DT } else { 0.0 };
            if s.hq_t >= vehicles::OUTSIDE_SECS - DT / 2.0 {  // aufsummiertes DT liegt nach 240 Ticks knapp unter 8 s
                s.hq_t = 0.0;
                let id = s.id;
                self.kill(i, id);
            }
        }
    }

    fn run_human(&mut self, i: usize) {
        let h = self.soldiers[i].human.as_mut().unwrap();
        // Guthaben begrenzt dauerhaft auf 30 Kommandos pro Sekunde, erlaubt aber Aufholen.
        h.credit = (h.credit + 1.0).min(6.0);
        // Aus der Teamwahl liegen beim Einstieg schon Kommandos ohne Bewegung an; nur das neueste zählt.
        if h.counters.is_none() && h.queue.len() > 1 {
            h.queue.drain(..h.queue.len() - 1);
        }
        // Ein dauerhafter Rückstand (nach einem Netzaussetzer) würde die Eingabe verzögern.
        h.backlog = if h.queue.len() > 1 { h.backlog + 1 } else { 0 };
        let catch_up = h.queue.len() > 3 || h.backlog >= TICK_RATE;
        // Reicht das Guthaben nie zum Aufholen, etwa wenn ein Mapwechsel den Server kurz aufhielt, bliebe jede
        // Eingabe bis zum Schluss verspätet. Verworfen geht nur ein Stück Weg verloren, Zähler gelten weiter.
        h.stuck = if h.queue.len() > 3 { h.stuck + 1 } else { 0 };
        if h.stuck >= TICK_RATE + 10 {
            h.queue.drain(..h.queue.len() - 1);
            (h.backlog, h.stuck) = (0, 0);
        }
        let n = if catch_up { 2 } else { 1 };
        for _ in 0..n {
            let h = self.soldiers[i].human.as_mut().unwrap();
            if h.credit < 1.0 {
                break;
            }
            let Some(cmd) = h.queue.pop_front() else { break };
            h.credit -= 1.0;
            self.apply_cmd(i, cmd);
        }
        // Wer nur steht, kommt durch Aufholen nicht schneller voran. So ist ein Stau meist vor dem ersten Schritt weg.
        loop {
            let s = &self.soldiers[i];
            let still = s.vehicle.is_none() && s.vy == 0.0 && !s.chute;
            let h = self.soldiers[i].human.as_mut().unwrap();
            if !still || h.queue.len() < 2 || h.queue[0].buttons != 0 || h.queue[0].stance != 0 {
                break;
            }
            let Some(cmd) = h.queue.pop_front() else { break };
            self.apply_cmd(i, cmd);
        }
    }

    fn apply_cmd(&mut self, i: usize, cmd: Cmd) {
        let now = [cmd.shot, cmd.use_, cmd.ability, cmd.reload, cmd.restart, cmd.confirm, cmd.flare, cmd.ping];
        let h = self.soldiers[i].human.as_mut().unwrap();
        h.ack_seq = cmd.seq;
        let new_class = h.wanted_class != cmd.class;
        h.wanted_class = cmd.class;
        h.wanted_kit = cmd.kit;
        h.wanted_spawn = cmd.spawn;
        let new_team = h.wanted_team != cmd.team && (1..=2).contains(&cmd.team);
        h.wanted_team = cmd.team;
        let before = h.counters.unwrap_or(now);
        h.counters = Some(now);
        let edge = |k: usize| before[k] != now[k];
        let (shot, use_, ability, reload, restart) = (edge(0), edge(1), edge(2), edge(3), edge(4));

        if restart {
            self.request_restart();
        }
        if new_team {
            self.switch_team(i, cmd.team - 1);
        }
        let s = &mut self.soldiers[i];
        // Gefallene schauen sich nur um; die liegende Figur dreht sich nicht mit.
        if s.alive {
            s.yaw = wrap_angle(cmd.yaw);
            s.pitch = cmd.pitch.clamp(-1.5, 1.5);
        }
        s.buttons = cmd.buttons;
        s.lamp = cmd.lamp != 0;
        if !s.alive && edge(5) && self.round.tickets_left(s.team) > 0 {
            s.down_t = 0.0;
        }
        if !s.alive || !self.round.playing() {
            self.soldiers[i].throw_t = None;
            return;
        }
        // Dieselbe Klasse mit anderem Loadout: nur auf ausdrücklichen Wunsch, nicht schon beim Umbauen im Menü.
        let s = &self.soldiers[i];
        let new_kit = cmd.kit & kit::KIT_NOW != 0 && cmd.class == s.class as u8 && (s.primary != s.class || kit::Kit(cmd.kit).fitting(s.class) != s.kit);
        let new_class = new_class && Class::from_u8(cmd.class) != s.class;
        if (new_class || new_kit) && self.switch_class(i) {
            return;
        }
        if shot || cmd.buttons & BTN_FIRE != 0 {
            self.drop_work(i);
        }
        self.soldiers[i].select_slot(cmd.slot);
        if let Some(seat) = (cmd.stance >> STANCE_SEAT_SHIFT).checked_sub(1) {
            self.change_seat(i, seat as usize);
        }
        if use_ && self.soldiers[i].diving(&self.level) {
            self.soldiers[i].canopy = true;
        } else if use_ && !self.use_locker(i) && !self.pick_up_weapon(i) {
            self.toggle_vehicle(i);
        }
        if self.soldiers[i].vehicle.is_none() {
            let boats = self.footprints(None);
            self.soldiers[i].move_on_foot(&self.level, &boats, cmd.stance);
        }
        if ability {
            self.start_heal(i);
        }
        if edge(6) {
            self.fire_flare(i);
        }
        if edge(7) {
            self.place_ping(i, cmd.ping_kind, cmd.ping_at);
        }
        let s = &mut self.soldiers[i];
        if reload && s.slot < 2 && s.reload_t <= 0.0 && s.ammo[s.slot as usize] < s.weapon_in(s.slot).magazine && s.can_reload() {
            s.reload_t = s.weapon_in(s.slot).reload;
        }
        let gadget = s.slot >= 2;
        let swimming = s.swimming(&self.level);
        if s.vehicle.is_some() || swimming {
            s.throw_t = None;
        }
        match s.vehicle {
            Some((v, seat)) if seat == 0 || seat == vehicles::gunner_seat(self.vehicles[v].kind) || vehicles::deck_flak(self.vehicles[v].kind, seat).is_some() => {
                let hold = cmd.stance & STANCE_BANK != 0;
                self.hold_bank(v, hold, self.soldiers[i].yaw);
                self.crew_input(v, seat, cmd.buttons, self.soldiers[i].yaw, self.soldiers[i].pitch, shot);
                if hold && self.vehicles[v].kind == vehicles::KIND_PLANE {
                    self.soldiers[i].yaw = self.vehicles[v].yaw; // Die Maus gibt hier keine Blickrichtung an.
                }
            }
            Some((v, _)) if matches!(self.vehicles[v].kind, vehicles::KIND_TANK | vehicles::KIND_TRANSPORT) => {}
            _ if swimming => {}
            _ if gadget => self.use_gadget(i, shot),
            _ => self.fire_personal(i, shot, cmd.view_tick),
        }
    }

    /// Neue Klasse oder neues Loadout mitten im Einsatz: raus aus dem Spiel und über die Karte neu einsteigen (kostet wie jeder
    /// Einstieg einen Nachschub, zählt aber nicht als Ausfall). Wahr, wenn der Spieler jetzt wartet.
    fn switch_class(&mut self, i: usize) -> bool {
        let s = &self.soldiers[i];
        let want = Class::from_u8(s.human.as_ref().unwrap().wanted_class);
        if self.tick.wrapping_sub(s.spawned) < FRESH_TICKS {
            // Auf der Karte geklickt, während der Server ihn schon einsteigen ließ.
            let s = &mut self.soldiers[i];
            s.class = want;
            s.equip();
            s.spawned = self.tick.wrapping_sub(FRESH_TICKS); // nur einmal je Einstieg
            return false;
        }
        let (id, pos) = (s.id, s.pos);
        if !self.can_return(s.team) {
            self.event(EV_MESSAGE, id, MSG_NO_TICKETS, pos, pos);
            return false;
        }
        self.take_out(i);
        let s = &mut self.soldiers[i];
        s.respawn_t = RESPAWN_SECS;
        s.down_t = 0.0;
        true
    }

    /// Wer schon wartet, braucht seinen Nachschub selbst: Freiwillig geht nur, wer danach auch zurückkann.
    fn can_return(&self, team: u8) -> bool {
        let waiting = self.soldiers.iter().filter(|s| s.team == team && s.human.is_some() && !s.alive).count() as u32;
        self.round.tickets_left(team) > waiting
    }

    /// Teamwechsel nach denselben Regeln wie `switch_class`; der Einstieg kostet das neue Team einen Nachschub.
    fn switch_team(&mut self, i: usize, team: u8) {
        let (id, pos, was_alive) = (self.soldiers[i].id, self.soldiers[i].pos, self.soldiers[i].alive);
        if self.soldiers[i].team == team {
            return;
        }
        let fresh = self.soldiers[i].human.as_ref().unwrap().fresh;
        if self.round.playing() && !fresh && !self.can_return(team) {
            self.event(EV_MESSAGE, id, MSG_NO_TICKETS, pos, pos);
            return;
        }
        if was_alive {
            self.take_out(i);
        }
        let s = &mut self.soldiers[i];
        if was_alive || s.down_t > 0.0 {
            s.respawn_t = RESPAWN_SECS;
        }
        s.down_t = 0.0;
        s.team = team;
        s.spotted = false;
        s.score.forget_pushes();
        self.forget_pings(id);
        // Gelegtes und Fliegendes zählte sonst plötzlich für die anderen; neue Kameraden schießen nicht mehr auf ihn.
        self.devices.retain(|d| d.owner != id);
        for b in self.soldiers.iter_mut().filter_map(|s| s.bot.as_mut()) {
            if b.foe == Some(bots::Foe::Soldier(id)) {
                b.foe = None;
            }
        }
        self.count_heads();
    }

    pub fn spawn_human(&mut self, i: usize) {
        let spots = self.rally_for(i);
        self.spawn_at(i, spots);
    }

    pub fn spawn_at(&mut self, i: usize, spots: Vec<Spot>) {
        // Plätze an Deck eines Kreuzers fahren mit ihm; liegt er versenkt, bleiben sie leer.
        let mut aboard: Vec<Spot> = spots.iter().filter_map(|s| self.ship_spot(*s)).collect();
        if aboard.is_empty() {
            // Alle gewählten Schiffe sind versenkt: an einen Platz der Basis, der nicht an Deck liegt.
            aboard = self.level.base(self.soldiers[i].team).iter().copied().filter(|p| !self.on_ship(*p)).collect();
        }
        let spots = if aboard.is_empty() { spots } else { aboard };
        let (spot, at) = if self.soldiers[i].human.is_some() {
            self.free_spot(i, &spots)
        } else {
            let spot = spots[(self.soldiers[i].id as usize - 1) % spots.len()];
            (spot, v3(spot.x, spot.y, spot.z))
        };
        let s = &mut self.soldiers[i];
        let want = s.human.as_ref().map(|h| Class::from_u8(h.wanted_class)).unwrap_or(s.class);
        s.class = want;
        if let Some(h) = &mut s.human {
            h.fresh = false;
        }
        s.pos = at;
        s.vy = 0.0;
        s.chute = false;
        s.crouching = false;
        s.prone = false;
        s.yaw = spot.yaw;
        s.pitch = 0.0;
        s.hp = 100.0;
        s.alive = true;
        s.down_t = 0.0;
        s.respawn_t = 0.0;
        s.spawned = self.tick;
        s.vehicle = None;
        s.equip();
        s.ability_cd = 0.0;
        s.history = [s.pos; HISTORY];
        if let Some(k) = self.transport().filter(|_| spot.second_base) {
            self.ride_transport(i, k);
        }
    }

    /// Freie Stelle für einen Einstieg: möglichst dort, wohin kein Gegner in der Nähe sieht, sonst an einem Platz, der
    /// noch frei ist, sonst daneben. So passen auch 64 Leute gleichzeitig an eine Basis.
    fn free_spot(&self, i: usize, spots: &[Spot]) -> (Spot, V3) {
        let me = &self.soldiers[i];
        let first = (me.id as usize - 1) % spots.len();
        let turned = || (0..spots.len()).map(|k| spots[(first + k) % spots.len()]);
        let feet = |spot: Spot, (x, z): (f32, f32)| v3(x, self.level.floor_at(x, z, spot.y), z);
        let taken = |x: f32, z: f32| self.soldiers.iter().any(|s| s.id != me.id && s.alive && (s.pos.x - x).hypot(s.pos.z - z) <= 0.9);
        let foes: Vec<V3> = self.soldiers.iter().filter(|s| s.alive && s.team != me.team).map(|s| s.head()).collect();
        let hidden = |at: V3| {
            let chest = at.add(v3(0.0, 1.1, 0.0));
            foes.iter().all(|eye| eye.sub(chest).len() > SPAWN_WATCH || !self.level.line_of_sight(*eye, chest))
        };
        let mut open = None;
        for spot in turned() {
            for (x, z) in self.rooms(spot, 2).filter(|(x, z)| !taken(*x, *z)) {
                let at = feet(spot, (x, z));
                if hidden(at) {
                    return (spot, at);
                }
                // Lieber genau auf einem geprüften Platz als daneben.
                if open.is_none() || (x, z) == (spot.x, spot.z) && open.is_some_and(|(s, a): (Spot, V3)| (a.x, a.z) != (s.x, s.z)) {
                    open = Some((spot, at));
                }
            }
        }
        open.or_else(|| turned().find_map(|spot| self.rooms(spot, 6).find(|(x, z)| !taken(*x, *z)).map(|p| (spot, feet(spot, p)))))
            .unwrap_or((spots[first], v3(spots[first].x, spots[first].y, spots[first].z)))
    }

    /// Teamheilung beginnen; sie wirkt nach WORK_SECS.
    pub fn start_heal(&mut self, i: usize) {
        let s = &self.soldiers[i];
        if s.class == Class::Medic && s.ability_cd <= 0.0 && s.alive {
            self.start_work(i, Work::Heal);
        }
    }

    fn heal_pulse(&mut self, i: usize) {
        let s = &self.soldiers[i];
        let (pos, id, team) = (s.pos, s.id, s.team);
        self.soldiers[i].ability_cd = if s.bot.is_some() { tactics::skill(self.cfg.difficulty).heal_pause } else { HEAL_COOLDOWN };
        let mut helped = vec![];
        let mut healed = 0.0;
        for o in &mut self.soldiers {
            if o.alive && o.team == team && o.pos.sub(pos).len_xz() <= HEAL_RADIUS && (o.pos.y - pos.y).abs() < 4.0 {
                let before = o.hp;
                o.hp = (o.hp + HEAL_AMOUNT).min(100.0);
                if o.id != id {
                    healed += o.hp - before;
                }
                helped.push(o.id);
            }
        }
        self.credit_heal(i, healed);
        for owner in helped {
            self.answer_call(owner, pings::PING_HEAL);
        }
        self.event(EV_HEAL, id, 0, pos, pos);
    }
}
