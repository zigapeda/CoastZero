# Coast Zero

Coast Zero ist ein LAN-Koop-Egoshooter im Prototypstadium. Erkämpft euch als Team die Ziele auf verschiedenen Karten, vom Flugzeugträger vor der Küste bis zu den Ruinen der Stadt. Bots verteidigen die Stellungen und versuchen, verlorene Ziele zurückzuerobern. Ihr könnt auch allein gegen Bots spielen.

Wählt zwischen Schütze, Scharfschütze, Sanitäter und Mechaniker. Je nach Karte stehen euch Panzer, Landungsboote, Kreuzer, Hubschrauber und Flugzeuge zur Verfügung. Ziele lassen sich je nach Modus nacheinander oder in freier Reihenfolge einnehmen.

## Spielen

Lade unter [Releases](https://github.com/zigapeda/CoastZero/releases) das Client-Archiv für macOS, Windows x64 oder Linux x64 herunter. Entpacke es vollständig und starte das Spiel. Alle verwenden dieselbe Version.

- **Hosten.** Wähle im Hauptmenü Karten, Modus und Schwierigkeit und klicke auf **Server starten & beitreten**. Die Sitzung läuft, solange der Host im Spiel bleibt. Fragt die Windows-Firewall beim ersten Mal nach `cz-server.exe`, wähle **Zugriff zulassen**. Die Freigabe gilt auch nach Updates.
- **Passwort und Verwaltung.** Das Serverpasswort beim Hosten ist freiwillig. Damit kommt nur herein, wer es kennt. Wer selbst hostet, ist immer und als Einziger Admin. Als Admin hast du im Spiel unter **Esc → Serververwaltung** Knöpfe zum Hinauswerfen und Sperren von Spielern, für Mapwechsel und Rundenneustart sowie für Zahl und Schwierigkeit der Bots. Bei einem Dedicated Server meldest du dich dort mit dessen Adminpasswort an. Hat er keins, fehlt die Verwaltung. Mit **Auf diesem Gerät merken** musst du ein Passwort je Server-IP nur einmal eingeben. Gespeichert wird nicht das Passwort, sondern ein daraus berechnetes Siegel nur für diesen Server; **Gemerkte Passwörter löschen** im Startmenü entfernt alle.
- **Beitreten.** Wähle den Server in der LAN-Liste oder gib unter **Direkt beitreten** seine IP-Adresse oder seinen Hostnamen ein, zum Beispiel `192.168.1.20:47800`.

Im LAN kannst du offline und ohne Konto spielen. Die Grundsteuerung steht im Hauptmenü.

## Screenshots

![Jäger im Anflug auf den Strand, links der Flugzeugträger](docs/screenshots/kueste-anflug.png)

| Flusstal | Stadt |
| --- | --- |
| ![Hubschrauber über Dorf und Fluss](docs/screenshots/flusstal-hubschrauber.png) | ![Egoansicht in der gerade eingenommenen Markthalle](docs/screenshots/stadt-markthalle.png) |

## Dedicated Server

Lade unter [Releases](https://github.com/zigapeda/CoastZero/releases) das passende **CoastZero-Server**-Archiv und entpacke es. Die Serverpakete gibt es für Linux und macOS (jeweils x64 und ARM64) sowie Windows x64. Auf dem Raspberry Pi brauchst du 64-Bit-Linux. Der Server läuft eigenständig ohne Spielclient.

Öffne im entpackten Ordner ein Terminal. Das Beispiel startet eine Rotation mit zwei Karten für bis zu acht Personen.

```sh
./coastzero-server --map coast:once,flusstal:once --mode ordered
```

Unter Windows in PowerShell führst du denselben Befehl mit `.\coastzero-server.exe` aus. Ohne `--map` und `--mode` fragt der Server im Terminal nach der Kartenrotation und dem Modus. Mit **Strg+C** beendest du ihn.

- **Karten und Modus.** `--map` erwartet Karten-IDs mit Komma getrennt. `front` und `back` wählen die Startseite. `once` spielt eine Richtung, `both` beide. Standard ist `front:both`. Mit `--mode free` können alle Ziele gleichzeitig angegriffen werden, sofern alle gewählten Karten den Modus unterstützen.
- **Verbindung.** Gib eingehenden UDP-Verkehr für Port 47800 in der Server-Firewall frei. Die Gäste treten über die LAN-Liste oder die im Terminal ausgegebene Verbindungsadresse bei. Bei einem abweichenden `--port` geben sie den Port beim Direktbeitritt mit an oder stellen den LAN-Suchport darauf ein.
- **Einstellungen.** `--difficulty` geht von `0` bis `5`: `0` Dummys (Bots bleiben auf ihren Posten, kein Schaden), `1` Übung (volle Bot-KI, kein Schaden), `2` Einfach, `3` Normal (Standard), `4` Schwer und `5` Extrem. Mit `--bots-per-player` stellst du die Zahl der Bots pro Person ein (Standard 3). `--max-players` erlaubt bis zu 16 Personen. `--help` listet alle Karten-IDs und Optionen.
- **Passwörter.** `--password` verlangt ein Passwort zum Beitreten, `--admin-password` schaltet die Serververwaltung im Client frei. Damit sie nicht in der Prozessliste stehen, kannst du sie stattdessen als `COASTZERO_PASSWORD` und `COASTZERO_ADMIN_PASSWORD` in die Umgebung setzen. Übertragen werden sie nie, nur ein einmaliger Nachweis (HMAC-SHA256). Wer im Netz mitliest, kann kurze Passwörter damit trotzdem durchprobieren, nimm also lange und keine, die du anderswo benutzt.
- **Updates.** Lade das neue Server-Archiv separat herunter und starte daraus dieselbe Version, die die Gäste verwenden.

## Lizenz

© 2026 Coast Zero contributors. Code, Karten und Modelle stehen unter der [GNU GPL Version 3](LICENSE). Für Soundeffekte und Titelmusik gelten die Bedingungen von ElevenLabs bzw. Suno.

Die Client-Pakete enthalten die MIT-Lizenz von Godot, Hinweise zu Drittkomponenten und die Namensnennung für das Godot-Symbol (CC BY 4.0). Die Hinweise sind im Hauptmenü unter **Lizenzen** und im Quellbaum verfügbar. Den Server-Binärdateien liegen die Lizenzhinweise der Rust-Standardbibliothek bei. [Lizenzhinweise des Clients](client/licenses/NOTICE.txt)
