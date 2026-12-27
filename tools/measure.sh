#!/bin/sh
# Lastmessung des Release-Servers mit synthetischen Protokoll-Clients auf demselben Rechner.
# Aufruf: tools/measure.sh [SEKUNDEN]    Ergebnisse: build/measure/
set -u
cd "$(dirname "$0")/.." || exit 2
SECS="${1:-60}"
PORT="${PORT:-47921}"
OUT=build/measure
mkdir -p "$OUT"
# Clients in Team 1 gegen so viele Bots oder Clients und Größe beider Teams
for combo in ${COMBOS:-2,18 8,32 16,48 2,32:32 64,32:32}; do
	set -- $(echo "$combo" | tr , " ")
	clients=$1; bots=$2
	case "$bots" in *:*) crew="--players $((${bots%:*} + ${bots#*:})) --ratio $bots" ;; *) crew="--players $((clients + bots)) --ratio 0:1" ;; esac
	server/target/release/coastzero-server --bind 127.0.0.1 --port "$PORT" $crew \
		--supply 50 --time-attack 60 --stats 10 >"$OUT/server-$clients-$bots.log" 2>&1 &
	pid=$!
	sleep 0.5
	server/target/release/coastzero-loadclient 127.0.0.1:"$PORT" "$clients" "$SECS" >"$OUT/load-$clients-$bots.log" 2>&1 &
	load=$!
	: >"$OUT/ps-$clients-$bots.txt"
	sleep 3
	while kill -0 $load 2>/dev/null; do
		ps -o rss=,%cpu= -p $pid >>"$OUT/ps-$clients-$bots.txt"
		sleep 2
	done
	wait $load
	cputime=$(ps -o time= -p $pid)
	kill $pid; wait $pid 2>/dev/null
	echo "== $clients Clients, $bots Bots, ${SECS}s =="
	awk '{ if ($1>rss) rss=$1; cpu+=$2; if ($2>max) max=$2; n++ } END { printf "RSS max %.1f MiB · CPU Mittel %.1f %% max %.1f %% eines Kerns (%d Stichproben)\n", rss/1024, cpu/n, max, n }' "$OUT/ps-$clients-$bots.txt"
	echo "CPU-Zeit gesamt: $cputime"
	grep -h '^STATS' "$OUT/server-$clients-$bots.log" | tail -n +2
	grep -h '^LOAD' "$OUT/load-$clients-$bots.log"
done
