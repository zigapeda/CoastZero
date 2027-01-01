#!/bin/sh
# Wie voll wird jede Map mit 64 und mit 16 Figuren? Rechnet Runden und macht davon Bilder.
# Aufruf: tools/crowd_shots.sh [MAP …]    Ergebnisse: build/crowd/ (Bilder und zahlen.csv)
set -eu
cd "$(dirname "$0")/.."
command -v cargo >/dev/null 2>&1 || PATH="$HOME/.cargo/bin:/opt/homebrew/opt/rustup/bin:$PATH"
GODOT="${GODOT:-$PWD/.tools/godot/Godot.app/Contents/MacOS/Godot}"
OUT="$PWD/build/crowd"
[ $# -gt 0 ] || set -- coast flusstal flugplatz silo stadt insel hafen oelfeld polar staudamm dschungel bunker
mkdir -p "$OUT/data"
cargo build --release --manifest-path server/Cargo.toml --example crowd
for map in "$@"; do echo "$map:64"; echo "$map:16"; done |
	xargs -P "${JOBS:-8}" -I{} sh -c 'server/target/release/examples/crowd "$1/data" "$2" >"$1/data/$2.csv"' _ "$OUT" {}
for map in "$@"; do cat "$OUT/data/$map:64.csv" "$OUT/data/$map:16.csv"; done | awk 'NR == 1 || !/^map;/' >"$OUT/zahlen.csv"
echo "$@" | tr ' ' '\n' | xargs -P 3 -n 4 "$GODOT" --path client --script res://tests/crowd_shots.gd -- "$OUT/data" "$OUT"
{
	echo '<!doctype html><meta charset="utf-8"><title>Wie voll wird jede Map?</title><style>body{background:#14181c;color:#eee;font:16px sans-serif;margin:24px}img{width:100%}div{display:grid;grid-template-columns:1fr 1fr;gap:12px}</style><h1>Wie voll wird jede Map?</h1><p>Links 16 Menschen + 48 Bots, rechts 4 Menschen + 12 Bots, nach 90 s. Blau: Menschen, Rot: Bots. Klick zeigt alle Zeitpunkte und die Sicht aus Augenhöhe.</p>'
	for map in "$@"; do echo "<h2>$map</h2><div><a href=\"$map-64.jpg\"><img src=\"$map-64-oben.jpg\"></a><a href=\"$map-16.jpg\"><img src=\"$map-16-oben.jpg\"></a></div>"; done
} >"$OUT/index.html"
echo "Übersicht: $OUT/index.html"
