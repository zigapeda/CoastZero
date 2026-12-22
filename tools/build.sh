#!/bin/sh
# Baut Server (für diesen Rechner) und Clients (macOS universal, Windows und Linux x86_64) nach build/.
# HOST_BIN_DIR liefert die drei Release-Server. Ohne Verzeichnis wird der native Server gepackt.
# Läuft unter macOS und Linux. SKIP_SERVER=1 überspringt den nativen Cargo-Build.
set -eu
cd "$(dirname "$0")/.."
ROOT="$PWD"
if [ "$(uname -s)" = Darwin ]; then
	GODOT="${GODOT:-$ROOT/.tools/godot/Godot.app/Contents/MacOS/Godot}"
else
	GODOT="${GODOT:-$ROOT/.tools/godot/godot}"
fi
command -v cargo >/dev/null 2>&1 || PATH="/opt/homebrew/opt/rustup/bin:$PATH"

mkdir -p build/linux build/server build/macos build/windows
if [ -z "${SKIP_SERVER:-}" ]; then
	cargo build --release --manifest-path server/Cargo.toml
	cp server/target/release/coastzero-server server/target/release/coastzero-loadclient build/server/
fi

# Die Server liegen im gemeinsamen PCK und werden mit diesem aktualisiert.
rm -rf client/host_bins
mkdir client/host_bins
trap 'rm -rf client/host_bins' EXIT
if [ -n "${HOST_BIN_DIR:-}" ]; then
	for platform in macos windows linux; do
		cp "$HOST_BIN_DIR/$platform.bin" "client/host_bins/$platform.bin"
	done
elif [ -z "${SKIP_SERVER:-}" ]; then
	platform=$(uname -s | tr '[:upper:]' '[:lower:]')
	[ "$platform" != darwin ] || platform=macos
	cp build/server/coastzero-server "client/host_bins/$platform.bin"
fi

"$GODOT" --headless --path client --import >build/import.log 2>&1
rm -rf build/macos/* build/windows/* build/linux/*
"$GODOT" --headless --path client --export-release macOS "$ROOT/build/macos/CoastZero.zip" >build/export-macos.log 2>&1
"$GODOT" --headless --path client --export-release Windows "$ROOT/build/windows/CoastZero.exe" >build/export-windows.log 2>&1
(cd build/macos && unzip -q CoastZero.zip)
(cd build/windows && zip -qr ../CoastZero-Windows.zip .)
grep -h "ERROR" build/export-macos.log build/export-windows.log && exit 1
ls -lh build/server build/macos build/windows build/CoastZero-Windows.zip
"$GODOT" --headless --path client --export-release Linux "$ROOT/build/linux/CoastZero.x86_64" >build/export-linux.log 2>&1
chmod +x build/linux/CoastZero.x86_64
tar -czf build/CoastZero-Linux.tar.gz -C build/linux .
if grep ERROR build/export-linux.log; then exit 1; fi
# Nur ein gemeinsames Update veröffentlichen, wenn alle drei Pakete identisch sind.
cmp build/windows/CoastZero.pck build/linux/CoastZero.pck
cmp build/windows/CoastZero.pck "build/macos/Coast Zero.app/Contents/Resources/Coast Zero.pck"
cp build/windows/CoastZero.pck build/CoastZero-4.8.pck
