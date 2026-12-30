# Stand der neuen Soundeffekte (30.12.2026)

Ziel: alle ElevenLabs-Sounds in `client/sounds` durch eigene aus dem lokalen Modell ersetzen. **Alle sind ausgetauscht.**

## Weitermachen

```bash
python tools/soundmodell/einrichten.py --rate 8          # nur einmal je PC
PY=~/KI/moss-soundeffect/venv/bin/python                 # Windows siehe README.md
$PY tools/soundmodell/coastzero.py stand                 # was fehlt
$PY tools/soundmodell/coastzero.py erzeugen              # rund 30 Minuten, abbrechen und fortsetzen geht
$PY tools/soundmodell/coastzero.py seite
$PY tools/soundmodell/hoerprobe.py tools/soundmodell/arbeit
```

Auswahl und Kommentare stehen in `arbeit/auswahl.json`. Einträge, die auf `_w` enden, gehören zur nächsten Runde.

## Fertig ausgewählt (`gewaehlt/`, Dateiname = Sound im Spiel)

Gewehr, Scharfschützengewehr, Maschinenpistole, Karabiner, Pistole, Fahrzeug-MG, Panzerkanone, Flak, platzende Flakgranate,
Kreuzergeschütz (`naval`), beide Explosionen, Panzermotor, Glas, Gerät ablegen, Schweißen, Boot und die Schritte auf
Sand (vier), Beton, Gras, Erde, Kies, Holz, Schnee, Metall und in Pfützen (je drei), Waten (zwei), Schwimmen (drei) sowie die Landung
auf allen Böden (`land_<boden>`, neu im Spiel), Gewehr und Pistole nachladen (`reload_pistol` ist neu), Wand,
explodierendes Fahrzeug, Raketenwerfer, Rauchgranate, Sprung ins Wasser, Hubschrauber und Flugzeug (Schleifen ohne hörbare Naht geprüft). Der früher gewählte einzelne Betonschritt ist durch die neue Auswahl ersetzt.
Dazu Gebäude, Baum, Granate (Sicherungsstift) und Defibrillator.

## Eingebaut

Alle gewählten Sounds liegen in `client/sounds`, gleich wie in `gewaehlt/`. Neu in `client/scripts/sound.gd`:

- Landung je Untergrund (`land_<boden>`), eigene Schalldämpfer (`rifle_quiet`, `pistol_quiet`), Pistole nachladen (`reload_pistol`)
- Defibrillator geteilt: `charge` (Aufladen, Piepen) am Ende des Wiederbelebens, `zap` (Stoß) beim Aufstehen

Nach dem ersten Probespielen neu gewählt: Pistole (`pistole`, klang wie mit Schalldämpfer) und Kreuzergeschütz (`kreuzer`,
aus der Panzerkanone tiefer gestimmt, mit Knall und Echo). Das Scharfschützengewehr ist im Spiel 5 dB lauter.

Gebäude, Baum, Granate und Defibrillator sind in `coastzero.py` Teil für Teil gebaut (`bauen`), Hubschrauber und Flugzeug an
die früheren Sounds angelehnt (`anlehnen`).

## Danach

1. `land.wav`, der letzte von ElevenLabs, ist ersetzt: `hurt.wav` (selbst getroffen) und `ammo.wav` (Munitionsschrank).
2. `arbeit/` und `gewaehlt/` löschen, wenn im Spiel alles passt. `tools/make_sounds.py` und `tools/derive_sounds.py` sind dann überflüssig.
3. Titelmusik (Suno) ist ein eigenes Thema.

**Flugzeug, neuer Stand:** `plane.wav` ist rein berechnet (`flugmotor.py`, Fassung 12). Fassung 4 klingt nach großem Bomber und ist für einen solchen vorgemerkt.

**Aufteilung:** Motoren werden berechnet, alles andere kommt vom Modell. Nachladen wurde dreimal berechnet und klang nie echt (Besteck, Tasten).
**Offen:** eigenes Nachladen für Sturmgewehr, Scharfschützengewehr, Maschinenpistole und Karabiner aus Modell-Teilen (Magazin raus, einrasten, Ladehebel, Verschluss), je Waffe zusammengesetzt auf 2,0 / 2,6 / 1,8 / 1,9 s.
