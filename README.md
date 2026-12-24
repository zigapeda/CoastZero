# Coast Zero

LAN-Koop-Egoshooter (Prototyp): Alle Menschen sind ein Team und nehmen gegen Server-Bots drei
Ziele auf der Küste oder im Flusstal ein. Szenario, Level,
Modelle und Texte sind eigens erstellt. LAN-Spiel ohne Konto. Die Updatesuche nutzt GitHub.

- **Server:** Rust, headless, autoritativ, ohne externe Crates (`server/`)
- **Client:** Godot 4.8, Compatibility-Renderer, macOS, Windows und Linux (`client/`)

## Screenshots

| | |
|---|---|
| ![Doppeldecker über dem Strand](docs/screenshots/kueste-flugzeug.png)<br>Küste: Anflug vom Träger | ![Panzer am Strandkopf](docs/screenshots/kueste-panzer.png)<br>Küste: Panzer am Strandkopf |
| ![Hubschrauber über Dorf und Fluss](docs/screenshots/flusstal.png)<br>Flusstal | ![Flugzeuge auf der Startbahn](docs/screenshots/flugplatz.png)<br>Flugplatz |
| ![Blick aus einer Ruine auf den Platz](docs/screenshots/stadt.png)<br>Stadt | ![Schlucht vor dem Talposten](docs/screenshots/silo.png)<br>Silo |

## Downloads und Updates

Unter [Releases](https://github.com/zigapeda/CoastZero/releases) das Client-Archiv für
macOS (Universal), Windows x64 oder Linux x64 herunterladen und vollständig entpacken.
Alle Release-Clients können ein Spiel hosten. Für den Dedicated-Betrieb gibt es Server-Archive
für macOS und Linux (x64 und ARM64) sowie Windows x64. Für einen Raspberry Pi ist ein 64-Bit-Linux erforderlich.
Windows und Linux erscheinen zuerst. Sobald der macOS-Build fertig ist, werden seine Archive
demselben Release hinzugefügt.

Die Lobby prüft bei jedem Start einer veröffentlichten Version das neueste stabile
GitHub-Release. **Update suchen** wiederholt die Prüfung. Das Spiel lädt immer das vollständige
Client-Archiv für das eigene System und ersetzt damit Programm und Spieldaten.
Das LAN-Spiel funktioniert auch offline. Für den Start ohne Updatesuche `-- --no-update` an die
ausführbare Datei anhängen.
Der Updater vergleicht die SHA-256-Prüfsumme mit den GitHub-Metadaten und entpackt das Archiv im Installationsordner oder neben der macOS-App.
**Aktualisieren und neu starten** beendet den Client, tauscht die Spieldateien und startet die neue
Version. Bestätigt sie ihren Start nicht, wird die bisherige Version wiederhergestellt.
Die Sicherung eines erfolgreichen Updates liegt im versteckten Ordner `.coastzero-update-…/backup`.
Bei einem schreibgeschützten Installationsordner kann das Archiv weiterhin manuell geladen werden.
Dedicated Server separat aktualisieren.

## Spielen

### Im Client hosten oder beitreten

- **Hosten:** Mapreihenfolge zusammenstellen und Modus wählen (siehe unten), dann **Server starten & beitreten** anklicken. Der Server lauscht
  auf UDP 47800. Kehrt der Host ins Menü zurück oder beendet das Spiel, endet die Sitzung für alle.
- **LAN:** Einen gefundenen Server auswählen und **Auswahl beitreten** anklicken oder den Eintrag
  doppelklicken. Die Suche läuft im lokalen IPv4-Netz auf UDP 47800. Für Dedicated Server auf einem
  anderen Port lässt sich der Suchport ändern.
- **Direkt beitreten:** Eine IP oder einen Hostnamen eingeben, bei Bedarf mit Port, etwa
  `spielserver.local:47900`, und **Beitreten** anklicken.

### Dedicated Server starten (Mac)

```sh
# Im Projektverzeichnis ausführen
tools/start-server.sh
```

Der Server nennt die Adresse für die Gäste, z. B. `Gäste verbinden sich mit: 192.168.1.20:47800`.
Er läuft, bis du Ctrl+C drückst. Dann auf demselben Mac den Client öffnen und `127.0.0.1` eingeben:

```sh
open "build/macos/Coast Zero.app"
```

Unter Windows: `tools\start-server.bat` doppelklicken, danach `tools\start-client.bat`. Beide erwarten
den gebauten Server in `build\server\` und Godot 4.8 in `.tools\godot\`.

### Map und Modus wählen

Der Server fragt beim Start nach Mapreihenfolge und Modus. Mit `--map` und `--mode ordered|free`
entfallen die Fragen. Die Clients übernehmen alles automatisch.

**Mapreihenfolge:** Jede Map lässt sich in beide Richtungen spielen. In der Gegenrichtung starten die Menschen
auf der anderen Seite, und die Ziele kommen in umgekehrter Folge. Im Hostmenü fügt **+ Map** eine Map an,
die Pfeile sortieren. Je Map gibt es zwei Einstellungen:

- **Start:** die Seite, auf der die Menschen beginnen.
- **Beide Seiten:** Danach folgt eine Runde auf derselben Map von der anderen Seite.

Nach jeder Runde geht es mit dem nächsten Eintrag weiter, egal ob gewonnen oder verloren, nach dem letzten wieder
von vorn. Für den Dedicated Server steht dieselbe Liste in `--map`, mit den Zusätzen `front` oder `back` (Startseite) und
`both` oder `once` (beide Richtungen oder nur eine). Ohne Zusatz gilt `front:both`:

```sh
tools/start-server.sh --map coast:back,flusstal:once,flugplatz:back:once
```

| Map | `front` | `back` |
|---|---|---|
| `coast` | Flugzeugträger | Festland (rote Basis hinter den Bunkern) |
| `flusstal`, `flugplatz` | Südwestbasis | Nordostbasis |
| `silo` | Tal | Silokammer hinter dem Leitstand |
| `stadt` | Stützpunkt Süd | Stützpunkt Nord |
| `insel` | Landungsstrand (blaue Basis am Vulkan) | Nordplateau (rotes Hauptquartier) |

`free` geht nur, wenn jede Map der Reihenfolge diesen Modus erlaubt.

| Modus | Regeln |
|---|---|
| `ordered` | Ziele nacheinander. Die Verteidiger können das vorderste gehaltene Ziel zurückerobern. |
| `free` | Alle Ziele gleichzeitig offen. Gegenangriffe richten sich zuerst gegen das zuletzt eingenommene Ziel. |

| Map | Ziele |
|---|---|
| `coast` | A Strandkopf → B Westbunker → C Ostbunker |
| `flusstal` | A Dorf → B Steinbrücke → C Burgruine → D Waldlager → E Depot. Der Fluss ist nur über drei Brücken passierbar. Je eine Flak steht am Waldlager und am Depot |
| `flugplatz` | A Flakstellung → D Lager → B Rollfeld → C Höhenposten. Je ein Hubschrauber steht am blauen und am roten Heliport. Die zwei Flugzeuge am Südende der Landebahn sind erst nach Einnahme von B nutzbar |
| `silo` | A Talposten → B Nordkehre → C Antennenfeld → D Bunkertor → E Leitstand. Der Weg führt in einer Spirale um ein Felsmassiv hinauf; graue Steilhänge sind nicht begehbar. Nur `ordered` |
| `stadt` | Stützpunkte im Süden (Spieler) und Norden (Verteidiger), dazwischen von West nach Ost A Markthalle → B Platz → C Kirche. Häuserkampf in Ruinen mit bis zu fünf begehbaren Etagen, ohne Fahrzeuge. An jedem Einnahmepunkt steht eine MG-Stellung |
| `insel` | A Vulkangipfel → B Flugfeld Süd → C Motoyama → D Steinbruch → E Reservefeld. Diagonale Insel im Meer: im Südwesten der Vulkan mit Krater, im Nordosten das Plateau mit Bunkerketten und Schützengräben. Zwei Landungsboote liegen vor dem Strand und laufen am Ufer auf. Das Flugzeug am Flugfeld Süd ist nach B nutzbar, das an Flugfeld Mitte nach C |

**Stadt ändern:** `tools/make_stadt.gd` anpassen, dann `godot --headless --path client --script ../tools/make_stadt.gd`
und den Server neu bauen. Bilder ohne Server macht `client/tests/map_shots.gd` (Aufruf steht in der Datei).
**Trichter:** `crater x z radius tiefe` drückt eine runde Mulde mit aufgeworfenem Rand ins Gelände; man kann hineinlaufen.

**Etagen:** `solid`-Quader haben Ober- und Unterseite; man kann auf, unter und über ihnen stehen. Stufen bis 45 cm
gehen ohne Sprung. Maps mit `solid` haben keine Fahrzeuge außer der MG-Stellung (Typ 7), Stürze richten keinen Schaden an.
**Flusstal oder Flugplatz ändern:** Werte in `tools/make_flusstal.py` bzw. `tools/make_flugplatz.py` anpassen
(`CELL_M` ist der Maßstab), dann etwa `python tools/make_flugplatz.py vorschau.png` und den Server neu bauen.
**MG und Flak setzen:** `tools/emplace.py` sucht für `make_flusstal.py` und `make_flugplatz.py` den nächsten freien, ebenen Platz am Wunschort.
**Insel ändern:** genauso mit `tools/make_insel.py`. Das Skript prüft beim Erzeugen, dass Nachschubpunkte, Fahrzeuge und MG-Stellungen an Land und frei stehen.

**Küste:** Die Angreifer starten auf dem Flugzeugträger. Auf dem Flugdeck stehen ein Flugzeug und ein
Hubschrauber, an den Seiten liegen zwei Landungsboote. Sobald ein Startplatz frei ist, kann dort nach
  18 bis 25 Sekunden ein Ersatzfahrzeug erscheinen. Der Träger bleibt fest verankert; der Kreuzer daneben
läuft vorn spitz zu und lässt sich steuern (siehe unten).
Zwei Aufgänge führen vom Strand zu den begehbaren Bunkern. Hinter ihnen liegt der gegnerische
Nachschubstützpunkt außerhalb der Einnahmeziele. Festgeschütze und Flak auf Schiffen und an Bunkern
lassen sich mit E besetzen, mit der Maus richten und per Linksklick abfeuern.
Die Bediener stationärer Geschütze stehen offen an der Lafette und können direkt getroffen werden.

**Küste ändern:** `tools/make_coast.mjs` bearbeiten, `node tools/make_coast.mjs` ausführen und den Server neu bauen.

**Silo ändern:** `tools/make_silo.mjs` bearbeiten, `node tools/make_silo.mjs` ausführen und den Server neu bauen.

**Titelmusik:** `client/sounds/title.ogg`, erzeugt mit Suno. Sie läuft im Hauptmenü, die Lautstärke steht dort unter **Musik**.

**Hintergrundbild im Hauptmenü:** `client/images/menu.jpg`, erzeugt mit Nano Banana.

**Sounds ändern:** Die übrigen Aufnahmen in `client/sounds/` stammen von ElevenLabs. Zum Neuerzeugen
`.env.example` als `.env` kopieren, dort den API-Schlüssel eintragen (die Datei bleibt lokal),
die Beschreibung in `tools/make_sounds.py` anpassen und zum Beispiel
`python tools/make_sounds.py --force rifle` ausführen. Das kostet Credits und braucht `numpy`.
**Eigene Map:** Textdatei nach `client/level/` legen und in `MAPS` in `server/src/level.rs`
sowie `TITLES` und `SIDES` in `client/scripts/level_data.gd` eintragen. Für die Gegenrichtung braucht sie eigene Zeilen
`rev spawn` (am letzten Ziel) und je Ziel `rev botspawn`. Zeilen mit `fwd` oder `rev` davor, etwa `rev vehicle …`,
gelten nur in dieser Richtung, alle anderen in beiden. Die Zielnummern zählen immer wie in den `obj`-Zeilen.
`spawn`-Zeilen mit einem Namen am Ende bilden eine zweite, eigens wählbare Basis.

### Clients lokal weitergeben

| System | Datei weitergeben (USB, AirDrop, Netzfreigabe) | Start |
|---|---|---|
| macOS | `build/macos/CoastZero.zip` | entpacken, `Coast Zero.app` öffnen |
| Windows | `build/CoastZero-Windows.zip` | **ganz** entpacken (`.exe` und `.pck` zusammen), `.exe` starten |

| Linux x64 | `build/CoastZero-Linux.tar.gz` | entpacken und `./CoastZero.x86_64` starten |

Die Builds sind nicht mit einem Entwicklerzertifikat signiert:

- **macOS:** Beim ersten Start blockiert Gatekeeper. Systemeinstellungen → Datenschutz & Sicherheit →
  „Trotzdem öffnen“ (oder `xattr -dr com.apple.quarantine "Coast Zero.app"`). Fragt macOS nach dem
  Zugriff auf das lokale Netzwerk, **erlauben**.
- **Windows:** SmartScreen → „Weitere Informationen“ → „Trotzdem ausführen“.
- **Firewall am Host:** Ist die macOS-Firewall an, eingehende Verbindungen für `coastzero-server` erlauben
  (UDP 47800).

Alle müssen denselben Stand verwenden; der Client lehnt ein abweichendes Level mit einer Meldung ab.

### Steuerung

| Taste | Wirkung |
|---|---|
| WASD, Shift | laufen, sprinten |
| Leertaste, Strg halten | springen (auch durch offene Fenster), ducken (halbes Tempo) |
| C | hinlegen und wieder aufstehen; auch Leertaste, Strg oder Shift lassen aufstehen. Im Liegen kriecht man (25 % Gehtempo), ist schwerer zu treffen und schießt ruhiger. |
| Maus, linke Taste | umsehen, schießen |
| rechte Taste | halten zum präziseren Zielen über Kimme und Korn (leichter Zoom, 55 % Gehtempo). Der Karabiner hat ein Zielfernrohr mit kleinem Zoom. Mit dem Scharfschützengewehr geht es nur ganz langsam voran (25 % Gehtempo), das Bild wackelt dabei, und Springen ist gesperrt. |
| E | ein-/aussteigen (in der Luft: mit dem Fallschirm abspringen, WASD lenkt); neben einer liegenden Waffe: aufheben |
| 1 / 2 / 3 / 4 oder Mausrad | Hauptwaffe / Pistole / Ausrüstung 1 / Ausrüstung 2 |
| Leertaste halten (am Boden) | aufgeben und Einstiegspunkt wählen |
| F oder Q | Sanitäter: Teamheilung im Umkreis von 9 m |
| R | nachladen |
| F1 / F2 / F3 / F4 | Schütze / Scharfschütze / Sanitäter / Mechaniker (am Sammelpunkt sofort, sonst beim Wiedereinstieg) |
| M | Übersichtskarte öffnen und schließen |
| Tab | Teamliste |
| Enter | nach Rundenende neue Runde |
| Esc | Menü |
| F11 oder Alt+Enter | Vollbild an/aus |

### Grafik

Anzeige und Auflösung stehen im Startmenü und im Esc-Menü und werden gespeichert. Im Fenster ist die
Auflösung die Fenstergröße. Im Vollbild bleibt die Desktop-Auflösung; eine kleinere Auflösung rechnet dann
nur die 3D-Ansicht gröber (mehr Bilder pro Sekunde), Text und Anzeigen bleiben scharf.

### Klassen

| Klasse | Hauptwaffe | Taste 3 | Taste 4 |
|---|---|---|---|
| Schütze | Sturmgewehr | Splittergranate (2) | Munitionskiste (1): füllt Magazine, Ersatzmunition und Ausrüstung im Umkreis von 4 m |
| Scharfschütze | Gewehr mit Zielfernrohr | Claymore (2): zündet, wenn ein Gegner näher als 2,6 m kommt | Bewegungssensor (1): zeigt Gegner im Umkreis von 32 m durch Wände |
| Sanitäter | Maschinenpistole | Defibrillator: belebt Gefallene ohne Nachschubkosten | Rauchgranate (2): nimmt Bots die Sicht, raucht erst am Boden |
| Mechaniker | Karabiner mit kleinem Zielfernrohr | Schweißgerät: Schießen halten repariert 8 % je Sekunde | Panzerfaust (2) |

**Munition:** Zur Hauptwaffe gibt es vier Ersatzmagazine, zur Pistole drei. Ist alles verschossen, hilft nur
eine Munitionskiste, der Wiedereinstieg oder eine andere Waffe: Wer zu Fuß fällt, lässt seine Hauptwaffe mit
den restlichen Patronen liegen, 60 Sekunden lang. Mit E tauscht man die eigene Hauptwaffe dagegen; die
Klasse und ihre Ausrüstung bleiben. Bots laden unbegrenzt nach und heben nichts auf.

Jede Waffe hat eine Entfernung, auf die sie vollen Schaden macht; davor und dahinter ist es weniger. Die Anzeige über
der Munition nennt sie:

| Waffe | voller Schaden | Rückstoß | Durchschlag |
|---|---|---|---|
| Maschinenpistole | bis 18 m | gering, unruhig | – |
| Pistole | bis 15 m | hoch | – |
| Sturmgewehr | 10–55 m | mittel | 35 % |
| Karabiner | 35–90 m | sehr gering | 40 % |
| Scharfschützengewehr | bis 220 m | sehr hoch | 60 % |

Der Rückstoß hebt den Lauf wirklich: mit der Maus gegenhalten, ducken (−25 %) oder hinlegen (−50 %). Durchschlag ist
der Schaden, der bei der nächsten Person dahinter noch ankommt (höchstens drei Personen); Wände und Fahrzeuge halten jede Kugel auf.

Alle tragen eine Pistole. Verbrauchte Ausrüstung füllt sich nach 25 bis 40 s je Stück von selbst auf.
Mit gezogenem Schweißgerät zeigen Balken den Zustand der Fahrzeuge in der Nähe. Ab 50 % Schaden
raucht ein Fahrzeug, unter 25 % Zustand brennt es sichtbar; Schaden entsteht dadurch nicht.

Plätze (in der Reihenfolge des Einsteigens):

| Fahrzeug | Plätze | Insassen |
|---|---|---|
| Boot | 8 | Fahrer ohne Waffe, Schütze am Buggeschütz, 6 Mitfahrer mit eigenen Waffen; alle treffbar |
| Panzer | 3 | Fahrer mit Kanone und Turm-MG, 2 Mitfahrer ohne Schussmöglichkeit; unsichtbar und geschützt |
| Hubschrauber | 3 | Pilot mit Bordgeschütz, 2 Mitfahrer mit eigenen Waffen; alle treffbar |
| Flugzeug | 1 | Pilot mit Bordgeschütz; treffbar |
| Kreuzer | 1 | Kapitän mit beiden Geschütztürmen; das Deck bleibt begehbar |

Zerstörte Panzer, Boote, Hubschrauber und Flugzeuge bleiben 10 s als Wrack: Aus der Luft stürzen sie ab, im Wasser gehen sie unter.
Bordwände halten Kugeln ab. Explosionen treffen Insassen offener Fahrzeuge mit halber Wirkung.

Fahrzeuge: **Boot** und **Panzer** W/S fahren, A/D lenken; im Panzer feuert
die linke Maustaste die Kanone und die rechte das Turm-MG gegen Fußtruppen. Panzer fahren Bäume um; der Stamm bleibt liegen,
hält aber nichts mehr auf, und zur neuen Runde stehen alle wieder. **Hubschrauber** WASD fliegen,
Leertaste steigen, C sinken. **Flugzeug** W halten (hebt am Ende der Anlaufstrecke selbst ab),
dann mit der Maus lenken wie mit einem Steuerknüppel (zurückziehen steigt, vorschieben sinkt), S langsamer, die rechte Maustaste klinkt eine Bombe aus (5 je Flugzeug, eine alle 4 s, ab 6 m Höhe); landen kann es nicht, mit E springt man ab.
**Kreuzer** (Küste, Insel): Am Steuerstand vor der Brücke mit E das Kommando übernehmen. W/S verstellen die Fahrt, sie bleibt
nach dem Loslassen eingestellt (bis 7 m/s voraus, 2,5 m/s zurück), A/D legen das Ruder. Beide Türme drehen gemeinsam auf den Punkt
im Fadenkreuz, jeder in seinem Schwenkbereich; ein Linksklick feuert die Salve, sobald beide ausgerichtet sind.
Danach laden die Türme 6 s nach. Wer an Deck steht, fährt mit, ebenso die Einstiegspunkte an Bord.
Wird der Kreuzer versenkt, erscheint er später wieder an seinem Liegeplatz.
**MG-Stellung** (alle Maps, meist an den Zielen) mit E bemannen, Maus zielen, Schießen halten; ab mittlerer Schwierigkeit setzen sich auch Bots daran.
**Flak** (Flugplatz) mit E bemannen, Maus richten, Schießen halten. Unbemannte Geschütze bedient ein
danebenstehender Bot und schießt damit auf fliegende Flugzeuge und Hubschrauber; ohne ihn schweigen sie.

### Regeln

- Ein Ziel wird eingenommen, solange mehr Menschen als Bots im Kreis stehen. Eine Person braucht 12 s.
- Auf jeden Menschen kommen 3 Bots (höchstens 48). Kommt jemand dazu oder geht, ändert sich die Zahl mit. Hostmenü und `--bots-per-player` ändern das Verhältnis.
- Bots haben dieselben Klassen und dieselbe Ausrüstung wie ihr: Schützen werfen Granaten und stellen Munitionskisten auf, Scharfschützen legen Claymores und Sensoren, Sanitäter heilen, beleben Gefallene wieder und werfen Rauch, Mechaniker reparieren Fahrzeuge und schießen mit der Panzerfaust. Abgelegte Geräte der Bots tragen eine rote Marke.
- Gefallene Bots kommen frühestens nach 12 s zurück; bis dahin kann ein Bot-Sanitäter sie wiederbeleben.
- Schwierigkeit: Übung (kein Schaden), Normal, Schwer, Extrem. Sie bestimmt Reaktion, Treffsicherheit, Schaden und wie oft Bots Ausrüstung einsetzen und wie viele Geräte sie gleichzeitig im Spiel haben (zusammen 12, 18, 26 oder 32).
- Ein Teil der Bots patrouilliert, greift gehaltene Ziele an oder besetzt Panzer, Hubschrauber und verfügbare Bunkergeschütze. Im Übungsmodus (`--difficulty 0`) bleiben Gegenangriffe und Bot-Fahrzeuge aus.
- Bei einem Gegenangriff sinkt der Haltebalken, solange die Bots im Zielkreis in der Überzahl sind. Geht ein Ziel verloren, fällt auch sein Einstiegspunkt weg.
- In der Leiste oben ist Blau euer Anteil und Rot der des Gegners; bei einem Gegenangriff pulsiert das Ziel rot.
- In tiefem Wasser schwimmt man: langsamer, ohne Waffen. Bots und Panzer meiden es.
- Waffen wirken auf Fahrzeuge je nach Art verschieden. Orange Zahlen zeigen den Schaden, „prallt ab“ heißt: falsche Waffe.

  | Waffe | Soldaten | Fahrzeuge |
  |---|---|---|
  | Handwaffen, MGs | hoch | wenig, Panzer gar nicht |
  | Splittergranate | hoch | mittel |
  | Panzerfaust, Panzerkanone, Festgeschütz | nur nah am Einschlag | sehr hoch |
  | Flak | mittel | hoch gegen Flugzeug und Hubschrauber, sonst wenig |

- Kopftreffer richten den 1,6-fachen Schaden an und erscheinen als gelbe Zahl mit „Kopf“.
- Wer ausfällt, bleibt 20 s am Boden und kann vom Sanitäter wiederbelebt werden. Leertaste halten gibt
  vorher auf. Danach öffnet sich die Karte: nach 6 s steigt man am gewählten Punkt ein, in der Basis oder an
  einem eroberten Ziel (anklicken oder Zahlentaste). An der Küste ist beim Angriff vom Meer auch das
  Kriegsschiff wählbar (Taste 2), eroberte Ziele beginnen dann bei 3, sonst bei 2; zum Rundenstart kommen je zwei Spieler auf den Träger und einer aufs Kriegsschiff. Ohne Nachschub hilft nur noch der Sanitäter.
- Wiedereinstiege kosten gemeinsamen Nachschub (30, +10 je weiterer Person). Niederlage, wenn er
  aufgebraucht ist und niemand mehr steht, oder nach 20 Minuten.
- Bots rücken nur nach, solange niemand nahe am Ziel ist. Wer im Umkreis des Sammelpunkts nicht
  schießt, wird dort nicht beachtet.
- Nach Rundenende startet Enter (oder nach 30 s automatisch) die nächste Runde der Mapreihenfolge.

### Serveroptionen

```sh
tools/start-server.sh --difficulty 0          # Bots richten keinen Schaden an (zum Ausprobieren)
tools/start-server.sh --difficulty 2          # schwer; 3 = extrem
tools/start-server.sh --bots-per-player 5     # Bots je Mensch (Standard 3)
tools/start-server.sh --bots 30               # feste Botzahl, egal wie viele mitspielen
tools/start-server.sh --max-players 16 --tickets 60 --time-limit 1800
build/server/coastzero-server --help
```

## Bauen

Einmalig:

```sh
brew install rustup && rustup default stable   # falls Rust fehlt
tools/setup.sh                                 # Godot 4.8 + Export-Vorlagen nach .tools/ (ca. 1,4 GB)
```

Danach:

```sh
tools/build.sh      # Server + Clients für macOS, Windows und Linux nach build/
```

Ein lokaler Build enthält den Host-Server für die Architektur des Build-Rechners. Für
plattformübergreifende Release-Pakete liefert die CI die nativen Server für Windows und
Linux x64 sowie macOS Universal. Beim Start aus dem Quellprojekt verwendet der Client
einen vorhandenen lokalen Cargo-Build des Servers.

Aus dem Projekt starten, ohne Export:

```sh
.tools/godot/Godot.app/Contents/MacOS/Godot --path client
```

## Prüfen und messen

```sh
cargo test --manifest-path server/Cargo.toml   # Regeln und UDP-Integration
tools/e2e.sh                                   # echte Godot-Clients gegen echten Server
tools/measure.sh 60                            # Server unter Last
tools/measure_client.sh                        # Bildzeiten im Fenster bei 64 Figuren
```

Ergebnisse, Messwerte und offene Punkte: [docs/REPORT.md](docs/REPORT.md).
Protokoll zwischen Client und Server: [docs/PROTOCOL.md](docs/PROTOCOL.md).

## GitHub Actions

Pushes auf `main` und Pull Requests starten die Rust-Tests. Unter **Actions → Coast Zero → Run workflow**
lassen sich alle Builds ohne Veröffentlichung testen. Die Actions-Artefakte bleiben einen Tag verfügbar.

Für ein Release den gewünschten Commit auf GitHub bereitstellen und mit einer neuen,
aufsteigenden Versionsnummer im Format `vMAJOR.MINOR.PATCH` markieren, zum Beispiel:

```sh
git tag v0.1.0
git push origin v0.1.0
```

Der Tag-Push startet Tests, die Client-Builds und drei Server-Builds (Windows x64, Linux x64
und arm64), alles ohne macOS-Runner. Erst wenn alle erfolgreich sind, veröffentlicht der Workflow
die Archive. Danach startet er **macOS server**, der die
macOS-Server nachreicht. Dieser Lauf ist optional: Ohne freien macOS-Runner bricht er nach etwa
einer Minute ab, das Release bleibt gültig. Er lässt sich unter Actions für den Tag erneut starten.
Selbst kompilieren: `cargo build --release --manifest-path server/Cargo.toml`.

Schreibrechte haben nur der Release-Job und der Workflow **macOS server**. Da die Clients Spielskripte
aus Releases laden, den Zugriff auf Tags und Veröffentlichungen auf vertrauenswürdige
Personen begrenzen. Die Prüfsumme ist keine unabhängige Signatur.

## Lizenz

Copyright © 2026 Coast Zero contributors. Code, Maps und Modelle stehen unter der
[GNU General Public License, Version 3](LICENSE). Ausgenommen sind die Dateien in `client/sounds/`:
Für die mit ElevenLabs erzeugten Sounds gelten die Nutzungsbedingungen von ElevenLabs, für die mit Suno
erzeugte Titelmusik (`title.ogg`) die von Suno.

Die Client-Pakete enthalten im Ordner `licenses/` die MIT-Lizenz von Godot,
die Hinweise zu den von Godot eingebundenen Drittkomponenten und die
Namensnennung für das Godot-Symbol im Startbild. Die Dateien stehen auch
im Quellbaum unter [client/licenses/](client/licenses/NOTICE.txt) und sind
in der Lobby über **Lizenzen** lesbar. Für den mitgelieferten Server kommen
die Hinweise der Rust-Standardbibliothek aus der beim Build verwendeten
Toolchain hinzu. Sie liegen auch den separaten Server-Archiven bei.
