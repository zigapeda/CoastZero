# Coast Zero – Architekturentwurf (Stand VOR Review 1; Abweichungen siehe REPORT.md)

## Ziel
LAN-FPS-Prototyp: zwei Teams aus Menschen und Server-Bots. Godot-4.8-Client
(GDScript, Compatibility-Renderer, macOS + Windows), headless Rust-Server (autoritativ) auf
einem Mac (M-Serie, 12 Kerne, 16 GB). Eigene Blockmodelle, eigenes Küsten-Level, fiktives Szenario.
Kein Account, keine Cloud, Beitritt per LAN-IP.

## Transport
- Reines UDP, eigenes Binärprotokoll, Rust ohne externe Crates, Godot `PacketPeerUDP` + `StreamPeerBuffer`.
- Alles zustandsbasiert, daher ohne Zuverlässigkeitsschicht: Client sendet 30×/s ein Input-Paket
  (idempotent), Server sendet Voll-Snapshots. Einmal-Aktionen (Einsteigen, Heilen, Schuss-Klick,
  Neustart) sind Zählerstände im Input; der Server reagiert auf Änderung des Zählers.
- Ereignisse (Tracer, Treffer, Explosion) als kleiner Ringpuffer mit laufender ID, der in mehreren
  Snapshots wiederholt wird; Client dedupliziert.
- Protokollversion + Level-Hash im Handshake. Quantisierte Positionen; Snapshot für
  16 Menschen + 32 Bots + 8 Fahrzeuge soll unter 1400 Byte bleiben.

## Simulation
- Fester Tick 30 Hz, Snapshots 20 Hz. Interpolationspuffer im Client ca. 100 ms.
- Eigene Figur: Client sagt Bewegung mit derselben einfachen Kollision voraus (Kreis gegen
  achsparallele Boxen + Höhenfunktion h(z)); Server ist maßgeblich und echot die letzte Input-Nummer,
  Client korrigiert den Fehler gegen seine Historie. Blickrichtung gehört dem Client.
- Treffer: Hitscan auf dem Server, mit Lag-Kompensation (Positionshistorie 0,5 s, Client nennt den
  Snapshot-Tick, den er gerade darstellt).
- Level: eine Textdatei (`box`/`spawn`/`objective`/`vehicle`-Zeilen), vom Server per `include_str!`
  und vom Client aus `res://` gelesen.

## Bots
- Server-seitig. Zustände: Wache/Patrouille → Alarm (Reaktionszeit) →
  Gefecht (Sichtlinie gegen Boxen, Streuung, Feuerstöße, Seitwärtsschritte) → Suchen → Rückkehr.
- Aufträge (`server/src/sim/goals.rs`), zweimal pro Sekunde zentral verteilt: Ziel verteidigen >
  Ziel zurückerobern > Fahrzeug holen > Position beziehen. Wichtigeres unterbricht, Erledigtes
  führt zum nächsten Auftrag. Rückeroberung in Trupps zu dritt: sammeln, dann gemeinsam stürmen.
  Trupps entstehen aus Bots, die nach Fußweg nahe beieinander sind (Treppen zählen mit), treffen sich
  vor dem Abmarsch und warten aufeinander. Je sechs Bots greift ein Trupp an, höchstens sechs zugleich.
  Unter vier Bots macht jeder alles: Niemand bleibt an der Flak oder dauerhaft im Panzer, und ein
  einzelner Bot stürmt allein.
  Verteidiger kommen nach Zahl der Angreifer, nicht alle. Dummys (0) bleiben auf Posten.
- Als Angreifer und im Gefecht stürmen dieselben Trupps, dann fast alle Bots statt eines Teils und auf mehrere
  Ziele verteilt. Wer noch keinen Trupp hat, sammelt sich am Einstieg (`Goal::Muster`); wer nach 20 s keine
  Kameraden findet, geht zu zweit oder allein. Ein Rest hält, was schon erobert ist.
- Angriffspläne (`server/src/sim/routes.rs`): Jeder Trupp greift von vorn, über die Flanke, von hinten oder aus dem
  Hinterhalt an, mit eigenem Sammelpunkt und Weg. Wo schon sechs Bots stehen, geht es möglichst außen herum;
  gesperrt ist die Stelle nie, falls es der einzige Übergang ist. Begehbare Löcher in Wänden kommen sofort ins Wegenetz.
- Haltung (`server/src/sim/cover.rs`): Bots ducken oder legen sich beim Nachladen, auf Posten und beim Lauern,
  verwundet suchen sie Deckung in der Nähe. Dummys bleiben stehen.
- Navigation: A* auf 2-m-Gitter, Pfade gecacht, höchstens wenige A*-Läufe pro Tick.
  Wahrnehmung gestaffelt mit ca. 5 Hz.
- Verständlichkeit: sichtbares „!“ bei Alarm, Tracer, Richtungsanzeige bei Treffern.
- `--players 2..64`, `--bots on|off`, `--ratio A:B`, `--difficulty 0..5`: 0 Dummys (stehen, kein Schaden, für Tests), 1 Übung
  (volle KI samt Gegenangriffen, kein Schaden), 2 einfach, 3 normal, 4 schwer, 5 extrem.

## Runde
- Die Map bestimmt den Modus (`level::Mode`, Regeln in `server/src/sim/round.rs`). Hat sie eine Zeile `sections`,
  greift die erste Startseite an und die zweite verteidigt; ohne diese Zeile ist es ein Gefecht.
- Angriff/Verteidigung: Ziele in Abschnitten, anfangs alle beim Verteidiger. Nur der laufende Abschnitt ist
  umkämpft, darin gilt jede Reihenfolge und Rückeroberung; gefallene Abschnitte sind endgültig.
  Der Angreifer verliert bei Zeitablauf oder ohne Nachschub und ohne Lebende. Verlängerung, solange ein
  Angreifer in einem offenen Ziel steht. Ein Abschnitt bringt etwas Nachschub, aber keine Zeit.
- Gefecht: alle Ziele neutral und offen. Alle Ziele = Sieg, sonst zählt bei Zeitablauf die Mehrheit, dann die
  längere Führung, sonst Unentschieden.
- Begrenzten Nachschub hat nur der Angreifer, bemessen an der Hälfte aller Kämpfer beider Teams, damit das Verhältnis
  nicht zählt. Es gibt ein Zeitlimit für alle Modi. Beides gilt für den ganzen Server, nicht je Map.
- Einstieg an der Basis oder an jedem eigenen, nicht umkämpften Ziel. Neustart per Taste nach Rundenende.

## Klassen
- Rifleman (Automatikgewehr), Sniper (Einzelschuss, Zielfernrohr), Medic (MPi + Flächenheilung
  für Verbündete im Umkreis, mit Abklingzeit). Klassenwechsel beim Respawn.

## Fahrzeuge (nach dem Infanterie-Koop)
- Landungsboot (nur Wasser + Strandkante, bis 8 Plätze), Panzer (Kanone), Hubschrauber
  (Steigen/Sinken, Bord-MG), Flugzeug (Arcade: Schub, Mindestgeschwindigkeit, Startstreifen am Strand).
- Ein-/Aussteigen per E; Fahrer steuert; Zerstörung wirft Insassen aus, Fahrzeug kehrt nach Zeit zurück.

## Prüfung & Messung
- Rust-Unit-Tests für Regeln; UDP-Integrationstest mit 2 Testclients gegen den echten Server.
- Zwei echte Godot-Clients (headless, mit Skript-Autopilot) in derselben Runde; Screenshots im Fenster.
- Lastprobe 16 synthetische Clients + 32/48 Bots: Tick-Zeit (Mittel/p99/max), RSS, CPU, Bandbreite.

## Geplanter MVP-Schnitt
1. Server: Protokoll, Bewegung, Kampf, Klassen, Ziele, Runde, Bots.
2. Client: Menü, Level, Figuren, HUD, Vorhersage/Interpolation.
3. Fahrzeuge: Server-Physik + Client-Modelle/Steuerung.
4. Tests, Messung, Builds (macOS, Windows), Anleitung.
Nicht im MVP: Ton (höchstens wenige synthetisierte Effekte), Animationen, Matchmaking,
LAN-Autodiscovery, Sicherheit gegen böswillige Clients über Plausibilitätsgrenzen hinaus.
