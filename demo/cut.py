import argparse
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw

# Clip, first bar, exclusive end bar, source in-point in seconds.
EDITS = [
    ("wind",        0,  2, 0.0),
    ("race_wide",   2,  5, 0.0),
    ("race_aboard", 5,  7, 0.0),
    ("fishing",     7, 10, 0.0),
    ("fish_landed", 10, 11, 0.0),
    ("waves_wide", 11, 13, 0.0),
    ("waves_deck", 13, 15, 0.0),
    ("capsize",    15, 19, 0.0),
    ("under",      19, 21, 0.0),
    ("island",     21, 24, 0.0),
    ("lantern",    24, 27, 0.0),
    ("burn_close", 27, 29, 0.0),
    ("burn_wide",  29, 31, 0.0),
    ("sunset",     31, 33, 0.0),
    ("title",      33, 36, 0.0),
]
BAR = 50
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


def cut(clips):
    assert EDITS[0][1] == 0 and EDITS[-1][2] == 36
    assert all(a[2] == b[1] for a, b in zip(EDITS, EDITS[1:]))
    inputs, filters = [], []
    for index, (name, first, end, start) in enumerate(EDITS):
        path = clips / f"{name}.mp4"
        offset = round(start * FPS)
        length = (end - first) * BAR
        available = frame_count(path)
        if available < offset + length:
            reason = f"{available} frames" if available else "missing or unreadable"
            print(f"Warning: {path} ({reason}), need {offset + length}. Using a slate.", file=sys.stderr)
            slate = WORK / "slates" / f"{name}.png"
            slate.parent.mkdir(exist_ok=True)
            image = Image.new("RGB", (960, 540), "#131518")
            ImageDraw.Draw(image).text((480, 270), name, font_size=56, anchor="mm", fill="white")
            image.save(slate)
            inputs += ["-framerate", str(FPS), "-i", slate]
            video = f"scale=1920:1080:flags=neighbor,format=yuv420p,loop=size=1:loop={length - 1}"
        else:
            inputs += ["-threads", "2", "-i", path]
            video = f"trim=start_frame={offset}:end_frame={offset + length}"
            if name != "title":
                # The capture uses full-range 4:4:4. Convert its colours before tagging the film.
                video += ",scale=1920:1080:flags=neighbor:out_color_matrix=bt709:out_range=tv,format=yuv420p"
        filters.append(f"[{index}:v]{video},setsar=1,setpts=PTS-STARTPTS[v{index}]")

    streams = "".join(f"[v{i}]" for i in range(len(EDITS)))
    filters.append(f"{streams}concat=n={len(EDITS)},settb=1/{FPS},setpts=N,"
                   "setparams=colorspace=bt709:color_primaries=bt709:color_trc=bt709:range=tv[film]")
    audio = []
    music = WORK / "music.wav"
    if music.exists():
        inputs += ["-i", music]
        audio = ["-map", f"{len(EDITS)}:a", "-af", "apad=whole_dur=30,atrim=duration=30",
                 "-c:a", "aac", "-b:a", "256k"]
    subprocess.run([
        "ffmpeg", "-loglevel", "error", "-y", *inputs, "-filter_complex_threads", "4",
        "-filter_complex", ";".join(filters), "-map", "[film]", *audio,
        "-r", str(FPS), "-c:v", "libx264", "-profile:v", "high", "-crf", "16", "-preset", "slow",
        "-pix_fmt", "yuv420p", "-movflags", "+faststart", FILM,
    ], check=True)


def sheet():
    samples = [(name, frame) for name, first, end, _ in EDITS
               for frame in (first * BAR, (first + end) * BAR // 2, end * BAR - 1)]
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
