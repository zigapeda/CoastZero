#!/bin/sh
# Startet den Server und hält den Mac währenddessen wach. Optionen werden durchgereicht:
#   tools/start-server.sh --difficulty 4 --max-players 12
set -eu
cd "$(dirname "$0")/.."
BIN=build/server/coastzero-server
[ -x "$BIN" ] || BIN=server/target/release/coastzero-server
[ -x "$BIN" ] || { echo "Server fehlt – zuerst tools/build.sh ausführen."; exit 1; }
exec caffeinate -i "$BIN" "$@"
