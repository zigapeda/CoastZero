#!/bin/sh
# Baut Server (macOS) und Clients (macOS universal, Windows und Linux x86_64) nach build/.
set -eu
cd "$(dirname "$0")/.."
ROOT="$PWD"
GODOT="${GODOT:-$ROOT/.tools/godot/Godot.app/Contents/MacOS/Godot}"
command -v cargo >/dev/null 2>&1 || PATH="/opt/homebrew/opt/rustup/bin:$PATH"

cargo build --release --manifest-path server/Cargo.toml
mkdir -p build/linux build/server build/macos build/windows
cp server/target/release/kz-server server/target/release/kz-loadclient build/server/

"$GODOT" --headless --path client --import >build/import.log 2>&1
rm -rf build/macos/* build/windows/* build/linux/*
"$GODOT" --headless --path client --export-release macOS "$ROOT/build/macos/KuesteZero.zip" >build/export-macos.log 2>&1
"$GODOT" --headless --path client --export-release Windows "$ROOT/build/windows/KuesteZero.exe" >build/export-windows.log 2>&1
(cd build/macos && ditto -x -k KuesteZero.zip .)
(cd build/windows && zip -qr ../KuesteZero-Windows.zip .)
grep -h "ERROR" build/export-macos.log build/export-windows.log && exit 1
ls -lh build/server build/macos build/windows build/KuesteZero-Windows.zip
"$GODOT" --headless --path client --export-release Linux "$ROOT/build/linux/KuesteZero.x86_64" >build/export-linux.log 2>&1
chmod +x build/linux/KuesteZero.x86_64
tar -czf build/KuesteZero-Linux.tar.gz -C build/linux .
if grep ERROR build/export-linux.log; then exit 1; fi
# Nur ein gemeinsames Update veröffentlichen, wenn alle drei Pakete identisch sind.
cmp build/windows/KuesteZero.pck build/linux/KuesteZero.pck
cmp build/windows/KuesteZero.pck "build/macos/Kueste Zero.app/Contents/Resources/Kueste Zero.pck"
cp build/windows/KuesteZero.pck build/KuesteZero-4.8.pck
