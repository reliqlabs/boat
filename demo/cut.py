import argparse
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw

# Clip, first frame in the film, first frame of the clip used. Each runs until the next. A bar of music is 50 frames.
EDITS = [
    ("cast_off", 0, 0),
    ("wind", 100, 0),
    ("race_wide", 200, 24),
    ("boom", 350, 0),  # knocks him overboard on the beat at 400
    ("troll", 500, 0),  # and he goes in after the fish on the beat at 650
    ("rollers", 700, 0),
    ("bail", 850, 0),
    ("strike_island", 950, 0),  # lightning strikes a tree on the first frame's beat
    ("storm", 1050, 5),  # and a boat on the beat at 1075
    ("capsize", 1150, 40),
    ("under", 1350, 0),
    ("night", 1450, 0),
    ("island", 1577, 0),  # hits the beach on the beat at 1600
    ("lantern", 1750, 0),  # smashes on the beat at 1850
    ("burn_close", 1900, 0),
    ("douse", 2000, 0),
    ("pier", 2150, 0),
    ("finale", 2300, 0),  # the whale lands on the beat at 2450
    ("title", 2550, 0),
]
FRAMES = 2700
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
    music = WORK / "music.wav"
    if not music.is_file():
        missing.append(f"{music}: missing")
    if missing:
        sys.exit("The film was left alone. Film or make these first:\n" + "\n".join(missing))
    inputs += ["-i", music]
    length = FRAMES // FPS
    audio = ["-map", f"{len(EDITS)}:a", "-af", f"apad=whole_dur={length},atrim=duration={length}",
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
