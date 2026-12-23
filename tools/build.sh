#!/bin/sh
# Baut Server (für diesen Rechner) und Clients (macOS universal, Windows und Linux x86_64) nach build/.
# Aufruf: tools/build.sh [all|windows-linux|macos]
# HOST_BIN_DIR liefert die Server und Rust-Hinweise für die gewählten Exporte.
# Sonst wird der native Server gepackt.
# Läuft unter macOS und Linux. SKIP_SERVER=1 überspringt den nativen Cargo-Build.
set -eu
cd "$(dirname "$0")/.."
ROOT="$PWD"
exports=${1:-all}
case "$exports" in
	all) platforms="windows linux macos" ;;
	windows-linux) platforms="windows linux" ;;
	macos) platforms="macos" ;;
	*) printf '%s\n' "Aufruf: $0 [all|windows-linux|macos]" >&2; exit 2 ;;
esac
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

# Die Server liegen im jeweiligen PCK und werden mit diesem aktualisiert.
rm -rf client/host_bins
mkdir client/host_bins
trap 'rm -rf client/host_bins' EXIT
if [ -n "${HOST_BIN_DIR:-}" ]; then
	for platform in $platforms; do
		cp "$HOST_BIN_DIR/$platform.bin" "client/host_bins/$platform.bin"
		notice="$HOST_BIN_DIR/$platform-rust-std-COPYRIGHT.html"
		if [ -f "$notice" ]; then cp "$notice" client/host_bins/; fi
	done
elif [ -z "${SKIP_SERVER:-}" ]; then
	platform=$(uname -s | tr '[:upper:]' '[:lower:]')
	[ "$platform" != darwin ] || platform=macos
	cp build/server/coastzero-server "client/host_bins/$platform.bin"
	cp "$(rustc --print sysroot)/share/doc/rust/COPYRIGHT-library.html" \
		"client/host_bins/$platform-rust-std-COPYRIGHT.html"
fi

"$GODOT" --headless --path client --import >build/import.log 2>&1
export_client() {
	"$GODOT" --headless --path client --export-release "$1" "$ROOT/$2" >"$3" 2>&1
	if grep ERROR "$3"; then exit 1; fi
}

copy_licenses() {
	cp -R client/licenses "$2/"
	notice="client/host_bins/$1-rust-std-COPYRIGHT.html"
	if [ -f "$notice" ]; then cp "$notice" "$2/licenses/"; fi
}

if [ "$exports" != macos ]; then
	rm -rf build/windows/* build/linux/*
	export_client Windows build/windows/CoastZero.exe build/export-windows.log
	export_client Linux build/linux/CoastZero.x86_64 build/export-linux.log
	cp LICENSE build/windows/
	cp LICENSE build/linux/
	copy_licenses windows build/windows
	copy_licenses linux build/linux
	rm -f build/CoastZero-Windows.tmp.zip
	(cd build/windows && zip -qr ../CoastZero-Windows.tmp.zip .)
	mv build/CoastZero-Windows.tmp.zip build/CoastZero-Windows.zip
	chmod +x build/linux/CoastZero.x86_64
	tar -czf build/CoastZero-Linux.tar.gz -C build/linux .
	cmp build/windows/CoastZero.pck build/linux/CoastZero.pck
	cp build/windows/CoastZero.pck build/CoastZero-4.8-Windows-Linux.pck
fi

if [ "$exports" != windows-linux ]; then
	rm -rf build/macos/*
	export_client macOS build/macos/CoastZero.zip build/export-macos.log
	zip -qj build/macos/CoastZero.zip LICENSE
	copy_licenses macos build/macos
	(cd build/macos && zip -qr CoastZero.zip licenses)
	(cd build/macos && unzip -q CoastZero.zip -x 'licenses/*')
	cp "build/macos/Coast Zero.app/Contents/Resources/Coast Zero.pck" build/CoastZero-4.8-macOS.pck
fi
