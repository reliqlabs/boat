#!/bin/sh
# Godot exits 0 after a script error, so any error in the output fails the run too.
set -e
cd "$(dirname "$0")/.."
LOG=$(mktemp)
run() {
	"$@" 2>&1 | tee "$LOG"
	! grep -qE "SCRIPT ERROR|FAIL" "$LOG"
}
godot --headless --path . --import >/dev/null 2>&1 || true
run godot --headless --fixed-fps 60 --path . res://tests/test_units.tscn
run godot --headless --fixed-fps 60 --path . res://tests/test_boat.tscn
run godot --headless --fixed-fps 60 --path . res://tests/test_agent.tscn -- --agent --seed 7
# The same run must come out bit for bit the same in another process and at another frame rate.
run godot --headless --fixed-fps 60 --path . res://tests/test_replay.tscn
FIRST=$(grep "^replay" "$LOG")
for fps in 60 23 144; do
	run godot --headless --fixed-fps $fps --path . res://tests/test_replay.tscn
	test "$FIRST" = "$(grep "^replay" "$LOG")" || { echo "FAIL replay differs at $fps fps"; exit 1; }
done
run sh tests/net_smoke.sh
grep -q "SMOKE OK" "$LOG"
