#!/bin/sh
# Baut Server (macOS) und Clients (macOS universal, Windows x86_64) nach build/.
set -eu
cd "$(dirname "$0")/.."
ROOT="$PWD"
GODOT="${GODOT:-$ROOT/.tools/godot/Godot.app/Contents/MacOS/Godot}"
command -v cargo >/dev/null 2>&1 || PATH="/opt/homebrew/opt/rustup/bin:$PATH"

cargo build --release --manifest-path server/Cargo.toml
mkdir -p build/server build/macos build/windows
cp server/target/release/kz-server server/target/release/kz-loadclient build/server/

"$GODOT" --headless --path client --import >build/import.log 2>&1
rm -rf build/macos/* build/windows/*
"$GODOT" --headless --path client --export-release macOS "$ROOT/build/macos/KuesteZero.zip" >build/export-macos.log 2>&1
"$GODOT" --headless --path client --export-release Windows "$ROOT/build/windows/KuesteZero.exe" >build/export-windows.log 2>&1
(cd build/macos && ditto -x -k KuesteZero.zip .)
(cd build/windows && zip -qr ../KuesteZero-Windows.zip .)
grep -h "ERROR" build/export-macos.log build/export-windows.log && exit 1
ls -lh build/server build/macos build/windows build/KuesteZero-Windows.zip
