# Protokoll (Version 15)

UDP, Standardport 47800, little-endian, höchstens 1400 Byte je Datagramm.
Quellen: `server/src/proto.rs`, `server/src/sim/snapshot.rs`, `client/scripts/net.gd`.

Jedes Paket beginnt mit `u16 0x5A43`, `u8 Version`, `u8 Typ`.

| Typ | Richtung | Inhalt |
|---|---|---|
| 1 HELLO | C→S | nonce u32, Klasse u8, Name (u8 Länge + UTF-8) |
| 10 WELCOME | S→C | nonce, Sitzung u32, Spieler-ID u8, Level-Hash u32, Tickrate u8, Gegenrichtung u8 |
| 11 REJECT | S→C | nonce, Grund u8 (1 Version, 2 voll) |
| 2 INPUT | C→S | Sitzung, Anzahl u8, bis zu 4 Kommandos (älteste zuerst) |
| 3 BYE | C→S | Sitzung |
| 12 SNAPSHOT | S→C | 30×/s, siehe unten |
| 13 ROSTER | S→C | 1×/s: ID, Klasse, Abschüsse, Ausfälle, Name |

**Kommando** (27 Byte, eines je 30-Hz-Schritt): Nummer u32, Tasten u8, yaw f32, pitch f32,
dargestellter Server-Tick f32, dann Zähler für Schuss, Einsteigen, Fähigkeit, Nachladen,
Neustart, gewünschte Klasse, Haltung und Slot (je u8; 0 Hauptwaffe, 1 Pistole, 2/3 Ausrüstung), dann ein Zähler zum Bestätigen des Ausfalls und der gewünschte Einstiegspunkt (0 keiner, 1 Basis, k+2 erobertes Ziel k; mit zweiter Basis ist diese 2 und Ziel k k+3). Haltung enthält den Sprungimpuls (Bit 0)
und Ducken (Bit 1); im Fahrzeug steht in den oberen vier Bits der gewünschte Platz (1 bis 8, 0 keiner). Tastenbit 6 bedeutet zu Fuß Zielen, im Hubschrauber Steigen, im Panzer das Turm-MG.

Ändert sich die gewünschte Klasse bei einem lebenden Spieler, nimmt der Server ihn aus dem Einsatz; er wartet
wie nach einem bestätigten Ausfall und steigt gegen einen Nachschub neu ein (`switch_class`). Reicht der
Nachschub nicht auch für alle schon Wartenden, bleibt alles beim Alten. In der ersten halben Sekunde nach dem
Einstieg gilt eine neue Klasse einmal sofort.

**Keine Zuverlässigkeitsschicht nötig:** Kommandos werden viermal wiederholt. Einmal-Aktionen sind
Zählerstände, auf deren *Änderung* der Server reagiert; das erste Kommando legt die Basis fest.
Jeder Snapshot enthält Rundenkopf, Eigenzustand, alle Figuren und alle besetzten Fahrzeuge. Leere Fahrzeuge
und Geräte gehen bei Änderungen drei Snapshots lang mit und werden sonst reihum etwa viermal je Sekunde
aufgefrischt; der Client behält, was er schon kennt. Reicht der Platz nicht, kommt zuerst dran, was am längsten
wartet, Raketen mit Vorrang. So gleicht sich jeder Paketverlust von selbst aus. Ereignisse (Leuchtspur, Treffer, Ausfall, Explosion, Heilung, Einnahme,
Meldung, Wiederbelebung, Reparatur) tragen eine laufende ID, werden in drei Snapshots wiederholt und im Client dedupliziert;
acht finden immer Platz, weitere füllen den Rest bis 1400 Byte.

**Map:** Der Server wechselt sie nach seiner Mapreihenfolge. Der Client sucht in `client/level/` die Datei, deren
Hash zum WELCOME passt; fehlt sie, meldet er sich wieder ab. Weichen Hash oder Richtung in einem Snapshot
von der geladenen Map ab, lädt er die neue; ein eigenes Paket für den Wechsel gibt es nicht.

**Snapshot:** Rundenkopf (immer 5 Fortschrittswerte, auch bei weniger Zielen; dann Bitmaske der umkämpften
Ziele und Bitmaske der eroberten Ziele, deren Bit 6 die Gegenrichtung und Bit 7 die freie Reihenfolge anzeigt; Level-Hash u32; nächste Runde u8 mit Bit 0 Gegenrichtung und darüber dem Index in `MAPS`; umgefallene Bäume als u8 Fenster und Bitmaske u64, Baum = Fenster × 64 + Bit in der Reihenfolge der `box`-Zeilen mit Material 5, frisch gefallene zuerst, sonst reihum; ist ein erobertes Ziel zugleich umkämpft, läuft ein Gegenangriff) → Eigenzustand (bestätigte Kommandonummer, Position als f32, LP, Munition,
Ladezeiten, Fahrzeug/Sitz, vertikale Geschwindigkeit f32, Ducken in Flag-Bit 2, Fallschirm in Flag-Bit 3, Liegen in Flag-Bit 4, Slot, dann je Ausrüstung Vorrat und Sekunden bis zum nächsten Stück, restliche Liegezeit, Bomben im eigenen Flugzeug, Zehntelsekunden des eigenen Fahrzeugs außerhalb des Kampfgebiets, Ersatzmunition der Waffe in der Hand (255 = unbegrenzt), Klasse der Hauptwaffe in der Hand) → Figuren (13 Byte, Position in 2-cm-Schritten; Insassen, Flag-Bit 6, nur 8 Byte mit u8 aus Fahrzeug (Bit 3–7) und Sitz (Bit 0–2, 0 fährt) statt der Position; abschließendes u8: Bit 0 Ducken, Bit 1–2 Slot, Bit 3 vom Sensor erfasst, Bit 4 kann wiederbelebt werden, Bit 5 Fallschirm, Bit 6 liegt) → Fahrzeuge (16 Byte, höchstens 32 je Map samt Ersatz) → belegte Geräteplätze als Bitmaske u64 (fehlt ein Bit, ist das Gerät weg) → Geräte
(8 Byte: Platz, Typ mit Bit 7 für Geräte der Bots, Position; höchstens 64, Typen in `server/src/sim/gear.rs`) → Ereignisse (18 Byte; bei Schüssen, Typ 1, sagt b die Waffe: 1 Kanone, 2 Flak, 3 Schiffsgeschütz; bei Treffern mit dem Schaden, Bit 7 für Kopftreffer; bei Fahrzeugtreffern, Typ 10, der volle Bytewert, 0 = prallt ab).
Bei gehaltenen Zielen steht der Fortschrittswert für die verbleibende Kontrolle. Im Zielereignis
ist `a` der Zielindex und `b` die einnehmende Fraktion (0 Spieler, 1 Bots).

**Vorhersage:** Der Client rechnet die Fußbewegung mit denselben Regeln wie der Server, setzt bei
jedem Snapshot auf den Serverstand und spielt unbestätigte Kommandos neu ab. Andere Figuren und
Fahrzeuge werden ca. 100 ms verzögert interpoliert. Für Handwaffen spult der Server Ziele auf den
dargestellten Tick zurück (höchstens 8 Ticks). Fahrzeuge werden nicht vorhergesagt.
Das Zustandsbyte eines Fahrzeugs trägt in Bit 0 „intakt“ und in Bit 1 „Wrack“: Ein zerstörter Panzer, ein Boot,
Hubschrauber oder Flugzeug liegt noch 10 s als Wrack, steht im Weg und deckt, lässt sich aber nicht besteigen. Lage und
Neigung kommen weiter vom Server: Er lässt es abstürzen oder untergehen.
Die Fahrzeugarten 4 (Flugplatz-Flak), 5 (Festgeschütz) und 6 (Küstenflak) sind ortsfest.
Ihr Nickfeld trägt die Rohrneigung. Drehwinkel des Unterbaus und Turmwinkel bleiben getrennt.
Art 8 ist der Kreuzer. Er liegt immer waagerecht: Sein Nickfeld trägt die Rohrerhöhung beider Türme, sein
Rollfeld den hinteren Turm, halbiert und relativ zur Gegenrichtung des vorderen (`(t2 − t1 − π) / 2`).
Seine Position ist die Mitte des Kriegsschiffdecks, das mit ihm fährt; der Client verschiebt das Deck
auf die neueste Lage und nimmt die eigene Figur an Deck in der Vorhersage mit.

**Vertrauen:** Für ein LAN unter Bekannten gedacht. Der Server begrenzt Bewegung, Kadenz, Kommandorate
und Rückspulzeit; es gibt keine Verschlüsselung oder Anmeldung. Nicht ins Internet freigeben.


## LAN-Suche

Der Browser sendet per IPv4-Broadcast an den Spielport (Standard UDP 47800) und fragt
zusätzlich die Loopback-Adresse ab. `DISCOVER` (Typ 4) trägt nach dem Protokollkopf eine
`u32`-Nonce und 24 Auffüllbytes (32 Bytes insgesamt). Ein Server mit passender
Protokollversion schickt `SERVER_INFO` (Typ 14) als Unicast an den Absender zurück.
Die Nutzdaten enthalten die Nonce, menschliche Spielerzahl (`u8`), Kapazität (`u8`),
Modus (`u8`, 0 = ordered, 1 = free) und die längenpräfixierte Map-Kennung. Der Browser
verwendet IP und Port des Absenders als Beitrittsadresse. Die Antwort ist höchstens
32 Bytes groß und die Abfrage belegt keinen Spielerplatz.
