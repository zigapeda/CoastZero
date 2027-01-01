#!/usr/bin/env bash
# Lässt einen Teil der Servertests laufen; alle Teile zusammen ergeben jeden Test genau einmal.
# Aufruf: tools/test_shard.sh TEIL ANZAHL [--list]      z. B. tools/test_shard.sh 1 3; --list zeigt nur die Namen
# PROFILE=--release nimmt lokal den optimierten Build; auf GitHub stellen das Umgebungsvariablen ein.
# Die Tests kommen aus `cargo test -- --list`, neue sind also von selbst dabei. Lange werden nach ihren
# CPU-Sekunden in tools/test_times.txt verteilt, denn ein Test mit vielen Threads hält die anderen auf seinem Runner auf.
set -euo pipefail
cd "$(dirname "$0")/.."
part=$1 parts=$2
[ "$part" -ge 1 ] && [ "$part" -le "$parts" ] || { echo "Teil $part von $parts gibt es nicht"; exit 2; }
run() { cargo test --locked --manifest-path server/Cargo.toml ${PROFILE:-} -- "$@"; }

run --list > /dev/null     # Kompilierfehler zeigen, bevor die Ausgabe gefiltert wird
all=$(run --list 2>/dev/null | sed -n 's/: test$//p' | sort)
# Der aufwendigste Test zuerst, jeder kommt in den Teil mit der bis dahin kleinsten Summe.
mine=$(awk 'NR == FNR { if ($1 + 0) secs[$2] = $1; next } { print ($0 in secs ? secs[$0] : 1), $0 }' tools/test_times.txt - <<< "$all" |
	sort -k1,1nr -k2 | awk -v part="$part" -v parts="$parts" '{
		best = 1
		for (i = 2; i <= parts; i++) if (sum[i] + 0 < sum[best] + 0) best = i
		sum[best] += $1
		if (best == part) print $2
	}')
count=$(grep -c . <<< "$mine")
if [ "${3:-}" = --list ]; then echo "$mine"; exit; fi
echo "Teil $part von $parts: $count von $(grep -c . <<< "$all") Tests"
log=$(mktemp)
trap 'rm -f "$log"' EXIT
# shellcheck disable=SC2086  # ein Name je Wort
run --exact $mine 2>&1 | tee "$log"
ran=$(awk '/^test result:/ { n += $4 + $6 + $8 } END { print n + 0 }' "$log")
[ "$ran" -eq "$count" ] || { echo "Nur $ran von $count Tests gelaufen"; exit 1; }
