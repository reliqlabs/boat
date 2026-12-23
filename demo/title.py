"""The end card: BOAT in plain red Futura, as large as the screen allows. Writes clips/title.mp4."""

import os
import subprocess

from PIL import Image, ImageChops, ImageDraw, ImageFont

FONT = "/System/Library/Fonts/Supplemental/Futura.ttc"
FACE = "Condensed ExtraBold"
SIZE = (1920, 1080)
FILL = 0.975  # of the screen's width
GAPS = (14, -6, -70)  # px between B O, O A and A T; the font's own spacing is loose at this size
OUT = "/tmp/boat-demo/clips/title.mp4"


def font(points):
    for index in range(8):
        face = ImageFont.truetype(FONT, points, index=index)
        if face.getname()[1] == FACE:
            return face
    raise SystemExit(f"no {FACE} in {FONT}")


def letter(face, char):
    image = Image.new("RGB", (face.size * 2, face.size * 2), "black")
    ImageDraw.Draw(image).text((face.size // 2, face.size // 2), char, fill=(255, 0, 0), font=face)
    return image.crop(image.getbbox())


def card():
    room = SIZE[0] * FILL - sum(GAPS)
    points = int(1000 * room / sum(letter(font(1000), c).width for c in "BOAT"))
    letters = [letter(font(points), c) for c in "BOAT"]
    image = Image.new("RGB", SIZE, "black")
    x = (SIZE[0] - sum(l.width for l in letters) - sum(GAPS)) // 2
    for l, gap in zip(letters, (*GAPS, 0)):
        y = (SIZE[1] - l.height) // 2
        # Lighter wins, so letters may tuck into each other's corners.
        spot = (x, y, x + l.width, y + l.height)
        image.paste(ImageChops.lighter(image.crop(spot), l), spot)
        x += l.width + gap
    return image


if __name__ == "__main__":
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    card().save("/tmp/boat-demo/title.png")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-loop", "1", "-framerate", "60", "-i", "/tmp/boat-demo/title.png",
                    "-frames:v", "150", "-c:v", "libx264", "-crf", "6", "-pix_fmt", "yuv444p", OUT], check=True)
