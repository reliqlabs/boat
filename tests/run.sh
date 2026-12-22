#!/bin/sh
set -e
cd "$(dirname "$0")/.."
godot --headless --path . --import >/dev/null 2>&1 || true
godot --headless --fixed-fps 60 --path . res://tests/test_units.tscn
godot --headless --fixed-fps 60 --path . res://tests/test_boat.tscn
sh tests/net_smoke.sh
