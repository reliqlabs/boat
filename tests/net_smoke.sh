#!/bin/sh
cd "$(dirname "$0")/.."
godot --headless --path . -- --host & HOST=$!
sleep 2
godot --headless --path . -- --join 127.0.0.1 --smoke; RC=$?
kill $HOST
exit $RC
