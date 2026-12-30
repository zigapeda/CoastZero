# Soundeffekte lokal erzeugen

Ersatz für ElevenLabs, dessen Sounds nicht als einzelne Dateien in einem öffentlichen Repo liegen dürfen.
Das Modell ist [MOSS-SoundEffect v2.0](https://huggingface.co/OpenMOSS-Team/MOSS-SoundEffect-v2.0) (Apache 2.0). Es läuft auf der eigenen Grafikkarte.

Was für Coast Zero noch fehlt und wie es weitergeht, steht in [STAND.md](STAND.md).

## Einrichten

Nötig sind git, [uv](https://docs.astral.sh/uv/), rund 35 GB Platz und eine Grafikkarte mit 16 GB Speicher
(Nvidia unter Linux oder Windows, AMD nur unter Linux). Getestet ist bisher nur eine RX 9070 unter Linux.

```bash
python tools/soundmodell/einrichten.py            # erkennt Nvidia, sonst AMD; --karte nvidia|amd legt es fest
python tools/soundmodell/einrichten.py --rate 8   # Modell mit höchstens 8 MB/s laden
```

Alles landet in `~/KI/moss-soundeffect` (anders über die Umgebungsvariable `MOSS_DIR`), nichts davon im Repo.

## Sounds erzeugen und anhören

```bash
PY=~/KI/moss-soundeffect/venv/bin/python          # Windows: %USERPROFILE%\KI\moss-soundeffect\venv\Scripts\python.exe
$PY tools/soundmodell/erzeugen.py "A submachine gun fires a single shot outdoors, snappy crack with a short echo." \
    --name smg --behalten 0.5 --takt 0.1 --vergleich client/sounds/smg.wav --ziel ~/KI/proben
$PY tools/soundmodell/hoerprobe.py ~/KI/proben    # Seite zum Anhören, Auswählen und Kommentieren
```

Eine Fassung dauert auf der RX 9070 etwa 25 Sekunden, egal wie kurz der Sound ist. Der Grafikspeicher ist dabei
fast voll, also nicht nebenher spielen. Auswahl und Kommentare stehen in `auswahl.json` im Zielordner.

## Bewährte Einstellungen

| Einstellung | Wert | Grund |
|---|---|---|
| Schritte | 100 | Vorgabe des Modells |
| cfg | 3 | die Vorgabe 4 übersteuert Schüsse und Explosionen |
| sigma_shift | 5 | Vorgabe des Modells |
| erzeugte Länge | 3 bis 5 s, Schleifen und Schritte 8 s | mit Luft, das Skript schneidet zu |

- **Beschreibung:** Englisch, wie die Bildunterschrift einer echten Aufnahme: Quelle, ein Ereignis, Ort, Ausklang
  („A tank fires its main cannon. One massive deep boom that echoes across an open field and fades away.“).
- **Nicht** „dry, very short, close“ schreiben, dann kommt nur ein Klick ohne Nachhall. Auch keine Verneinungen („no music“).
- Einzelne Schüsse klappen oft besser mit „fires single shots with long pauses“; danach einen herausschneiden.
- Zu jedem Sound zwei Beschreibungen mit je drei Fassungen erzeugen und aussortieren, etwa ein Drittel ist unbrauchbar.
- Übersteuerung nicht nachträglich zurückrechnen, das knistert. Lieber neu erzeugen.
- Automatische Waffen immer als Dauerfeuer prüfen (`--takt`), nicht nur als Einzelschuss.
