# Opus-5.6-Review 1 (Architektur / MVP-Schnitt)

Der Plan trägt: UDP ohne Crates, Voll-Snapshots und ein autoritativer Server passen gut zum LAN. Die größten Lücken sind das Input-Modell, das Snapshot-Budget und die Reihenfolge der Arbeit. Geprüft habe ich nur `docs/PLAN.md`, Code gibt es noch nicht. Die Godot-Hinweise stammen aus Erfahrung mit 4.x und sind nicht gegen 4.8 verifiziert.

## Hinweise nach Priorität

1. **muss: Input als nummerierte Kommandos statt „letzter Stand“.** Ein Kommando entspricht genau einem 30-Hz-Schritt. Jedes Paket enthält die letzten 3–4 Kommandos. Der Server verarbeitet normalerweise eines pro Tick aus einem kleinen Puffer (Ziel 1–2, Überlauf begrenzt aufholen). Sonst führen Jitter und Verlust zu dauernden Korrekturen. Die Quittung nennt das zuletzt *simulierte* Kommando, nicht das zuletzt empfangene.

2. **muss: Zuerst ein vertikaler Durchstich.** Reihenfolge:
   - Handshake, ein Spieler, Bewegung und Snapshot mit zwei echten Godot-Clients
   - Schießen und ein Bot
   - Ziele, Runde, Klassen
   - Fahrzeuge

   Der Plan baut erst den ganzen Server, dann den ganzen Client. Protokollfehler fielen so zu spät auf. Jede Stufe bleibt lauffähig, der Windows-Export wird schon nach Stufe 1 probiert.

3. **muss: Snapshot-Budget korrigieren.** Gerechnet ist mit 32 Bots, erlaubt sind 48. Bei angenommenen 14 B je Figur und 20 B je Fahrzeug ergeben 64 Figuren und 8 Fahrzeuge schon 1056 B, ohne Kopf, Eigenzustand und Ereignisse. Also etwa 12 B je Figur anpeilen, Ereignisse nur in den Restplatz packen und die Maximalgröße per Test absichern. Alternativ Bots auf 32 begrenzen.

4. **muss: Eigenzustand getrennt und unquantisiert senden.** Position und Geschwindigkeit als f32, dazu Bodenkontakt, Munition, HP und Cooldowns. Abgleich: auf den Serverstand setzen, offene Kommandos neu abspielen, kleine Fehler nur visuell glätten. Exakte Gleichheit ist nicht erreichbar (GDScript-`float` ist 64 Bit, `Vector3` normalerweise 32 Bit), daher eine Toleranz verwenden.

5. **muss: Bewegungsregeln festschreiben und doppelt testen.** Offen sind Springen, Stehen auf Boxen, Stufen, Decken und die Reihenfolge der Achsenauflösung. Empfehlung: Boxen sind nicht begehbar, Höhe kommt nur aus h(z). Rust erzeugt Testvektoren (Input → Position), ein Godot-Headless-Test prüft dagegen.

6. **muss: Zähler und Sitzungen absichern.**
   - Aktionszähler beim Beitritt und Respawn als Basis übernehmen, sonst löst eine Phantomaktion aus.
   - Differenzen mit Wraparound rechnen und pro Tick begrenzen.
   - Sitzungs-ID, Timeout, Wiederbeitritt und Runden-ID vorsehen.
   - Handshake wiederholen, bis eine Antwort kommt, und veraltete Snapshots verwerfen.

7. **muss: Blockaden in der Runde verhindern.** „Keine Bots darin“ hängt an einem einzigen festsitzenden Bot. Besser zählt eine Mehrheit im Radius, oder der Fortschritt läuft bei Anwesenheit langsamer. Bot-Nachschub während der Einnahme begrenzen. Tickets und Botzahl nach Spielerzahl skalieren, damit auch eine Person gewinnen kann.

8. **muss: Fahrzeuge kinematisch und ohne Vorhersage.** Der Server simuliert, der Client interpoliert, die Kamera ist Third-Person. Insassen sind an Sitze gebunden, niemand läuft auf dem Deck. Ein gemeinsamer Controller mit Parametersätzen genügt. Sichere Ausstiegspunkte und Kollision mit Boxen und Gelände definieren. Reihenfolge: Boot, Panzer, Hubschrauber, Flugzeug.

9. **sollte: Lag-Kompensation begrenzen.** Der Client nennt Tick plus Bruchteil, der Server klemmt auf etwa 250 ms und interpoliert die Historie. Nur Figuren zurückspulen. Fahrzeuge und Panzergranaten laufen in Echtzeit.

10. **sollte: Bots einfacher halten.** Wache, Gefecht und Rückkehr reichen, „Suchen“ heißt: zur letzten bekannten Position gehen. Statt freiem A* genügt je Ziel ein vorberechnetes Distanzfeld. Dazu ein Festhänger-Timer. Bots brauchen eine Antwort auf Panzer und Luftziele, sonst entwerten Fahrzeuge die Runde.

11. **sollte: Server-Loop einfach und messbar bauen.** Ein Thread, nicht blockierender Socket, fester Akkumulator mit begrenztem Aufholen, fester RNG-Seed. 20 Hz passen nicht glatt in 30 Hz: Entweder unregelmäßig senden und nach Server-Tick interpolieren, oder einfacher **30-Hz-Snapshots**. Bei 16 Clients und 1,4 kB sind das rund 5,4 Mbit/s Nutzdaten. Messung im Release-Build, Ziel p99 deutlich unter 33 ms.

12. **sollte: Abnahme automatisieren.** Ein Skript startet den Server und zwei Autopilot-Clients, spielt bis Sieg, Niederlage und Neustart und liefert einen Exit-Code. Dazu ein Lauf mit künstlichem Verlust und Jitter. Der Windows-Build gilt ohne Windows-Rechner nur als „exportiert, nicht getestet“, und so sollte es auch im Bericht stehen.

## Godot- und Plattformfallen

- **Export:** Eigene Textdateien wie das Level landen nur per `include_filter` im Paket. Im Editor läuft es, im Build fehlt die Datei. Den Hash über normalisierte Zeilenenden bilden.
- **Headless:** Vor dem ersten Lauf `--import` ausführen, sonst können `class_name`-Typen und Ressourcen fehlen. `--headless` rendert nicht, Screenshots brauchen ein Fenster.
- **Takt:** Die Physikrate steht standardmäßig auf 60 und muss auf 30. Kamera und eigene Figur zwischen den Ticks interpolieren, die Mausdrehung sofort pro Frame anwenden.
- **UDP:** Pro Frame alle Pakete leeren, sonst wächst die Latenz. Byte-Reihenfolge auf beiden Seiten explizit little-endian, Paketlänge vor dem Lesen prüfen.
- **GDScript:** `:=` mit Variant-Werten (Dictionary, untypisierte Arrays) scheitert oft beim Parsen, also explizit typisieren. Nodes für Figuren und Tracer wiederverwenden.
- **Compatibility-Renderer:** Wenige dynamische Lichter, eine Sonne, geteilte Materialien.
- **macOS:** Der lokale Netzwerkzugriff und die Firewall können UDP stumm blockieren. Unsignierte Builds hält Gatekeeper auf. Den Server mit `caffeinate` starten. Beides gehört in die Anleitung.

## Größte Risiken

1. Vorhersage und Server laufen auseinander (1, 4, 5).
2. Fahrzeuge verdrängen die Stabilität des Infanteriespiels (2, 8).
3. Alles funktioniert im Editor auf localhost, aber nicht als Export im LAN (2, 12, Plattformfallen).

## Streichen oder kürzen

- **Streichen:** Klettern auf Boxen, Vorhersage für Fahrzeuge, freies A*, Patrouillen, Seitwärtsschritte der Bots, Ton.
- **Kürzen:** Schwierigkeit auf 0 (ohne Schaden), 1 und 2. Boot auf 4–6 Plätze. Bord-MG und Kanone nutzen die vorhandene Waffenlogik. Das Flugzeug bekommt Luftstart oder automatischen Start statt Pistenphysik und keine Landung.
- **Behalten:** alle vier Fahrzeuge, drei Ziele, drei Klassen und den Neustart. Das ist der Auftrag. Wird es knapp, die Fahrzeuge vereinfachen und Lücken offen benennen.
