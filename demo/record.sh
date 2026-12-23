#!/bin/sh
# sh demo/record.sh <shot> [dry]
# Plays demo/shots/<shot>.gd in a private copy of the game and films every clip it rolls into
# /tmp/boat-demo/clips/<clip>.mp4, with a contact sheet in /tmp/boat-demo/sheets/<clip>.png.
# A game/ folder there, if any, overrides the last commit. LIVE=1 films the working tree instead of the last commit.
# dry runs it without a window or film, to try out the action quickly; prints come through either way.
SHOT=$1
OUT=/tmp/boat-demo
ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$OUT/work/$SHOT
rm -rf "$WORK"
mkdir -p "$WORK" "$OUT/clips" "$OUT/sheets"
# The game comes from the last commit, so work in progress cannot spoil a take.
git -C "$ROOT" archive HEAD | tar -x -C "$WORK" --exclude addons --exclude demo
[ -d "$OUT/game" ] && rsync -a "$OUT/game/" "$WORK/"
[ -n "$LIVE" ] && rsync -a "$ROOT/scripts" "$ROOT/shaders" "$ROOT/assets" "$WORK/"
mkdir -p "$WORK/demo/shots"
cp "$ROOT/demo/stage.gd" "$ROOT/demo/actor.gd" "$WORK/demo/"
cp "$ROOT/demo/shots/$SHOT.gd" "$WORK/demo/shots/" || exit 1
PORT=$((26000 + $(printf %s "$SHOT" | cksum | cut -d' ' -f1) % 3000))
sed -i '' "s/PORT := 24565/PORT := $PORT/" "$WORK/scripts/net.gd"
sed -i '' 's/MOUSE_MODE_CAPTURED/MOUSE_MODE_VISIBLE/g' "$WORK"/scripts/*.gd
# The director may set the wind; the game itself only lets it drift.
sed -i '' 's/^func base_speed() -> float:/var forced := 0.0\
\
\
func base_speed() -> float:\
	if forced > 0.0:\
		return forced/' "$WORK/scripts/sea.gd"
sed -i '' "s|^Net=.*|&\\
Shot=\"*res://demo/shots/$SHOT.gd\"|; s/^window\/size\/viewport_width=.*/window\/size\/viewport_width=960\\
window\/size\/no_focus=true/; s/^window\/size\/viewport_height=.*/window\/size\/viewport_height=540/; s/^window\/size\/window_width_override=.*/window\/size\/window_width_override=960/; s/^window\/size\/window_height_override=.*/window\/size\/window_height_override=540/" "$WORK/project.godot"
printf '\n[editor]\n\nmovie_writer/video_quality=1.0\nmovie_writer/mjpeg_quality=1.0\n' >> "$WORK/project.godot"
godot --headless --path "$WORK" --import 2>&1 | grep -E "SCRIPT ERROR|Parse Error|at: GDScript" && exit 1
LOG=$WORK/log.txt
if [ "$2" = dry ]; then
	timeout 240 godot --headless --fixed-fps 60 --path "$WORK" -- --host --seed 7 > "$LOG" 2>&1
else
	timeout 280 godot --path "$WORK" --write-movie "$WORK/film.avi" --fixed-fps 60 --disable-vsync -- --host --seed 7 > "$LOG" 2>&1
fi
grep -vE "^(Godot|Metal|Movie|$)|S_API|breakpad|SteamInternal|^[-]+$|Done recording|frames at|render time|Encoding time" "$LOG"
[ "$2" = dry ] && exit 0
awk '/^ROLL/ { from[$2] = $3 } /^CUT/ { print $2, from[$2], $3 }' "$LOG" | while read -r CLIP FROM TO; do
	ffmpeg -nostdin -v error -y -i "$WORK/film.avi" -vf "trim=start_frame=$FROM:end_frame=$TO,setpts=PTS-STARTPTS" -an -r 60 -c:v libx264 -qp 8 -preset fast -pix_fmt yuv444p "$OUT/clips/$CLIP.mp4"
	N=$(ffprobe -v error -count_frames -select_streams v -show_entries stream=nb_read_frames -of csv=p=0 "$OUT/clips/$CLIP.mp4")
	STEP=$((N / 12)); [ $STEP -lt 1 ] && STEP=1
	ffmpeg -nostdin -v error -y -i "$OUT/clips/$CLIP.mp4" -vf "select=not(mod(n\,$STEP)),scale=640:-1:flags=neighbor,tile=4x3:padding=4" -frames:v 1 "$OUT/sheets/$CLIP.png"
	# macOS stops drawing a covered window.
	ffmpeg -nostdin -i "$OUT/clips/$CLIP.mp4" -vf freezedetect=n=0.0005:d=0.1 -an -f null - 2>&1 | grep -q freeze_start && echo "ERROR: $CLIP froze, film it again"
	echo "clip $CLIP: $N frames, $OUT/clips/$CLIP.mp4, sheet every $STEP frames in $OUT/sheets/$CLIP.png"
done
rm -f "$WORK/film.avi"
