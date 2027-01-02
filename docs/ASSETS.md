# Herkunft der Assets

Stand: 02.01.2027. Grundlage für eine mögliche Veröffentlichung auf Steam. Erfasst ist, was mit dem Spiel ausgeliefert wird.
Neue Assets bitte gleich hier eintragen. Lizenzhinweise für Spieler stehen in `client/licenses/NOTICE.txt`.

**Quelle der Angaben:** *Datei* = aus der Datei oder dem Repository belegt, *Angabe* = von den Beteiligten genannt.

## Klänge und Musik

| Asset | Werkzeug | Lizenz, Rechte | Beleg |
|---|---|---|---|
| `client/sounds/*.wav` außer `plane.wav` | MOSS-SoundEffect v2.0 (KI, lokal), danach geschnitten und gemischt | Modell unter Apache 2.0 | Datei: `tools/soundmodell/coastzero.py` |
| `client/sounds/plane.wav` | berechnet, ohne KI-Klangmodell | eigenes Werk | Datei: `tools/soundmodell/flugmotor.py` |
| kurze Signaltöne (Treffer, Heilung) | im Spielcode berechnet | eigenes Werk | Datei: `client/scripts/sound.gd` |
| `client/sounds/title.ogg` | Suno (KI), erstellt am 22.12.2026 | mit Pro-Abo erstellt; laut Suno gehört das Lied damit dem Ersteller und darf kommerziell genutzt werden | Datum: Datei; Abo: Angabe |

ElevenLabs: seit Commit `8bd8dda` nicht mehr im Spiel. Bis einschließlich v0.39.0 enthielten Releases Klänge von dort.

## Modelle

| Asset | Werkzeug | Lizenz, Rechte | Beleg |
|---|---|---|---|
| `client/models/figuren`, `client/models/waffen` samt `teile` | in Blender gebaut, mit Unterstützung durch Claude | eigenes Werk, GPL-3.0 | Export aus Blender: Datei; Eigenbau: Angabe |
| `client/models/waffen`: StG 44, M16A1, AK-47, Karabiner 98k, M40, MP 40, M3, M1 Carbine, XM177, Pistole, Raketenwerfer, Rakete | in Blender per Skript gebaut, geschrieben mit Claude; Oberflächen mit `tools/detail_weapons.py` | eigenes Werk, GPL-3.0 | Datei: `tools/blender/waffen.py` |
| `client/models/fahrzeuge/jaeger.glb` | in Blender per Skript gebaut, geschrieben mit Claude | eigenes Werk, GPL-3.0 | Datei: `tools/make_fighter.py`, Flächen zusammengefasst mit `tools/merge_surfaces.py` |
| `client/models/fahrzeuge/` (alle übrigen `.glb`) | in Blender per Skript gebaut, geschrieben mit Claude | eigenes Werk, GPL-3.0 | Dateien: `tools/blender/` |
| `client/models/kulisse/*.glb` | in Blender per Skript gebaut, geschrieben mit Claude | eigenes Werk, GPL-3.0 | Dateien: `tools/blender/kulisse.py`, `bauten.py`, `pflanzen.py` |
| Fahrzeuge, Schiffe, Gebäude, Pflanzen, Schränke | entstehen im Spielcode | eigenes Werk, GPL-3.0 | Datei: `client/scripts` |

Bis v0.35.0 waren Modelle von Tripo (KI) im Spiel, seit v0.36.0 sind sie ersetzt.

## Texturen

| Asset | Werkzeug | Lizenz, Rechte | Beleg |
|---|---|---|---|
| `jute.png`; in `blocks.png` Busch, Rinde, Deck, Wellblech, Platten; in `blocks_fein.webp` zusätzlich 19 feine Kacheln, seit 02.01.2027 auch Asphalt, Putz, Dach, Holz, Metall, Stoff, Sandsack, Rinde, Laub und Busch | Codex mit ChatGPT Pro (KI), mit `tools/make_textures.py` zusammengesetzt | Bedingungen von OpenAI | Datei: `tools/make_textures.py` |
| Asphalt, Beton, Dach, Erde, Fels, Gras, Holz, Laub, Metall, Putz, Sand, Sandsack in `blocks.png` | Gemini, kostenloser Tarif (KI von Google) | Bedingungen von Google | Google-KI: Datei (C2PA-Nachweis in den Vorlagen); Gemini: Angabe |
| Stoff in beiden Bögen | Codex mit ChatGPT Pro (KI) | Bedingungen von OpenAI | Angabe |
| `wasser.png` | berechnet | eigenes Werk | Datei: `tools/make_water.py` |
| Materialien der Waffen (`*_farbe.jpg`) | Codex mit ChatGPT Pro (KI), mit `tools/detail_weapons.py` aufgetragen | Bedingungen von OpenAI | Datei: `tools/detail_weapons.py` |
| Farben der Figuren (`figuren/*_farbe.png`) | gehören zu den Blender-Modellen | eigenes Werk | Angabe |

## Bilder

| Asset | Werkzeug | Lizenz, Rechte | Beleg |
|---|---|---|---|
| `menu.jpg`, `logo.png` | Gemini, kostenloser Tarif (KI von Google); `menu.jpg` ist der Hintergrund des Startbilds, mit Real-ESRGAN vergrößert | Bedingungen von Google | Google-KI: Datei (C2PA-Nachweis in den Vorlagen); Gemini: Angabe |
| `boot-splash.png` | Hintergrund und Logo mit Gemini, kostenloser Tarif (KI von Google); mit Real-ESRGAN (KI, lokal, BSD-3) auf 4K vergrößert, zusammengesetzt mit `tools/make_splash.py`, dazu das Symbol der Godot Engine | Bedingungen von Google; Godot-Symbol CC BY 4.0, Andrea Calabró | Datei: `tools/make_splash.py`, `NOTICE.txt`; Gemini: Angabe |
| `coast-zero-icon.png`, `.ico` | das Logo ohne Schrift (Gemini, kostenloser Tarif) auf sandfarbener Kachel | Bedingungen von Google | Google-KI: Datei (C2PA-Nachweis in der Vorlage); Gemini: Angabe |

Schriften werden nicht eigens mitgeliefert, das Spiel nutzt die eingebaute der Godot Engine.

## Programm

| Teil | Lizenz |
|---|---|
| Spielcode und Karten | GPL-3.0 (`LICENSE`) |
| Godot Engine 4.8 | MIT |
| Rust-Standardbibliothek | MIT oder Apache 2.0 |

Beim Programmieren halfen KI-Werkzeuge (Claude, Codex).

## Offen

- [ ] Gemini (Menübild, Startbild, Logo, Programmsymbol, Kacheln): kommerzielle Nutzung beim kostenlosen Tarif in den Bedingungen nachlesen
- [ ] Suno: Nachweis des Pro-Abos vom Dezember 2026 (Rechnung) aufbewahren
- [ ] GPL und Steam klären, siehe unten
- [ ] Vor der Einreichung den Fragebogen und die Bedingungen aller Anbieter noch einmal im Original lesen

## Steam

**KI-Angaben:** Im Fragebogen zum Inhalt muss stehen, welche mit KI erzeugten Inhalte Spieler zu sehen oder zu hören bekommen.
Das gilt auch für Shopseite und Werbung. Bei uns fällt alles unter „vorab erzeugt“, im laufenden Spiel erzeugt keine KI etwas.
Reine Hilfe beim Entwickeln steht seit Januar 2026 nicht mehr im Mittelpunkt der Frage.
Quelle ist Berichterstattung, nicht der Fragebogen selbst:
[PC Gamer](https://www.pcgamer.com/software/ai/steam-updates-ai-disclosure-form-to-specify-that-its-focused-on-ai-generated-content-that-is-consumed-by-players-not-efficiency-tools-used-behind-the-scenes/)

**Entwurf für die Angabe** (vor der Einreichung prüfen):
> Some assets were created with generative AI tools during development and then edited by us: sound effects, title music,
> textures, and menu artwork. No content is generated by AI while the game is running.

**GPL:** Valve nennt die GPL als bekanntestes Beispiel für Lizenzen, die sich nicht mit dem Steamworks SDK vertragen
([Steamworks](https://partner.steamgames.com/doc/sdk/uploading/distributing_opensource)). Das SDK braucht man zum Beispiel für Erfolge und Freundeslisten.
Mögliche Wege: ohne SDK veröffentlichen, oder alle, die Code beigetragen haben, erlauben Steam zusätzlich. Das ist keine Rechtsberatung.

**Musik:** [Suno zu den Rechten an Liedern](https://help.suno.com/en/articles/2416769)
