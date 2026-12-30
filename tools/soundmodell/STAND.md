# Stand der neuen Soundeffekte (30.12.2026)

Ziel: alle ElevenLabs-Sounds in `client/sounds` durch eigene aus dem lokalen Modell ersetzen. **Im Spiel ist noch nichts ausgetauscht.**

## Weitermachen

```bash
python tools/soundmodell/einrichten.py --rate 8          # nur einmal je PC
PY=~/KI/moss-soundeffect/venv/bin/python                 # Windows siehe README.md
$PY tools/soundmodell/coastzero.py stand                 # was fehlt
$PY tools/soundmodell/coastzero.py erzeugen              # rund 30 Minuten, abbrechen und fortsetzen geht
$PY tools/soundmodell/coastzero.py seite
$PY tools/soundmodell/hoerprobe.py tools/soundmodell/arbeit
```

`seite` geht auch sofort: Rauchgranate, Defibrillator, Landung, Sprung ins Wasser, Schweißen, Boot, Hubschrauber, Flugzeug
und die Schritte auf Beton, Gras und Erde sind schon erzeugt, aber noch nicht angehört.
Auswahl und Kommentare stehen in `arbeit/auswahl.json`. Einträge, die auf `_w` enden, gehören zur nächsten Runde.

## Fertig ausgewählt (`gewaehlt/`, Dateiname = Sound im Spiel)

Gewehr, Scharfschützengewehr, Maschinenpistole, Karabiner, Pistole, Fahrzeug-MG, Panzerkanone, Flak, platzende Flakgranate,
Kreuzergeschütz (`naval`), beide Explosionen, Panzermotor, Glas, Gerät ablegen und ein Schritt auf Beton (`concrete1`).
Neu im Spiel wären die Schalldämpfer `rifle_quiet` und `pistol_quiet`: Bisher spielt `client/scripts/sound.gd` dafür nur den
normalen Schuss leiser und höher ab.

## Noch einmal neu, nach Kommentar

| Sound | Kommentar | Rezept in `coastzero.py` |
|---|---|---|
| Fahrzeug explodiert | Klang besser, aber die Trümmerteile fehlen | Explosion + fallendes Metall |
| Raketenwerfer | nur die Fassung, bei der man die Rakete wegfliegen hört, passt; sonst klingt es nach Explosion | neue Beschreibung |
| Wand | Neu 2 gut, fängt direkt an, mehr Trümmer | Neu 2 + Geröll |
| Gebäude | erst Aufbrechen beim Einschlag, dann Fall der Trümmer, dann Aufkommen am Boden | drei Aufnahmen gemischt |
| Baum | klingt nicht nach Baum: Äste müssen brechen, dann fällt der Stamm | zwei Aufnahmen gemischt |
| Nachladen | Neu 2 gut, beim Gewehr fehlt das Zurückziehen des Verschlusses, die Pistole braucht einen eigenen Sound | zwei neue Beschreibungen |
| Granate werfen | der gezogene Sicherungsstift muss hörbar sein | Stift + Wurf |

## Danach

1. Gewählte Sounds nach `client/sounds` übernehmen. Schritte liegen einzeln in `arbeit/fertig/tritt_<sound>_<Neu-Nummer>_<i>.wav`.
2. In `sound.gd` eigene Sounds für Schalldämpfer und Pistole nachladen einbauen.
3. `tools/make_sounds.py`, `tools/derive_sounds.py`, README und `client/licenses/NOTICE.txt` anpassen (MOSS-SoundEffect v2.0, Apache 2.0).
4. `arbeit/` und `gewaehlt/` löschen. Die alten ElevenLabs-Dateien bleiben im Git-Verlauf und in alten Releases.
5. Titelmusik (Suno) ist ein eigenes Thema.
