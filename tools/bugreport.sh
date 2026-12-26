#!/bin/sh
# Fehlerbericht aus dem Spiel (F12) untersuchen.
#   tools/bugreport.sh DATEI.zip          Beschreibung und jeder eigene Schuss, nachgerechnet
#   tools/bugreport.sh --play DATEI.zip   im Spiel ansehen
# Der Stand des Projekts muss zur Protokollversion des Berichts passen.
set -eu
mode=replay-check
if [ "${1:-}" = --play ]; then mode=replay; shift; fi
[ -f "${1:-}" ] || { echo "Aufruf: tools/bugreport.sh [--play] DATEI.zip"; exit 2; }
file="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
cd "$(dirname "$0")/.."
GODOT="${GODOT:-$PWD/.tools/godot/Godot.app/Contents/MacOS/Godot}"
[ -x "$GODOT" ] || { echo "Godot fehlt: GODOT=/Pfad/zu/Godot setzen"; exit 2; }
if [ $mode = replay ]; then exec "$GODOT" --path client -- "--replay=$file"; fi
exec "$GODOT" --headless --quit-after 600 --path client -- "--replay-check=$file"
