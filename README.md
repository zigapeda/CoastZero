# Küste Zero

LAN-Koop-Egoshooter (Prototyp): Alle Menschen sind ein Team und nehmen gegen Server-Bots drei
Ziele ein – Dünenstellung, Fischerdorf Salzbrück, Höhenbatterie Möwenkopf. Szenario, Level,
Modelle und Texte sind eigens erstellt. Kein Konto, keine Cloud.

- **Server:** Rust, headless, autoritativ, ohne externe Crates (`server/`)
- **Client:** Godot 4.8, Compatibility-Renderer, macOS und Windows (`client/`)

## Spielen

### Host (Mac)

```sh
cd ~/workspace/KuesteZero
tools/start-server.sh
```

Der Server nennt die Adresse für die Gäste, z. B. `Gäste verbinden sich mit: 192.168.1.20:47800`.
Er läuft, bis du Ctrl+C drückst. Dann auf demselben Mac den Client öffnen und `127.0.0.1` eingeben:

```sh
open "build/macos/Kueste Zero.app"
```

### Gäste

| System | Datei weitergeben (USB, AirDrop, Netzfreigabe) | Start |
|---|---|---|
| macOS | `build/macos/KuesteZero.zip` | entpacken, `Kueste Zero.app` öffnen |
| Windows | `build/KuesteZero-Windows.zip` | **ganz** entpacken (`.exe` und `.pck` zusammen), `.exe` starten |

Dann die IP des Hosts eintragen, Name und Klasse wählen, **Beitreten**.

Die Builds sind nicht mit einem Entwicklerzertifikat signiert:

- **macOS:** Beim ersten Start blockiert Gatekeeper. Systemeinstellungen → Datenschutz & Sicherheit →
  „Trotzdem öffnen“ (oder `xattr -dr com.apple.quarantine "Kueste Zero.app"`). Fragt macOS nach dem
  Zugriff auf das lokale Netzwerk, **erlauben**.
- **Windows:** SmartScreen → „Weitere Informationen“ → „Trotzdem ausführen“.
- **Firewall am Host:** Ist die macOS-Firewall an, eingehende Verbindungen für `kz-server` erlauben
  (UDP 47800).

Alle müssen denselben Stand verwenden; der Client lehnt ein abweichendes Level mit einer Meldung ab.

### Steuerung

| Taste | Wirkung |
|---|---|
| WASD, Shift | laufen, sprinten |
| Maus, linke Taste | zielen, schießen |
| rechte Taste | zielen (Scharfschütze: Zielfernrohr) |
| E | ein-/aussteigen (in der Luft: abspringen) |
| F oder Q | Sanitäter: Teamheilung im Umkreis von 9 m |
| R | nachladen |
| 1 / 2 / 3 | Schütze / Scharfschütze / Sanitäter (am Sammelpunkt sofort, sonst beim Wiedereinstieg) |
| Tab | Teamliste |
| Enter | nach Rundenende neue Runde |
| Esc | Menü |

Fahrzeuge: **Boot** und **Panzer** W/S fahren, A/D lenken. **Hubschrauber** WASD fliegen,
Leertaste steigen, C sinken. **Flugzeug** W halten (hebt am Ende der Anlaufstrecke selbst ab),
dann mit der Maus lenken, S langsamer; landen kann es nicht, mit E springt man ab.

### Regeln

- Ein Ziel wird eingenommen, solange mehr Menschen als Bots im Kreis stehen; eine Person braucht 12 s.
- Wiedereinstiege kosten gemeinsamen Nachschub (30, +10 je weiterer Person). Niederlage, wenn er
  aufgebraucht ist und niemand mehr steht, oder nach 20 Minuten.
- Bots rücken nur nach, solange niemand nahe am Ziel ist. Wer im Umkreis des Sammelpunkts nicht
  schießt, wird dort nicht beachtet.
- Nach Rundenende startet Enter (oder nach 30 s automatisch) eine neue Runde.

### Serveroptionen

```sh
tools/start-server.sh --difficulty 0          # Bots richten keinen Schaden an (zum Ausprobieren)
tools/start-server.sh --difficulty 2          # hart
tools/start-server.sh --bots 30               # feste Botzahl (Standard: auto = 8, +3 je weiterer Person)
tools/start-server.sh --max-players 16 --tickets 60 --time-limit 1800
build/server/kz-server --help
```

## Bauen

Einmalig:

```sh
brew install rustup && rustup default stable   # falls Rust fehlt
tools/setup.sh                                 # Godot 4.8 + Export-Vorlagen nach .tools/ (ca. 1,4 GB)
```

Danach:

```sh
tools/build.sh      # Server + macOS- und Windows-Client nach build/
```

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
