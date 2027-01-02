//! Arcade-Fahrzeuge: Landungsboot, Panzer, Hubschrauber, Flugzeug und die feste Flak. Rein serverseitig simuliert.

use super::combat::{Damage, Shot, Target, BULLET_BASE, SHELL_BASE};
use super::*;

/// So lange liegt ein zerstörtes Fahrzeug als Wrack (Client: `WRECK_TIME` in game.gd).
pub const WRECK_TIME: f32 = 10.0;
pub const KIND_BOAT: u8 = 0;
pub const KIND_TANK: u8 = 1;
pub const KIND_HELI: u8 = 2;
pub const KIND_PLANE: u8 = 3;
/// Flugplatz-Flak, bedient von einem Spieler oder einem Bot in Reichweite.
pub const KIND_FLAK: u8 = 4;
pub const KIND_CANNON: u8 = 5;
pub const KIND_AA: u8 = 6;
/// Schweres MG auf Dreibein hinter Sandsäcken; das einzige Geschütz auf Maps mit Etagen.
pub const KIND_MG: u8 = 7;
/// Kreuzer: fährt mit seinem begehbaren Deck (`deck … warship`), zwei Geschütztürme zielen gemeinsam aufs Fadenkreuz.
pub const KIND_CRUISER: u8 = 8;
/// Transportflugzeug der Angreifer: fliegt seine Runde von selbst und nimmt keinen Schaden, siehe `transport`.
pub const KIND_TRANSPORT: u8 = 9;

/// Maße und Fahrwerte des Kreuzers; alle Kreuzer sind gleich groß (58 × 16 m), wie die Aufbauten im Client.
pub const CRUISER_HALF_LEN: f32 = 29.0;
pub const CRUISER_HALF_WIDTH: f32 = 8.0;
const CRUISER_MAX: f32 = 7.0;
const CRUISER_REVERSE: f32 = 2.5;
const CRUISER_ACCEL: f32 = 0.8;
const CRUISER_TURN: f32 = 0.14;
/// So tief muss das Wasser unter dem ganzen Rumpf sein; rund um die Insel ist das Meer 4,5 m tief.
const CRUISER_DRAFT: f32 = 4.4;
/// Nachladen beider Türme nach einer Salve.
pub const CRUISER_RELOAD: f32 = 9.0;
const CRUISER_SHELL: f32 = 200.0;
/// Ein Volltreffer zerstört jedes Fahrzeug außer einem anderen Kreuzer; der hält gut zwölf aus.
const CRUISER_DIRECT: f32 = 1000.0;
/// So viel stärker trifft die Druckwelle Fahrzeuge in der Nähe, wieder außer Kreuzern.
pub const NAVAL_BLAST: f32 = 4.0;
const CRUISER_SPLASH: f32 = 8.0;
/// Streukreis um das Ziel, als Anteil der Entfernung: 5 m auf 200 m. Gegenstück: `SPREAD` in client/scripts/naval.gd
pub const CRUISER_SPREAD: f32 = 0.025;
const SPREAD_TRIES: usize = 8;
const CRUISER_RANGE: f32 = 500.0;
/// Mündungsgeschwindigkeit und Fall der Schiffsgranaten: auf 300 m gut 2,5 s Flug und etwa 13 m Bogenhöhe.
const NAVAL_SPEED: f32 = 110.0;
pub(super) const NAVAL_FALL: f32 = 14.0;
/// Bogenschuss mit der Zielkarte (rechte Maustaste, BTN_UP): feste Erhöhung und kleinere Ladung, so fliegt die Granate über
/// Hügel und Häuser. Die Blickhöhe gibt dabei die Entfernung an: ganz unten LOB_NEAR, ganz oben LOB_FAR. Der Client rechnet genauso.
const LOB_LIFT: f32 = CRUISER_PITCH.1;
pub const LOB_NEAR: f32 = 45.0;
pub const LOB_FAR: f32 = 500.0;
/// Grenzen der Blickhöhe am Steuer
pub const CRUISER_LOOK: (f32, f32) = (-0.6, 0.3);
const CRUISER_TURRET_TURN: f32 = 0.5;
/// Drehpunkte der Türme längs (vorn negativ, in Fahrzeugkoordinaten +z hinten) und Höhe der Rohre über Deck. Der hintere
/// steht so weit achtern, dass seine Rohre ringsum am Schornstein vorbeikommen.
pub const CRUISER_TURRETS: [f32; 2] = [-16.0, 20.2];
/// Erhöhung der Rohre (rad), unten und oben.
pub const CRUISER_PITCH: (f32, f32) = (-0.05, 0.6);
const CRUISER_GUN_Y: f32 = 1.3;
/// Vom Drehpunkt eines Turms bis zur Rohrmündung, siehe `turret` in client/scripts/cruiser.gd.
pub const CRUISER_BARREL: f32 = 6.6;
/// Kein Turm schießt durch die eigenen Aufbauten: so weit (rad) aus seiner Ruherichtung feuert er. Der vordere dreht auch
/// nur so weit, der hintere ringsum.
pub const CRUISER_ARC: f32 = 2.6;
/// Steuerstand vor der Brücke, an dem man an Bord geht, und Augpunkt über dem Schiff fürs Zielen.
pub const CRUISER_HELM: V3 = v3(0.0, 0.0, -3.3);
pub const CRUISER_EYE: f32 = 14.0;
/// Zwillingsflak auf dem Brückenhaus, Sitz 1 backbord und Sitz 2 steuerbord: Standfläche, Höhe der Rohre darüber,
/// Abstand des Schützen dahinter. Gegenstück: CRUISER_AA in client/scripts/game.gd
pub const CRUISER_AA: [V3; 2] = [v3(-2.9, 4.6, -0.9), v3(2.9, 4.6, -0.9)];
pub(super) const CRUISER_AA_GUN_Y: f32 = 1.25;
const CRUISER_AA_BACK: f32 = 0.7;
/// So weit (rad) schwenkt sie von querab nach vorn und achtern, dazu ihre Neigung. Über die Mittellinie schießt sie nicht.
pub const CRUISER_AA_ARC: f32 = 1.55;
const CRUISER_AA_PITCH: (f32, f32) = (-0.25, 1.4);
const CRUISER_AA_INTERVAL: f32 = 0.2;
/// Schwächer als die Flak an Land (30), dafür sind es zwei.
const CRUISER_AA_DAMAGE: f32 = 22.0;

/// Was bleibt nach der Zerstörung als Wrack zurück? Der Kreuzer sinkt samt Deck, Geschütze verschwinden.
/// So lange fehlt ein zerstörtes Fahrzeug seinem Team. Landungsboote kommen schnell wieder, ohne sie stockt die Landung.
pub fn respawn_secs(kind: u8) -> f32 {
    match kind {
        KIND_TANK | KIND_HELI => 60.0,
        KIND_PLANE => 45.0,
        KIND_CRUISER => 90.0,
        KIND_FLAK | KIND_CANNON | KIND_AA | KIND_MG => 30.0,
        _ => 20.0,
    }
}

fn leaves_wreck(kind: u8) -> bool {
    matches!(kind, KIND_BOAT | KIND_TANK | KIND_HELI | KIND_PLANE)
}

pub fn fixed_gun(kind: u8) -> bool {
    matches!(kind, KIND_FLAK | KIND_CANNON | KIND_AA | KIND_MG)
}

/// So viel Höhenunterschied ist beim Einsteigen erlaubt; ans MG kommt niemand durch die Decke.
fn reach_height(kind: u8) -> f32 {
    if kind == KIND_MG { 1.5 } else { 3.5 }
}

/// Richtung des Kreuzerdecks (Winkel der Längsachse zum Bug) zu einem Fahrzeug-Gierwinkel.
pub fn deck_angle(yaw: f32) -> f32 {
    -yaw - std::f32::consts::FRAC_PI_2
}

/// Im Panzer sitzt man geschützt, in Boot, Hubschrauber und Flugzeug offen und treffbar.
pub fn open_crew(kind: u8) -> bool {
    matches!(kind, KIND_BOAT | KIND_HELI | KIND_PLANE | KIND_TRANSPORT)
}

/// Dieser Sitz bedient die Bordwaffe. Im Boot ist es der zweite Mann, sonst der Fahrer.
pub fn gunner_seat(kind: u8) -> usize {
    if kind == KIND_BOAT { 1 } else { 0 }
}

/// Welche Bordflak des Kreuzers oder welches Türgeschütz des Transportflugzeugs dieser Sitz bedient.
pub fn deck_flak(kind: u8, seat: usize) -> Option<usize> {
    match kind {
        KIND_CRUISER => seat.checked_sub(1),
        KIND_TRANSPORT => (seat < transport::CABIN).then_some(seat),
        _ => None,
    }
}

/// Wer steht, sitzt nicht: Bootsführer und Bordschützen.
fn standing_seat(kind: u8, seat: usize) -> bool {
    !open_crew(kind) || matches!(kind, KIND_BOAT | KIND_TRANSPORT) && seat < 2
}

/// Drehpunkt des Buggeschützes im Boot; der Schütze steht dahinter und geht beim Schwenken mit.
const BOAT_GUN: V3 = v3(0.0, 1.6, -1.8);
const BOAT_GUNNER_BACK: f32 = 0.75;
/// Boden, auf dem Fahrer und Schütze stehen; die Bänke sind erhöht, damit man über die Bordwand sieht.
const BOAT_DECK: f32 = 0.4;
const BOAT_BENCH: f32 = 0.65;

/// Tempo, ab dem ein Flugzeug abhebt und in der Luft voll getragen wird; darunter sackt es durch.
pub const PLANE_TAKEOFF: f32 = 28.0;
/// Langsamer wird es in der Luft nicht.
pub(super) const PLANE_STALL: f32 = 14.0;
/// Sinken bei PLANE_STALL in m/s, und wie viel davon das Fahrwerk beim Aufsetzen aushält.
pub(super) const PLANE_SINK: f32 = 7.3;
const PLANE_GEAR: f32 = 8.0;
const PLANE_REVERSE: f32 = 3.0;
/// So tief darf das Wasser sein, durch das es noch rollt.
const PLANE_WADE: f32 = 0.6;
const PLANE_MAX: f32 = 34.0;
/// Drehraten des Flugzeugs in rad/s: Es folgt der Maus träge. In steiler Schräglage dreht es enger.
const PLANE_TURN: f32 = 0.95;
const PLANE_TURN_STEEP: f32 = 1.4;
const PLANE_TILT: f32 = 0.85;
/// Steilster Steig- und Sinkflug und größte Schräglage; der Client begrenzt die Maus genauso.
pub const PLANE_PITCH: f32 = 1.2;
pub const PLANE_BANK: f32 = 1.2;
/// So wenig gehaltene Schräglage gilt als waagerecht, damit man mit der Maus wieder geradeaus findet.
const BANK_REST: f32 = 0.06;
/// Bis zur Spitze des Leitwerks
const PLANE_HEIGHT: f32 = 3.2;
const PLANE_ROLL: f32 = 2.0;
/// So viele Sekunden wartet ein gelandetes, verlassenes Flugzeug, bevor es an seinen Platz zurückkehrt.
const PLANE_PARKED: f32 = 30.0;
/// Ab dieser Höhe über Grund springt man mit dem Fallschirm ab.
const CHUTE_MIN: f32 = 2.5;
pub const CEILING: f32 = 60.0;
/// Flugzeuge steigen höher, für Bomben und lange Sturzflüge. Die Wolken (client/scripts/clouds.gd) liegen darüber.
pub const PLANE_CEILING: f32 = 150.0;
const ENTER_REACH: f32 = 2.2;
/// Bots gehen an Deck nur bis zur Mitte der äußersten Zelle ihres Wegenetzes.
const BOAT_CREW_REACH: f32 = 4.0;
/// Turm-MG des Panzers gegen Fußtruppen, unabhängig von der Kanone.
const MG_INTERVAL: f32 = 0.1;
const MG_DAMAGE: f32 = 18.0;
/// Turm-MG und MG-Stellung werden beim Feuern warm: Anteil je Schuss, Abkühlung je Sekunde in der Feuerpause
/// und überhitzt. Gut vier Sekunden Dauerfeuer überhitzen es; dann schweigt es, bis es ganz kalt ist.
const MG_HEAT: f32 = 0.024;
const MG_COOL: f32 = 0.4;
const MG_COOL_HOT: f32 = 0.2;
/// So lange nach dem letzten Schuss beginnt es abzukühlen.
const MG_REST: f32 = 0.3;
/// Neigung der MG-Stellung (wie im Client).
pub const MG_ARC: (f32, f32) = (-0.5, 0.9);
/// Die Flak steht auf einem Betonsockel dieser Höhe.
const FLAK_BASE: f32 = 1.0;
const FLAK_RANGE: f32 = 130.0;
const FLAK_CREW_REACH: f32 = 5.0;
const FLAK_BOT_INTERVAL: f32 = 0.25;
const FLAK_SPREAD: f32 = 0.03;
/// Streuung der übrigen Bordwaffen und der MG-Stellung mit einem Menschen dahinter; Bots streuen dort wie bisher.
const GUN_SPREAD: f32 = 0.012;
const NEST_SPREAD: f32 = 0.008;
/// Flak ist für Luftziele gebaut; Soldaten trifft nur dieser Anteil.
const FLAK_VS_SOLDIER: f32 = 0.65;
/// Panzerbrechende Einschläge wirken auf Soldaten nur aus der Nähe.
/// Sprengradien (m): Bombe 15 (gear::BOMB_RADIUS) > Panzergranate 6 > Handgranate 5 > Rakete 4,5.
pub const SHELL_SPLASH: f32 = 6.0;
/// Kennzeichen in `Event::b` von EV_SHOT: 1 Kanone, 2 Flak, 3 Schiffsgeschütz des Kreuzers.
const SHOT_FLAK: u8 = 2;
pub const SHOT_NAVAL: u8 = 3;

pub struct Spec {
    pub hp: f32,
    pub seats: usize,
    pub radius: f32,
    pub height: f32,
    pub interval: f32,
    pub damage: f32,
}

/// Mitte und halbe Breite des Kastens, mit dem Bug und Heck des Panzers anstoßen.
const TANK_END: f32 = 1.75;
const TANK_END_HALF: f32 = 1.5;
/// Halbe Kante, mit der ein Hubschrauber an Dächer stößt und auf ihnen aufsetzt.
pub(super) const HELI_HALF: f32 = 2.05;

pub fn spec(kind: u8) -> Spec {
    match kind {
        KIND_BOAT => Spec { hp: 400.0, seats: 8, radius: 2.4, height: 1.8, interval: 0.16, damage: 14.0 },
        KIND_TANK => Spec { hp: 600.0, seats: 3, radius: 3.0, height: 3.2, interval: 2.5, damage: 140.0 },
        KIND_HELI => Spec { hp: 300.0, seats: 3, radius: 2.5, height: 3.0, interval: 0.1, damage: 16.0 },
        KIND_CANNON => Spec { hp: 500.0, seats: 1, radius: 1.5, height: 2.0, interval: 2.5, damage: 155.0 },
        KIND_AA => Spec { hp: 350.0, seats: 1, radius: 1.5, height: 2.0, interval: 0.12, damage: 28.0 },
        KIND_MG => Spec { hp: 300.0, seats: 1, radius: 0.6, height: 1.3, interval: 0.1, damage: 17.0 },
        KIND_FLAK => Spec { hp: 500.0, seats: 1, radius: 1.4, height: 1.8, interval: 0.2, damage: 30.0 },
        KIND_CRUISER => Spec { hp: 4000.0, seats: 3, radius: 2.5, height: 8.5, interval: CRUISER_RELOAD, damage: CRUISER_SHELL },
        KIND_TRANSPORT => Spec { hp: 1000.0, seats: 8, radius: 3.0, height: 3.4, interval: CRUISER_AA_INTERVAL, damage: CRUISER_AA_DAMAGE },
        _ => Spec { hp: 700.0, seats: 1, radius: 2.4, height: 2.9, interval: 0.09, damage: 16.0 },
    }
}

/// Feste Teile der Geschütze ohne Rohre, passend zu `Models.vehicle` im Client.
fn gun_parts(kind: u8) -> &'static [(V3, V3)] {
    const FLAK: [(V3, V3); 1] = [(v3(-0.7, 0.0, -0.45), v3(0.7, 1.11, 0.45))];
    // Bodenplatte, Sockel, Verschluss
    const COAST: [(V3, V3); 3] = [
        (v3(-1.25, 0.0, -1.25), v3(1.25, 0.35, 1.25)),
        (v3(-0.8, 0.35, -0.8), v3(0.8, 1.03, 0.8)),
        (v3(-0.9, 1.03, -0.6), v3(0.9, 1.68, 0.9)),
    ];
    // Dreibein und Gehäuse; der Schütze steht dahinter fast frei.
    const MG: [(V3, V3); 2] = [
        (v3(-0.15, 0.4, -0.15), v3(0.15, 1.13, 0.15)),
        (v3(-0.12, 1.13, -0.2), v3(0.12, 1.37, 0.4)),
    ];
    match kind {
        KIND_FLAK => &FLAK,
        KIND_MG => &MG,
        _ => &COAST,
    }
}

/// Flugzeuge und Hubschrauber dürfen das Kampfgebiet so lange (s) verlassen; danach stürzen sie ab.
/// Gegenstück: OUTSIDE_SECS in client/scripts/hud.gd. OUTSIDE_MARGIN ist die feste Grenze.
/// Für Flugzeuge beginnt der Countdown erst am Rand ihres Flugraums (`in_flight_area`).
pub const OUTSIDE_SECS: f32 = 8.0;
pub const OUTSIDE_MARGIN: f32 = 300.0;
/// So weit über den Kartenrand hinaus fliegen Flugzeuge ohne Countdown, um zu wenden und neu anzufliegen.
pub const FLIGHT_MARGIN: f32 = 150.0;
/// Weiter von der Kartenmitte darf der freie Flugraum nicht reichen, und erst recht kein Flugzeug:
/// Positionen im Snapshot enden bei ±655 m.
const FLIGHT_LIMIT: f32 = 640.0;
const PLANE_LIMIT: f32 = 650.0;

/// Abstand zwischen zwei Bomben (s) und Mindesthöhe über Grund (m) für den Abwurf.
pub const BOMB_INTERVAL: f32 = 4.0;
/// Bomben je Flugzeug; Nachschub gibt es auf dem eigenen Flugplatz oder Träger (`service`) oder mit dem nächsten Flugzeug.
pub const BOMBS: u8 = 5;
const BOMB_MIN_HEIGHT: f32 = 6.0;

/// Ab dieser Fahrt (m/s) überfährt ein Fahrzeug Gegner zu Fuß, statt sie nur beiseitezuschieben.
pub const RUN_OVER_SPEED: f32 = 5.0;
const RUN_OVER_DAMAGE: f32 = 500.0;

/// Teile von Boot, Hubschrauber und Flugzeug, die Kugeln von den Insassen abhalten, passend zu
/// `Models.vehicle` im Client. Vorn ist -z; Scheiben und Tragflächen halten nichts ab.
fn hull_parts(kind: u8) -> &'static [(V3, V3)] {
    // Boden, Bordwände, Bugklappe, Steuerstand, Motor
    const BOAT: [(V3, V3); 6] = [
        (v3(-1.6, -0.1, -3.5), v3(1.6, 0.4, 3.5)),
        (v3(-1.65, 0.4, -3.0), v3(-1.45, 1.4, 3.4)),
        (v3(1.45, 0.4, -3.0), v3(1.65, 1.4, 3.4)),
        (v3(-1.45, 0.2, -3.75), v3(1.45, 1.5, -3.25)),
        (v3(-0.45, 0.4, 1.75), v3(0.45, 1.4, 2.0)),
        (v3(-0.8, 0.4, 2.95), v3(0.8, 1.1, 3.45)),
    ];
    // Boden, Nase, Rückwand, Dach
    const HELI: [(V3, V3); 4] = [
        (v3(-1.1, 0.35, -2.9), v3(1.1, 0.66, 1.7)),
        (v3(-0.95, 0.5, -3.0), v3(0.95, 1.1, -2.2)),
        (v3(-1.1, 0.55, 0.6), v3(1.1, 2.55, 1.95)),
        (v3(-1.05, 2.28, -1.7), v3(1.05, 2.6, 1.8)),
    ];
    // Motorhaube, Cockpitwanne, Rumpf dahinter; der Kopf des Piloten sitzt unter Glas.
    const PLANE: [(V3, V3); 3] = [
        (v3(-0.8, 0.85, -3.6), v3(0.8, 2.4, -0.2)),
        (v3(-0.65, 0.95, -0.2), v3(0.65, 2.1, 1.4)),
        (v3(-0.45, 1.2, 1.4), v3(0.45, 2.3, 3.8)),
    ];
    // Kabinenboden, Dach, rechte Wand, linke Wand mit zwei Türen (unten eine Brüstung), Nase, Heck, Tragflächen
    const TRANSPORT: [(V3, V3); 12] = [
        (v3(-1.6, 0.0, -9.0), v3(1.6, 0.45, 9.0)),
        (v3(-1.6, 3.0, -9.0), v3(1.6, 3.4, 9.0)),
        (v3(1.45, 0.4, -9.0), v3(1.65, 3.0, 9.0)),
        (v3(-1.65, 0.4, -9.0), v3(-1.45, 3.0, -4.6)),
        (v3(-1.65, 0.4, -2.4), v3(-1.45, 3.0, 2.9)),
        (v3(-1.65, 0.4, 5.1), v3(-1.45, 3.0, 9.0)),
        (v3(-1.65, 0.4, -4.6), v3(-1.45, 1.1, -2.4)),
        (v3(-1.65, 0.4, 2.9), v3(-1.45, 1.1, 5.1)),
        (v3(-1.3, 0.3, -11.6), v3(1.3, 3.1, -9.0)),
        (v3(-0.8, 1.0, 9.0), v3(0.8, 3.1, 14.0)),
        (v3(-14.5, 3.0, -2.6), v3(14.5, 3.35, 0.8)),
        (v3(-5.0, 2.6, 11.8), v3(5.0, 2.85, 13.8)),
    ];
    match kind {
        KIND_TRANSPORT => &TRANSPORT,
        KIND_BOAT => &BOAT,
        KIND_HELI => &HELI,
        KIND_PLANE => &PLANE,
        _ => &[],
    }
}

/// So lange wartet ein Bot am Steuer, ob noch jemand zusteigt. Ist alles besetzt, geht es sofort los.
pub fn boarding_secs(kind: u8) -> f32 {
    match kind {
        KIND_BOAT => 6.0,
        KIND_HELI => 3.0,
        KIND_TANK => 1.0,
        _ => 0.0,
    }
}

/// So weit neben der Bordwand eines Kreuzers liegt der Startplatz eines Boots höchstens, das zu ihm gehört.
const DAVIT_REACH: f32 = 4.0;
/// So hoch über dem Wasser hängt es: die Bordwand auf Höhe des Decks. Gegenstück: DAVIT_HEIGHT im Client.
pub const DAVIT_HEIGHT: f32 = 1.4;
/// Beim Ablegen schwingt es von der Bordwand weg (m/s), damit es dem drehenden Schiff nicht im Weg liegt.
const DAVIT_SWING: f32 = 4.5;
/// So lange liegt ein leeres Boot neben seinem Kreuzer, bis es wieder hochgezogen wird.
const HOIST_SECS: f32 = 10.0;

/// So tief liegt ein Bootswrack, wenn andere darüber hinwegfahren.
const BOAT_SUNK: f32 = 1.2;

/// Trefferfläche des Panzers in Fahrzeugkoordinaten: Wanne samt Ketten, Turm (in jeder Drehung).
const TANK_PARTS: [(V3, V3); 2] = [(v3(-2.34, 0.0, -3.25), v3(2.34, 2.0, 3.25)), (v3(-1.5, 2.0, -1.5), v3(1.5, 3.15, 1.8))];

/// Trefferfläche des Jägers in Fahrzeugkoordinaten (fighter.gd im Flug): Rumpf vorn und hinten, Tragflächen,
/// Höhenleitwerk, Seitenflosse. Dünne Flächen sind etwas dicker als gezeichnet.
const PLANE_PARTS: [(V3, V3); 5] = [
    (v3(-0.85, 0.85, -3.6), v3(0.85, 2.7, 0.5)),
    (v3(-0.6, 1.1, 0.5), v3(0.6, 2.6, 3.8)),
    (v3(-5.15, 0.95, -1.3), v3(5.15, 2.0, 1.2)),
    (v3(-1.95, 1.5, 2.55), v3(1.95, 2.15, 3.85)),
    (v3(-0.2, 1.9, 2.45), v3(0.2, 3.3, 3.9)),
];
/// Stellen des Jägers, die an Hindernissen zerschellen: Nase, Heck und die Tragflächen, so dicht,
/// dass auch ein Baumstamm (0,5 m) nicht zwischen zwei Punkten hindurchpasst.
const PLANE_EDGES: [V3; 14] = [
    v3(0.0, 1.7, -3.3), v3(0.0, 1.8, 3.3),
    v3(-4.7, 1.5, -0.1), v3(-4.0, 1.5, -0.1), v3(-3.3, 1.4, -0.1), v3(-2.6, 1.4, -0.1), v3(-1.9, 1.4, -0.1), v3(-1.2, 1.4, -0.1),
    v3(1.2, 1.4, -0.1), v3(1.9, 1.4, -0.1), v3(2.6, 1.4, -0.1), v3(3.3, 1.4, -0.1), v3(4.0, 1.5, -0.1), v3(4.7, 1.5, -0.1),
];

/// Eine Bordflak des Kreuzers: Tasten und Blick ihres Schützen, Nachladezeit.
#[derive(Clone, Copy, Default)]
pub struct DeckFlak {
    held: bool,
    /// Vorgemerkter Klick in Sekunden Restgültigkeit.
    request: f32,
    pub cooldown: f32,
    yaw: f32,
    pitch: f32,
}

pub struct Vehicle {
    pub kind: u8,
    pub home: VehicleSpot,
    pub pos: V3,
    pub yaw: f32,
    pub pitch: f32,
    pub roll: f32,
    pub speed: f32,
    pub vel: V3,
    pub hp: f32,
    pub alive: bool,
    pub respawn_t: f32,
    /// Ausgebranntes Fahrzeug: Restzeit, in der das Wrack noch liegt, deckt und im Weg steht.
    pub wreck_t: f32,
    /// Soldaten-IDs; Sitz 0 fährt.
    pub seats: Vec<Option<u8>>,
    pub turret_yaw: f32,
    pub gun_pitch: f32,
    pub cooldown: f32,
    pub mg_cooldown: f32,
    /// Hitze des MGs von 0 bis 1, und ob es überhitzt ist und erst auskühlen muss.
    pub heat: f32,
    pub overheated: bool,
    pub idle_t: f32,
    /// Seite der letzten Besatzung: Verlassen gehört das Fahrzeug weiter ihr, bis es ersetzt wird oder andere einsteigen.
    pub crew_side: Option<u8>,
    /// Sekunden außerhalb des Kampfgebiets; nach OUTSIDE_SECS ist die Maschine verloren.
    pub outside_t: f32,
    /// Verbleibende Bomben im Flugzeug; ein neues Flugzeug kommt mit BOMBS.
    pub bombs: u8,
    /// Versorgung (`service`): Zeit auf die nächste Bombe, und wie lange sie nach einem Treffer noch ruht.
    pub bomb_t: f32,
    pub hit_t: f32,
    /// Noch nicht reparierter Schaden und wer ihn angerichtet hat, für die Rangliste.
    pub wounds: Vec<super::score::Wound>,
    pub buttons: u8,
    pub aim_yaw: f32,
    pub aim_pitch: f32,
    /// Flugzeug, dessen Pilot die Schräglage hält (STANCE_BANK): Die Maus zur Seite kippt es, und so bleibt es.
    pub bank: Option<f32>,
    /// Vorgemerkter Klick in Sekunden Restgültigkeit.
    pub fire_request: f32,
    /// Kreuzer: Platz seines Decks in `Level::decks`, hinterer Turm, Sollfahrt und Punkt unter dem Fadenkreuz.
    pub deck: Option<usize>,
    pub turret2_yaw: f32,
    /// Rohrerhöhung des hinteren Kreuzerturms (`gun_pitch` gilt für den vorderen).
    pub gun_pitch2: f32,
    pub throttle: f32,
    /// Transportflugzeug: Stelle auf seiner Bahn (Bogenmaß)
    pub lap: f32,
    pub target: V3,
    /// Kreuzer: Bogenschuss statt flacher Bahn
    pub lob: bool,
    /// Überfahrt mit Bots, siehe `ferry`.
    pub ferry: super::ferry::Ferry,
    pub flak: [DeckFlak; 2],
    /// Boot eines Kreuzers, das nicht mehr an ihm hängt, sondern schwimmt (oder gerade ins Wasser fällt).
    pub loose: bool,
    /// Restzeit, die der Bot am Steuer noch auf Mitfahrer wartet (`boarding_secs`).
    pub board_t: f32,
    pub news: snapshot::News,
}

impl Vehicle {
    fn warm_mg(&mut self) {
        self.heat = (self.heat + MG_HEAT).min(1.0);
        self.overheated = self.heat >= 1.0;
    }

    fn cool_mg(&mut self) {
        let wait = if self.kind == KIND_MG { self.cooldown } else { self.mg_cooldown };
        if self.heat == 0.0 || wait > -MG_REST {
            return;
        }
        self.heat = (self.heat - if self.overheated { MG_COOL_HOT } else { MG_COOL } * DT).max(0.0);
        self.overheated &= self.heat > 0.0;
    }

    pub fn new(home: VehicleSpot, level: &Level) -> Vehicle {
        // Ein Kreuzer gehört zum nächsten Kriegsschiffdeck; seine Lage ist die Mitte des Decks.
        let deck = (home.kind == KIND_CRUISER)
            .then(|| level.decks.iter().enumerate().filter(|(_, d)| d.bow > 0.0).min_by(|a, b| {
                (a.1.x - home.x).hypot(a.1.z - home.z).total_cmp(&(b.1.x - home.x).hypot(b.1.z - home.z))
            }).map(|(n, _)| n))
            .flatten();
        let y = match deck {
            Some(n) => level.decks[n].y,
            None if home.kind == KIND_BOAT => level.boat_height(home.x, home.z),
            None if home.kind == KIND_TRANSPORT => transport::ALTITUDE,
            None => home.floor.unwrap_or(level.height(home.x, home.z)) + if home.kind == KIND_FLAK { FLAK_BASE } else { 0.0 },
        };
        Vehicle {
            kind: home.kind,
            home,
            pos: v3(home.x, y, home.z),
            yaw: home.yaw,
            pitch: 0.0,
            roll: 0.0,
            speed: 0.0,
            vel: V3::default(),
            hp: spec(home.kind).hp,
            alive: true,
            wreck_t: 0.0,
            respawn_t: 0.0,
            seats: vec![None; spec(home.kind).seats],
            turret_yaw: home.yaw,
            gun_pitch: 0.0,
            cooldown: 0.0,
            mg_cooldown: 0.0,
            heat: 0.0,
            overheated: false,
            idle_t: 0.0,
            crew_side: None,
            outside_t: 0.0,
            bombs: if home.kind == KIND_PLANE { BOMBS } else { 0 },
            bomb_t: 0.0,
            hit_t: 0.0,
            wounds: vec![],
            buttons: 0,
            aim_yaw: home.yaw,
            aim_pitch: 0.0,
            bank: None,
            fire_request: 0.0,
            deck,
            turret2_yaw: home.yaw + std::f32::consts::PI,
            gun_pitch2: 0.0,
            throttle: 0.0,
            lap: 0.0,
            target: v3(home.x, y, home.z),
            lob: false,
            ferry: Default::default(),
            flak: Default::default(),
            loose: false,
            board_t: 0.0,
            news: Default::default(),
        }
    }

    /// Punkt in Fahrzeugkoordinaten (rechts, hoch, hinten) in der Welt, nur um die Hochachse gedreht.
    pub fn flat_world(&self, at: V3) -> V3 {
        let (s, c) = self.yaw.sin_cos();
        self.pos.add(v3(c * at.x + s * at.z, at.y, -s * at.x + c * at.z))
    }

    /// Ob das Fahrzeug über dem Kampfgebiet ist; draußen läuft der Countdown (`outside_t`).
    pub fn in_battle_area(&self, l: &Level) -> bool {
        self.pos.x >= l.xmin && self.pos.x <= l.xmax && self.pos.z >= l.zmin && self.pos.z <= l.zmax
    }

    /// Ob es hier ohne Countdown fliegen darf: Flugzeuge haben um das Kampfgebiet herum Platz zum Wenden.
    pub fn in_flight_area(&self, l: &Level) -> bool {
        let free = |p: f32, min: f32, max: f32| p >= (min - FLIGHT_MARGIN).max(-FLIGHT_LIMIT).min(min) && p <= (max + FLIGHT_MARGIN).min(FLIGHT_LIMIT).max(max);
        self.in_battle_area(l) || self.kind == KIND_PLANE && free(self.pos.x, l.xmin, l.xmax) && free(self.pos.z, l.zmin, l.zmax)
    }

    /// Im Weg für andere Schiffe: heil oder als Wrack noch nicht untergegangen.
    fn afloat(&self) -> bool {
        self.alive || (self.wreck_t > 0.0 && self.pos.y > -BOAT_SUNK)
    }

    /// Steht im Weg und deckt: ein heiles Fahrzeug oder ein Wrack, das noch liegt.
    pub fn solid(&self) -> bool {
        self.alive || self.wreck_t > 0.0
    }

    pub fn footprint(&self) -> Footprint {
        Footprint { pos: self.pos, yaw: self.yaw, kind: self.kind }
    }

    fn boat(&self) -> Boat {
        Boat { pos: self.pos, yaw: self.yaw }
    }

    /// Abstand zum Einstieg: am Kreuzer vom Steuerstand, sonst vom Rand des Fahrzeugs.
    pub fn reach_from(&self, pos: V3) -> f32 {
        if self.kind == KIND_CRUISER {
            return self.flat_world(CRUISER_HELM).sub(pos).len_xz();
        }
        (self.pos.x - pos.x).hypot(self.pos.z - pos.z) - spec(self.kind).radius
    }

    pub fn occupied(&self) -> bool {
        self.seats.iter().any(|s| s.is_some())
    }

    /// Der Sitz wechselt den Besitzer: gehaltene Tasten des Vorgängers gelten nicht weiter.
    fn release(&mut self, seat: usize) {
        if let Some(n) = deck_flak(self.kind, seat) {
            (self.flak[n].held, self.flak[n].request) = (false, 0.0);
            return;
        }
        let gunner = gunner_seat(self.kind);
        if seat == 0 {
            self.buttons &= if gunner == 0 { 0 } else { BTN_FIRE };
        }
        if seat == gunner {
            self.buttons &= !BTN_FIRE;
            self.fire_request = 0.0;
        }
    }

    pub fn wait_for_berth(&mut self) {
        self.alive = false;
        self.respawn_t = self.home.restock_secs;
    }

    pub fn hit_box(&self) -> (V3, V3) {
        if self.kind == KIND_CRUISER {
            let (s, c) = (self.yaw.sin().abs(), self.yaw.cos().abs());
            let (hx, hz) = (c * CRUISER_HALF_WIDTH + s * CRUISER_HALF_LEN, s * CRUISER_HALF_WIDTH + c * CRUISER_HALF_LEN);
            return (v3(self.pos.x - hx, self.pos.y - 4.8, self.pos.z - hz), v3(self.pos.x + hx, self.pos.y + 8.5, self.pos.z + hz));
        }
        let s = spec(self.kind);
        let r = s.radius * 0.85;
        (v3(self.pos.x - r, self.pos.y, self.pos.z - r), v3(self.pos.x + r, self.pos.y + s.height, self.pos.z + r))
    }

    /// Wo ein Schuss das Fahrzeug trifft. Feste Geschütze zählen nur mit ihren sichtbaren Teilen,
    /// sonst verdeckt die grobe `hit_box` den Schützen, der offen dahinter steht.
    /// Panzerbrechende Geschosse nehmen immer die grobe Box; ihre Splitter treffen den Schützen ohnehin.
    pub fn ray_hit(&self, origin: V3, dir: V3, kind: Damage) -> Option<f32> {
        if self.kind == KIND_CRUISER {
            // Rumpf unter dem Deck und die Aufbauten darauf, in Schiffskoordinaten.
            let (o, d) = (self.to_local(origin.sub(self.pos)), self.to_local(dir));
            // Der Rumpf läuft vorn (-z) spitz zu wie das Deck: gerades Stück und Stufen zum Bug.
            let bow = 2.0 * CRUISER_HALF_LEN * crate::level::BOW_SHARE;
            let straight = (v3(-CRUISER_HALF_WIDTH, -4.8, -CRUISER_HALF_LEN + bow), v3(CRUISER_HALF_WIDTH, 0.0, CRUISER_HALF_LEN));
            const STEPS: usize = 8;
            let steps = (0..STEPS).map(|i| {
                let (a, b) = (-CRUISER_HALF_LEN + bow * i as f32 / STEPS as f32, -CRUISER_HALF_LEN + bow * (i + 1) as f32 / STEPS as f32);
                let w = CRUISER_HALF_WIDTH * (i as f32 + 1.0) / STEPS as f32;
                (v3(-w, -4.8, a), v3(w, 0.0, b))
            });
            let tops = crate::level::footprint_parts(KIND_CRUISER).iter().map(|&[cx, cz, hx, hz, y0, y1]| (v3(cx - hx, y0, cz - hz), v3(cx + hx, y1, cz + hz)));
            return std::iter::once(straight).chain(steps).chain(tops).filter_map(|(min, max)| ray_aabb(o, d, min, max)).min_by(f32::total_cmp);
        }
        if self.kind == KIND_TRANSPORT {
            return self.hull_hit(origin, dir);
        }
        if self.kind == KIND_PLANE {
            let (o, d) = (self.to_local(origin.sub(self.pos)), self.to_local(dir));
            return PLANE_PARTS.iter().filter_map(|(min, max)| ray_aabb(o, d, *min, *max)).min_by(f32::total_cmp);
        }
        if self.kind == KIND_TANK {
            let (o, d) = (self.to_local(origin.sub(self.pos)), self.to_local(dir));
            return TANK_PARTS.iter().filter_map(|(min, max)| ray_aabb(o, d, *min, *max)).min_by(f32::total_cmp);
        }
        if !fixed_gun(self.kind) || kind == Damage::Shell {
            let (min, max) = self.hit_box();
            let hull = if kind.is_bullet() { self.hull_hit(origin, dir) } else { None };
            return ray_aabb(origin, dir, min, max).into_iter().chain(hull).min_by(f32::total_cmp);
        }
        // In Lafettenkoordinaten drehen: -z zeigt das Rohr entlang, der Schütze steht bei +z.
        let (s, c) = self.turret_yaw.sin_cos();
        let turn = |v: V3| v3(c * v.x - s * v.z, v.y, s * v.x + c * v.z);
        let (o, d) = (turn(origin.sub(self.pos)), turn(dir));
        gun_parts(self.kind).iter().filter_map(|(min, max)| ray_aabb(o, d, *min, *max)).min_by(f32::total_cmp)
    }

    /// Stelle des Fahrzeugs, die einer Explosion am nächsten ist.
    pub fn nearest_point(&self, center: V3) -> V3 {
        let clamp = |p: V3, min: V3, max: V3| v3(p.x.clamp(min.x, max.x), p.y.clamp(min.y, max.y), p.z.clamp(min.z, max.z));
        if self.kind == KIND_PLANE {
            let p = self.to_local(center.sub(self.pos));
            let near = PLANE_PARTS.iter().map(|(min, max)| clamp(p, *min, *max)).min_by(|a, b| a.sub(p).len().total_cmp(&b.sub(p).len()));
            return self.pos.add(self.to_world(near.unwrap_or_default()));
        }
        let (min, max) = self.hit_box();
        clamp(center, min, max)
    }

    /// Wo eine Kugel an der Bordwand hängen bleibt, statt einen Insassen dahinter zu treffen.
    pub fn hull_hit(&self, origin: V3, dir: V3) -> Option<f32> {
        if self.kind == KIND_CRUISER {
            return self.ray_hit(origin, dir, Damage::Bullet);
        }
        let (o, d) = (self.to_local(origin.sub(self.pos)), self.to_local(dir));
        hull_parts(self.kind).iter().filter_map(|(min, max)| ray_aabb(o, d, *min, *max)).min_by(f32::total_cmp)
    }

    /// Aus Fahrzeugkoordinaten (vorn = -z) in Weltrichtung drehen, wie Godots `rotation`.
    fn to_world(&self, v: V3) -> V3 {
        let (s, c) = self.roll.sin_cos();
        let v = v3(c * v.x - s * v.y, s * v.x + c * v.y, v.z);
        let (s, c) = self.pitch.sin_cos();
        let v = v3(v.x, c * v.y - s * v.z, s * v.y + c * v.z);
        let (s, c) = self.yaw.sin_cos();
        v3(c * v.x + s * v.z, v.y, -s * v.x + c * v.z)
    }

    fn to_local(&self, v: V3) -> V3 {
        let (s, c) = self.yaw.sin_cos();
        let v = v3(c * v.x - s * v.z, v.y, s * v.x + c * v.z);
        let (s, c) = self.pitch.sin_cos();
        let v = v3(v.x, c * v.y + s * v.z, -s * v.y + c * v.z);
        let (s, c) = self.roll.sin_cos();
        v3(c * v.x + s * v.y, -s * v.x + c * v.y, v.z)
    }

    /// Richtung der Bordflak `n` gegenüber dem Schiff: dem Blick ihres Schützen nach, begrenzt auf ihre Seite.
    /// Die Türgeschütze des Transportflugzeugs stehen beide links.
    fn flak_turn(&self, n: usize) -> f32 {
        let door = self.kind == KIND_TRANSPORT;
        let abeam = std::f32::consts::FRAC_PI_2 * if n == 0 || door { 1.0 } else { -1.0 };
        let arc = if door { transport::DOOR_ARC } else { CRUISER_AA_ARC };
        abeam + wrap_angle(self.flak[n].yaw - self.yaw - abeam).clamp(-arc, arc)
    }

    /// Drehpunkt eines Türgeschützes in der Welt.
    pub(super) fn door_pivot(&self, n: usize) -> V3 {
        self.pos.add(self.to_world(transport::DOORS[n].add(v3(0.0, transport::DOOR_GUN_Y, 0.0))))
    }

    /// Mündung der Bordwaffe.
    pub fn muzzle(&self) -> V3 {
        if self.kind == KIND_CRUISER {
            return self.flat_world(v3(0.0, CRUISER_GUN_Y, CRUISER_TURRETS[0]));
        }
        if self.kind == KIND_BOAT {
            return self.pos.add(self.to_world(BOAT_GUN));
        }
        self.pos.add(v3(0.0, muzzle_height(self.kind), 0.0))
    }

    pub fn aim_point(&self) -> V3 {
        if self.kind == KIND_CRUISER {
            return self.pos.add(v3(0.0, 3.0, 0.0));
        }
        self.pos.add(v3(0.0, spec(self.kind).height * 0.6, 0.0))
    }

    fn seat_offset(&self, seat: usize) -> V3 {
        if self.kind == KIND_MG {
            return v3(self.turret_yaw.sin() * 0.9, 0.0, self.turret_yaw.cos() * 0.9);
        }
        if fixed_gun(self.kind) {
            let back = if self.kind == KIND_FLAK { 0.9 } else { 1.25 };
            return v3(self.turret_yaw.sin() * back, 0.37, self.turret_yaw.cos() * back);
        }
        // Füße in Fahrzeugkoordinaten: (rechts, hoch, -vorn)
        let at = match (self.kind, seat) {
            (KIND_BOAT, 0) => v3(0.0, BOAT_DECK, 2.4),
            (KIND_BOAT, 1) => {
                let aim = self.aim_yaw - self.yaw;
                v3(BOAT_GUN.x + aim.sin() * BOAT_GUNNER_BACK, BOAT_DECK, BOAT_GUN.z + aim.cos() * BOAT_GUNNER_BACK)
            }
            // Je drei Mitfahrer auf den Bänken links und rechts.
            (KIND_BOAT, _) => v3(if seat % 2 == 0 { -0.95 } else { 0.95 }, BOAT_BENCH, -0.5 + 0.9 * (seat / 2 - 1) as f32),
            (KIND_HELI, 0) => v3(0.0, 0.67, -1.24),
            // Mitfahrer sitzen auf der Türkante, die Beine hängen hinaus.
            (KIND_HELI, _) => v3(if seat == 1 { -0.84 } else { 0.84 }, 0.62, -0.45),
            (KIND_PLANE, _) => v3(0.0, 1.44, 0.72),
            (KIND_CRUISER, 1 | 2) => {
                let (n, aim) = (seat - 1, self.flak_turn(seat - 1));
                CRUISER_AA[n].add(v3(aim.sin() * CRUISER_AA_BACK, 0.0, aim.cos() * CRUISER_AA_BACK))
            }
            (KIND_TRANSPORT, 0 | 1) => {
                let aim = self.flak_turn(seat);
                transport::DOORS[seat].add(v3(aim.sin() * transport::DOOR_BACK, 0.0, aim.cos() * transport::DOOR_BACK))
            }
            // Springer auf den Bänken links und rechts, zwischen den Türen
            (KIND_TRANSPORT, _) => v3(if seat % 2 == 0 { -0.95 } else { 0.95 }, 0.75, -1.2 + 1.3 * (seat / 2 - 1) as f32),
            // Der Kommandant steht geschützt im Brückenhaus.
            (KIND_CRUISER, _) => v3(0.0, 4.6, 1.98),
            _ => v3(0.0, 1.2, 0.0),
        };
        // Die Trefferbox bleibt senkrecht: In Schräglage muss ihre Mitte stimmen, nicht die Füße.
        let middle = v3(0.0, (BODY_HEIGHT - if standing_seat(self.kind, seat) { 0.0 } else { CROUCH_DROP }) / 2.0, 0.0);
        self.to_world(at.add(middle)).sub(middle)
    }
}

/// Alle Fahrzeuge der Map an ihren Startplätzen, dahinter die wartenden Ersatzfahrzeuge.
pub fn park(level: &Level) -> Vec<Vehicle> {
    let mut all: Vec<_> = level.vehicles.iter().map(|s| Vehicle::new(*s, level)).collect();
    all.extend(level.vehicles.iter().filter(|s| s.restock_secs > 0.0).map(|s| {
        let mut spare = Vehicle::new(*s, level);
        spare.wait_for_berth();
        spare
    }));
    all
}

/// Grundriss in der Welt: Mitte (x, z), Gierwinkel, halbe Breite und Länge.
type Outline = (f32, f32, f32, f32, f32);

/// Teile eines Fahrzeugs in der Welt: Grundriss, Unter- und Oberkante.
fn solid_parts(kind: u8, pos: V3, yaw: f32) -> impl Iterator<Item = (Outline, f32, f32)> {
    let (s, c) = yaw.sin_cos();
    footprint_parts(kind).iter()
        .map(move |p| ((pos.x + c * p[0] + s * p[1], pos.z - s * p[0] + c * p[1], yaw, p[2], p[3]), pos.y + p[4], pos.y + p[5]))
}

/// Was von einem Fahrzeug, Geschütz oder Wrack einem Panzer auf Höhe `y` im Weg steht.
fn tank_obstacles(o: &Vehicle, y: f32) -> impl Iterator<Item = Outline> {
    let tall = footprint_parts(KIND_TANK)[0][5];
    solid_parts(o.kind, o.pos, o.yaw).filter(move |(_, low, high)| *low < y + tall && *high > y).map(|(outline, ..)| outline)
}

/// Wie tief ein Fahrzeug dieser Art in dieser Lage in `o` steckt, waagerecht oder senkrecht; 0 oder weniger heißt frei.
fn clash(kind: u8, pos: V3, yaw: f32, o: &Vehicle) -> f32 {
    solid_parts(kind, pos, yaw).flat_map(|a| solid_parts(o.kind, o.pos, o.yaw).map(move |b| (a, b)))
        .map(|((a, a0, a1), (b, b0, b1))| outline_depth(a, b).min(a1.min(b1) - a0.max(b0)))
        .fold(f32::MIN, f32::max)
}

/// Fahrzeuge, die nicht immer an derselben Stelle stehen: Um sie muss ein Bot herumlenken, um Geschütze führt schon sein Weg.
pub fn may_block(kind: u8) -> bool {
    leaves_wreck(kind)
}

fn tank_outline(x: f32, z: f32, yaw: f32) -> Outline {
    let [_, _, hx, hz, ..] = footprint_parts(KIND_TANK)[0];
    (x, z, yaw, hx, hz)
}

/// Wie tief ein Panzer im Grundriss in einem anderen Fahrzeug steckt (kürzester Weg heraus in Metern); 0 oder weniger heißt frei.
#[cfg(test)]
pub fn tank_depth(tank: &Vehicle, other: &Vehicle) -> f32 {
    let own = tank_outline(tank.pos.x, tank.pos.z, tank.yaw);
    tank_obstacles(other, tank.pos.y).map(|o| outline_depth(own, o)).fold(f32::MIN, f32::max)
}

/// Kleinste Überlappung zweier Grundrisse längs ihrer vier Kantenrichtungen.
fn outline_depth(a: Outline, b: Outline) -> f32 {
    let sides = |yaw: f32| [(yaw.cos(), -yaw.sin()), (yaw.sin(), yaw.cos())];
    let (sa, sb) = (sides(a.2), sides(b.2));
    let reach = |o: Outline, s: &[(f32, f32); 2], n: (f32, f32)| o.3 * (s[0].0 * n.0 + s[0].1 * n.1).abs() + o.4 * (s[1].0 * n.0 + s[1].1 * n.1).abs();
    sa.iter().chain(&sb)
        .map(|&n| reach(a, &sa, n) + reach(b, &sb, n) - ((a.0 - b.0) * n.0 + (a.1 - b.1) * n.1).abs())
        .fold(f32::MAX, f32::min)
}

impl World {
    /// Rümpfe aller Boote im Wasser, ohne das Boot `except`; ein Wrack zählt, bis es unter der Oberfläche ist.
    pub fn boats(&self, except: Option<usize>) -> Vec<Boat> {
        self.vehicles.iter().enumerate().filter(|(k, v)| v.kind == KIND_BOAT && v.afloat() && Some(*k) != except).map(|(_, v)| v.boat()).collect()
    }

    /// Grundrisse aller Fahrzeuge, durch die man nicht läuft, ohne das Fahrzeug `except`.
    pub fn footprints(&self, except: Option<usize>) -> Vec<Footprint> {
        let solid = |v: &Vehicle| v.solid() && !footprint_parts(v.kind).is_empty();
        self.vehicles.iter().enumerate().filter(|(k, v)| solid(v) && Some(*k) != except).map(|(_, v)| v.footprint()).collect()
    }

    /// Wer zu Fuß vor ein schnelles, gelenktes Fahrzeug gerät, wird überfahren; der Fahrer bekommt den Abschuss.
    /// Eigene Leute schiebt es nur beiseite (`push_from_vehicles`).
    fn run_over(&mut self, k: usize) {
        let v = &self.vehicles[k];
        let fast = v.speed.abs().max(v.vel.x.hypot(v.vel.z)) >= RUN_OVER_SPEED;
        let (Some(driver), true) = (v.seats[0], fast && !footprint_parts(v.kind).is_empty()) else { return };
        let Some(d) = self.index_of(driver) else { return };
        let (team, from, fp) = (self.soldiers[d].team, v.pos, v.footprint());
        // Nur wer im Weg steht: Berührung und vor dem Fahrzeug in Fahrtrichtung, nicht daneben oder dahinter.
        let way = if v.vel.x.hypot(v.vel.z) > 0.5 { v3(v.vel.x, 0.0, v.vel.z) } else { dir_from(v.yaw, 0.0).scale(v.speed) };
        let ahead = |p: V3| {
            let (ox, oz) = (p.x - from.x, p.z - from.z);
            // innerhalb von 60° um die Fahrtrichtung
            ox * way.x + oz * way.z > 0.5 * ox.hypot(oz) * way.x.hypot(way.z)
        };
        let hit = |s: &Soldier| s.alive && s.vehicle.is_none() && s.team != team && ahead(s.pos) && fp.push(s.pos.x, s.pos.z, s.pos.y, BODY_HALF).is_some();
        let victims: Vec<usize> = (0..self.soldiers.len()).filter(|&i| hit(&self.soldiers[i])).collect();
        for i in victims {
            let at = self.soldiers[i].chest();
            self.damage_soldier(i, RUN_OVER_DAMAGE, driver, from, at);
        }
    }

    /// Unerreichbar im Panzer.
    pub fn protected_occupant(&self, s: &Soldier) -> bool {
        s.vehicle.is_some_and(|(k, _)| self.vehicles[k].kind == KIND_TANK)
    }

    /// Fährt in einem beweglichen Fahrzeug mit; Bots zielen dann auf das Fahrzeug.
    pub fn aboard(&self, s: &Soldier) -> bool {
        s.vehicle.is_some_and(|(k, _)| !fixed_gun(self.vehicles[k].kind))
    }

    /// Zu welcher Seite ein Fahrzeug gehört: der Besatzung, sonst der Seite seines Startplatzes.
    pub fn vehicle_side(&self, k: usize) -> u8 {
        self.vehicle_team(k).or(self.vehicles[k].crew_side).unwrap_or_else(|| self.home_side(k))
    }

    /// Nimmt es von dieser Seite keinen Schaden? Nur wer es fährt oder zuletzt gefahren hat, ist davor geschützt.
    /// Noch nie bestiegen ist es neutral: Beide Seiten dürfen es zerstören, bevor der Gegner es bekommt.
    pub fn spared_by(&self, k: usize, team: u8) -> bool {
        self.vehicle_team(k).or(self.vehicles[k].crew_side) == Some(team)
    }

    /// Fester Besitzer, oder wer das Ziel gerade hält, an dem es hängt.
    fn home_side(&self, k: usize) -> u8 {
        let home = &self.vehicles[k].home;
        let bound = home.holder.or(home.needs.filter(|_| self.vehicles[k].kind == KIND_PLANE));
        match bound {
            Some(goal) => self.round.owner[goal],
            None if home.defender => TEAM_BOTS,
            None => TEAM_PLAYERS,
        }
    }

    /// Dürfen Bots dieser Seite es von sich aus nehmen?
    pub fn home_of(&self, team: u8, k: usize) -> bool {
        self.home_side(k) == team
    }

    pub fn vehicle_team(&self, k: usize) -> Option<u8> {
        self.vehicles[k].seats.iter().flatten().find_map(|id| self.index_of(*id).map(|i| self.soldiers[i].team))
    }

    /// Wechselt auf einen freien Platz im selben Fahrzeug.
    pub fn change_seat(&mut self, i: usize, seat: usize) {
        let Some((k, old)) = self.soldiers[i].vehicle else { return };
        if seat != old && self.soldiers[i].human.is_some() {
            self.relieve_bot(k, seat);
        }
        let v = &mut self.vehicles[k];
        if v.seats.get(seat) != Some(&None) {
            return;
        }
        v.seats[old] = None;
        v.release(old);
        v.seats[seat] = Some(self.soldiers[i].id);
        self.settle(i, k, seat);
        self.carry_crew(k); // Sonst fiele der nächste Schuss noch vom alten Platz.
    }

    /// Nach dem Platznehmen: Steuerung zurücksetzen und Haltung einnehmen.
    pub(super) fn settle(&mut self, i: usize, k: usize, seat: usize) {
        let v = &mut self.vehicles[k];
        v.release(seat);
        if seat == gunner_seat(v.kind) {
            v.aim_yaw = v.yaw;
            v.bank = None;
        }
        if let Some(n) = deck_flak(v.kind, seat) {
            (v.flak[n].yaw, v.flak[n].pitch) = (self.soldiers[i].yaw, self.soldiers[i].pitch);
        }
        let kind = v.kind;
        if seat == 0 {
            v.board_t = if self.soldiers[i].bot.is_some() { boarding_secs(kind) } else { 0.0 };
        }
        self.soldiers[i].vehicle = Some((k, seat));
        // Wer sitzt, ist so niedrig wie ein Hockender.
        self.soldiers[i].crouching = !standing_seat(kind, seat);
    }

    /// Wartet der Bot am Steuer noch auf Mitfahrer? Zählt die Wartezeit je Takt herunter; ein volles Fahrzeug wartet nicht.
    pub fn awaits_crew(&mut self, k: usize) -> bool {
        let v = &mut self.vehicles[k];
        v.board_t = if v.seats.iter().all(|s| s.is_some()) { 0.0 } else { (v.board_t - DT).max(0.0) };
        v.board_t > 0.0
    }

    pub fn vacate_seat(&mut self, i: usize) {
        if let Some((v, seat)) = self.soldiers[i].vehicle.take() {
            self.soldiers[i].crouching = false;
            self.vehicles[v].seats[seat] = None;
            self.vehicles[v].release(seat);
        }
    }

    /// Eingaben eines Fahrers oder Bordschützen; im Boot teilen sich zwei Leute die Aufgaben.
    pub fn crew_input(&mut self, v: usize, seat: usize, buttons: u8, yaw: f32, pitch: f32, shot: bool) {
        if let Some(n) = deck_flak(self.vehicles[v].kind, seat) {
            let gun = &mut self.vehicles[v].flak[n];
            (gun.held, gun.yaw, gun.pitch) = (buttons & BTN_FIRE != 0, yaw, pitch);
            if shot {
                gun.request = CLICK_BUFFER;
            }
            return;
        }
        let gunner = gunner_seat(self.vehicles[v].kind);
        if gunner == 0 {
            return self.drive_input(v, buttons, yaw, pitch, shot);
        }
        let v = &mut self.vehicles[v];
        if seat == 0 {
            v.buttons = v.buttons & BTN_FIRE | buttons & !BTN_FIRE;
        } else if seat == gunner {
            let buttons = v.buttons & !BTN_FIRE | buttons & BTN_FIRE;
            drive(v, buttons, yaw, pitch.clamp(-0.5, 1.0), shot);
        }
    }

    /// Vor `crew_input`: Hält der Pilot die Schräglage selbst, zählt nur, wie weit sich die Maus seit dem letzten Kommando bewegt hat.
    pub fn hold_bank(&mut self, v: usize, hold: bool, yaw: f32) {
        let v = &mut self.vehicles[v];
        v.bank = (hold && v.kind == KIND_PLANE).then(|| v.bank.map_or(v.roll, |b| b + wrap_angle(yaw - v.aim_yaw)).clamp(-PLANE_BANK, PLANE_BANK));
    }

    pub fn drive_input(&mut self, v: usize, buttons: u8, yaw: f32, pitch: f32, shot: bool) {
        drive(&mut self.vehicles[v], buttons, yaw, pitch, shot);
    }

    pub fn toggle_vehicle(&mut self, i: usize) {
        if self.soldiers[i].vehicle.is_some() {
            self.exit_vehicle(i);
        } else {
            self.enter_vehicle(i);
        }
    }

    fn enter_vehicle(&mut self, i: usize) {
        let Some(k) = self.vehicle_in_reach(i) else { return };
        self.board_vehicle(i, k);
    }

    /// Nächstes Fahrzeug, das dieser Soldat mit der Benutzen-Taste besteigen würde.
    pub fn vehicle_in_reach(&self, i: usize) -> Option<usize> {
        let pos = self.soldiers[i].pos;
        let best = self
            .vehicles
            .iter()
            .enumerate()
            .filter(|(k, v)| v.alive && v.kind != KIND_TRANSPORT && (v.pos.y - pos.y).abs() < reach_height(v.kind)
                && self.vehicle_team(*k).is_none_or(|team| team == self.soldiers[i].team))
            .map(|(k, v)| (v.reach_from(pos), k))
            .filter(|(d, _)| *d <= ENTER_REACH)
            .min_by(|a, b| a.0.total_cmp(&b.0));
        best.map(|(_, k)| k)
    }

    pub fn board_vehicle(&mut self, i: usize, k: usize) -> bool {
        let s = &self.soldiers[i];
        let v = &self.vehicles[k];
        let (id, pos) = (s.id, s.pos);
        let reach = if v.kind == KIND_FLAK && s.bot.is_some() { FLAK_CREW_REACH - spec(v.kind).radius } else if v.kind == KIND_BOAT && s.bot.is_some() { BOAT_CREW_REACH } else { ENTER_REACH };
        if s.vehicle.is_some() || !v.alive || (v.pos.y - pos.y).abs() >= reach_height(v.kind)
            || v.reach_from(pos) > reach
            || v.kind == KIND_TRANSPORT
            || (v.kind == KIND_CRUISER && s.bot.is_some() && v.seats[0].is_some() && self.deck_gun_free(s.team, k).is_none()) // die Bordflak nur bei Fliegeralarm
            || self.vehicle_team(k).is_some_and(|team| team != s.team)
        {
            return false;
        }
        let bot = s.bot.is_some();
        if bot && v.kind == KIND_PLANE && v.home.needs.is_some() && !self.home_of(s.team, k) {
            return false; // Flugzeuge eines Stützpunkts fliegen Bots nur, solange ihre Seite ihn hält
        }
        if !bot && v.home.needs.is_some_and(|goal| !self.round.owns(s.team, goal)) {
            self.event(EV_MESSAGE, id, MSG_LOCKED, pos, pos);
            return false;
        }
        if !bot {
            // Ans Steuer zuerst; führt dort schon ein Mensch, muss notfalls ein Bot von der Bordflak weichen.
            for seat in 0..if self.vehicles[k].kind == KIND_CRUISER { CRUISER_AA.len() + 1 } else { 0 } {
                if seat == 0 || self.vehicles[k].seats.iter().all(|s| s.is_some()) {
                    self.relieve_bot(k, seat);
                }
            }
        }
        let flak = if bot { self.deck_gun_free(self.soldiers[i].team, k).filter(|_| self.vehicles[k].seats[0].is_some()) } else { None };
        let Some(seat) = flak.or_else(|| self.vehicles[k].seats.iter().position(|s| s.is_none())) else {
            self.event(EV_MESSAGE, id, MSG_SEAT_FULL, pos, pos);
            return false;
        };
        self.vehicles[k].seats[seat] = Some(id);
        self.vehicles[k].crew_side = Some(self.soldiers[i].team);
        self.vehicles[k].idle_t = 0.0;
        self.settle(i, k, seat);
        self.soldiers[i].vy = 0.0;
        self.soldiers[i].chute = false;
        self.soldiers[i].prone = false;
        true
    }

    /// Boden für jemanden, der bei (x, z) aus dem Fahrzeug steigt: aus der Luft die oberste Fläche, sonst die Etage,
    /// auf der das Fahrzeug steht.
    fn landing(&self, k: usize, x: f32, z: f32) -> f32 {
        let l = &self.level;
        if self.hangs(k) && l.decks.iter().any(|d| d.hull && d.contains(x, z, 0.0)) {
            return l.height(x, z);
        }
        let y = if l.solids.boxes.is_empty() {
            l.height(x, z)
        } else if self.airborne(k) {
            l.surface(x, z, BODY_HALF)
        } else {
            l.floor_at(x, z, self.vehicles[k].pos.y + 0.5)
        };
        y.max(l.water(x, z) + SWIM_FEET)
    }

    fn standable(&self, x: f32, z: f32, feet: f32) -> bool {
        let l = &self.level;
        x > l.xmin + 1.0 && x < l.xmax - 1.0 && z > l.zmin + 1.0 && !l.too_deep_at(x, z, feet) && !l.overlaps_at(x, z, feet, BODY_HALF)
    }

    fn swimmable(&self, x: f32, z: f32) -> bool {
        let l = &self.level;
        x > l.xmin + 1.0 && x < l.xmax - 1.0 && z > l.zmin + 1.0 && z < l.zmax - 1.0 && l.height(x, z) < l.water(x, z) + DEEP && !l.overlaps_block(x, z, BODY_HALF)
    }

    pub(super) fn airborne(&self, k: usize) -> bool {
        let p = self.vehicles[k].pos;
        p.y - self.level.surface(p.x, p.z, BODY_HALF).max(0.0) > CHUTE_MIN
    }

    /// Absprungstelle in der Luft: möglichst senkrecht unter dem Fahrzeug, nicht über Gebäuden oder Fels.
    /// Bots können nicht schwimmen und brauchen festen Boden.
    pub(super) fn jump_spot(&self, k: usize, bot: bool) -> Option<V3> {
        if !self.airborne(k) {
            return None;
        }
        let p = self.vehicles[k].pos;
        let l = &self.level;
        let clear = |x: f32, z: f32| {
            x > l.xmin + 1.0 && x < l.xmax - 1.0 && z > l.zmin + 1.0 && z < l.zmax - 1.0
                && !l.overlaps_at(x, z, l.surface(x, z, BODY_HALF), BODY_HALF) && !(l.too_steep(x, z) && l.too_deep_at(x, z, l.surface(x, z, BODY_HALF)))
                && l.surface(x, z, BODY_HALF) < p.y - 0.5
        };
        let spot = if bot {
            self.exit_spot(k)
        } else {
            (0..=12).flat_map(|ring| (0..16).map(move |n| (ring as f32 * 1.5, n as f32 * std::f32::consts::TAU / 16.0)))
                .map(|(r, a)| (p.x + a.cos() * r, p.z + a.sin() * r))
                .find(|(x, z)| clear(*x, *z))
        };
        spot.map(|(x, z)| v3(x, p.y, z))
    }

    /// Ein im Fahrzeug Gefallener sinkt aus der Höhe am Schirm, sonst liegt er sofort am Boden.
    pub fn drop_body(&mut self, i: usize) {
        let at = self.soldiers[i].pos;
        let floor = self.level.floor_at(at.x, at.z, at.y).max(self.level.water(at.x, at.z) + SWIM_FEET);
        let high = at.y - floor > CHUTE_MIN;
        self.put_down(i, v3(at.x, if high { at.y } else { floor }, at.z), high);
    }

    /// Setzt den Ausgestiegenen ab; in der Luft beginnt ein Sprung mit dem Fallschirm.
    pub(super) fn put_down(&mut self, i: usize, at: V3, chute: bool) {
        let s = &mut self.soldiers[i];
        s.pos = at;
        s.vy = 0.0;
        s.chute = chute;
        s.canopy = false;
        s.history = [at; HISTORY];
    }

    /// Freier Platz neben dem Fahrzeug bzw. am Boden darunter.
    pub fn exit_spot(&self, k: usize) -> Option<(f32, f32)> {
        let v = &self.vehicles[k];
        if v.kind == KIND_CRUISER {
            let at = v.flat_world(CRUISER_HELM);
            return Some((at.x, at.z));
        }
        // Vom hängenden Boot geht es zurück an Deck.
        if let Some(at) = self.davit(k).filter(|_| self.hangs(k)).and_then(|(c, _)| self.deck_beside(k, c)) {
            return Some(at);
        }
        let r = spec(v.kind).radius + 0.8;
        let airborne = self.airborne(k);
        let (s, c) = (v.yaw.sin(), v.yaw.cos());
        let mut candidates = vec![];
        if airborne {
            candidates.push((v.pos.x, v.pos.z));
        }
        if v.kind == KIND_MG {
            // Hinter dem Geschütz ist der Sandsackring offen.
            candidates.push((v.pos.x + s * r, v.pos.z + c * r));
        }
        if v.kind == KIND_PLANE && !airborne {
            // Neben dem Rumpf, in der Lücke zwischen Tragfläche und Leitwerk.
            candidates.extend([-1.5, 1.5].map(|side| (v.pos.x + c * side + s * 1.85, v.pos.z - s * side + c * 1.85)));
        }
        for dist in [r, r + 2.0, r + 5.0, r + 9.0] {
            // links, rechts, vorn, hinten
            for (rx, f) in [(-1.0, 0.0), (1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
                candidates.push((v.pos.x + (c * rx - s * f) * dist, v.pos.z + (-s * rx - c * f) * dist));
            }
        }
        // Über Wasser darf es etwas weiter landeinwärts sein.
        if self.level.grid.is_none() {
            for back in [2.0, 6.0] {
                candidates.push((v.pos.x, self.level.wade - back));
            }
        } else {
            // Über dem Fluss: im Kreis nach dem nächsten Ufer suchen.
            for ring in 1..=12 {
                for k in 0..16 {
                    let a = k as f32 * std::f32::consts::TAU / 16.0;
                    candidates.push((v.pos.x + a.cos() * ring as f32 * 3.0, v.pos.z + a.sin() * ring as f32 * 3.0));
                }
            }
        }
        let parked = self.footprints(if airborne { Some(k) } else { None });
        // Auf der Höhe, auf der man dort landet: Ein Hubschrauber hoch darüber sperrt nichts.
        let feet = |x: f32, z: f32| if airborne { self.level.surface(x, z, BODY_HALF).max(0.0) } else { self.level.floor_at(x, z, v.pos.y + 0.5) };
        candidates.retain(|(x, z)| parked.iter().all(|f| f.push(*x, *z, feet(*x, *z), BODY_HALF).is_none()));
        let near = |x: f32, z: f32| airborne || (v.pos.x - x).hypot(v.pos.z - z) <= 16.0;
        let land = candidates.iter().find(|(x, z)| self.standable(*x, *z, self.landing(k, *x, *z)) && near(*x, *z));
        // Kein Ufer in der Nähe: schwimmen.
        land.or_else(|| candidates.iter().find(|(x, z)| self.swimmable(*x, *z) && near(*x, *z))).copied()
    }

    pub fn exit_vehicle(&mut self, i: usize) -> bool {
        let Some((k, _)) = self.soldiers[i].vehicle else { return false };
        if let Some(at) = self.jump_spot(k, self.soldiers[i].bot.is_some()) {
            self.vacate_seat(i);
            self.put_down(i, at, true);
            return true;
        }
        let Some((x, z)) = self.exit_spot(k) else {
            let (id, pos) = (self.soldiers[i].id, self.soldiers[i].pos);
            self.event(EV_MESSAGE, id, MSG_TOO_DEEP, pos, pos);
            return false;
        };
        let y = self.landing(k, x, z);
        self.vacate_seat(i);
        self.put_down(i, v3(x, y, z), false);
        true
    }

    pub fn damage_vehicle(&mut self, k: usize, dmg: f32) {
        let v = &mut self.vehicles[k];
        if !v.alive || dmg <= 0.0 || v.kind == KIND_TRANSPORT {
            return;
        }
        v.hp -= dmg;
        v.hit_t = super::service::SERVICE_PAUSE;
        if v.hp <= 0.0 {
            self.destroy_vehicle(k);
        }
    }

    pub fn destroy_vehicle(&mut self, k: usize) {
        // Nach einem letzten Treffer ist schon abgerechnet, hier bleiben Absturz und Verlust außerhalb des Kampfgebiets.
        self.credit_vehicle(k, 0);
        let center = self.vehicles[k].aim_point();
        let crew: Vec<u8> = self.vehicles[k].seats.iter().flatten().copied().collect();
        let spot = self.exit_spot(k);
        for id in crew {
            let Some(i) = self.index_of(id) else { continue };
            self.vacate_seat(i);
            if let Some(at) = self.jump_spot(k, self.soldiers[i].bot.is_some()) {
                self.put_down(i, at, true);
                self.damage_soldier(i, 40.0, 0, center, center);
                continue;
            }
            let v = &self.vehicles[k];
            // Ohne freien Platz: an der Küste ins flache Wasser, sonst neben den Startplatz.
            let (x, z) = spot.unwrap_or(if self.level.grid.is_some() { (v.home.x, v.home.z) } else { (v.pos.x, self.level.wade - 1.0) });
            let y = if spot.is_some() { self.landing(k, x, z) } else { self.level.height(x, z).max(self.level.water(x, z) + SWIM_FEET) };
            self.put_down(i, v3(x, y, z), false);
            self.damage_soldier(i, 40.0, 0, center, center);
        }
        self.event(EV_EXPLOSION, 0, 0, center, center);
        // Ein versenkter Kreuzer nimmt sein Deck mit: Wer darauf stand, schwimmt.
        if let Some(d) = self.vehicles[k].deck {
            self.level.decks[d].active = false;
        }
        // Ein hängendes Boot versinkt im Wasser darunter, nicht in der Luft.
        if self.hangs(k) {
            let v = &mut self.vehicles[k];
            v.pos.y = self.level.boat_height(v.pos.x, v.pos.z);
        }
        let v = &mut self.vehicles[k];
        // Was fliegt, trudelt mit einem Teil seiner Fahrt weiter.
        v.vel = match v.kind {
            KIND_PLANE => dir_from(v.yaw, v.pitch).scale(v.speed * 0.7),
            KIND_HELI => v.vel,
            _ => V3::default(),
        };
        v.speed = 0.0;
        v.alive = false;
        v.hp = 0.0;
        v.respawn_t = respawn_secs(v.kind);
        v.wreck_t = if leaves_wreck(v.kind) { WRECK_TIME } else { 0.0 };
    }

    /// Wracks fallen vom Himmel, bleiben an Land liegen und gehen im Wasser unter.
    fn step_wreck(&mut self, k: usize) {
        let v = &self.vehicles[k];
        if v.wreck_t <= 0.0 || v.kind == KIND_TANK {
            return;
        }
        let l = &self.level;
        let flies = matches!(v.kind, KIND_HELI | KIND_PLANE);
        // Ein Boot liegt über dem Grund, nicht auf einem Deck; Trümmer aus der Luft bleiben auch auf Dächern liegen.
        let inside = |x: f32, z: f32| l.blocks.iter().filter(move |b| x + 1.0 > b.min.x && x - 1.0 < b.max.x && z + 1.0 > b.min.z && z - 1.0 < b.max.z);
        let floor = |x: f32, z: f32| {
            // Unter Brücken und Schiffen zählt der Grund, sonst spränge ein versunkenes Wrack aufs Deck.
            let top = l.height(x, z);
            let ground = if flies && top < v.pos.y + 1.5 { top } else { l.ground(x, z) };
            inside(x, z).filter(|b| flies && b.max.y <= v.pos.y + 0.5).map(|b| b.max.y).fold(ground, f32::max)
        };
        let (mut pos, mut vel, mut pitch, mut roll, mut yaw) = (v.pos, v.vel, v.pitch, v.roll, v.yaw);
        let (nx, nz) = (pos.x + vel.x * DT, pos.z + vel.z * DT);
        if flies && inside(nx, nz).any(|b| b.max.y > pos.y + 0.5 && b.min.y < pos.y + 1.5) {
            (vel.x, vel.z) = (0.0, 0.0); // an einer Wand zerschellt
        } else {
            (pos.x, pos.z) = (nx, nz);
        }
        let low = floor(pos.x, pos.z);
        let wet = low < -0.5;
        let falling = pos.y > low.max(0.0) + 0.01;
        let mut crashed = false;
        if flies && falling {
            vel.y -= GRAVITY * 0.7 * DT;
            pos.y += vel.y * DT;
            pitch = approach(pitch, if v.kind == KIND_PLANE { -0.7 } else { -0.25 }, 0.6 * DT);
            roll = approach(roll, 0.5, 0.5 * DT);
            yaw = wrap_angle(yaw + if v.kind == KIND_HELI { 2.5 } else { 0.4 } * DT);
            if pos.y <= low.max(0.0) {
                crashed = vel.y < -4.0;
                pos.y = low.max(0.0);
                vel = V3::default();
            }
        } else if wet {
            // Untergehen, mit einer Seite voran
            vel = V3::default();
            pos.y = (pos.y - 0.45 * DT).max(low);
            roll = approach(roll, 0.45, 0.12 * DT);
            pitch = approach(pitch, 0.25, 0.3 * DT);
        } else {
            vel = V3::default();
            pos.y = low;
            pitch = approach(pitch, 0.0, 3.0 * DT);
            roll = approach(roll, if flies { 0.2 } else { 0.12 }, 1.5 * DT);
        }
        let v = &mut self.vehicles[k];
        (v.pos, v.vel, v.pitch, v.roll, v.yaw) = (pos, vel, pitch, roll, yaw);
        if crashed {
            self.event(EV_EXPLOSION, 0, 0, pos, pos);
        }
    }

    pub fn reset_vehicle(&mut self, k: usize) {
        let home = self.vehicles[k].home;
        for s in &mut self.soldiers {
            if s.vehicle.is_some_and(|(v, _)| v == k) {
                s.vehicle = None;
                s.crouching = false;
            }
        }
        // Die Deckzuordnung stammt vom Kartenladen; ein gefahrenes Deck liegt nicht mehr am Liegeplatz.
        let deck = self.vehicles[k].deck;
        self.vehicles[k] = Vehicle::new(home, &self.level);
        if self.vehicles[k].kind == KIND_CRUISER {
            self.vehicles[k].deck = deck;
            self.berth_cruiser(k);
        }
    }

    pub fn step_vehicles(&mut self) {
        if !self.round.playing() {
            self.carry_boats();
            return;
        }
        for k in 0..self.vehicles.len() {
            if !self.vehicles[k].alive {
                self.vehicles[k].wreck_t = (self.vehicles[k].wreck_t - DT).max(0.0);
                self.step_wreck(k);
                let home = self.vehicles[k].home;
                let berth_y = if home.kind == KIND_BOAT {
                    self.level.boat_height(home.x, home.z)
                } else {
                    home.floor.unwrap_or(self.level.height(home.x, home.z))
                };
                // Ein Kreuzer braucht seinen Liegeplatz: Kein anderes Fahrzeug darf in Rumpf oder Aufbauten stecken.
                // Feste Geschütze zählen nicht: Sie bewegen sich nie, und die an Deck gehören zum Schiff.
                let berth = self.vehicles[k].deck.map(|d| {
                    let a = deck_angle(home.yaw);
                    Deck { x: home.x, z: home.z, cos: a.cos(), sin: a.sin(), active: true, ..self.level.decks[d] }
                });
                let blocked = self.vehicles.iter().enumerate().any(|(n, other)| {
                    n != k && other.alive && match berth {
                        Some(hull) => !fixed_gun(other.kind) && hull.contains(other.pos.x, other.pos.z, spec(other.kind).radius)
                            && other.pos.y > hull.y - CRUISER_DRAFT && other.pos.y < hull.y + 9.0,
                        None => home.restock_secs > 0.0 && (other.pos.x - home.x).hypot(other.pos.z - home.z) < 8.0
                            && (other.pos.y - berth_y).abs() < 5.0,
                    }
                });
                // Ein Beiboot gibt es nur an seinem Kreuzer, und nur wenn daneben Platz ist.
                let blocked = blocked || self.davit(k).is_some_and(|(c, at)| !self.vehicles[c].alive || !self.davit_free(k, at));
                if blocked {
                    self.vehicles[k].respawn_t = home.restock_secs.max(1.0);
                } else {
                    self.vehicles[k].respawn_t -= DT;
                    if self.vehicles[k].respawn_t <= 0.0 {
                        self.reset_vehicle(k);
                    }
                }
                continue;
            }
            if self.vehicles[k].kind == KIND_TRANSPORT {
                self.step_transport(k);
                continue;
            }
            self.vehicles[k].cooldown -= DT;
            self.vehicles[k].mg_cooldown -= DT;
            self.vehicles[k].cool_mg();
            match self.vehicles[k].kind {
                KIND_BOAT => self.step_boat(k),
                KIND_TANK => self.step_tank(k),
                KIND_HELI => self.step_heli(k),
                KIND_PLANE => self.step_plane(k),
                KIND_FLAK => self.step_flak(k),
                KIND_CRUISER => self.step_cruiser(k),
                KIND_MG => {
                    let v = &mut self.vehicles[k];
                    if v.seats[0].is_some() {
                        v.turret_yaw = turn_towards(v.turret_yaw, v.aim_yaw, 12.0 * DT);
                        v.gun_pitch = v.aim_pitch.clamp(MG_ARC.0, MG_ARC.1);
                        v.pitch = v.gun_pitch;
                    }
                }
                _ => {
                    let v = &mut self.vehicles[k];
                    if v.seats[0].is_some() {
                        v.turret_yaw = turn_towards(v.turret_yaw, v.aim_yaw, 2.8 * DT);
                        v.gun_pitch = if v.kind == KIND_AA { v.aim_pitch.clamp(-0.15, 1.3) } else { v.aim_pitch.clamp(-0.45, 0.35) };
                        v.pitch = v.gun_pitch;
                    }
                }
            }
            if !self.vehicles[k].alive {
                continue;
            }
            if matches!(self.vehicles[k].kind, KIND_HELI | KIND_PLANE) && self.left_battle_area(k) {
                continue;
            }
            if self.vehicles[k].kind == KIND_CRUISER {
                self.carry_crew(k);
                continue;
            }
            self.step_service(k);
            self.run_over(k);
            self.drop_bomb(k);
            self.vehicle_weapon(k);
            self.tank_mg(k);
            self.carry_crew(k);
            if self.deck_carrier(k).is_none() {
                self.return_abandoned(k);
            }
        }
        self.carry_deck_guns();
        self.carry_boats();
    }

    /// Kreuzer, zu dem dieses Boot gehört, und sein Platz an dessen Bordwand, wo das Schiff gerade ist.
    pub fn davit(&self, k: usize) -> Option<(usize, Boat)> {
        let home = self.vehicles[k].home;
        if home.kind != KIND_BOAT {
            return None;
        }
        self.vehicles.iter().enumerate().filter(|(_, v)| v.kind == KIND_CRUISER).find_map(|(c, ship)| {
            let a = deck_angle(ship.home.yaw);
            let berth = Deck { x: ship.home.x, z: ship.home.z, cos: a.cos(), sin: a.sin(), active: true, ..self.level.decks[ship.deck?] };
            berth.contains(home.x, home.z, DAVIT_REACH).then(|| (c, davit_at(&home, ship, ship.pos.x, ship.pos.z, ship.yaw)))
        })
    }

    /// Hängt dieses Boot an seinem Kreuzer?
    pub fn hangs(&self, k: usize) -> bool {
        let v = &self.vehicles[k];
        v.kind == KIND_BOAT && v.alive && !v.loose && self.davit(k).is_some()
    }

    /// Ob Boot `k` an dieser Stelle neben seinem Kreuzer hängen kann: über Wasser, frei von Schiffen, Booten und allem anderen.
    fn davit_free(&self, k: usize, at: Boat) -> bool {
        let l = &self.level;
        let (x, z) = (at.pos.x, at.pos.z);
        x > l.xmin + 3.0 && x < l.xmax - 3.0 && z > l.zmin + 3.0 && z < l.zmax - 3.0
            && l.ground(x, z) < 0.0 && l.boat_draft(&at) < crate::level::BOAT_SHORE && !l.overlaps_block(x, z, 2.0) && !l.boat_hits_deck(&at)
            && !self.boats(Some(k)).iter().any(|b| b.overlaps(&at))
            && !self.vehicles.iter().enumerate().any(|(n, o)| n != k && o.solid() && o.kind != KIND_BOAT && o.pos.sub(at.pos).len_xz() < 35.0 && clash(KIND_BOAT, at.pos, at.yaw, o) > 0.0)
    }

    /// Freier Platz an Deck des Kreuzers `c` neben dem Boot, das an ihm hängt.
    fn deck_beside(&self, k: usize, c: usize) -> Option<(f32, f32)> {
        let (boat, ship) = (&self.vehicles[k], &self.vehicles[c]);
        let deck = self.level.decks[ship.deck?];
        let (dx, dz) = (boat.pos.x - ship.pos.x, boat.pos.z - ship.pos.z);
        let (s, co) = ship.yaw.sin_cos();
        let (across, along) = (co * dx - s * dz, s * dx + co * dz);
        [0.0f32, 1.5, -1.5, 3.0, -3.0].into_iter().map(|shift| {
            let z = along + shift;
            let at = ship.flat_world(v3(across.signum() * (deck.half_width_at_bow(-z) - 0.8), 0.0, z));
            (at.x, at.z)
        }).find(|(x, z)| deck.contains(*x, *z, 0.0) && !self.level.overlaps_at(*x, *z, deck.y, BODY_HALF))
    }

    /// Beiboote hängen an ihrem Kreuzer und fahren mit. Gibt der Fahrer Gas, fallen sie ins Wasser.
    /// Sinkt das Schiff, gehen leere mit unter; besetzte kommen frei.
    fn carry_boats(&mut self) {
        for k in 0..self.vehicles.len() {
            let Some((c, at)) = self.davit(k) else { continue };
            if !self.vehicles[c].alive {
                if self.hangs(k) {
                    if self.vehicles[k].occupied() {
                        self.drop_boat(k);
                    } else {
                        self.destroy_vehicle(k);
                    }
                }
                continue;
            }
            if self.hangs(k) {
                let v = &mut self.vehicles[k];
                (v.pos, v.yaw, v.speed, v.idle_t) = (at.pos, at.yaw, 0.0, 0.0);
                self.carry_crew(k);
            }
        }
    }

    /// Löst das Boot vom Kreuzer, mit dessen Fahrt und etwas Schwung von der Bordwand weg; den Fall ins Wasser rechnet `step_boat`.
    fn drop_boat(&mut self, k: usize) {
        let Some((c, at)) = self.davit(k) else { return };
        let ship = &self.vehicles[c];
        let (s, co) = ship.yaw.sin_cos();
        let side = (co * (at.pos.x - ship.pos.x) - s * (at.pos.z - ship.pos.z)).signum() * DAVIT_SWING;
        let vel = v3(co * side - s * ship.speed, -0.01, -s * side - co * ship.speed);
        let v = &mut self.vehicles[k];
        v.loose = true;
        v.speed = 0.0;
        v.vel = vel;
    }

    /// Der Kreuzer, auf dessen Liegeplatz ein festes Geschütz steht: Es gehört zum Schiff.
    pub fn deck_carrier(&self, k: usize) -> Option<usize> {
        let gun = &self.vehicles[k];
        if !fixed_gun(gun.kind) {
            return None;
        }
        self.vehicles.iter().position(|v| v.kind == KIND_CRUISER && v.deck.is_some_and(|d| {
            let a = deck_angle(v.home.yaw);
            let home = Deck { x: v.home.x, z: v.home.z, cos: a.cos(), sin: a.sin(), active: true, ..self.level.decks[d] };
            home.contains(gun.home.x, gun.home.z, 0.0)
        }))
    }

    /// Geschütze an Deck fahren und drehen mit ihrem Kreuzer wie der Turm mit dem Panzer;
    /// sinkt er, gehen sie mit unter und kommen erst mit ihm wieder.
    fn carry_deck_guns(&mut self) {
        for k in 0..self.vehicles.len() {
            let Some(c) = self.deck_carrier(k) else { continue };
            let ship = &self.vehicles[c];
            if !ship.alive {
                if self.vehicles[k].alive {
                    self.destroy_vehicle(k);
                }
                self.vehicles[k].respawn_t = self.vehicles[k].respawn_t.max(1.0);
                continue;
            }
            if !self.vehicles[k].alive {
                continue;
            }
            let turn = ship.yaw - ship.home.yaw;
            let (s, co) = turn.sin_cos();
            let y = ship.deck.map_or(ship.pos.y, |d| self.level.decks[d].y);
            let (sx, sz, home) = (ship.pos.x, ship.pos.z, ship.home);
            let gun = &mut self.vehicles[k];
            let (rx, rz) = (gun.home.x - home.x, gun.home.z - home.z);
            let yaw = gun.home.yaw + turn;
            if !gun.occupied() {
                gun.turret_yaw = wrap_angle(gun.turret_yaw + yaw - gun.yaw);
            }
            gun.pos = v3(sx + co * rx + s * rz, y, sz - s * rx + co * rz);
            gun.yaw = yaw;
            gun.idle_t = 0.0;
            self.carry_crew(k);
        }
    }

    /// Zählt die Zeit außerhalb des Kampfgebiets; nach OUTSIDE_SECS stürzt die Maschine samt Besatzung ab.
    fn left_battle_area(&mut self, k: usize) -> bool {
        let v = &mut self.vehicles[k];
        v.outside_t = if v.in_flight_area(&self.level) { 0.0 } else { v.outside_t + DT };
        if v.outside_t < OUTSIDE_SECS {
            return false;
        }
        let crew: Vec<u8> = v.seats.iter().flatten().copied().collect();
        for id in crew {
            if let Some(i) = self.index_of(id) {
                self.kill(i, id);
            }
        }
        self.destroy_vehicle(k);
        true
    }

    pub(super) fn carry_crew(&mut self, k: usize) {
        for seat in 0..self.vehicles[k].seats.len() {
            let Some(id) = self.vehicles[k].seats[seat] else { continue };
            let Some(i) = self.index_of(id) else {
                self.vehicles[k].seats[seat] = None;
                continue;
            };
            let p = self.vehicles[k].pos.add(self.vehicles[k].seat_offset(seat));
            self.soldiers[i].pos = p;
            if fixed_gun(self.vehicles[k].kind) {
                self.soldiers[i].yaw = self.vehicles[k].turret_yaw;
            }
        }
    }

    fn return_abandoned(&mut self, k: usize) {
        let davit = self.davit(k);
        let hangs = self.hangs(k);
        let v = &mut self.vehicles[k];
        let beside = davit.is_some_and(|(_, at)| at.pos.sub(v.pos).len_xz() < 6.0);
        let away = if davit.is_some() { !hangs } else { (v.pos.x - v.home.x).hypot(v.pos.z - v.home.z) > 6.0 };
        if v.occupied() || !away {
            v.idle_t = 0.0;
            return;
        }
        v.idle_t += DT;
        let limit = if v.kind == KIND_PLANE { PLANE_PARKED } else if v.ferry.landed { super::ferry::BOAT_BACK } else if beside { HOIST_SECS } else { 90.0 };
        if v.idle_t > limit {
            // Beiboote kommen erst wieder, wenn ihr Kreuzer da ist und Platz hat.
            if v.home.restock_secs > 0.0 || davit.is_some() {
                v.wait_for_berth();
            } else {
                self.reset_vehicle(k);
            }
        }
    }

    fn throttle(buttons: u8) -> (f32, f32) {
        let bit = |m: u8| if buttons & m != 0 { 1.0f32 } else { 0.0 };
        (bit(BTN_FWD) - bit(BTN_BACK), bit(BTN_LEFT) - bit(BTN_RIGHT))
    }

    /// Kreuzer: Fahrt mit Sollgeschwindigkeit (W/S stellen sie ein), Ruder (A/D), dann trägt das Deck mit,
    /// wer und was darauf steht. Zuletzt zielen die Türme und feuern.
    pub(super) fn step_cruiser(&mut self, k: usize) {
        let Some(d) = self.vehicles[k].deck else { return };
        let v = &self.vehicles[k];
        let crewed = v.seats[0].is_some();
        let (gas, steer) = if crewed { Self::throttle(v.buttons) } else { (0.0, 0.0) };
        let throttle = if crewed { (v.throttle + gas * 2.0 * DT).clamp(-CRUISER_REVERSE, CRUISER_MAX) } else { 0.0 };
        let speed = approach(v.speed, throttle, CRUISER_ACCEL * DT);
        let yaw = wrap_angle(v.yaw + steer * CRUISER_TURN * (speed.abs() / 3.0).clamp(0.2, 1.0) * DT);
        let (px, pz, old_yaw) = (v.pos.x, v.pos.z, v.yaw);
        let (x, z) = (px - yaw.sin() * speed * DT, pz - yaw.cos() * speed * DT);
        let (x, z, yaw, stopped) = [(x, z, yaw), (px, pz, yaw)]
            .into_iter()
            .find(|&(x, z, yaw)| self.cruiser_clear(k, d, x, z, yaw))
            .map_or((px, pz, old_yaw, true), |(x, z, yaw)| (x, z, yaw, x == px && z == pz));
        {
            let v = &mut self.vehicles[k];
            v.throttle = if stopped && speed.abs() > 0.5 { 0.0 } else { throttle };
            v.speed = if stopped { 0.0 } else { speed };
            v.yaw = yaw;
            v.pos = v3(x, v.pos.y, z);
        }
        self.move_deck(d, (px, pz, old_yaw), (x, z, yaw));
        self.aim_cruiser(k);
        self.fire_cruiser(k);
        for n in 0..CRUISER_AA.len() {
            self.fire_deck_flak(k, n);
        }
    }

    /// Bordflak und Türgeschütz: feuert, solange die Taste gehalten wird und der Schütze in ihr Schussfeld zielt.
    pub(super) fn fire_deck_flak(&mut self, k: usize, n: usize) {
        let v = &mut self.vehicles[k];
        let gun = &mut v.flak[n];
        gun.cooldown -= DT;
        let wanted = gun.held || gun.request > 0.0;
        gun.request = (gun.request - DT).max(0.0);
        let door = v.kind == KIND_TRANSPORT;
        let Some(gunner) = v.seats[if door { n } else { n + 1 }] else { return };
        let gun = v.flak[n];
        let yaw = v.yaw + v.flak_turn(n);
        if !wanted || gun.cooldown > 0.0 || wrap_angle(gun.yaw - yaw).abs() > 0.001 {
            return;
        }
        let Some(i) = self.index_of(gunner) else { return };
        let v = &mut self.vehicles[k];
        v.flak[n].cooldown = CRUISER_AA_INTERVAL + gun.cooldown.max(-DT);
        v.flak[n].request = 0.0;
        let origin = if door { v.door_pivot(n) } else { v.flat_world(CRUISER_AA[n].add(v3(0.0, CRUISER_AA_GUN_Y, 0.0))) };
        let lift = if door { transport::DOOR_PITCH } else { CRUISER_AA_PITCH };
        let pitch = gun.pitch.clamp(lift.0, lift.1);
        let dir = dir_from(yaw + self.rng.range(-GUN_SPREAD, GUN_SPREAD), pitch + self.rng.range(-GUN_SPREAD, GUN_SPREAD));
        // An der Bordflak trifft ein Bot je nach Stufe schwächer, im gleichen Verhältnis wie an der Flak an Land.
        let power = if door || self.soldiers[i].bot.is_none() { 1.0 } else { (tactics::skill(self.cfg.difficulty).flak / spec(KIND_FLAK).damage).min(1.0) };
        let shot = Shot { shooter: gunner, team: self.soldiers[i].team, origin, dir, range: if door { 240.0 } else { 200.0 }, damage: CRUISER_AA_DAMAGE * FLAK_VS_SOLDIER * power, rewind: 0.0, vehicle_damage: CRUISER_AA_DAMAGE * power, kind: Damage::Flak };
        self.fire_past(shot, SHOT_FLAK, Some(k));
        (self.soldiers[i].fired_t, self.soldiers[i].fired_quiet) = (0.0, false);
    }

    /// Ob der Rumpf an dieser Stelle tief genug im Wasser liegt, in der Karte bleibt und kein anderes Deck berührt.
    fn cruiser_clear(&self, k: usize, d: usize, x: f32, z: f32, yaw: f32) -> bool {
        let l = &self.level;
        let (s, c) = yaw.sin_cos();
        let mut points = vec![(0.0, -CRUISER_HALF_LEN)];
        for i in 0..=14 {
            let along = -CRUISER_HALF_LEN + i as f32 * CRUISER_HALF_LEN / 7.0;
            // Am Bug schmaler, wie das Deck
            let half = l.decks[d].half_width_at_bow(-along);
            points.push((half, along));
            points.push((-half, along));
        }
        // Landungsboote haben kein Deck: Der Rumpf darf nicht über sie fahren.
        let a = deck_angle(yaw);
        let hull = Deck { x, z, cos: a.cos(), sin: a.sin(), ..l.decks[d] };
        // Die eigenen hängenden Boote fahren mit: Sie dürfen nirgends anstoßen.
        let own: Vec<usize> = (0..self.vehicles.len()).filter(|n| self.hangs(*n) && self.davit(*n).is_some_and(|(c, _)| c == k)).collect();
        let snagged = own.iter().any(|n| {
            let at = davit_at(&self.vehicles[*n].home, &self.vehicles[k], x, z, yaw);
            at.points().any(|(px, pz)| l.ground(px, pz) > 0.0 || l.decks.iter().enumerate().any(|(n, other)| n != d && other.contains(px, pz, 0.0)))
                || self.vehicles.iter().enumerate().any(|(m, o)| m != *n && o.kind == KIND_BOAT && o.afloat() && o.boat().overlaps(&at))
        });
        let boats = snagged || self.vehicles.iter().enumerate().any(|(n, v)| !own.contains(&n) && v.kind == KIND_BOAT && v.afloat() && hull.contains(v.pos.x, v.pos.z, spec(v.kind).radius));
        !boats && points.into_iter().all(|(across, along)| {
            let (px, pz) = (x + c * across + s * along, z - s * across + c * along);
            px > l.xmin + 2.0 && px < l.xmax - 2.0 && pz > l.zmin + 2.0 && pz < l.zmax - 2.0
                && l.ground(px, pz) < -CRUISER_DRAFT
                && !l.decks.iter().enumerate().any(|(n, other)| n != d && other.contains(px, pz, 1.0))
        })
    }

    /// Setzt das Deck auf die neue Lage und nimmt mit, wer darauf steht, springt oder gefallen ist, samt liegenden Geräten.
    fn move_deck(&mut self, d: usize, from: (f32, f32, f32), to: (f32, f32, f32)) {
        let turn = to.2 - from.2;
        if from == to {
            return;
        }
        let (s, c) = turn.sin_cos();
        let carry = |p: V3| {
            let (rx, rz) = (p.x - from.0, p.z - from.1);
            v3(to.0 + c * rx + s * rz, p.y, to.1 - s * rx + c * rz)
        };
        let deck = self.level.decks[d];
        let aboard = |p: V3| deck.carries(p);
        for s in &mut self.soldiers {
            if s.vehicle.is_none() && aboard(s.pos) {
                s.pos = carry(s.pos);
            }
        }
        for dev in &mut self.devices {
            if dev.vel.len() < 0.01 && aboard(dev.pos) {
                dev.pos = carry(dev.pos);
            }
        }
        let a = deck_angle(to.2);
        let deck = &mut self.level.decks[d];
        (deck.x, deck.z, deck.cos, deck.sin) = (to.0, to.1, a.cos(), a.sin());
    }

    /// Ein neuer Kreuzer liegt wieder an seinem Platz: Deck dorthin, und wer jetzt im Rumpf schwimmt, steht an Deck.
    fn berth_cruiser(&mut self, k: usize) {
        let Some(d) = self.vehicles[k].deck else { return };
        let v = &self.vehicles[k];
        let a = deck_angle(v.yaw);
        let deck = &mut self.level.decks[d];
        (deck.x, deck.z, deck.cos, deck.sin, deck.active) = (v.pos.x, v.pos.z, a.cos(), a.sin(), true);
        let deck = *deck;
        for s in &mut self.soldiers {
            if s.alive && s.vehicle.is_none() && deck.contains(s.pos.x, s.pos.z, 0.0) && s.pos.y < deck.y {
                s.pos.y = deck.y;
                s.vy = 0.0;
            }
        }
    }

    /// Ein Startplatz auf dem Deck eines Kreuzers an seinem Liegeplatz liegt jetzt dort, wo das Schiff ist.
    /// None, wenn der Kreuzer versenkt ist; andere Plätze bleiben, wie sie sind.
    /// Liegt der Platz (in Kartenlage) an Deck eines Kreuzers?
    pub fn on_ship(&self, spot: Spot) -> bool {
        self.vehicles.iter().filter(|v| v.kind == KIND_CRUISER).any(|v| {
            v.deck.is_some_and(|d| {
                let home = Deck { x: v.home.x, z: v.home.z, cos: deck_angle(v.home.yaw).cos(), sin: deck_angle(v.home.yaw).sin(), active: true, ..self.level.decks[d] };
                home.contains(spot.x, spot.z, 0.0)
            })
        })
    }

    pub fn ship_spot(&self, spot: Spot) -> Option<Spot> {
        for v in self.vehicles.iter().filter(|v| v.kind == KIND_CRUISER) {
            let Some(d) = v.deck else { continue };
            let home = Deck { x: v.home.x, z: v.home.z, cos: deck_angle(v.home.yaw).cos(), sin: deck_angle(v.home.yaw).sin(), active: true, ..self.level.decks[d] };
            if !home.contains(spot.x, spot.z, 0.0) {
                continue;
            }
            if !v.alive {
                return None;
            }
            let turn = v.yaw - v.home.yaw;
            let (s, c) = turn.sin_cos();
            let (rx, rz) = (spot.x - v.home.x, spot.z - v.home.z);
            return Some(Spot { x: v.pos.x + c * rx + s * rz, z: v.pos.z - s * rx + c * rz, y: self.level.decks[d].y, yaw: spot.yaw + turn, ..spot });
        }
        Some(spot)
    }

    /// Punkt unter dem Fadenkreuz: Strahl vom Augpunkt über dem Schiff bis Gelände, Wasser oder Reichweite.
    /// Beide Türme drehen darauf zu, jeder nur in seinem Schwenkbereich.
    pub(super) fn aim_cruiser(&mut self, k: usize) {
        let v = &self.vehicles[k];
        if v.seats[0].is_none() {
            return;
        }
        let eye = v.pos.add(v3(0.0, CRUISER_EYE, 0.0));
        // Gleiche Grenzen wie die Kamera des Kapitäns (game.gd), sonst läge das Ziel nicht im Fadenkreuz.
        let look = v.aim_pitch.clamp(CRUISER_LOOK.0, CRUISER_LOOK.1);
        let dir = dir_from(v.aim_yaw, look);
        let mut t = self.level.raycast(eye, dir, CRUISER_RANGE);
        if dir.y < -0.001 {
            t = t.min(eye.y / -dir.y);
        }
        // Fahrzeuge im Fadenkreuz zählen wie beim Schuss, das eigene Schiff nicht.
        for (n, other) in self.vehicles.iter().enumerate() {
            if n != k && other.alive {
                if let Some(hit) = other.ray_hit(eye, dir, Damage::Shell) {
                    t = t.min(hit);
                }
            }
        }
        let lob = v.buttons & BTN_UP != 0;
        let target = if lob {
            // Von oben gesehen: das Dach, der Boden oder das Wasser in dieser Entfernung.
            let far = LOB_NEAR + (look - CRUISER_LOOK.0) / (CRUISER_LOOK.1 - CRUISER_LOOK.0) * (LOB_FAR - LOB_NEAR);
            let over = v.pos.add(dir_from(v.aim_yaw, 0.0).scale(far));
            v3(over.x, self.level.top_below(over.x, over.z), over.z)
        } else {
            eye.add(dir.scale(t))
        };
        let (yaw, front) = (v.yaw, [v.turret_yaw, v.turret2_yaw]);
        let mut turned = [0.0; 2];
        let mut pitch = [0.0; 2];
        for (n, along) in CRUISER_TURRETS.into_iter().enumerate() {
            let pivot = v.flat_world(v3(0.0, CRUISER_GUN_Y, along));
            let (want, up, _) = naval_aim(pivot, target, lob);
            let step = CRUISER_TURRET_TURN * DT;
            turned[n] = if n == 0 {
                // Im Winkel zur Ruherichtung drehen, so nimmt der Turm nie den Weg durch den gesperrten Bereich.
                let want = wrap_angle(want - yaw).clamp(-CRUISER_ARC, CRUISER_ARC);
                let now = wrap_angle(front[n] - yaw).clamp(-CRUISER_ARC, CRUISER_ARC);
                wrap_angle(yaw + approach(now, want, step))
            } else {
                // Der hintere dreht ringsum, immer auf dem kürzeren Weg.
                wrap_angle(front[n] + approach(0.0, wrap_angle(want - front[n]), step))
            };
            pitch[n] = up.clamp(CRUISER_PITCH.0, CRUISER_PITCH.1);
        }
        let v = &mut self.vehicles[k];
        (v.turret_yaw, v.turret2_yaw, v.gun_pitch, v.gun_pitch2, v.target, v.lob) = (turned[0], turned[1], pitch[0], pitch[1], target, lob);
    }

    /// Klick: Beide Türme feuern zusammen, sobald sie auf das Ziel zeigen. Kommt einer dort nie hin, etwa der hintere
    /// genau voraus, feuert der andere allein. Danach laden beide nach.
    fn fire_cruiser(&mut self, k: usize) {
        let v = &mut self.vehicles[k];
        let request = v.fire_request > 0.0;
        v.fire_request = (v.fire_request - DT).max(0.0);
        let Some(captain) = v.seats[0] else { return };
        if !request || v.cooldown > 0.0 {
            return;
        }
        let Some(i) = self.index_of(captain) else { return };
        let v = &self.vehicles[k];
        let mut guns = vec![];
        let mut turning = false;
        for (n, along) in CRUISER_TURRETS.into_iter().enumerate() {
            let muzzle = v.flat_world(v3(0.0, CRUISER_GUN_Y, along));
            let (want, up, _) = naval_aim(muzzle, v.target, v.lob);
            let yaw = if n == 0 { v.turret_yaw } else { v.turret2_yaw };
            // Geschossen wird, wohin das Rohr zeigt: Turmrichtung und begrenzte Erhöhung.
            let lift = up.clamp(CRUISER_PITCH.0, CRUISER_PITCH.1);
            let rest = v.yaw + if n == 0 { 0.0 } else { std::f32::consts::PI };
            if wrap_angle(want - rest).abs() > CRUISER_ARC || (up - lift).abs() >= 0.05 {
                continue;
            }
            // Auch das Rohr selbst muss schon im erlaubten Bereich stehen, der hintere Turm kommt von außerhalb.
            if wrap_angle(want - yaw).abs() < 0.05 && wrap_angle(yaw - rest).abs() <= CRUISER_ARC + 0.001 {
                guns.push((muzzle, yaw, want));
            } else {
                turning = true;
            }
        }
        if guns.is_empty() || turning {
            return;
        }
        // Ins gegnerische HQ wird nicht geschossen: kein Schuss, kein Nachladen.
        let (target, lob, by) = (v.target, v.lob, (captain, self.soldiers[i].team));
        guns.retain(|&(muzzle, yaw, _)| {
            let (_, up, speed) = naval_aim(muzzle, target, lob);
            let at = self.naval_impact(k, by, muzzle, dir_from(yaw, up.clamp(CRUISER_PITCH.0, CRUISER_PITCH.1)), speed);
            !self.hq_closed(by.1, target) && !self.hq_closed(by.1, at)
        });
        if guns.is_empty() {
            self.vehicles[k].fire_request = 0.0;
            return;
        }
        let v = &mut self.vehicles[k];
        v.cooldown = CRUISER_RELOAD;
        v.fire_request = 0.0;
        for (origin, yaw, want) in guns {
            let aimed = |to: V3| {
                let (aside, up, speed) = naval_aim(origin, to, lob);
                (dir_from(yaw + wrap_angle(aside - want), up.clamp(CRUISER_PITCH.0, CRUISER_PITCH.1)), speed)
            };
            // Mitte des Streukreises ist, wo die Granate ohne Streuung einschlägt, auch vor dem Ziel an einem Hindernis.
            let (mut dir, mut speed) = aimed(target);
            let middle = self.naval_impact(k, by, origin, dir, speed);
            let spread = middle.sub(origin).len_xz() * CRUISER_SPREAD;
            // Jede Granate fliegt auf einen eigenen Punkt im Kreis, gleichmäßig über die Fläche verteilt. Trüge ein Hang
            // oder eine Kante sie hinaus, kommt der nächste Versuch, jedes Mal etwas enger.
            for n in 0..SPREAD_TRIES {
                let off = spread * self.rng.range(0.0, 1.0).sqrt() * (1.0 - n as f32 / SPREAD_TRIES as f32);
                let around = self.rng.range(0.0, std::f32::consts::TAU);
                let mut to = target.add(v3(around.cos() * off, 0.0, around.sin() * off));
                if lob {
                    to.y = self.level.top_below(to.x, to.z);
                }
                let (d, v) = aimed(to);
                let at = self.naval_impact(k, by, origin, d, v);
                if at.sub(middle).len_xz() <= spread && !self.hq_closed(by.1, at) {
                    (dir, speed) = (d, v);
                    break;
                }
            }
            // Nur Mündungsfeuer und Knall; die Granate selbst sehen alle als Gerät fliegen. `to` ist die Mitte des
            // Streukreises, den die Zielkarte bis zum Einschlag zeigt.
            self.event(EV_SHOT, captain, SHOT_NAVAL, origin, middle);
            // Gerechnet wird ab dem Drehpunkt, sichtbar wird die Granate auf derselben Bahn erst an der Mündung.
            // Steht schon davor etwas im Weg, beginnt sie am Turm und trifft es.
            let clear = self.naval_impact(k, by, origin, dir, speed).sub(origin).len() > CRUISER_BARREL + 1.0;
            let t = if clear { CRUISER_BARREL / speed } else { 0.0 };
            let start = origin.add(dir.scale(speed * t)).sub(v3(0.0, NAVAL_FALL * t * t / 2.0, 0.0));
            // Ein halber Takt Fall vorweg, dann liegt die schrittweise Bahn genau auf der gerechneten.
            let vel = dir.scale(speed).sub(v3(0.0, NAVAL_FALL * (t + DT / 2.0), 0.0));
            self.spawn_device(gear::DEV_SHELL, captain, start, vel);
            self.devices.last_mut().unwrap().rounds = k as u16;
        }
        (self.soldiers[i].fired_t, self.soldiers[i].fired_quiet) = (0.0, false);
    }

    /// Träfe eine Schiffsgranate dieses Teams hier das gegnerische HQ, auch nur mit Splittern?
    pub(super) fn hq_closed(&self, team: u8, at: V3) -> bool {
        self.level.hqs.iter().any(|hq| hq.team != team && hq.near(at.x, at.z, CRUISER_SPLASH))
    }

    /// Wo eine Granate des Kreuzers `ship` einschlägt, nach denselben Regeln wie `step_shell`. Rechnet in Schritten von drei Takten.
    pub(super) fn naval_impact(&self, ship: usize, (owner, team): (u8, u8), origin: V3, dir: V3, speed: f32) -> V3 {
        let (mut from, vel) = (origin, dir.scale(speed));
        for n in 1..150 {
            let t = n as f32 * 3.0 * DT;
            let to = origin.add(vel.scale(t)).sub(v3(0.0, NAVAL_FALL * t * t / 2.0, 0.0));
            let way = to.sub(from);
            let (len, d) = (way.len(), way.norm());
            let water = if d.y < 0.0 { from.y / -d.y } else { f32::INFINITY };
            let shot = Shot { shooter: owner, team, origin: from, dir: d, range: len, damage: CRUISER_SHELL, rewind: 0.0, vehicle_damage: CRUISER_SHELL * SHELL_BASE, kind: Damage::Shell };
            let hit = self.trace_except(&shot, ship).1.min(water);
            if hit < len {
                return from.add(d.scale(hit));
            }
            from = to;
        }
        from
    }

    /// Ein Takt einer Schiffsgranate. false, wenn sie einschlägt.
    pub(super) fn step_shell(&mut self, n: usize) -> bool {
        let d = &self.devices[n];
        let (owner, team, pos, vel, ship) = (d.owner, d.team, d.pos, d.vel, d.rounds as usize);
        let force = if d.by_bot { super::tactics::skill(self.cfg.difficulty).vehicle.sqrt() } else { 1.0 };
        let len = vel.len() * DT;
        let dir = vel.norm();
        let shot = Shot { shooter: owner, team, origin: pos, dir, range: len, damage: CRUISER_SHELL, rewind: 0.0, vehicle_damage: CRUISER_SHELL * SHELL_BASE, kind: Damage::Shell };
        let (target, dist) = self.trace_except(&shot, ship);
        // Wie die Bombe zündet sie am Wasserspiegel.
        let water = if dir.y < 0.0 && pos.y > 0.0 { pos.y / -dir.y } else { f32::INFINITY };
        let stop = dist.min(water);
        if stop < len || d.age > 15.0 {
            let center = pos.add(dir.scale((stop.min(len) - 0.3).max(0.0)));
            // Fuhr das getroffene Ziel weg und die Granate fliegt weiter ins gegnerische HQ, verpufft sie dort.
            if self.hq_closed(team, center) {
                self.event(EV_EXPLOSION, owner, SHOT_NAVAL, center, center);
                return false;
            }
            let direct = if let (Target::Vehicle(t), true) = (target, dist <= water) { Some(t) } else { None };
            if let Some(t) = direct {
                let base = if self.vehicles[t].kind == KIND_CRUISER { shot.vehicle_damage } else { CRUISER_DIRECT };
                self.hit_vehicle(t, base * force, Damage::Shell, owner, center);
            }
            self.salvo_landed(team, center);
            self.detonate(center, CRUISER_SPLASH, CRUISER_SHELL * force, team, owner, direct, true);
            return false;
        }
        let d = &mut self.devices[n];
        d.pos = pos.add(dir.scale(len));
        d.vel.y -= NAVAL_FALL * DT;
        true
    }

    /// Passt ein Boot hierhin? `aground` ist der höchste Grund unter ihm an der jetzigen Stelle.
    pub fn boat_clear(&self, x: f32, z: f32, yaw: f32, aground: f32, others: &[Boat]) -> bool {
        let l = &self.level;
        let boat = Boat { pos: v3(x, 0.0, z), yaw };
        let draft = l.boat_draft(&boat);
        (draft < crate::level::BOAT_SHORE || draft <= aground) && !l.overlaps_block(x, z, 2.0) && !l.boat_hits_deck(&boat) && !others.iter().any(|b| b.overlaps(&boat))
    }

    fn step_boat(&mut self, k: usize) {
        if self.hangs(k) {
            let v = &self.vehicles[k];
            let (at, gas) = (v.boat(), v.seats[0].is_some() && v.buttons & (BTN_FWD | BTN_BACK) != 0);
            if gas && at.pos.z >= self.level.boatmin && self.davit_free(k, at) {
                self.drop_boat(k);
            }
            return;
        }
        // Eben vom Kreuzer gelöst: erst ins Wasser fallen, dann fahren.
        if self.vehicles[k].vel.y < 0.0 {
            let v = &self.vehicles[k];
            let (x, z) = (v.pos.x + v.vel.x * DT, v.pos.z + v.vel.z * DT);
            let l = &self.level;
            let room = x > l.xmin + 3.0 && x < l.xmax - 3.0 && z >= l.boatmin && z < l.zmax - 3.0
                && self.boat_clear(x, z, v.yaw, l.boat_draft(&v.boat()), &self.boats(Some(k))) && self.room_for(k)(v3(x, v.pos.y, z), v.yaw);
            let (x, z) = if room { (x, z) } else { (v.pos.x, v.pos.z) };
            let water = l.boat_height(x, z);
            let v = &mut self.vehicles[k];
            v.vel.y -= GRAVITY * DT;
            v.pos = v3(x, (v.pos.y + v.vel.y * DT).max(water), z);
            if v.pos.y <= water {
                v.vel = V3::default();
            }
            return;
        }
        let v = &self.vehicles[k];
        let (x, z, yaw, speed) = boat_ahead(v.pos.x, v.pos.z, v.yaw, v.speed, v.buttons, DT);
        let dz = z - v.pos.z;
        let l = &self.level;
        let x = x.clamp(l.xmin + 3.0, l.xmax - 3.0);
        let z = z.clamp(l.boatmin, l.zmax - 3.0);
        // Wer nach dem Wiedereinsetzen schon in einem anderen Boot steckt, darf heraus.
        let others: Vec<Boat> = self.boats(Some(k)).into_iter().filter(|b| !b.overlaps(&v.boat())).collect();
        // Wer schon aufgelaufen ist, darf sich vom Ufer lösen, aber nicht weiter hinauf.
        let aground = l.boat_draft(&v.boat());
        let room = self.room_for(k);
        let clear = |x: f32, z: f32, yaw: f32| self.boat_clear(x, z, yaw, aground, &others) && room(v3(x, l.boat_height(x, z), z), yaw);
        // Am Hindernis erst ohne Drehung, dann entlanggleiten, zuletzt nur drehen.
        let (px, pz) = (v.pos.x, v.pos.z);
        let (x, z, yaw) = [(x, z, yaw), (x, z, v.yaw), (x, pz, yaw), (x, pz, v.yaw), (px, z, yaw), (px, z, v.yaw), (px, pz, yaw)]
            .into_iter()
            .find(|(x, z, yaw)| clear(*x, *z, *yaw))
            .unwrap_or((px, pz, v.yaw));
        let blocked = (dz < 0.0 && v.pos.z + dz < l.boatmin) || (x - v.pos.x).hypot(z - v.pos.z) < 0.001;
        drop(room);
        let y = l.boat_height(x, z);
        let v = &mut self.vehicles[k];
        v.speed = if blocked { speed * 0.6 } else { speed };
        v.yaw = yaw;
        v.pos = v3(x, y, z);
    }

    /// Prüft Lagen (Ort, Gierwinkel) des Fahrzeugs `k` gegen alle anderen Fahrzeuge, Geschütze und Wracks: Wer schon in einem
    /// steckt, darf heraus, aber nicht tiefer hinein. Boote unter sich prüft `boat_clear`.
    pub(super) fn room_for(&self, k: usize) -> impl Fn(V3, f32) -> bool + '_ {
        let v = &self.vehicles[k];
        let others: Vec<(&Vehicle, f32)> = self.vehicles.iter().enumerate()
            .filter(|(n, o)| *n != k && o.solid() && !(v.kind == KIND_BOAT && o.kind == KIND_BOAT) && o.pos.sub(v.pos).len_xz() < if o.kind == KIND_CRUISER { 35.0 } else { 16.0 })
            .map(|(_, o)| (o, clash(v.kind, v.pos, v.yaw, o).max(0.0)))
            .collect();
        move |pos, yaw| others.iter().all(|(o, now)| clash(v.kind, pos, yaw, o) <= now + 0.0001)
    }

    pub(super) fn step_tank(&mut self, k: usize) {
        let v = &self.vehicles[k];
        let (gas, steer) = Self::throttle(v.buttons);
        let target = if gas > 0.0 { 8.0 } else if gas < 0.0 { -4.0 } else { 0.0 };
        let mut speed = approach(v.speed, target, 9.0 * DT);
        let yaw = wrap_angle(v.yaw + steer * 1.0 * DT);
        let (dx, dz) = (-yaw.sin() * speed * DT, -yaw.cos() * speed * DT);
        // Bäume im Weg fallen um und kosten etwas Fahrt.
        if speed.abs() > 1.0 {
            let (x, z) = (v.pos.x + dx, v.pos.z + dz);
            for (end, half) in [(0.0, 2.34), (-TANK_END, TANK_END_HALF + 0.2), (TANK_END, TANK_END_HALF + 0.2)] {
                for n in self.level.trees_at(x + yaw.sin() * end, z + yaw.cos() * end, half) {
                    self.level.fell_tree(n);
                    self.mark_fallen(n);
                    speed *= 0.7;
                }
            }
        }
        let v = &self.vehicles[k];
        let l = &self.level;
        let from = v.pos;
        let end = if speed > 0.0 { -TANK_END } else { TANK_END };
        let (ex, ez) = (from.x + yaw.sin() * end, from.z + yaw.cos() * end);
        let go = |dx: f32, dz: f32| {
            // Schmaler als das Modell: Einige Durchfahrten der Maps sind nur gut 4 m breit.
            let (x, z) = l.slide(from.x, from.z, from.y, dx, dz, 2.0);
            // Vorwärts stößt auch der Bug an, rückwärts das Heck. Drehen und Wegfahren gehen immer, damit er nie festklemmt.
            let (mx, mz) = (x - from.x, z - from.z);
            let got = l.slide(ex, ez, from.y, mx, mz, TANK_END_HALF);
            // Steckt er am Hang in einer Sandsackreihe, gleitet er heraus, statt auf die andere Seite zu springen.
            let x = from.x + (got.0 - ex).clamp(mx.min(0.0), mx.max(0.0)).clamp(-0.4, 0.4);
            let z = from.z + (got.1 - ez).clamp(mz.min(0.0), mz.max(0.0)).clamp(-0.4, 0.4);
            let (x, z) = (x.clamp(l.xmin + 3.2, l.xmax - 3.2), z.clamp(l.zmin + 3.2, l.tankmax));
            // Auch wer schon über den Brückenrand ragt, fährt nicht ganz hinüber.
            if l.deck_ledge((from.x, from.z), (x, z)) { (from.x, from.z) } else { (x, z) }
        };
        let want = dx.hypot(dz);
        let gain = |(x, z): (f32, f32)| if want > 0.0 { ((x - from.x) * dx + (z - from.z) * dz) / want } else { 0.0 };
        let (mut x, mut z) = go(dx, dz);
        // `slide` gleitet nur längs der Achsen. An schrägen Steilhängen und Ufern weicht der Panzer zu der Seite aus,
        // auf der es weitergeht; trifft er frontal auf, sind beide Seiten gleich gut und er bleibt stehen.
        if gain((x, z)) < want * 0.3 && (l.footprint_deep(from.x + dx, from.z + dz, 2.0) || l.footprint_deep(ex + dx, ez + dz, TANK_END_HALF)) {
            for turn in [0.35f32, 0.7, 1.05] {
                let (s, c) = (turn.sin() * turn.cos(), turn.cos() * turn.cos());
                let (left, right) = (go(dx * c + dz * s, dz * c - dx * s), go(dx * c - dz * s, dz * c + dx * s));
                let best = if gain(left) > gain(right) { left } else { right };
                if (gain(left) - gain(right)).abs() > want * 0.1 && gain(best) > gain((x, z)) + want * 0.05 {
                    (x, z) = best;
                    break;
                }
            }
        }
        if (x, z) == (from.x, from.z) && l.deck_ledge((from.x, from.z), (from.x + dx, from.z + dz)) {
            speed = 0.0;
        }
        // Alle anderen Fahrzeuge, Geschütze und Wracks halten auf. Wer schon in einem steckt (etwa nach dem Wiedereinsetzen), darf heraus,
        // aber nicht tiefer hinein. Am Hindernis erst ohne Drehung, dann daran entlang, zuletzt nur drehen.
        let mut yaw = yaw;
        let others: Vec<Outline> = self.vehicles.iter().enumerate()
            .filter(|(n, o)| *n != k && o.solid() && o.pos.sub(from).len_xz() < 12.0)
            .flat_map(|(_, o)| tank_obstacles(o, from.y))
            .collect();
        let old = (from.x, from.z, v.yaw);
        let depth = |at: (f32, f32, f32), o: &Outline| outline_depth(tank_outline(at.0, at.1, at.2), *o);
        let clear = |to: (f32, f32, f32)| others.iter().all(|o| depth(to, o) <= depth(old, o).max(0.0) + 0.0001);
        if !clear((x, z, yaw)) {
            let (mx, mz) = (x - from.x, z - from.z);
            let mut along: Vec<(f32, f32)> = others.iter()
                .flat_map(|o| [(o.2.cos(), -o.2.sin()), (o.2.sin(), o.2.cos())])
                .map(|(ax, az)| (ax * (mx * ax + mz * az), az * (mx * ax + mz * az)))
                .map(|(ax, az)| go(ax, az))
                .collect();
            along.sort_by(|a, b| gain(*b).total_cmp(&gain(*a)));
            let turned = yaw;
            (x, z, yaw) = std::iter::once((x, z)).chain(along).chain([(from.x, from.z)])
                .flat_map(|(x, z)| [(x, z, turned), (x, z, old.2)])
                .find(|to| clear(*to))
                .unwrap_or(old);
            // Nur die wirkliche Fahrt bleibt übrig.
            speed = speed.signum() * speed.abs().min((x - from.x).hypot(z - from.z) / DT);
        }
        // Neigung aus der Geländehöhe vorn/hinten und rechts/links; an Brückenrändern und Steilkanten zählt die Mitte.
        let y = l.height(x, z);
        let probe = |px: f32, pz: f32| if l.deck_ledge((x, z), (px, pz)) || l.too_steep(px, pz) { y } else { l.height(px, pz) };
        let (s, c) = (yaw.sin() * 2.0, yaw.cos() * 2.0);
        let pitch = ((probe(x - s, z - c) - probe(x + s, z + c)) / 4.0).atan();
        let roll = ((probe(x + c, z - s) - probe(x - c, z + s)) / 4.0).atan();
        let has_driver = v.seats[0].is_some();
        let (aim_yaw, aim_pitch) = (v.aim_yaw, v.aim_pitch);
        // Panzer treffen beim Überrollen nur die Gegenseite.
        let pos = v3(x, y, z);
        let driver = v.seats[0];
        // Es zählt die wirkliche Fahrt: Wer an einer Wand festhängt, überrollt niemanden.
        let moved = (x - v.pos.x).hypot(z - v.pos.z) / DT;
        if let Some(i) = driver.filter(|_| moved > 3.0).and_then(|id| self.index_of(id)) {
            let (driver, team) = (self.soldiers[i].id, self.soldiers[i].team);
            let dmg = 200.0 * self.vehicle_power(i);
            for i in 0..self.soldiers.len() {
                let s = &self.soldiers[i];
                if dmg > 0.0 && s.alive && s.team != team && s.vehicle.is_none() && s.pos.sub(pos).len_xz() < 2.8 && (s.pos.y - pos.y).abs() < 2.5 {
                    self.damage_soldier(i, dmg, driver, pos, pos);
                }
            }
        }
        let v = &mut self.vehicles[k];
        v.speed = speed;
        v.yaw = yaw;
        v.pos = pos;
        v.pitch = pitch;
        v.roll = roll;
        if has_driver {
            v.turret_yaw = turn_towards(v.turret_yaw, aim_yaw, 2.2 * DT);
            v.gun_pitch = aim_pitch.clamp(-0.2, 0.45);
        }
    }

    fn step_heli(&mut self, k: usize) {
        let v = &self.vehicles[k];
        let piloted = v.seats[0].is_some();
        let bit = |m: u8| if v.buttons & m != 0 { 1.0f32 } else { 0.0 };
        let fwd = bit(BTN_FWD) - bit(BTN_BACK);
        let side = bit(BTN_RIGHT) - bit(BTN_LEFT);
        let yaw = if piloted { turn_towards(v.yaw, v.aim_yaw, 2.2 * DT) } else { v.yaw };
        let l = &self.level;
        let ground = l.surface(v.pos.x, v.pos.z, HELI_HALF).max(0.0);
        let grounded = v.pos.y <= ground + 0.3;
        // Ohne Pilot stürzt er trudelnd ab, bis ein Mitfahrer den Platz übernimmt.
        // Kurz über dem Boden gilt noch, was er an Fall mitbringt: Sonst setzte er im letzten Schritt heil auf.
        let adrift = !piloted && (!grounded || v.vel.y < -7.0);
        let yaw = if adrift { wrap_angle(yaw + 2.0 * DT) } else { yaw };
        let (s, c) = (yaw.sin(), yaw.cos());
        let mut want = v3((-s * fwd + c * side) * 18.0, 0.0, (-c * fwd - s * side) * 18.0);
        if !piloted || (grounded && bit(BTN_UP) == 0.0) {
            want = V3::default();
        }
        let drag = if adrift { 2.0 } else { 10.0 };
        let vx = approach(v.vel.x, want.x, drag * DT);
        let vz = approach(v.vel.z, want.z, drag * DT);
        let lift = if piloted { (bit(BTN_UP) - bit(BTN_DOWN)) * 8.0 } else { -5.0 };
        let vy = if adrift { approach(v.vel.y, -22.0, 7.0 * DT) } else { approach(v.vel.y, lift, 16.0 * DT) };
        let mut crash = false;
        let mut x = (v.pos.x + vx * DT).clamp(l.xmin - OUTSIDE_MARGIN, l.xmax + OUTSIDE_MARGIN);
        let mut z = (v.pos.z + vz * DT).clamp(l.zmin - OUTSIDE_MARGIN, l.zmax + OUTSIDE_MARGIN);
        // Hindernisse, die höher als die Flughöhe sind, blockieren; unter Dächer geht es nicht.
        let roof = l.surface(x, z, HELI_HALF);
        if roof > v.pos.y && roof > l.height(x, z) || l.blocks.iter().any(|b| v.pos.y < b.max.y && x + 2.05 > b.min.x && x - 2.05 < b.max.x && z + 2.05 > b.min.z && z - 2.05 < b.max.z) {
            crash = adrift && vx.hypot(vz) > 5.0;
            x = v.pos.x;
            z = v.pos.z;
        }
        let floor = l.surface(x, z, HELI_HALF).max(0.0);
        let y = (v.pos.y + vy * DT).clamp(floor, CEILING);
        // Wer dicht über dem Boden aussteigt, setzt ihn nur hart auf.
        crash |= adrift && y <= floor && vy < -7.0;
        // Andere Fahrzeuge halten ihn auf: erst ohne Drehung, dann ohne Vorwärtsfahrt, zuletzt ohne Höhenänderung.
        let to = [(v3(x, y, z), yaw), (v3(x, y, z), v.yaw), (v3(v.pos.x, y, v.pos.z), yaw), (v3(v.pos.x, y, v.pos.z), v.yaw), (v3(x, v.pos.y, z), yaw), (v3(x, v.pos.y, z), v.yaw)];
        let room = self.room_for(k);
        let (at, yaw) = to.into_iter().find(|(at, yaw)| room(*at, *yaw)).unwrap_or((v.pos, v.yaw));
        drop(room);
        let held = (at.x != x || at.z != z, at.y != y);
        // Ohne Pilot zerschellt er daran.
        crash |= adrift && (held.0 || held.1);
        let (vx, vz) = if held.0 { (0.0, 0.0) } else { (vx, vz) };
        let vy = if held.1 { 0.0 } else { vy };
        let V3 { x, y, z } = at;
        let (pitch, roll) = (v.pitch, v.roll);
        let v = &mut self.vehicles[k];
        v.vel = v3(vx, if y <= floor || y >= CEILING { 0.0 } else { vy }, vz);
        v.pos = v3(x, y, z);
        v.yaw = yaw;
        v.pitch = -(vx * -yaw.sin() + vz * -yaw.cos()) / 18.0 * 0.25;
        v.roll = -(vx * yaw.cos() + vz * -yaw.sin()) / 18.0 * 0.25;
        if adrift {
            v.pitch = approach(pitch, -0.3, 0.3 * DT);
            v.roll = approach(roll, 0.45, 0.3 * DT);
        }
        if crash {
            self.destroy_vehicle(k);
        }
    }

    /// Wie viele Randpunkte eines rollenden Flugzeugs in Mauern stecken.
    fn plane_scrapes(&self, pos: V3, yaw: f32) -> usize {
        let (s, c) = yaw.sin_cos();
        PLANE_EDGES.iter().filter(|e| {
            let p = v3(pos.x + c * e.x + s * e.z, pos.y + e.y, pos.z - s * e.x + c * e.z);
            self.level.blocks.iter().any(|b| p.y > b.min.y && p.y < b.max.y && p.x > b.min.x - 0.2 && p.x < b.max.x + 0.2 && p.z > b.min.z - 0.2 && p.z < b.max.z + 0.2)
        }).count()
    }

    fn step_plane(&mut self, k: usize) {
        let v = &self.vehicles[k];
        let piloted = v.seats[0].is_some();
        let bot_pilot = v.seats[0].and_then(|id| self.index_of(id)).is_some_and(|i| self.soldiers[i].bot.is_some() && !self.lands_plane(i, k));
        let (gas, steer) = Self::throttle(v.buttons);
        let l = &self.level;
        let ground = l.height(v.pos.x, v.pos.z).max(0.0);
        let airborne = v.pos.y > ground + 0.4;
        // Ohne Pilot in der Luft: Das Flugzeug behält seine Fahrt, senkt die Nase und schlägt weiter vorn auf.
        let adrift = !piloted && airborne;
        let speed = if adrift {
            approach(v.speed, PLANE_TAKEOFF, 4.0 * DT)
        } else if !piloted {
            approach(v.speed, 0.0, 12.0 * DT)
        } else if airborne {
            if gas > 0.0 {
                approach(v.speed, PLANE_MAX, 9.0 * DT)
            } else if v.speed < PLANE_STALL {
                approach(v.speed, PLANE_STALL, 9.0 * DT) // über eine Kante gerollt, auch rückwärts: fällt und nimmt erst dabei Fahrt auf
            } else {
                // Leerlauf: Luftwiderstand bremst, Steigen kostet Fahrt, im Sinkflug kommt sie zurück. S bremst zusätzlich.
                let drag = 4.5 * (v.speed / PLANE_TAKEOFF).powi(2) + 8.0 * v.pitch.sin() - 4.0 * gas;
                (v.speed - drag * DT).clamp(PLANE_STALL, PLANE_MAX)
            }
        } else {
            // S bremst bis zum Stand und rollt dann langsam rückwärts.
            let target = if gas > 0.0 { PLANE_MAX } else if gas < 0.0 { if v.speed > 0.0 { 0.0 } else { -PLANE_REVERSE } } else { v.speed.clamp(0.0, PLANE_TAKEOFF - 1.0) };
            approach(v.speed, target, if gas < 0.0 && v.speed <= 0.0 { 3.0 } else if gas > 0.0 { 12.0 } else { 13.0 } * DT) // der vordere Jäger auf dem Träger der Insel hat 38 m Deck vor sich
        };
        let mut yaw = v.yaw;
        let mut pitch = 0.0;
        if piloted && airborne {
            let mut want = v.aim_yaw;
            // Bots drehen am Kartenrand von selbst zur Mitte, außer im Landeanflug; Menschen warnt der Countdown.
            let margin = 30.0;
            if bot_pilot && (v.pos.x < l.xmin + margin || v.pos.x > l.xmax - margin || v.pos.z < l.zmin + margin || v.pos.z > l.zmax - margin) {
                want = yaw_pitch_to(v.pos, v3((l.xmin + l.xmax) / 2.0, v.pos.y, (l.zmin + l.zmax) / 2.0)).0;
            }
            if v.bank.is_some() {
                yaw = wrap_angle(yaw + PLANE_TURN_STEEP * v.roll.sin() / PLANE_BANK.sin() * DT);
            } else {
                let steep = ((v.roll.abs() - 0.7) / (PLANE_BANK - 0.7)).clamp(0.0, 1.0);
                yaw = turn_towards(yaw, want, (PLANE_TURN + (PLANE_TURN_STEEP - PLANE_TURN) * steep) * DT);
            }
            // Unter der größten Höhe geht die Nase von selbst herunter, statt an der Decke zu hängen.
            let top = ((PLANE_CEILING - v.pos.y) * 0.1).clamp(0.0, PLANE_PITCH);
            pitch = approach(v.pitch, v.aim_pitch.clamp(-PLANE_PITCH, top), PLANE_TILT * DT);
        } else if adrift {
            yaw = wrap_angle(yaw - v.roll * 0.3 * DT);
            pitch = approach(v.pitch, -0.7, 0.35 * DT);
        } else if piloted {
            // Am Boden lenkt das Spornrad mit A/D, auch im Stand, bei Tempo nur noch wenig.
            yaw = wrap_angle(yaw + steer * (1.0 - speed / PLANE_MAX).clamp(0.15, 1.0) * DT);
        }
        let takeoff = piloted && !airborne && gas > 0.0 && speed >= PLANE_TAKEOFF;
        let slow = if piloted { ((PLANE_TAKEOFF - speed) / (PLANE_TAKEOFF - PLANE_STALL)).clamp(0.0, 1.0) } else { 0.0 };
        let climb = if takeoff { 7.0 } else if airborne { pitch.sin() * speed - PLANE_SINK * slow * slow } else { 0.0 };
        let mut x = v.pos.x - yaw.sin() * pitch.cos() * speed * DT;
        let mut z = v.pos.z - yaw.cos() * pitch.cos() * speed * DT;
        let mut y = v.pos.y + climb * DT;
        let floor = l.height(x, z).max(0.0);
        // Feste Grenze erst weit draußen; davor läuft der Countdown (left_battle_area).
        let edge = |min: f32, max: f32| ((min - OUTSIDE_MARGIN).max(-PLANE_LIMIT), (max + OUTSIDE_MARGIN).min(PLANE_LIMIT));
        let ((x0, x1), (z0, z1)) = (edge(l.xmin, l.xmax), edge(l.zmin, l.zmax));
        let hard_edge = x < x0 || x > x1 || z < z0 || z > z1;
        x = x.clamp(x0, x1);
        z = z.clamp(z0, z1);
        let mut crash = hard_edge && !airborne && speed > 10.0;
        // Unter Stürzen und Dächern, etwa durch einen aufgesprengten Hangar, passt der Rumpf hindurch.
        crash |= l.blocks.iter().any(|b| y < b.max.y && y + PLANE_HEIGHT > b.min.y && x > b.min.x - 1.0 && x < b.max.x + 1.0 && z > b.min.z - 1.0 && z < b.max.z + 1.0) && speed > 5.0;
        // Die Tragflächen sind breiter als der Rumpf und bleiben an allem hängen, was in ihre Höhe ragt.
        if speed > 5.0 {
            let edges = PLANE_EDGES.map(|p| v3(x, y.max(floor), z).add(v.to_world(p)));
            crash |= l.blocks.iter().filter(|b| x > b.min.x - 6.0 && x < b.max.x + 6.0 && z > b.min.z - 6.0 && z < b.max.z + 6.0)
                .any(|b| edges.iter().any(|p| p.y > b.min.y && p.y < b.max.y && p.x > b.min.x - 0.2 && p.x < b.max.x + 0.2 && p.z > b.min.z - 0.2 && p.z < b.max.z + 0.2));
        }
        if airborne && y <= floor + 0.4 {
            // Landen: ohne Gas sanft auf Land oder ein Deck sinken, Wasser trägt nicht. Mit Gas hält es sich knapp darüber.
            let landing = gas <= 0.0;
            crash |= !piloted || if landing { climb < -PLANE_GEAR || l.height(x, z) <= 0.0 } else { pitch < -0.3 };
            y = if landing { floor } else { floor + 0.5 };
        } else if !airborne && !takeoff && y < floor + 1.0 {
            y = floor; // rollt auch bergab auf den Rädern
            crash |= piloted && l.height(x, z) < -PLANE_WADE; // ins Meer gerollt
        }
        y = y.clamp(floor, PLANE_CEILING);
        // Beim langsamen Rollen hält es vor Mauern an, statt an ihnen zu zerschellen. Wer schon anstößt, kommt noch weg.
        let mut speed = speed;
        if !airborne && speed.abs() <= 5.0 && (speed != 0.0 || yaw != v.yaw) && self.plane_scrapes(v3(x, y, z), yaw) > self.plane_scrapes(v.pos, v.yaw) {
            (x, z, yaw, speed) = (v.pos.x, v.pos.z, v.yaw, 0.0);
        }
        // An anderen Fahrzeugen zerschellt es wie an Mauern, beim langsamen Rollen bleibt es davor stehen.
        if (speed.abs() > 0.01 || yaw != v.yaw) && !self.room_for(k)(v3(x, y, z), yaw) {
            crash |= speed > 5.0;
            (x, z, speed) = (v.pos.x, v.pos.z, 0.0);
            if !airborne {
                yaw = v.yaw;
            }
        }
        let bank = match v.bank {
            _ if !airborne => 0.0,
            Some(b) => if b.abs() < BANK_REST { 0.0 } else { b },
            None => wrap_angle(v.aim_yaw - yaw).clamp(-PLANE_BANK, PLANE_BANK),
        };
        let roll = approach(v.roll, bank, PLANE_ROLL * DT);
        let v = &mut self.vehicles[k];
        if !airborne {
            v.bank = v.bank.map(|_| 0.0); // hebt immer waagerecht ab
        }
        v.speed = speed;
        v.yaw = yaw;
        v.pitch = if takeoff { 0.2 } else { pitch };
        v.roll = if piloted { roll } else if adrift { approach(v.roll, if v.roll < 0.0 { -0.6 } else { 0.6 }, 0.25 * DT) } else { 0.0 };
        v.pos = v3(x, y, z);
        if adrift {
            v.idle_t = 0.0; // erst abstürzen, dann zurück an den Start
        }
        if crash {
            self.destroy_vehicle(k);
        }
    }

    /// Nächster freier Bot, der die Flak bemannen kann, egal aus welchem Team: Sie steht an keinem festen Ziel.
    fn flak_gunner(&self, k: usize) -> Option<usize> {
        let p = self.vehicles[k].pos;
        self.soldiers.iter().enumerate()
            .filter(|(_, s)| s.alive && s.bot.is_some() && s.vehicle.is_none() && (s.pos.y - p.y).abs() < 3.5)
            .map(|(i, s)| (s.pos.sub(p).len_xz(), i))
            .filter(|(distance, _)| *distance < FLAK_CREW_REACH)
            .min_by(|a, b| a.0.total_cmp(&b.0)).map(|(_, i)| i)
    }

    /// Gehört dieser Wachposten zu einer Flak? Solche Bots laufen Luftzielen nicht hinterher.
    pub fn mans_flak(&self, spot: Spot) -> bool {
        self.vehicles.iter().any(|v| v.kind == KIND_FLAK && (v.pos.x - spot.x).hypot(v.pos.z - spot.z) < FLAK_CREW_REACH)
    }

    fn step_flak(&mut self, k: usize) {
        let v = &self.vehicles[k];
        let driver = v.seats[0].and_then(|id| self.index_of(id));
        if driver.is_some_and(|i| self.soldiers[i].bot.is_none()) {
            let v = &mut self.vehicles[k];
            v.turret_yaw = turn_towards(v.turret_yaw, v.aim_yaw, 3.0 * DT);
            v.gun_pitch = v.aim_pitch.clamp(-0.12, 1.4);
            v.pitch = v.gun_pitch;
            return;
        }
        let Some(gunner) = driver.or_else(|| self.flak_gunner(k)) else { return };
        let muzzle = v.pos.add(v3(0.0, muzzle_height(KIND_FLAK), 0.0));
        let team = self.soldiers[gunner].team;
        let target = self
            .vehicles
            .iter()
            .enumerate()
            .filter(|(i, a)| matches!(a.kind, KIND_PLANE | KIND_HELI) && a.alive && self.vehicle_team(*i) == Some(enemy_of(team))
                && a.aim_point().sub(muzzle).len() <= self.vehicle_seen_at_night(*i, FLAK_RANGE))
            .map(|(_, a)| a)
            .filter(|a| a.pos.y - self.level.height(a.pos.x, a.pos.z).max(0.0) > 3.0)
            .map(|a| (a.aim_point().sub(muzzle).len(), a.aim_point(), a.kind))
            .filter(|(d, p, _)| *d <= FLAK_RANGE && self.level.line_of_sight(muzzle, *p))
            .min_by(|a, b| a.0.total_cmp(&b.0));
        let Some((dist, point, kind)) = target else {
            if let Some(i) = driver {
                let bot = self.soldiers[i].bot.as_mut().unwrap();
                bot.mode_t += DT;
                if bot.mode_t > 4.0 && self.exit_vehicle(i) {
                    let bot = self.soldiers[i].bot.as_mut().unwrap();
                    bot.mode = bots::Mode::Move;
                    bot.mode_t = 0.0;
                }
            }
            return;
        };
        if driver.is_none() && !self.board_vehicle(gunner, k) {
            return;
        }
        let gunner_id = self.soldiers[gunner].id;
        self.soldiers[gunner].bot.as_mut().unwrap().mode_t = 0.0;
        let (yaw, pitch) = yaw_pitch_to(muzzle, point);
        let v = &mut self.vehicles[k];
        v.turret_yaw = turn_towards(v.turret_yaw, yaw, 1.6 * DT);
        v.gun_pitch = approach(v.gun_pitch, pitch.clamp(-0.12, 1.4), 1.2 * DT);
        v.pitch = v.gun_pitch;
        if v.cooldown > 0.0 || wrap_angle(v.turret_yaw - yaw).abs() > 0.1 || (v.gun_pitch - pitch).abs() > 0.1 {
            return;
        }
        v.cooldown = FLAK_BOT_INTERVAL + v.cooldown.max(-DT);
        let damage = tactics::skill(self.cfg.difficulty).flak * if kind == KIND_HELI { 0.5 } else { 1.0 };
        let dir = dir_from(yaw + self.rng.range(-FLAK_SPREAD, FLAK_SPREAD), pitch + self.rng.range(-FLAK_SPREAD, FLAK_SPREAD));
        // Die Granate zerlegt sich auf Höhe des Ziels, auch wenn sie danebengeht.
        self.fire_as(Shot { shooter: gunner_id, team, origin: muzzle, dir, range: dist + 3.0, damage: 0.0, rewind: 0.0, vehicle_damage: damage, kind: Damage::Flak }, SHOT_FLAK);
    }

    /// Rechtsklick im Flugzeug: Bombe unter dem Rumpf ausklinken, sie fliegt mit seiner Fahrt weiter.
    fn drop_bomb(&mut self, k: usize) {
        let v = &mut self.vehicles[k];
        let Some(pilot) = v.seats[0] else { return };
        let high = v.pos.y > self.level.height(v.pos.x, v.pos.z).max(0.0) + BOMB_MIN_HEIGHT;
        if v.kind != KIND_PLANE || v.buttons & BTN_UP == 0 || v.mg_cooldown > 0.0 || !high || v.bombs == 0 {
            return;
        }
        v.mg_cooldown = BOMB_INTERVAL;
        v.bombs -= 1;
        let forward = dir_from(v.yaw, v.pitch);
        let (at, vel) = (v.pos.add(v3(0.0, -0.4, 0.0)), forward.scale(v.speed).add(v3(0.0, -2.0, 0.0)));
        self.spawn_device(gear::DEV_BOMB, pilot, at, vel);
    }

    fn tank_mg(&mut self, k: usize) {
        let v = &mut self.vehicles[k];
        let Some(driver) = v.seats[0] else { return };
        if v.kind != KIND_TANK || v.buttons & BTN_UP == 0 || v.mg_cooldown > 0.0 || v.overheated {
            return;
        }
        v.mg_cooldown = MG_INTERVAL + v.mg_cooldown.max(-DT);
        v.warm_mg();
        let (yaw, pitch) = (v.turret_yaw, v.gun_pitch);
        let origin = v.pos.add(v3(0.0, muzzle_height(KIND_TANK), 0.0));
        let spread = 0.008;
        let dir = dir_from(yaw + self.rng.range(-spread, spread), pitch + self.rng.range(-spread, spread));
        if let Some(i) = self.index_of(driver) {
            let team = self.soldiers[i].team;
            let power = self.vehicle_power(i);
            self.fire(Shot { shooter: driver, team, origin, dir, range: 200.0, damage: MG_DAMAGE * power, rewind: 0.0, vehicle_damage: MG_DAMAGE * power * BULLET_BASE, kind: Damage::Bullet });
            (self.soldiers[i].fired_t, self.soldiers[i].fired_quiet) = (0.0, false);
        }
    }

    pub(super) fn vehicle_weapon(&mut self, k: usize) {
        let v = &mut self.vehicles[k];
        let request = v.fire_request > 0.0;
        v.fire_request = (v.fire_request - DT).max(0.0);
        let Some(driver) = v.seats[gunner_seat(v.kind)] else { return };
        let s = spec(v.kind);
        let held = v.buttons & BTN_FIRE != 0;
        let auto = !matches!(v.kind, KIND_TANK | KIND_CANNON);
        if v.cooldown > 0.0 || v.kind == KIND_MG && v.overheated || !(request || (auto && held)) {
            return;
        }
        v.cooldown = s.interval + v.cooldown.max(-DT);
        if v.kind == KIND_MG {
            v.warm_mg();
        }
        v.fire_request = 0.0;
        let (yaw, pitch) = match v.kind {
            KIND_TANK | KIND_FLAK | KIND_CANNON | KIND_AA | KIND_MG => (v.turret_yaw, v.gun_pitch),
            KIND_PLANE => (v.yaw, v.pitch),
            _ => (v.aim_yaw, v.aim_pitch),
        };
        let origin = v.muzzle();
        let kind = v.kind;
        let dir = dir_from(yaw, pitch);
        let range = if matches!(kind, KIND_CANNON | KIND_AA) { 310.0 } else { 200.0 };
        let Some(i) = self.index_of(driver) else { return };
        let team = self.soldiers[i].team;
        let power = self.vehicle_power(i);
        let damage = s.damage * power;
        let (ammo, damage, vehicle_damage) = match kind {
            KIND_TANK | KIND_CANNON => (Damage::Shell, damage, damage * SHELL_BASE),
            KIND_FLAK | KIND_AA => (Damage::Flak, damage * FLAK_VS_SOLDIER, damage),
            KIND_PLANE => (Damage::Wing, damage, damage * BULLET_BASE),
            _ => (Damage::Bullet, damage, damage * BULLET_BASE),
        };
        let shot = Shot { shooter: driver, team, origin, dir, range, damage, rewind: 0.0, vehicle_damage, kind: ammo };
        if matches!(kind, KIND_TANK | KIND_CANNON) {
            let (target, dist) = self.trace(&shot);
            let end = origin.add(dir.scale(dist));
            self.event(EV_SHOT, driver, 1, origin, end);
            let direct = if let Target::Vehicle(target) = target { Some(target) } else { None };
            if let Some(target) = direct {
                self.hit_vehicle(target, vehicle_damage, ammo, driver, end);
            }
            // Etwas vor die Wand setzen, damit die Explosion nicht im Quader liegt.
            let center = origin.add(dir.scale((dist - 0.3).max(0.0)));
            self.explode(center, SHELL_SPLASH, damage, team, driver, direct);
        } else {
            let spread = if kind == KIND_MG && self.soldiers[i].bot.is_none() { NEST_SPREAD } else { GUN_SPREAD };
            let dir = dir_from(yaw + self.rng.range(-spread, spread), pitch + self.rng.range(-spread, spread));
            self.fire_as(Shot { dir, ..shot }, if kind == KIND_FLAK { SHOT_FLAK } else { 0 });
        }
        (self.soldiers[i].fired_t, self.soldiers[i].fired_quiet) = (0.0, false);
    }

    /// Anteil des vollen Schadens von Fahrzeugwaffen; Bots je nach Schwierigkeit weniger.
    fn vehicle_power(&self, i: usize) -> f32 {
        if self.soldiers[i].bot.is_some() { tactics::skill(self.cfg.difficulty).vehicle } else { 1.0 }
    }
}

/// Höhe der Mündung über dem Fahrzeugursprung; der Client zielt mit denselben Werten.
pub fn muzzle_height(kind: u8) -> f32 {
    match kind {
        KIND_TANK => 2.45,
        KIND_CANNON | KIND_AA => 1.7,
        KIND_MG => 1.25,
        KIND_HELI => 0.4,
        KIND_PLANE => 1.4,
        KIND_FLAK => 0.9,
        _ => BOAT_GUN.y,
    }
}

/// Platz eines Beiboots, dessen Kreuzer bei (x, z) liegt und nach `yaw` zeigt.
fn davit_at(home: &VehicleSpot, ship: &Vehicle, x: f32, z: f32, yaw: f32) -> Boat {
    let turn = yaw - ship.home.yaw;
    let (s, c) = turn.sin_cos();
    let (rx, rz) = (home.x - ship.home.x, home.z - ship.home.z);
    Boat { pos: v3(x + c * rx + s * rz, DAVIT_HEIGHT, z - s * rx + c * rz), yaw: wrap_angle(home.yaw + turn) }
}

/// Lage, Richtung und Fahrt eines Boots nach `dt` Sekunden mit diesen Tasten, ohne Hindernisse.
pub fn boat_ahead(x: f32, z: f32, yaw: f32, speed: f32, buttons: u8, dt: f32) -> (f32, f32, f32, f32) {
    let (gas, steer) = World::throttle(buttons);
    let target = if gas > 0.0 { 13.0 } else if gas < 0.0 { -5.0 } else { 0.0 };
    let speed = approach(speed, target, 7.0 * dt);
    let yaw = wrap_angle(yaw + steer * 1.1 * (speed.abs() / 5.0).clamp(0.3, 1.0) * dt);
    (x - yaw.sin() * speed * dt, z - yaw.cos() * speed * dt, yaw, speed)
}

fn drive(v: &mut Vehicle, buttons: u8, yaw: f32, pitch: f32, shot: bool) {
    v.buttons = buttons;
    v.aim_yaw = yaw;
    v.aim_pitch = pitch;
    if shot {
        v.fire_request = CLICK_BUFFER;
    }
}

fn approach(current: f32, target: f32, step: f32) -> f32 {
    current + (target - current).clamp(-step, step)
}

/// Bogenschuss mit fester Erhöhung `lift`: Die Ladung bestimmt die Weite.
pub(super) fn lob_aim(from: V3, to: V3, lift: f32) -> (f32, f32, f32) {
    let (yaw, _) = yaw_pitch_to(from, to);
    let (d, h) = (to.sub(from).len_xz().max(0.1), to.y - from.y);
    let rise = (d * lift.tan() - h).max(1.0);
    let speed = (NAVAL_FALL * d * d / (2.0 * lift.cos().powi(2) * rise)).sqrt();
    (yaw, lift, speed.min(NAVAL_SPEED))
}

/// Richtung, Erhöhung und Mündungsgeschwindigkeit, mit der eine Schiffsgranate am Ziel ankommt: im flachen Bogen
/// (außer Reichweite 45°) oder als Bogenschuss mit fester Erhöhung. Gegenstück: `naval_aim` in client/scripts/naval.gd
fn naval_aim(from: V3, to: V3, lob: bool) -> (f32, f32, f32) {
    let (yaw, _) = yaw_pitch_to(from, to);
    let (d, h) = (to.sub(from).len_xz().max(0.1), to.y - from.y);
    if lob {
        return lob_aim(from, to, LOB_LIFT);
    }
    let v2 = NAVAL_SPEED * NAVAL_SPEED;
    let root = v2 * v2 - NAVAL_FALL * (NAVAL_FALL * d * d + 2.0 * h * v2);
    let up = if root < 0.0 { std::f32::consts::FRAC_PI_4 } else { ((v2 - root.sqrt()) / (NAVAL_FALL * d)).atan() };
    (yaw, up, NAVAL_SPEED)
}
