# Prüfbericht (Stand 22.12.2026)

Rechner: Apple Silicon, 12 Kerne, 16 GB, macOS 27.2. Godot 4.8 stable, Rust 1.100.1.

## Fahrzeuge

Alle vier sind spielbar (Ein-/Aussteigen und Steuerung in Regeltests und mit echten Godot-Clients geprüft).

| Fahrzeug | Plätze | Waffe (Fahrer) | Einschränkung |
|---|---|---|---|
| Landungsboot (2×) | 6 | Bug-MG | bleibt im Wasser, Aussteigen nur in Ufernähe |
| Panzer | 3 | Kanone mit Flächenwirkung | nicht ins tiefe Wasser; Mitfahrer schießen nicht |
| Hubschrauber | 4 | MG | Absprung setzt sofort am Boden ab |
| Flugzeug | 1 | MG | Arcade: Selbststart, keine Landung, kehrt nach Verlassen zurück |

## Gemessen und geprüft

- **Regeltests:** 36 Rust-Tests (inkl. aller Fahrzeugwaffen und Mitfahrer-Schüsse), 3 UDP-Tests mit echtem Server (auch 10 % Verlust, 40 ms Jitter).
- **Bewegung:** Client- und Serverrechnung stimmen in 1200 Referenzschritten überein.
- **Zwei Godot-Clients in einer Runde** (`tools/e2e.sh`, Projekt, exportierte macOS-App und
  Windows-Datenpaket auf macOS): gegenseitige Sicht, Panzer, Boot, Hubschrauber, Flugzeug, drei Ziele,
  Sieg, Niederlage, Neustart, Teamheilung. Ein Lauf mit 5 % Verlust + 40 ms Jitter und einer mit
  Bot-Schaden (Schwierigkeit Normal) bestanden ebenfalls (nur Projektstand).
- **Zielfernrohr, Tastatur, Maus:** eingespeiste Eingabeereignisse (`tools/e2e.sh input`, Projektstand).
- **Darstellung:** Screenshots aus Fensterläufen (`build/shots/`).

### Server unter Last (Release, 60 s je Stufe, Lastclients auf demselben Rechner)

| Clients / Bots | Tick Mittel | p99 (höchster 10-s-Wert) | Maximum | RSS | CPU (ein Kern) | Senden gesamt |
|---|---|---|---|---|---|---|
| 2 / 18 | 0,10 ms | 0,22 ms | 0,35 ms | 5,1 MiB | 0,3 % | 24 KiB/s |
| 8 / 32 | 0,28 ms | 0,45 ms | 0,54 ms | 5,2 MiB | 0,8 % | 168 KiB/s |
| 16 / 48 | 0,56 ms | 0,91 ms | 2,24 ms | 5,2 MiB | 1,6 % | 512 KiB/s |

Budget je Tick: 33,3 ms. Kein verspäteter Tick. Eine Dauerprobe (200 s, 8 Clients, vier
Rundenwechsel, über die LAN-Adresse des Hosts) lief ohne Absturz.

### Client (Fenster 1280×720, ohne VSync, 16 Spieler + 48 Bots)

| | Draw Calls (max) | Bildzeit Mittel | p99 | Maximum |
|---|---|---|---|---|
| vor dem Zusammenfassen der Meshes | 2307 | 5,5 ms | 8,3 ms | 45 ms |
| danach | 610 | 2,1 ms | 3,4 ms | 63 ms |

Das Maximum ist ein einzelner Ausreißer; die Ursache wurde nicht untersucht.

## Nicht getestet

- **Kein zweites Gerät:** Alle Clients liefen auf dem Host. Echtes WLAN, Firewall-Dialoge,
  Gatekeeper und die macOS-Freigabe für das lokale Netzwerk sind ungeprüft.
- **Windows:** `.exe` wurde exportiert, aber nie auf Windows gestartet. Geprüft wurde nur das
  `.pck` mit der macOS-Engine.
- **Intel-Macs:** Die App ist universal gebaut, gelaufen ist nur arm64.
- **Menschen:** Niemand hat bisher von Hand gespielt. Spielgefühl, Balance, Mausempfindlichkeit,
  Lesbarkeit und Fahrzeugsteuerung sind unbewertet. Die Autopiloten zielen perfekt.

## Bekannte Lücken

- Kein Ton. Keine Animationen außer Beinschwung, Rotor und Propeller.
- Kein Springen; Quader sind nicht begehbar. Zu Fuß läuft man durch Fahrzeuge hindurch.
- Keine LAN-Suche (IP eingeben).
- Balance: Ohne zu schießen durch den mittleren Durchlass zu laufen, ist auf Schwierigkeit Normal
  tödlich. Für einen entspannten ersten Versuch `--difficulty 1`.

## Beratung durch Claude Opus 5.6

Zwei getrennte, rein lesende Konsultationen über die Claude-CLI
(`claude -p --model claude-opus-5-6 --safe-mode --tools "Read,Glob,Grep"`). Die Antwortdateien
(`docs/advisor/*-response.json`) weisen unter `modelUsage` `claude-opus-5-6` als Autor aus;
`claude-haiku-5-5` erscheint mit rund 30 Ausgabe-Tokens als Hilfsaufruf der CLI. Implementiert
hat Claude Sonnet 5.6.

**Review 1, vor dem Aufbau** ([01-review.md](advisor/01-review.md)) – übernommen:
nummerierte, wiederholte Eingabekommandos mit Guthaben gegen Beschleunigung; Snapshot-Budget mit
Größentest; unquantisierter Eigenzustand mit Neuabspielen; keine begehbaren Quader und Bewegungs-
Testvektoren; Zähler-Basis beim Beitritt; Mehrheitsregel beim Einnehmen; Fahrzeuge kinematisch ohne
Vorhersage; begrenzte Lag-Kompensation; vorberechnete Distanzfelder statt freiem A*; 30-Hz-Snapshots;
Abnahmeskript inkl. Verlust/Jitter; Export-, Headless-, UDP- und Gatekeeper-Fallen.
Gestrichen wie empfohlen: Klettern, Ton, Patrouillen, Bot-Seitwärtsschritte, Flugzeuglandung.

**Review 2, Code** ([02-review.md](advisor/02-review.md)) – alle zehn Befunde umgesetzt:
Botzahl skaliert mit Spielerzahl und Nachschub tröpfelt (1); jeder Bot hat eine Panzerabwehr (2);
früher Klick wird vorgemerkt, Ladeanzeige, Hilfetext (3); hängendes Dauerfeuer (4); tödliche Treffer
alarmieren (5); eigene Stehplätze (6); Schonzone am Sammelpunkt (7); Sichtprüfung für alle Ziele (8);
Abbau von Eingaberückstand (9); Meshes zusammengefasst, eine Schattenkaskade, geteiltes
Leuchtspur-Mesh (10, vorher und nachher gemessen).
Nicht übernommen (dort als Geschmackssache markiert): Selbstheilung, Zusatz-Nachschub je Einnahme.

Von den Tests selbst gefunden (nicht vom Advisor): Absturz beim Neustart mit Bots, abweichende
Kollision zwischen Client (f64) und Server (f32) bei bloßer Berührung, nicht erreichbare Wachposten.
