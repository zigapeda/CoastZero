# Releases

- Ein Release ist vollständig, sobald die Client- und Serverpakete für Windows und Linux auf GitHub veröffentlicht sind. macOS-Pakete sind optional.
- Überwache macOS-Builds nicht gesondert und starte sie bei Fehlern, Abbrüchen oder fehlender Runner-Kapazität nicht erneut. Wer macOS-Pakete braucht, kann sie aus dem jeweiligen Release-Tag selbst bauen.

# Servertests

- Starte Servertests mit `cargo test` ohne `--release`. Sie sind über `[profile.dev]` in `server/Cargo.toml` schon optimiert und bauen nach einer Änderung deutlich schneller neu als mit `--release`.
- Volle Testläufe laufen auf einem Rechner nacheinander, nie gleichzeitig, auch nicht aus verschiedenen Worktrees. Auf dem Mac sorgt diese Sperre dafür: `lockf -k /tmp/coastzero-tests.lock cargo test --locked --manifest-path server/Cargo.toml`. Der Befehl wartet, bis ein anderer Lauf fertig ist; plane dafür ein großzügiges Zeitlimit ein oder starte ihn im Hintergrund.
- Einzelne, gezielt ausgewählte Tests brauchen die Sperre nicht.
