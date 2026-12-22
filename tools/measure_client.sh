#!/bin/sh
# Bildzeiten eines Godot-Clients im Fenster (ohne VSync) bei 16 Spielern und 48 Bots.
set -u
cd "$(dirname "$0")/.." || exit 2
GODOT="${GODOT:-$PWD/.tools/godot/Godot.app/Contents/MacOS/Godot}"
PORT="${PORT:-47922}"
mkdir -p build/measure build/shots
server/target/release/coastzero-server --bind 127.0.0.1 --port "$PORT" --bots 48 --max-players 16 --difficulty 0 \
	--tickets 100000 --time-limit 3600 --stats 10 >build/measure/client-server.log 2>&1 &
server=$!
sleep 0.5
server/target/release/coastzero-loadclient 127.0.0.1:"$PORT" 15 45 >build/measure/client-load.log 2>&1 &
load=$!
sleep 2
"$GODOT" --path client --disable-vsync --resolution 1280x720 -- --connect=127.0.0.1:"$PORT" --autopilot=perf \
	--class=rifle --name=Messung --shots="$PWD/build/shots" 2>&1 | grep -E "^(PERF|RESULT)|ERROR"
wait $load
kill $server
wait $server 2>/dev/null
