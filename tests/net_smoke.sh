#!/bin/sh
# A guest joins a host who plays too, then a server without a player.
cd "$(dirname "$0")/.."
for HOW in --host --server; do
	godot --headless --path . -- $HOW & HOST=$!
	sleep 2
	godot --headless --path . -- --join 127.0.0.1 --smoke; RC=$?
	kill $HOST
	wait $HOST 2>/dev/null
	[ $RC = 0 ] || exit $RC
done
