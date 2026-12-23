"""Render one clap of thunder with Python and NumPy."""

import wave
from pathlib import Path

import numpy as np

RATE = 44100
LENGTH = 6.5  # s
OUT = Path(__file__).resolve().parents[1] / "assets" / "thunder.wav"


def noise(rng, low, high):
    """Noise between two frequencies (Hz), louder toward the low end."""
    n = int(RATE * LENGTH)
    hz = np.fft.rfftfreq(n, 1 / RATE)
    shape = np.where((hz > low) & (hz < high), 1 / np.sqrt(np.maximum(hz, 1)), 0)
    out = np.fft.irfft(np.fft.rfft(rng.normal(size=n)) * shape, n)
    return out / np.abs(out).max()


def main():
    rng = np.random.default_rng(3)
    t = np.arange(int(RATE * LENGTH)) / RATE
    # A tearing crack, then rolls that arrive from farther and farther up the bolt.
    crack = noise(rng, 300, 7000) * np.exp(-t / .09) * (1 + rng.normal(size=t.size) * .5)
    body = noise(rng, 45, 420) * np.exp(-t / .55)
    rolls = np.zeros_like(t)
    for at in np.sort(rng.uniform(.25, 4.2, 11)):
        since = t - at
        rolls += np.where(since > 0, np.minimum(since / .07, 1) * np.exp(-since / rng.uniform(.25, .7)), 0) * rng.uniform(.3, 1) * np.exp(-at / 2.6)
    clap = np.tanh(1.5 * (1.0 * crack + 1.3 * body + 1.1 * noise(rng, 35, 190) * rolls))
    clap *= np.minimum(1, np.minimum(t / .002, (LENGTH - t) / .8))
    clap *= .89 / np.abs(clap).max()
    with wave.open(str(OUT), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes((clap * 32767).astype("<i2").tobytes())


if __name__ == "__main__":
    main()
