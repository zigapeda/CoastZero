# Opus-5.6-Review 2 (Multiplayer, Bots, Performance)

# Review 2: Multiplayer, Bots, Performance

Nur gelesen, nichts ausgeführt. In Protokoll, Rundenneustart, Lag-Kompensation für Handwaffen und Server-Performance habe ich keinen schweren Fehler gefunden. Die Probleme liegen vor allem bei Balance und menschlicher Eingabe. Trefferquoten und Zeiten unten sind aus den Konstanten gerechnet, nicht gemessen.

## Fehler

**1. Hoch: Die Verteidigung skaliert nicht, und solo setzt jeder Tod sie zurück.**
- **Wo:** `bots.rs` `spawn_all_bots`, `try_respawn_bot`
- **Szenario:** Es sind immer 18 Bots, bei 1 wie bei 16 Menschen; nur Tickets und Einnahmetempo wachsen mit.
  - **Solo:** An Ziel A stehen 14 Bots gegen eine Person. Stirbt sie, ist niemand mehr im 32-m-Radius. Im selben Tick kommen alle Bots zurück, deren 12 s abgelaufen sind. Der Rückweg dauert samt Wiedereinstieg etwa 11 s, der Fortschritt verfällt währenddessen.
  - **Aus der Distanz:** Wer aus mehr als 32 m kämpft, bekommt endlos Nachschub.
  - **Viele Spieler:** Fast immer steht jemand im Radius, also kommt gar kein Nachschub.
- **Fix:** Sollzahl nach Spielerzahl, z. B. 8 Bots solo, +3 je weiterer Person, höchstens 48. Bots mit `k >= soll` bleiben inaktiv und fehlen im Snapshot, sonst liegen sie als Leichen herum. Nachschub höchstens ein Bot je 3 s und Ziel.

**2. Hoch: Der Panzer ist nach wenigen Abschüssen unverwundbar.**
- **Wo:** `bots.rs` `bot_combat` (`vehicle_damage` 0.001), `rocket: k % 5 == 4`
- **Szenario:** An A gibt es nur zwei Raketenschützen. Sind sie tot, schadet dem Panzer nichts mehr. Er zählt für die Einnahme und blockiert zugleich den Nachschub. Gewehr-Bots feuern wirkungslos weiter auf ihn, auch wenn Infanterie nur wenig weiter weg steht. Zu Fuß ist solo sehr hart, im Panzer fast risikolos.
- **Fix:** Gegen Panzer darf jeder Bot Raketen nutzen, ohne `rocket`-Flag mit etwa 15 s Abklingzeit. In `sense` Panzer für reine Gewehr-Bots hinter sichtbare Infanterie sortieren.

**3. Hoch: Klicks während der Ladezeit verfallen ohne Anzeige.**
- **Wo:** `combat.rs` `fire_personal`, `vehicles.rs` `vehicle_weapon` (`mem::take` vor der Cooldown-Prüfung), `hud.gd` `_status`
- **Szenario:** Das Scharfschützengewehr braucht 1,2 s, die Kanone 2,5 s. Wer etwas zu früh klickt, löst nichts aus und sieht keinen Grund. Der Autopilot wartet beim Scharfschützen 1,3 s und merkt es nie. Außerdem verspricht das HUD Panzer-Mitfahrern „Klick schießen“, der Server ignoriert das (`mod.rs` `apply_cmd`).
- **Fix:** Klick bis etwa 0,3 s vormerken. Restladezeit als ein Byte in den Eigenzustand (Protokollversion erhöhen) und als Balken zeigen. Hilfetext für Panzer-Mitfahrer korrigieren.

**4. Hoch: Dauerfeuer nach dem Esc-Menü.**
- **Wo:** `game.gd` `_unhandled_input`
- **Szenario:** Feuer halten, Esc drücken, Maus loslassen, „Weiterspielen“. Das Loslassen kommt bei freier Maus nie bei `_fire_held` an. Automatikwaffen schießen dann von selbst bis zum nächsten Klick. Für `_aim_held` gilt dasselbe.
- **Fix:** Beide Flags in `_keys()` auf `false` setzen, sobald die Maus nicht gefangen ist.

**5. Mittel: Tödliche Treffer alarmieren niemanden.**
- **Wo:** `combat.rs` `damage_soldier` (`if dead … else if … alert_bot`)
- **Szenario:** Der Scharfschütze tötet mit jedem Treffer. Aus über 65 m räumt er eine Stellung Bot für Bot, und die Nachbarn bleiben im Wachmodus.
- **Fix:** `alert_bot` für Bots auch beim Tod aufrufen. Den Toten überspringt die Funktion bereits.

**6. Mittel: Bots stehen exakt ineinander.**
- **Wo:** `bots.rs` `guard_for` (`nth % list.len()`)
- **Szenario:** Schon mit 18 Bots teilen sich an A je zwei Bots die Posten (2,26) und (18,26). An C sind sechs Posten doppelt besetzt, bei 48 Bots alle vierfach. Das wirkt wie ein Gegner mit doppeltem Feuer, der nach dem Abschuss stehen bleibt.
- **Fix:** Je Ziel mindestens 18 `guard`-Zeilen in `coast.txt`. Darüber hinaus ein geprüfter Versatz je Bot, in `spawn_all_bots` und `bot_return` gleich.

**7. Mittel: Beschuss direkt am Startpunkt.**
- **Wo:** `bots.rs` `sense` (`VIEW_RANGE` 65), `mod.rs` `spawn_human`
- **Szenario:** Vom Posten (2,26) geht die Sichtlinie durch den mittleren Durchlass bis zum Startplatz von Spieler 1 (-16,86), rund 63 m. Dort stehen wegen Befund 6 zwei Bots. Pro Schuss treffen nur etwa 6 %, aber man wird schon beim Orientieren verletzt und heilt ohne Sanitäter nicht.
- **Fix:** `sense` ignoriert Spieler im Umkreis von 10 m um aktive Startpunkte, bis sie selbst schießen.

**8. Mittel: Bei mehr als vier Spielern werden Bots teilweise blind.**
- **Wo:** `bots.rs` `sense` (`.take(4)` vor der Sichtprüfung)
- **Szenario:** Vier Spieler stehen verdeckt hinter der Ufermauer, ein fünfter weiter hinten im Freien. Der Bot prüft nur die vier nächsten und ignoriert den fünften, auch wenn dieser ihn beschießt.
- **Fix:** `.take(4)` streichen. Bei 5 Hz und 0,5 ms mittlerem Tick ist dafür genug Reserve.

**9. Mittel: Ein Netzruckler erhöht die Eingabelatenz dauerhaft.**
- **Wo:** `mod.rs` `run_human` (`queue.len() > 3`)
- **Szenario:** Nach einem WLAN-Aussetzer liegen drei Kommandos im Puffer. Danach kommt je Tick eines hinzu und eines wird verarbeitet, der Rückstand bleibt also. Schüsse und Fahrzeuge reagieren dann bis zu 67 ms später. Die Laufvorhersage verdeckt es, und die Tests prüfen keine Latenz.
- **Fix:** Liegt die Pufferlänge etwa 1 s lang durchgehend über 1, einmalig zwei Kommandos verarbeiten.

**10. Risiko, nicht gemessen: Zeichenaufrufe im Client bei vielen Figuren.**
- **Wo:** `models.gd` `soldier`/`box`, `level_view.gd` `_environment`, `game.gd` `_tracer`
- **Szenario:** Jede Figur besteht aus etwa 12 einzelnen Meshes. 64 Figuren ergeben rund 770 Zeichenaufrufe, dazu die Schattendurchläufe (Godot-Standard: vier Kaskaden). Jeder Schuss erzeugt zudem ein neues Mesh. Die 120 FPS mit 8 Bots sagen darüber nichts aus, kritisch wären Windows-Rechner mit integrierter Grafik.
- **Fix:** Zuerst im Fenster mit 48 Bots und Lastclients messen. Dann `directional_shadow_mode` auf orthogonal stellen und ein gemeinsames Tracer-Mesh skalieren. Reicht das nicht, den Rumpf je Figurtyp zu einem Mesh mit Vertexfarben zusammenfassen.

## Geschmackssache

Kein eigener Befund, da die zehn Plätze belegt sind:
- Langsame Selbstheilung nach etwa 8 s ohne Treffer würde Solo ohne Sanitäter entspannen.
- Ein paar Tickets je Einnahme brächten Ausgefallene zurück, die sonst bis zum Rundenende zuschauen.

## Reihenfolge

1. **Zuerst 4, 5 und 8:** jeweils wenige Zeilen.
2. **Dann 3, 6 und 7.**
3. **Danach 1 und 2 gemeinsam**, weil sie sich gegenseitig beeinflussen. Anschließend mit `--difficulty 1` und echten Menschen testen, einmal solo und einmal mit mindestens vier Personen.
4. **Zuletzt 9 und 10**, bei 10 erst messen.
