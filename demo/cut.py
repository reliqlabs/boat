import argparse
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw

# Clip, first frame in the film, first frame of the clip used. Each runs until the next. The song keeps 120 beats a
# minute, so a beat is 30 frames.
EDITS = [
    ("wind", 0, 0),
    ("race_wide", 120, 24),
    ("race_aboard", 240, 0),
    ("storm", 300, 0),  # lightning strikes on the beat at 330
    ("waves_deck", 390, 0),
    ("capsize", 450, 40),
    ("under", 600, 0),  # the song goes quiet
    ("fishing", 720, 0),
    ("fish_landed", 900, 0),
    ("sunset", 960, 0),
    ("lantern", 1050, 10),  # smashes on the beat at 1140
    ("burn_close", 1230, 0),
    ("burn_wide", 1380, 0),
    ("island", 1477, 0),  # hits the beach on the beat at 1500
    ("black", 1620, 0),  # the song holds its breath
    ("title", 1650, 0),  # and ends
]
FRAMES = 1800
SONG = Path(__file__).with_name("Salt_Spray_and_Steel.mp3")
SONG_START = 30.09  # s, puts its last chord on the title
FPS = 60
WORK = Path("/tmp/boat-demo")
FILM = Path(__file__).with_name("boat-demo.mp4")


def frame_count(path):
    if not path.is_file():
        return 0
    result = subprocess.run([
        "ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=nb_frames",
        "-of", "csv=p=0", path,
    ], capture_output=True, text=True)
    count = result.stdout.strip()
    return int(count) if count.isdecimal() else 0


def end_of(index):
    return EDITS[index + 1][1] if index + 1 < len(EDITS) else FRAMES


def cut(clips):
    inputs, filters, missing = [], [], []
    for index, (name, first, offset) in enumerate(EDITS):
        length = end_of(index) - first
        if name == "black":
            inputs += ["-f", "lavfi", "-i", f"color=black:size=1920x1080:rate={FPS}"]
            filters.append(f"[{index}:v]trim=end_frame={length},format=yuv420p,setsar=1,setpts=PTS-STARTPTS[v{index}]")
            continue
        path = clips / f"{name}.mp4"
        available = frame_count(path)
        if available < offset + length:
            missing.append(f"{path}: {available} frames, need {offset + length}")
        inputs += ["-threads", "2", "-i", path]
        video = f"trim=start_frame={offset}:end_frame={offset + length}"
        if name != "title":
            # The capture uses full-range 4:4:4. Convert its colours before tagging the film.
            video += ",scale=1920:1080:flags=neighbor:out_color_matrix=bt709:out_range=tv,format=yuv420p"
        filters.append(f"[{index}:v]{video},setsar=1,setpts=PTS-STARTPTS[v{index}]")

    streams = "".join(f"[v{i}]" for i in range(len(EDITS)))
    filters.append(f"{streams}concat=n={len(EDITS)},settb=1/{FPS},setpts=N,"
                   "setparams=colorspace=bt709:color_primaries=bt709:color_trc=bt709:range=tv[film]")
    if not SONG.is_file():
        missing.append(f"{SONG}: missing")
    if missing:
        sys.exit("The film was left alone. Film or make these first:\n" + "\n".join(missing))
    inputs += ["-i", SONG]
    sound = f"atrim=start={SONG_START}:duration=30,asetpts=PTS-STARTPTS,volume=-2.5dB,afade=t=in:d=0.01,afade=t=out:st=29.7:d=0.3,apad=whole_dur=30"
    audio = ["-map", f"{len(EDITS)}:a", "-af", sound,
             "-c:a", "aac", "-b:a", "256k"]
    subprocess.run([
        "ffmpeg", "-loglevel", "error", "-y", *inputs, "-filter_complex_threads", "4",
        "-filter_complex", ";".join(filters), "-map", "[film]", *audio,
        "-r", str(FPS), "-c:v", "libx264", "-profile:v", "high", "-crf", "16", "-preset", "slow",
        "-pix_fmt", "yuv420p", "-movflags", "+faststart", FILM,
    ], check=True)


def sheet():
    samples = [(name, frame) for index, (name, first, _) in enumerate(EDITS)
               for frame in (first, (first + end_of(index)) // 2, end_of(index) - 1)]
    select = "+".join(f"eq(n,{frame})" for _, frame in samples)
    rows = len(EDITS)
    pixels = subprocess.check_output([
        "ffmpeg", "-loglevel", "error", "-i", FILM, "-vf",
        f"select='{select}',scale=384:216:flags=area,pad=384:244:0:28,tile=3x{rows}",
        "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgb24", "pipe:1",
    ])
    image = Image.frombytes("RGB", (3 * 384, rows * 244), pixels)
    draw = ImageDraw.Draw(image)
    for index, (name, frame) in enumerate(samples):
        row, col = divmod(index, 3)
        label = f"{name}    {frame / FPS:06.3f} s    frame {frame}"
        draw.text((col * 384 + 8, row * 244 + 4), label, font_size=17, fill="white")
    image.save(WORK / "sheet.png")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--clips", type=Path, default=WORK / "clips")
    parser.add_argument("--sheet", action="store_true")
    args = parser.parse_args()
    WORK.mkdir(parents=True, exist_ok=True)
    cut(args.clips)
    if args.sheet:
        sheet()
