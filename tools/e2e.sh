#!/bin/sh
# Abnahme: echter Rust-Server plus echte Godot-Clients (headless) mit Autopilot.
# Aufruf: tools/e2e.sh [Szenario …], ohne Angabe alle: [coop|heal|revive|death|defeat|input|gear|flusstal|flugplatz|silo|siloback|stadt|stadtback|flug|besatzung|schwimmen|frei|verlust|wechsel|baeume|selbst|sitz|seiten|nacht|wetter|anzeige|zielkarte|beiboot|marken|tasten|schraenke|loadout|moerser|highlights|abbruch|verwaltung|bericht|datenschutz|bunker|all]
#         sowie [hafen|oelfeld|polar|staudamm|dschungel], jeweils auch mit angehängtem "back", und bunkerback
#            Ergebnisse: build/test/
# APP=Pfad/zur/exportierten/Binärdatei  prüft den macOS-Build statt des Projekts.
# PACK=Pfad/zur/Datei.pck                prüft die Daten eines Exports (z. B. Windows).
set -u
cd "$(dirname "$0")/.." || exit 2
GODOT="${GODOT:-$PWD/.tools/godot/Godot.app/Contents/MacOS/Godot}"
SERVER="$PWD/server/target/release/coastzero-server"
OUT="${OUT:-$PWD/build/test}"
PORT="${PORT:-47911}"
mkdir -p "$OUT"
[ -x "$SERVER" ] || { echo "Server fehlt: cargo build --release --manifest-path server/Cargo.toml"; exit 2; }
[ -x "$GODOT" ] || { echo "Godot fehlt: GODOT=/Pfad/zu/Godot setzen"; exit 2; }
server_pid=""
trap '[ -n "$server_pid" ] && kill "$server_pid" 2>/dev/null' EXIT INT TERM

start_server() { # name, weitere Optionen
	name="$1"; shift
	"$SERVER" --bind 127.0.0.1 --port "$PORT" --stats 5 "$@" ${SERVER_EXTRA:-} >"$OUT/$name-server.log" 2>&1 &
	server_pid=$!
	sleep 0.5
}
# Team 1 ohne Bots gegen so viele Bots: Plätze zählen Menschen mit.
versus() { # Bots, Menschen
	echo "--players $(($1 + ${2:-1})) --ratio 0:1"
}
stop_server() { kill "$server_pid" 2>/dev/null; wait "$server_pid" 2>/dev/null; server_pid=""; }

godot() {
	if [ -n "${APP:-}" ]; then "$APP" --headless --max-fps 60 "$@"
	elif [ -n "${PACK:-}" ]; then "$GODOT" --headless --max-fps 60 --main-pack "$PACK" "$@"
	else "$GODOT" --headless --max-fps 60 --path client "$@"
	fi
}

client() { # logname, szenario, klasse, name
	godot -- --connect="127.0.0.1:$PORT" \
		--autopilot="$2" --class="$3" --name="$4" --side="${SIDE:-1}" --report="$OUT/$1.txt" >"$OUT/$1.log" 2>&1
}

pair() { # prefix, szenario_a, klasse_a, szenario_b, klasse_b
	client "$1-a" "$2" "$3" Anna & a=$!
	sleep 0.7
	client "$1-b" "$4" "$5" Ben & b=$!
	wait $a; ra=$?
	wait $b; rb=$?
	[ $ra -eq 0 ] && [ $rb -eq 0 ]
}

show() { grep -hE "^(CHECK|RESULT)|SCRIPT ERROR|^ERROR" "$@"; grep -hE "^\*|^[+-] " "$OUT/$current-server.log"; }

status=0
# Zuerst: rechnet der Client die Bewegung wie der Server?
if [ -z "${APP:-}${PACK:-}" ]; then
	for map in coast flusstal flugplatz silo stadt insel insel_konzept hafen oelfeld polar staudamm dschungel bunker; do
		"$SERVER" --map "$map" --movement-vectors >"$OUT/vectors-$map.txt"
		"$GODOT" --headless --path client --script res://tests/movement_test.gd -- "$OUT/vectors-$map.txt" "$map" >"$OUT/movement-$map.log" 2>&1 || status=1
		grep -E "^(ok|FAIL)" "$OUT/movement-$map.log" || status=1
	done
fi
run() {
	current="$1"
	echo "== $current =="
	case "$current" in
	coop)
		start_server coop $(versus 8 2) --difficulty 0 --capture-secs 3
		pair coop coop_a medic coop_b sniper || status=1
		stop_server; show "$OUT/coop-a.log" "$OUT/coop-b.log" ;;
	flusstal)
		start_server flusstal --map flusstal $(versus 8) --difficulty 0 --capture-secs 3
		client flusstal-a flusstal rifle Anna || status=1
		stop_server; show "$OUT/flusstal-a.log" ;;
	baeume)
		start_server baeume --map insel:back:once $(versus 4) --difficulty 0
		client baeume-a baeume rifle Anna || status=1
		stop_server; show "$OUT/baeume-a.log" ;;
	flugplatz)
		start_server flugplatz --map flugplatz $(versus 8) --difficulty 0 --capture-secs 3
		client flugplatz-a flugplatz rifle Anna || status=1
		stop_server; show "$OUT/flugplatz-a.log" ;;
	verlust)
		start_server verlust --map coast:back:once $(versus 12) --difficulty 1
		client verlust-a verlust rifle Anna || status=1
		stop_server; show "$OUT/verlust-a.log" ;;
	hafen|oelfeld|polar|staudamm|dschungel|hafenback|oelfeldback|polarback|staudammback|dschungelback|bunkerback)
		side=front; [ "${1%back}" = "$1" ] || side=back
		# Verteidigen heißt hier: warten, bis die Zeit um ist.
		case "$1" in hafenback|staudammback|bunkerback) limit=1 ;; *) limit=15 ;; esac
		start_server "$1" --map "${1%back}:$side:once" $(versus 12) --difficulty 0 --capture-secs 3 --time "$limit"
		client "$1-a" "$1" rifle Anna || status=1
		stop_server; show "$OUT/$1-a.log" ;;
	bunker)
		start_server bunker --map bunker:front:once $(versus 12) --difficulty 0 --capture-secs 3
		client bunker-a bunker rifle Anna || status=1
		stop_server; show "$OUT/bunker-a.log" ;;
	schwimmen)
		for pair in "fluss flusstal" "meer coast" "leiter coast" "see staudamm:back"; do
			set -- $pair
			start_server "schwimmen-$1" --map "$2" --bots off
			client "schwimmen-$1" "schwimmen_$1" rifle Anna || status=1
			stop_server; show "$OUT/schwimmen-$1.log"
		done ;;
	flug)
		start_server flug --map coast $(versus 8) --difficulty 0
		client flug-a flug rifle Anna || status=1
		stop_server; show "$OUT/flug-a.log" ;;
	besatzung)
		start_server besatzung --map coast $(versus 8 3) --difficulty 0
		client besatzung-a besatzung_fahrer rifle Anna & a=$!
		client besatzung-b besatzung_schuetze medic Ben & b=$!
		client besatzung-c besatzung_gast rifle Cem & c=$!
		wait $a || status=1; wait $b || status=1; wait $c || status=1
		stop_server; show "$OUT/besatzung-a.log" "$OUT/besatzung-b.log" "$OUT/besatzung-c.log" ;;
	stadt)
		start_server stadt --map stadt $(versus 12) --difficulty 0 --capture-secs 3
		client stadt-a stadt rifle Anna || status=1
		stop_server; show "$OUT/stadt-a.log" ;;
	silo)
		start_server silo --map silo $(versus 12) --difficulty 0 --capture-secs 3
		client silo-a silo rifle Anna || status=1
		stop_server; show "$OUT/silo-a.log" ;;
	frei)
		start_server frei --map flusstal $(versus 15) --difficulty 0 --capture-secs 3
		client frei-a frei rifle Anna || status=1
		stop_server; show "$OUT/frei-a.log" ;;
	stadtback)
		start_server stadtback --map stadt:back:once $(versus 12) --difficulty 0 --capture-secs 3
		client stadtback-a stadtback rifle Anna || status=1
		stop_server; show "$OUT/stadtback-a.log" ;;
	siloback)
		start_server siloback --map silo:back:once $(versus 12) --difficulty 0 --time 1
		client siloback-a siloback rifle Anna || status=1
		stop_server; show "$OUT/siloback-a.log" ;;
	wechsel)
		start_server wechsel --map coast:back:once,flusstal:back:once $(versus 8) --difficulty 0 --capture-secs 3 --time 2
		client wechsel-a wechsel rifle Anna || status=1
		stop_server; show "$OUT/wechsel-a.log" ;;
	heal)
		# Zwei Plätze: Der einzelne Bot bleibt auch nach dem zweiten Beitritt, bis er fällt. Er holt sich den Panzer; auf „Einfach“ überlebt der Sanitäter dessen Beschuss.
		start_server heal $(versus 1) --difficulty 2
		pair heal heal_medic medic heal_rifle rifle || status=1
		stop_server; show "$OUT/heal-a.log" "$OUT/heal-b.log" ;;
	revive)
		start_server revive $(versus 1) --difficulty 2
		pair revive revive_medic medic revive_down rifle || status=1
		stop_server; show "$OUT/revive-a.log" "$OUT/revive-b.log" ;;
	death)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		start_server death $(versus 14) --difficulty 4
		godot -- --connect="127.0.0.1:$PORT" --class=rifle --name=Mensch --input-test=death >"$OUT/death.log" 2>&1 || status=1
		stop_server; show "$OUT/death.log" ;;
	selbst)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		for map in coast flugplatz insel stadt; do
			start_server selbst --map "$map" --bots off
			godot -- --connect="127.0.0.1:$PORT" --class=rifle --name=Mensch --input-test=self >"$OUT/selbst-$map.log" 2>&1 || status=1
			stop_server; show "$OUT/selbst-$map.log"
		done ;;
	sitz)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		start_server sitz --map flusstal $(versus 8) --difficulty 0
		godot -- --connect="127.0.0.1:$PORT" --class=rifle --name=Mensch --input-test=seat >"$OUT/sitz.log" 2>&1 || status=1
		stop_server; show "$OUT/sitz.log" ;;
	seiten)
		# Ein Mensch je Team, Angriff wie Gefecht in beiden Richtungen.
		for map in coast coast:back silo:back flusstal flusstal:back; do
			start_server seiten --map "$map" --players 16 --difficulty 1
			SIDE=1 client seiten-a seiten_1 rifle Anna & a=$!
			SIDE=2 client seiten-b seiten_2 medic Ben & b=$!
			wait $a || status=1; wait $b || status=1
			stop_server; echo "$map"; show "$OUT/seiten-a.log" "$OUT/seiten-b.log"
		done ;;
	nacht)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		start_server nacht --map flugplatz:night $(versus 8) --difficulty 0
		godot -- --connect="127.0.0.1:$PORT" --class=rifle --name=Mensch --input-test=night >"$OUT/nacht.log" 2>&1 || status=1
		stop_server; show "$OUT/nacht.log" ;;
	wetter)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		start_server wetter --map insel:once:fog,flugplatz:once:night:rain $(versus 8) --difficulty 0 --time 1
		godot -- --connect="127.0.0.1:$PORT" --class=rifle --name=Mensch --input-test=weather >"$OUT/wetter.log" 2>&1 || status=1
		stop_server; show "$OUT/wetter.log" ;;
	anzeige)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		start_server anzeige --map flusstal $(versus 8) --difficulty 0
		godot -- --connect="127.0.0.1:$PORT" --class=medic --name=Mensch --input-test=hud >"$OUT/anzeige.log" 2>&1 || status=1
		stop_server; show "$OUT/anzeige.log" ;;
	zielkarte)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		start_server zielkarte --map coast --bots off
		godot -- --connect="127.0.0.1:$PORT" --class=rifle --name=Mensch --input-test=naval >"$OUT/zielkarte.log" 2>&1 || status=1
		stop_server; show "$OUT/zielkarte.log" ;;
	beiboot)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		for map in coast insel; do
			start_server beiboot --map $map --bots off
			godot -- --connect="127.0.0.1:$PORT" --class=rifle --name=Mensch --input-test=davit >"$OUT/beiboot-$map.log" 2>&1 || status=1
			stop_server; show "$OUT/beiboot-$map.log"
		done ;;
	marken)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		start_server marken --map coast --bots off
		godot -- --connect="127.0.0.1:$PORT" --class=medic --name=Rufer --input-test=ping >"$OUT/marken-a.log" 2>&1 & a=$!
		godot -- --connect="127.0.0.1:$PORT" --class=sniper --name=Kapitän --input-test=ping >"$OUT/marken-b.log" 2>&1 & b=$!
		wait $a || status=1; wait $b || status=1
		stop_server; show "$OUT/marken-a.log" "$OUT/marken-b.log" ;;
	tasten)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		start_server tasten --map flusstal --bots off
		godot -- --connect="127.0.0.1:$PORT" --class=rifle --name=Mensch --input-test=keys >"$OUT/tasten.log" 2>&1 || status=1
		stop_server; show "$OUT/tasten.log" ;;
	schraenke)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		start_server schraenke --map coast:back:once --bots off
		godot -- --connect="127.0.0.1:$PORT" --class=rifle --name=Mensch --input-test=locker >"$OUT/schraenke.log" 2>&1 || status=1
		stop_server; show "$OUT/schraenke.log" ;;
	moerser)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		start_server moerser --map insel:back --players 16
		godot -- --connect="127.0.0.1:$PORT" --class=sniper --name=Mensch --input-test=mortar >"$OUT/moerser.log" 2>&1 || status=1
		stop_server; show "$OUT/moerser.log" ;;
	loadout)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		start_server loadout --map insel --bots off
		# Rotpunkt, kurzer Schalldämpfer, Vordergriff, langes Magazin, Laser
		godot -- --connect="127.0.0.1:$PORT" --class=rifle --name=Mensch --kit=1353 --input-test=kit >"$OUT/loadout.log" 2>&1 || status=1
		stop_server; show "$OUT/loadout.log" ;;
	highlights)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		start_server highlights --map flugplatz $(versus 8) --difficulty 0 --time 1
		godot -- --connect="127.0.0.1:$PORT" --class=sniper --name=Mensch --input-test=highlights >"$OUT/highlights.log" 2>&1 || status=1
		stop_server; show "$OUT/highlights.log" ;;
	abbruch)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		start_server abbruch --map flusstal $(versus 8) --difficulty 0
		godot -- --connect="127.0.0.1:$PORT" --class=medic --name=Mensch --input-test=resume >"$OUT/abbruch.log" 2>&1 || status=1
		stop_server; show "$OUT/abbruch.log" ;;
	verwaltung)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		# Startet seine Server selbst, wie der Host im Startmenü (UDP 47800).
		"$GODOT" --headless --path client --script res://tests/minimap_test.gd >"$OUT/minimap.log" 2>&1 || status=1
		"$GODOT" --headless --path client --script res://tests/settings_test.gd >"$OUT/settings.log" 2>&1 || status=1
		"$GODOT" --headless --path client --script res://tests/bindings_test.gd >"$OUT/bindings.log" 2>&1 || status=1
		"$GODOT" --headless --path client --script res://tests/barrel_test.gd >"$OUT/barrel.log" 2>&1 || status=1
		"$GODOT" --headless --path client --script res://tests/kit_test.gd >"$OUT/kit.log" 2>&1 || status=1
		"$GODOT" --headless --path client --script res://tests/collapse_test.gd >"$OUT/collapse.log" 2>&1 || status=1
		"$GODOT" --headless --path client --script res://tests/plane_test.gd >"$OUT/plane.log" 2>&1 || status=1
		# Eigenes Heimverzeichnis: Die Probe spielt wie ein Mensch und merkt sich dabei Einstellungen.
		mkdir -p "$OUT/home"
		HOME="$OUT/home" "$GODOT" --headless --path client --script res://tests/admin_probe.gd >"$OUT/verwaltung.log" 2>&1 || status=1
		grep -E "^CHECK|SCRIPT ERROR" "$OUT/verwaltung.log" ;;
	datenschutz)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		# Mehrere Pakete lang, damit auch das Zusammensetzen mit Verlust geprüft ist.
		{ echo "Betreiber: Testserver, [b]kein BBCode[/b]"; for i in $(seq 1 80); do echo "Absatz $i: Der Server speichert Prüfgrößen für die Übertragung."; done; } >"$OUT/datenschutz.txt"
		start_server datenschutz --map flusstal --bots off --sim-loss 5 --privacy "$OUT/datenschutz.txt"
		"$GODOT" --headless --path client --script res://tests/privacy_probe.gd -- "--port=$PORT" "--text=$OUT/datenschutz.txt" >"$OUT/datenschutz.log" 2>&1 || status=1
		stop_server; show "$OUT/datenschutz.log" ;;
	bericht)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		rm -rf "$OUT/bugreports"
		start_server bericht --map flusstal $(versus 8) --difficulty 0 --bug-reports "$OUT/bugreports" --sim-loss 3
		godot -- --connect="127.0.0.1:$PORT" --class=rifle --name=Mensch --input-test=report >"$OUT/bericht.log" 2>&1 || status=1
		stop_server; show "$OUT/bericht.log"
		tools/bugreport.sh "$OUT"/bugreports/*.zip >"$OUT/bericht-auswertung.log" 2>&1 || status=1
		grep -E "SCRIPT ERROR|Beschreibung|Aufzeichnung" "$OUT/bericht-auswertung.log" || status=1
		# Echte Gefechte: Die Auswertung muss zu jedem Schuss dasselbe sagen wie der Server.
		start_server bericht-kampf --map stadt $(versus 24) --difficulty 1 --bug-reports ""
		godot -- --connect="127.0.0.1:$PORT" --class=rifle --name=Anna --autopilot=stadt --input-test=report >"$OUT/bericht-kampf.log" 2>&1 || status=1
		stop_server; grep -E "bericht\]|SCRIPT ERROR|UNKLAR" "$OUT/bericht-kampf.log" ;;
	defeat)
		start_server defeat $(versus 14) --difficulty 4 --supply 0
		client defeat-a defeat rifle Anna || status=1
		stop_server; show "$OUT/defeat-a.log" ;;
	input)
		# Tastatur- und Mausereignisse statt Autopilot: der Weg eines Menschen.
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		for cls in rifle medic engineer; do
			start_server input $(versus 8) --difficulty 0
			godot -- --connect="127.0.0.1:$PORT" --class="$cls" --name=Mensch --input-test=1 >"$OUT/input-$cls.log" 2>&1 || status=1
			stop_server; show "$OUT/input-$cls.log"
		done
		start_server input $(versus 8) --difficulty 0
		godot -- --connect="127.0.0.1:$PORT" --class=sniper --name=Mensch --input-test=1 >"$OUT/input.log" 2>&1 || status=1
		stop_server; show "$OUT/input.log" ;;
	gear)
		if [ -n "${APP:-}${PACK:-}" ]; then echo "(nur gegen das Projekt, Tests sind nicht im Export)"; return; fi
		for cls in rifle sniper medic engineer; do
			start_server gear --map flusstal $(versus 8) --difficulty 0
			godot -- --connect="127.0.0.1:$PORT" --class="$cls" --name=Mensch --input-test=gear >"$OUT/gear-$cls.log" 2>&1 || status=1
			stop_server; show "$OUT/gear-$cls.log"
		done ;;
	esac
}

case "${1:-all}" in
all) run coop; run heal; run revive; run death; run defeat; run input; run gear; run flusstal; run flugplatz; run silo; run siloback; run stadt; run stadtback; for map in hafen oelfeld polar staudamm dschungel bunker; do run "$map"; run "${map}back"; done; run flug; run besatzung; run schwimmen; run frei; run verlust; run wechsel; run baeume; run selbst; run sitz; run seiten; run nacht; run wetter; run anzeige; run zielkarte; run beiboot; run marken; run tasten; run schraenke; run loadout; run moerser; run highlights; run abbruch; run verwaltung; run bericht; run datenschutz ;;
*) for name in "$@"; do run "$name"; done ;;
esac
[ $status -eq 0 ] && echo "E2E: bestanden" || echo "E2E: FEHLGESCHLAGEN (Logs in $OUT)"
exit $status
