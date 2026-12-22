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
run sh tests/net_smoke.sh
grep -q "SMOKE OK" "$LOG"
