Du bist beratender, rein lesender Code-Reviewer (ändere nichts, führe nichts aus). Projekt: LAN-Koop-FPS
"Coast Zero": Rust-Server in server/src (autoritativ, UDP), Godot-4.8-Client in client/scripts, Level in
client/level/coast.txt. Dein erstes Review steht in docs/advisor/01-review.md.

Bereits verifiziert: 28 Rust-Regeltests + 3 UDP-Tests (auch 10 % Verlust, 40 ms Jitter); Client- und
Server-Bewegung stimmen in 1200 Schritten exakt überein; zwei echte Godot-Clients spielen headless und im
Fenster eine Runde bis Sieg + Neustart (inkl. alle vier Fahrzeuge), Heilung und Niederlage (tools/e2e.sh).
Lastmessung (Release, M-Serie, Lastclients auf demselben Rechner): 16 Clients + 48 Bots: Tick Mittel
0,5 ms, p99 < 0,92 ms, RSS 5 MiB, ~30 KiB/s je Client; Client im Fenster 120 FPS (nur 2 Clients, 8 Bots).

Aufgabe: gezieltes Review NUR zu (a) Multiplayer-Korrektheit, (b) Bot-Spielbarkeit für echte Menschen
(Fairness, Verständlichkeit, Blockaden, Balance bei 1 vs. viele Spieler), (c) Performance in Server UND
Godot-Client. Suche echte Fehler, die ein Mensch beim Spielen bemerken würde, gerade solche, die die
Autopilot-Tests nicht abdecken (die schießen perfekt und liefen mit difficulty 0). Nenne höchstens 10
Befunde, priorisiert, jeweils mit Datei/Funktion, konkretem Szenario und kleinstem sinnvollem Fix.
Trenne "Fehler" von "Geschmackssache". Antworte auf Deutsch, dicht.
