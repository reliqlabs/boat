"""Render the three crew hails with Python and NumPy."""

import wave
from pathlib import Path

import numpy as np

RATE = 44100
ASSETS = Path(__file__).resolve().parents[1] / "assets"

# Seconds and pitch (Hz) at attack, schwa, h, snarl, stress, glide, i and release.
TAKES = [
    ([0, .070, .180, .255, .355, .495, .735, .855], [96, 107, 84, 102, 131, 116, 88, 76]),
    ([0, .110, .245, .350, .510, .775, 1.070, 1.260], [86, 100, 81, 94, 126, 112, 98, 82]),
    ([0, .045, .115, .170, .230, .310, .455, .535], [108, 93, 89, 123, 147, 129, 99, 84]),
]


def glottis(t, pitch, rng):
    # Perturb each cycle together so the folds still close between pulses.
    jitter = np.interp(t, t[::441], rng.normal(0, .018, len(t[::441])))
    phase = np.cumsum(pitch * (1 + jitter)) / RATE
    cycle = phase.astype(int)
    p = phase - cycle
    # Rosenberg pulse with a fast closing edge for a brassy shout.
    rise = .5 - .5 * np.cos(np.pi * p / .38)
    fall = np.cos(np.pi / 2 * np.clip((p - .38) / (pitch * .00024), 0, 1))
    pulse = np.where(p < .38, rise, fall)
    shimmer = rng.normal(1, .08, cycle[-1] + 1)[cycle]
    growl = 1 + .22 * (1 - 2 * (cycle % 2)) + .17 * np.sin(2 * np.pi * 29 * t)
    return pulse * shimmer * growl


def resonate(source, hz, bandwidth):
    radius = np.exp(-np.pi * bandwidth / RATE)
    angle = 2 * np.pi * hz / RATE
    feedback = 2 * radius * np.cos(angle)
    drive = (1 - radius) * np.sin(angle) * source
    out = np.empty_like(source)
    last = older = 0.0
    for i, (x, a) in enumerate(zip(drive, feedback)):
        older, last = last, x + a * last - radius * radius * older
        out[i] = last
    return out


def hail(take):
    times, notes = TAKES[take]
    t = np.arange(round(times[-1] * RATE)) / RATE
    rng = np.random.default_rng(710 + take)

    def curve(*values):
        return np.interp(t, times, values)

    pitch = curve(*notes)
    if take == 1:
        pitch += curve(0, 0, 0, 0, 0, 3, 10, 7) * np.sin(2 * np.pi * 5.5 * t)
    h = times[2]
    voice = np.interp(t, [0, .018, times[1], h * .91, h * 1.10, times[3]], [0, 1, 1, 0, 0, 1])
    air = np.convolve(rng.normal(size=t.size), np.ones(12) / 12, mode="same")
    source = voice * glottis(t, pitch, rng) + (.014 + .17 * (1 - voice)) * air

    # A long vocal tract brings the formants down four percent.
    f1 = curve(540, 620, 490, 510, 550, 550, 350, 320) * .96
    f2 = curve(1200, 980, 850, 770, 830, 850, 1900, 2020) * .96
    f3 = curve(2740, 2750, 2750, 2210, 2550, 2510, 2500, 2560) * .96
    f4 = curve(3430, 3380, 3350, 3200, 3220, 3280, 3450, 3500) * .96
    f5 = curve(4520, 4450, 4360, 4250, 4300, 4300, 4490, 4520) * .96

    # Cascade the close vowel resonances. Give the shout its own upper band.
    low = resonate(source, f1, 72)
    low = resonate(low * (f2 / 95) - source * curve(0, 0, 0, 0, 0, 0, .17, .2), f2, 95)
    ring = resonate(source, f3, 108) - resonate(source, f4, 160) + .26 * resonate(source, f5, 215)
    chest = np.convolve(source, np.hanning(300) / 149.5, mode="same")
    tract = low + .23 * chest + ring * curve(.27, .27, .24, .13, .18, .18, .115, .085)
    tract *= curve(.36, .65, .68, 1, 1, .95, .83, 0)
    tract *= np.minimum(1, t / .009) * np.minimum(1, (t[-1] - t) / .012)
    sound = np.diff(tract, prepend=0)  # Lip radiation.
    sound *= 32767 * 10 ** (-2 / 20) / np.max(np.abs(sound))
    return np.rint(sound).astype("<i2")


if __name__ == "__main__":
    for i in range(len(TAKES)):
        with wave.open(str(ASSETS / f"ahoy_{i}.wav"), "wb") as wav:
            wav.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
            wav.writeframes(hail(i).tobytes())
