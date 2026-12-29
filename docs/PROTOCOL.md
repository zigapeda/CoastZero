# Protokoll (Version 26)

UDP, Standardport 47800, little-endian, höchstens 1400 Byte je Datagramm.
Quellen: `server/src/proto.rs`, `server/src/sim/snapshot.rs`, `client/scripts/net.gd`.

Jedes Paket beginnt mit `u16 0x5A43`, `u8 Version`, `u8 Typ`.

| Typ | Richtung | Inhalt |
|---|---|---|
| 1 HELLO | C→S | nonce u32, Klasse u8, Name (u8 Länge + UTF-8, höchstens 64 Byte); nach CHALLENGE zusätzlich Challenge (16 Byte), Kennung des Siegels (16 Byte) und Nachweis (32 Byte) |
| 1 HELLO als Frage | C→S | nonce u32, 0xFF statt der Klasse, Stück u16, Auffüllung auf 1212 Byte: fragt nach der Datenschutzerklärung |
| 18 PRIVACY | S→C | nonce, Gesamtgröße in Byte u16 (0 = keine Erklärung), Stück u16, bis zu 1200 Byte UTF-8 |
| 16 CHALLENGE | S→C | nonce, Challenge (16 Byte): Der Server verlangt ein Passwort |
| 10 WELCOME | S→C | nonce, Sitzung u32, Spieler-ID u8, Level-Hash u32, Tickrate u8, Richtung u8 (Bit 0 Gegenrichtung, Bit 1 Nacht, Bit 2–3 Wetter), Verwaltung möglich u8, Challenge der Sitzung (16 Byte) |
| 11 REJECT | S→C | nonce, Grund u8 (1 Version, 2 voll, 3 Passwort, 4 hinausgeworfen, 5 gesperrt) |
| 2 INPUT | C→S | Sitzung, Anzahl u8, bis zu 4 Kommandos (älteste zuerst) |
| 3 BYE | C→S | Sitzung |
| 5 ADMIN | C→S | Sitzung, Nummer u32, Aktion u8, Daten je Aktion, Nachweis (32 Byte) |
| 15 ADMIN_STATE | S→C | bestätigte Nummer u32, Ergebnis u8, angemeldet u8, Schwierigkeit u8, Bots je Mensch u8 (0 = feste Zahl), Sperren u8, Regeln (5 × u8 wie Aktion 10) |
| 6 REPORT | C→S | Sitzung, Nummer des Berichts u32, Gesamtgröße u32, Stück u32, bis zu 1200 Byte |
| 17 REPORT_ACK | S→C | Nummer des Berichts u32, lückenlos angekommene Stücke u32, Stand u8 (0 läuft, 1 gespeichert, 2 abgelehnt) |
| 12 SNAPSHOT | S→C | 30×/s, siehe unten |
| 13 ROSTER | S→C | 1×/s: ID, Klasse, Abschüsse, Ausfälle, Name |

**Kommando** (29 Byte, eines je 30-Hz-Schritt): Nummer u32, Tasten u8, yaw f32, pitch f32,
dargestellter Server-Tick f32, dann Zähler für Schuss, Einsteigen, Fähigkeit, Nachladen,
Neustart, gewünschte Klasse, Haltung und Slot (je u8; 0 Hauptwaffe, 1 Pistole, 2/3 Ausrüstung), dann ein Zähler zum Bestätigen des Ausfalls und der gewünschte Einstiegspunkt (0 keiner, 1 Basis, k+2 erobertes Ziel k; mit zweiter Basis ist diese 2 und Ziel k k+3), Taschenlampe (0 aus, 1 an) und ein Zähler für Leuchtraketen; beides wirkt nur bei Nacht. Haltung enthält den Sprungimpuls (Bit 0)
und Ducken (Bit 1); im Fahrzeug steht in den oberen vier Bits der gewünschte Platz (1 bis 8, 0 keiner). Tastenbit 6 bedeutet zu Fuß Zielen, im Hubschrauber Steigen, im Panzer das Turm-MG, am Steuer des Kreuzers den Bogenschuss über die Zielkarte: Der pitch von -0,6 bis 0,3 gibt dann die Entfernung von 45 bis 500 m an. Beim Schuss des Kreuzers (Schussereignis mit `b` = 3) ist `to` die Mitte des Streukreises, sein Radius 4 % der Entfernung von `from`.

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

**Snapshot:** Rundenkopf (Tick u32, Runde u16, Ausgang u8 mit 0 läuft, 1 Sieg, 2 Niederlage, 3 Unentschieden; laufender Abschnitt u8,
Neustart in s u8, Restzeit in s u16, Nachschub der Menschen u16 und der Bots u16, je 0xFFFF = unbegrenzt; immer 5 Fortschrittswerte,
auch bei weniger Zielen, von 0 = Bots über die Mitte = neutral bis 255 = Menschen; dann Bitmaske der umkämpften
Ziele, Bitmaske der Ziele der Menschen, deren Bit 6 die Gegenrichtung und Bit 7 die Verlängerung anzeigt, und Bitmaske der Ziele der Bots, deren Bit 7 Nacht anzeigt; Level-Hash u32; nächste Runde u8 mit Bit 0 Gegenrichtung Bit 1–6 dem Index in `MAPS` und Bit 7 Nacht; Wetter u8 mit Bit 0–1 jetzt und Bit 2–3 in der nächsten Runde (0 klar, 1 Nebel, 2 Regen, 3 zufällig, das gibt es nur für die nächste Runde); umgefallene Bäume und zerstörte Wandstücke als u16 Fenster und Bitmaske u64, Nummer = Fenster × 64 + Bit; zuerst die Bäume in der Reihenfolge der `box`-Zeilen mit einem Baum-Material (5, 17, 18, 19, 29), dahinter die Wandstücke, in die `split_box`, `split_solid` und `found_houses` in `server/src/level.rs` die Wände, Türme und Hangars (`BUILDINGS`) beim Laden zerlegen; frisch geänderte Fenster bevorzugt, sonst reihum; mit einer neuen Rundennummer steht alles wieder, ohne dass es gemeldet wird; ist ein erobertes Ziel zugleich umkämpft, läuft ein Gegenangriff) → Eigenzustand (bestätigte Kommandonummer, Position als f32, LP, Munition,
Ladezeiten, Fahrzeug/Sitz, vertikale Geschwindigkeit f32, Ducken in Flag-Bit 2, Fallschirm in Flag-Bit 3, Liegen in Flag-Bit 4, Slot (Bit 0–2) samt übrigen Leuchtraketen (Bit 4–7), dann je Ausrüstung Vorrat und Sekunden bis zum nächsten Stück, restliche Liegezeit, Bomben im eigenen Flugzeug, Zehntelsekunden des eigenen Fahrzeugs außerhalb des Kampfgebiets oder im gegnerischen Hauptquartier (auch zu Fuß; der größere Wert), Ersatzmunition der Waffe in der Hand (255 = unbegrenzt), Klasse der Hauptwaffe in der Hand) → Figuren (13 Byte, Position in 2-cm-Schritten; Insassen, Flag-Bit 6, nur 8 Byte mit u8 aus Fahrzeug (Bit 3–7) und Sitz (Bit 0–2, 0 fährt) statt der Position; abschließendes u8: Bit 0 Ducken, Bit 1–2 Slot, Bit 3 vom Sensor erfasst, Bit 4 kann wiederbelebt werden, Bit 5 Fallschirm, Bit 6 liegt, Bit 7 Taschenlampe an) → Fahrzeuge (16 Byte, höchstens 32 je Map samt Ersatz) → belegte Geräteplätze als Bitmaske u64 (fehlt ein Bit, ist das Gerät weg) → Geräte
(8 Byte: Platz, Typ mit Bit 7 für Geräte der Bots, Position; höchstens 64, Typen in `server/src/sim/gear.rs`) → Ereignisse (18 Byte; bei Schüssen, Typ 1, sagt b die Waffe: 1 Kanone, 2 Flak, 3 Schiffsgeschütz (nur Mündung und Richtung, die Granate fliegt als Gerät 13); bei Explosionen, Typ 4, ist b 3 für den Einschlag einer Schiffsgranate, sonst 0; bei Treffern mit dem Schaden, Bit 7 für Kopftreffer; bei Fahrzeugtreffern, Typ 10, der volle Bytewert, 0 = prallt ab).
Den Modus schickt der Server nicht mit: Er folgt aus der Map (Zeile `sections`) und der Richtung. Im Zielereignis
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
und Rückspulzeit; es gibt keine Verschlüsselung. Nicht ins Internet freigeben.

**Nachweise:** Weder Passwort noch Siegel gehen über die Leitung (`server/src/auth.rs`, `client/scripts/seal.gd`):

1. Grundschlüssel = PBKDF2-HMAC-SHA256(Passwort, Salt `coastzero password`, 600 000 Runden, 32 Byte). Der Server rechnet
   ihn einmal beim Start.
2. Siegel = HMAC-SHA256(Grundschlüssel, Zweck + Kennung). Zweck ist der ASCII-Text `coastzero join` oder
   `coastzero admin`, die Kennung würfelt der Client je Eingabe (16 Byte).
3. Nachweis = HMAC-SHA256(Siegel, nonce aus HELLO (u32) + Challenge + Befehl). Befehl ist beim Beitritt leer und sonst das
   ADMIN-Paket ab der Nummer bis vor den Nachweis.

Auf Wunsch merkt sich der Client Kennung und Siegel je `Host:Port` in `user://siegel.cfg` (unter macOS und Linux nur für den
Benutzer lesbar). Das Passwort steht nicht darin, aber wer die Datei hat, kommt damit auf den Server, bis dieser ein anderes
Passwort bekommt.

Grenzen: Wer mitliest, kann schwache
Passwörter offline durchprobieren; die langsame Ableitung bremst das nur. Wer Pakete unterwegs verändern kann, kann eine Anmeldung durchreichen und Antworten des
Servers fälschen, denn nur Beitritt und Adminbefehle sind gesichert, nicht INPUT, BYE oder Pakete des Servers.

**Passwort:** Auf HELLO ohne Nachweis antwortet ein Server mit Passwort mit CHALLENGE, der Client wiederholt HELLO mit
Nachweis. Eine Challenge gilt für Adresse und nonce, einen gewerteten Versuch und höchstens 10 s; ist sie verfallen, kommt
eine neue. Stimmt der Nachweis nicht, folgt REJECT 3.
Nach einem falschen Passwort überhört er weitere Versuche dieser IP-Adresse eine Sekunde lang; weil der Client HELLO und
ADMIN wiederholt, kommt der nächste richtige Versuch von selbst durch.

**Datenschutzerklärung:** Vor jedem Beitritt fragt der Client nach der Erklärung des Betreibers (`--privacy`), noch ohne Namen. Kennt
er den Text nicht, trennt er sich, zeigt ihn an und beginnt erst nach der Bestätigung von vorn; gemerkt wird nur die
SHA-256-Prüfsumme des Textes. Die Frage ist ein HELLO, damit auch Server anderer Versionen mit REJECT 1 antworten. Der Server
merkt sich dazu nichts, beantwortet nur Fragen mit voller Auffüllung und erzwingt das Lesen nicht. Längstens 32 KiB.

**Verwaltung:** Nur wenn der Server ein Adminpasswort hat (Verwaltungsbyte in WELCOME). Startet der Client den Server selbst
(`--hosted-ready`), würfelt er das Adminpasswort aus; das Byte bleibt dann 0, damit nur dem Host die Verwaltung offensteht. Der Client zählt seine Befehle ab 1
und wiederholt jeden, bis ADMIN_STATE seine Nummer bestätigt; der Server führt jede Nummer nur einmal aus.
Jeder Befehl trägt einen Nachweis mit der Challenge aus WELCOME und gilt deshalb nur in dieser Sitzung. Abgelehnte Befehle
verbrauchen ihre Nummer nicht; stimmt der Nachweis eines angemeldeten Admins nicht, verwirft der Server das Paket stumm.
Aktionen: 1 Anmelden (Kennung des Siegels, 16 Byte), 2 Kick (Spieler), 3 Sperren (Spieler; gilt für die IP-Adresse, bis der Server endet),
4 alle Sperren aufheben, 5 Map (Index in `MAPS`, Richtung wie im WELCOME), 6 nächste Runde der Reihenfolge,
7 Runde neu starten, 8 Schwierigkeit, 9 Bots je Mensch,
10 Regeln ab der nächsten Runde (je u8: Nachschub der Menschen, Nachschub je Bot, Minuten für Angriff, Verteidigung und Gefecht). Ergebnisse: 0 ausgeführt, 1 falsches Passwort, 2 nicht angemeldet,
3 ungültig (auch Kick und Sperre gegen sich selbst). Angemeldete bekommen ADMIN_STATE zusätzlich mit jedem ROSTER.
Eine Map außerhalb der Reihenfolge ist ein Abstecher, danach läuft die Reihenfolge an der alten Stelle weiter.
Wer entfernt wurde, bekommt REJECT mit der Nonce seiner Sitzung, auch als Antwort auf jedes weitere INPUT.


## Fehlerberichte

F12 öffnet im Client den Dialog (`client/scripts/bug_report.gd`). Der Client schreibt laufend mit (`recorder.gd`): alle SNAPSHOT-Pakete
im Original, dazu je 30-Hz-Schritt das eigene Kommando, die Kamera und die vorhergesagte Position. In den Bericht
kommt das laufende Leben, mindestens 60 s und höchstens 5 min. Weil jeder Snapshot alle Figuren enthält, genügt die Sicht des
Meldenden. Sitzung, Challenge und Nachweise werden nicht aufgezeichnet, ROSTER auch nicht:
Spielernamen kommen in keine Datei des Berichts, es gibt nur Nummern. Darum ist auch kein Bild dabei. Namen aktueller Mitspieler im Text ersetzt der Client.

Gemessen auf Hafen, ein Client: 5 KiB/s mit 3 Bots, 14 KiB/s mit 24 und 24 KiB/s mit 48, als ZIP etwa ein Viertel davon oder weniger. Fünf Minuten im
vollen Gefecht sind also rund 2 MB.

Die ZIP-Datei enthält `beschreibung.txt`, `info.json` und `aufzeichnung.bin` (je Eintrag Zeit in ms u32, Art u8 mit 1 Paket und
2 Schritt, Länge u16, Daten). Der Client schickt sie in Stücken, höchstens 48 unbestätigt; der Server nimmt nur das nächste fehlende, der
Client wiederholt nach 250 ms ab dort. Der Server speichert sie im Ordner aus `--bug-reports`, höchstens 8 MB je Bericht und 100 Dateien.
Neuere Clients schreiben in `info.json` den gewählten Typ als `kind: "bug"` oder `kind: "feature"`.
Nach 30 Tagen löscht er sie; er prüft das beim Start und dann stündlich, maßgeblich ist die Zeit im Dateinamen.
Lehnt er ab oder schweigt er 5 s lang (ältere Server kennen das Paket nicht), bleibt die Datei beim Spieler unter `user://bugreports`.

`tools/bugreport.sh DATEI.zip` rechnet jeden eigenen Schuss nach: Treffer, verdeckt, zu weit, daneben und um wie viel, dazu Streuung,
Paketverlust, zu alte Ansicht und Abweichung der Vorhersage. „UNKLAR“ heißt, dass die Linie durch den Gegner geht und der Server trotzdem
keinen Treffer meldet. `--play` zeigt den Bericht im Spiel aus Sicht des Spielers.

## LAN-Suche

Der Browser sendet per IPv4-Broadcast an den Spielport (Standard UDP 47800) und fragt
zusätzlich die Loopback-Adresse ab. `DISCOVER` (Typ 4) trägt nach dem Protokollkopf eine
`u32`-Nonce und 24 Auffüllbytes (32 Bytes insgesamt). Ein Server mit passender
Protokollversion schickt `SERVER_INFO` (Typ 14) als Unicast an den Absender zurück.
Die Nutzdaten enthalten die Nonce, menschliche Spielerzahl (`u8`), Kapazität (`u8`),
Modus (`u8`, Bits 0 und 1: 0 Angriff, 1 Verteidigung, 2 Gefecht aus Sicht der Menschen; Bit 2 = Passwort nötig) und die längenpräfixierte Map-Kennung. Der Browser
verwendet IP und Port des Absenders als Beitrittsadresse. Die Antwort ist höchstens
32 Bytes groß und die Abfrage belegt keinen Spielerplatz.
