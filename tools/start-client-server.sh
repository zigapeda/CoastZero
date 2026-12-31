#!/bin/sh
set -eu

cd "$(dirname "$0")/.."

godot=.tools/godot/Godot_v4.8-stable_win64.exe
if [ ! -x "$godot" ]; then
    printf '%s\n' "Godot 4.8 fehlt: $godot" >&2
    exit 1
fi

cargo=cargo
if ! command -v cargo >/dev/null 2>&1; then
    cargo="$HOME/.cargo/bin/cargo.exe"
    if [ ! -x "$cargo" ]; then
        printf '%s\n' 'Cargo fehlt. Installiere Rust oder ergänze Cargo im PATH.' >&2
        exit 1
    fi
fi

"$cargo" build --release --manifest-path server/Cargo.toml
exec "$godot" --path client
