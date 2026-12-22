#!/bin/sh
# Lädt Godot und die nötigen Export-Vorlagen projektlokal nach .tools/ (ohne Systeminstallation).
# Rust wird separat vorausgesetzt (z. B. brew install rustup && rustup default stable).
set -eu
cd "$(dirname "$0")/.."
VERSION=4.8-stable
BASE="https://github.com/godotengine/godot/releases/download/$VERSION"
TEMPLATES="Godot_v${VERSION}_export_templates.tpz"
case "$(uname -s)-$(uname -m)" in
Darwin-arm64) EDITOR="Godot_v${VERSION}_macos.arm64.zip" ;;
Darwin-*) EDITOR="Godot_v${VERSION}_macos.x86_64.zip" ;;
Linux-x86_64) EDITOR="Godot_v${VERSION}_linux.x86_64.zip" ;;
*) echo "Nicht unterstützt: $(uname -s) $(uname -m)"; exit 1 ;;
esac
mkdir -p .tools/dl .tools/godot
cd .tools/dl
for f in SHA512-SUMS.txt "$EDITOR" "$TEMPLATES"; do
	[ -f "$f" ] || curl -fL --retry 3 -o "$f" "$BASE/$f"
done
grep -E " ($EDITOR|$TEMPLATES)\$" SHA512-SUMS.txt | shasum -a 512 -c -
cd ../godot
if [ "$(uname -s)" = Darwin ]; then
	[ -d Godot.app ] || unzip -q "../dl/$EDITOR"
	bin=Godot.app
else
	bin=godot
	[ -x "$bin" ] || { unzip -q "../dl/$EDITOR"; mv "${EDITOR%.zip}" "$bin"; }
fi
# "Self-contained"-Modus: Vorlagen und Editor-Daten bleiben im Projekt.
touch ._sc_
dest=editor_data/export_templates/4.8.stable
mkdir -p "$dest"
unzip -ojq "../dl/$TEMPLATES" templates/version.txt templates/macos.zip templates/linux_release.x86_64 \
	templates/windows_release_x86_64.exe templates/windows_debug_x86_64.exe -d "$dest"
echo "Godot bereit: $PWD/$bin"
