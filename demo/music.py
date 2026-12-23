from pathlib import Path
import wave

import numpy as np

RATE = 44100
BAR = RATE * 5 // 6
TAU = 2 * np.pi
rng = np.random.default_rng(1668)
mix = np.zeros((36 * BAR, 2))

# One dot holds a note for another sixteenth. A dash starts a rest.
call = 'D5... A4. F5.. E5 D5.'
answer = 'Bb4.. F4 D5... C5. Bb4.'
turn = 'C#5... A4 E4 Bb4.. A4 G4.'
melody = [
    '', 'A3. -. E5. -. C#5. -.',
    call, answer, 'G4. D5. Bb4 A4 G4. Eb5.. D5', turn, 'F4. A4. D5.. A4 F5. E5.',
    'D5. - A4 - F5. - E5. D5.', 'C5. - G4 - E5. - D5. C5.', 'A4. E5. C#5 Bb5 A5. -...',
    'D5. A5 F5 D6.... D5..',
    'G4..... D4. Bb4...', 'F4.... D4 Bb3.. D4..', 'Eb4... Bb3. G4.. F4 Eb4.', 'E4.. C#4.. Bb4... A4.',
    'D5... A4. F5.. E5 C#5.', 'Eb5.. Bb4. G5... F5 D5.', 'D#5. F#5.. B4. D#5.. C#5.', 'A4. E5. C#5.. Bb4....',
    'D5..... A4.. F5..', 'E5... D5. Bb4... F4.',
    'D5.. A4 F5. D6. C6 A5 F5.', 'Eb5.. Bb4 G5. Db6. Bb5 G5 Eb5.',
    'D4.. - G4.. - A4.. -', 'Bb4.. - D5.. - E5. G5.', 'Bb5. A5. C#6. -.....',
    call, answer, turn, 'D5....... A4...', 'F5......... E5.',
    'D5. Bb4 G4 D5. G5. Bb5. A5 G5', 'E5 C#5 Bb4 G4 E4 A4 C#5.. -..', 'D5...........', '', '',
]
roots = 'D D D Bb G A D D C A D G Bb Eb A D Eb B A D Bb D Eb G E A D Bb A D Bb G A D'.split()
scale = {'C': 0, 'D': 2, 'E': 4, 'F': 5, 'G': 7, 'A': 9, 'B': 11}


def pitch(name):
    return scale[name[0]] + ('#' in name) - ('b' in name) + 12 * (int(name[-1]) + 1)


def sample(bar):
    return round(bar * BAR)


def clock(bars):
    return np.arange(sample(bars)) / RATE


def add(bar, signal, gain, pan=0):
    start = sample(bar)
    out = mix[start:start + len(signal)]
    out += signal[:len(out), None] * (gain * np.sqrt([1 - pan, 1 + pan]))


def envelope(t, attack=.002, release=.009):
    return np.minimum(t / attack, 1) * np.minimum((t[-1] - t) / release, 1)


def phase(note, t, bend=0):
    freq = 440 * np.exp2((note - 69 + bend) / 12)
    return t * freq if np.isscalar(freq) else np.cumsum(freq) / RATE


def pulse(p, duty):
    # Round both pulse edges over six samples to roll off harmonics before Nyquist.
    half = 3 * np.gradient(p)
    edge = np.abs((p - duty * .5 + .5) % 1 - .5)
    x = np.clip((duty * .5 - edge) / half, -1, 1)
    return x * (1.5 - .5 * x * x) + 1 - 2 * duty


def lead(b, at, n, length):
    pluck = 7 <= b <= 9 or 23 <= b <= 25
    deep = b in (19, 20)
    wild = 15 <= b <= 18 or 26 <= b <= 28
    t = clock(length * (.97 if deep else .92))
    bend = (.32 if wild else .13) * np.sin(TAU * 6.2 * t) * np.minimum(8 * t, 1)
    bend -= (2 if wild else .55) * np.exp(-t / .014)
    bend += (.29 if wild or deep else .055) * np.sin(TAU * 1.7 * (at * 5/6 + t))
    if 15 <= b <= 18:
        bend -= (b - 14) * .8 * (t / t[-1]) ** 5
    p = phase(n, t, bend)
    env = envelope(t, .004, .019) * (.73 + .27 * np.exp(-22 * t))
    if deep:
        bell = np.sin(TAU * p) + .32 * np.sin(TAU * p * 2.013)
        add(at, bell * env * np.exp(-3 * t), .37, -.24)
        add(at, np.sin(TAU * p * .989) * env, .16, .45)
        return
    if pluck:
        env *= np.exp(-14 * t)
    if b == 33:
        env *= np.exp(-4 * t)
    duty = .125 if pluck else (.25 if wild else .5)
    pwm = duty + .045 * np.sin(TAU * 3.2 * t)
    voice = .68 * pulse(p, pwm) + .47 * np.sin(TAU * p)
    add(at, voice * env, .27, -.08)
    twin = p * (1.012 if wild else 1.004) + .13
    add(at, pulse(twin, .25) * env, .102, .57)
    if b in (10, 21, 22) or 26 <= b <= 32:
        add(at, pulse(p / 2, .5) * env, .082, -.63)


def rhythm(b, root, chord):
    fish = 7 <= b <= 9
    heavy = 11 <= b <= 14
    fuse = 23 <= b <= 25
    frantic = b in (17, 21, 22, 26, 27, 28, 31, 32)
    level = .54 if fish or fuse else 1
    if b in (19, 20):
        t = clock(1)
        add(b, np.sin(TAU * phase(root + 12, t)) * envelope(t, .1, .16), .16)
        return
    for tick in ([0, 6] if heavy else [0, 4, 6, 10]):
        n = root + (chord[2] if tick == 10 else 0)
        t = clock((5.8 if heavy else 3.85 if tick % 6 == 0 else 1.65) / 12)
        p = phase(n, t, .22 * np.exp(-90 * t))
        tri = np.abs(np.floor(p * 32) % 32 - 15.5) / 8 - 1
        bass = tri + .35 * np.sin(TAU * p * 2)
        attack = .012 if tick or heavy or fuse else .064
        add(b + tick / 12, bass * envelope(t, attack, .025), .239 * level)
    for tick in (0, 2, 3, 4, 6, 8, 9, 10):
        n = root + 12 + (chord[2] if tick in (4, 9) else 12 if tick == 3 else 0)
        t = clock((1.72 if tick % 2 == 0 and tick % 6 != 2 else .8) / 12)
        p = phase(n, t)
        bow = pulse(p, .25 + .14 * np.exp(-40 * t)) + .52 * pulse(p * .994, .5)
        strength = 1 if tick % 6 == 0 else .63 if tick % 2 == 0 else .44
        add(b + tick / 12, bow * envelope(t) * np.exp(-8 * t), .134 * strength * level, -.32)
    if fuse:
        return
    for tick in ([0, 6] if heavy or b in (29, 30) else [0, 5, 9]):
        t = clock(.47 if heavy or b in (29, 30) else .123)
        env = envelope(t, .008, .028) * (.52 + .48 * np.exp(-13 * t))
        if heavy:
            env *= 1 + 1.5 * t
        for j, interval in enumerate(chord[:3]):
            p = phase(root + 24 + interval, t, (j - 1) * .075)
            add(b + tick / 12, pulse(p, .5) * env, .066 * level, (.76, -.67, .22)[j])
    steps = 24 if frantic else 12
    for i in range(steps):
        if heavy and i < 6 or fish and i % 3 == 0:
            continue
        t = clock(.91 / steps)
        n = root + 36 + chord[(0, 2, 1, 3, 2, 1)[i % 6]]
        add(b + i / steps, pulse(phase(n, t), .125) * envelope(t, .001, .004), .065, .7 * (-1)**(i // 3))


def drum(at, kind, gain=1, pan=0):
    t = clock({'kick': .45, 'snare': .32, 'hat': .1, 'crash': 1.4, 'tom': .38}[kind])
    noise = rng.standard_normal(len(t))
    bright = np.diff(noise, prepend=0)
    if kind == 'kick':
        p = 49 * t + 3.45 * (1 - np.exp(-45 * t))
        sound = .81 * np.sin(TAU * p) * np.exp(-13 * t) + .17 * noise * np.exp(-320 * t)
    elif kind == 'tom':
        sound = .57 * np.sin(TAU * (86 * t + 2 * (1 - np.exp(-32 * t)))) * np.exp(-13 * t)
    elif kind == 'snare':
        body = np.sin(TAU * (178 * t + .74 * (1 - np.exp(-70 * t))))
        sound = .40 * body * np.exp(-24 * t) + .23 * noise * np.exp(-16 * t)
    elif kind == 'hat':
        sound = .077 * bright * np.exp(-69 * t)
    else:
        metal = sum(np.sin(TAU * f * t) for f in (3131, 4297, 5669, 7717))
        sound = (.105 * bright + .034 * metal) * np.exp(-4.7 * t)
    add(at, sound * envelope(t, .0007, .008), gain, pan)


def kit(b):
    heavy = 11 <= b <= 14
    busy = b in (16, 17, 21, 22, 26, 27, 28, 31, 32)
    if 23 <= b <= 25:
        for i in range(6):
            drum(b + i / 6, 'hat', 1.1, .5 * (-1)**i)
            drum(b + i / 6, 'tom', .4 if i % 3 == 0 else .13)
        return
    gain = .62 if 7 <= b <= 9 else 1
    if heavy:
        drum(b, 'kick' if b % 2 else 'snare', 1.45)
        drum(b + .5, 'tom', .88)
        t = clock(1)
        swell = rng.normal(size=len(t)) * (t / t[-1]) ** 3
        add(b, swell * envelope(t), .081, .42 * (-1)**b)
    else:
        for i in ([0, 4, 7, 10] if busy else [0, 4, 9]):
            drum(b + i / 12, 'kick', gain * (1 if i == 0 else .71))
        drum(b + .5, 'snare', gain)
    if busy:
        drum(b + .25, 'snare', .42, -.4)
        drum(b + 11/12, 'snare', .58, .4)
    for i in range(0, 12, 1 if busy else 2):
        drum(b + i / 12, 'hat', gain * (.95 if i % 3 == 0 else .52), (-1)**(i // 2) * .48)
    if b in (6, 9, 14, 17, 22, 28, 32):
        for i in range(4):
            drum(b + (8 + i) / 12, 'tom', .42 + i * .13, .66 - .4 * i)


for b, line in enumerate(melody):
    tick = 0
    for token in line.split():
        beats = 1 + token.count('.')
        if token[0] != '-':
            lead(b, b + tick / 12, pitch(token.rstrip('.')), beats / 12)
        tick += beats
    assert tick == (12 if line else 0), b

# Keep the stereo echoes off the kit and bass.
for lag, gain in ((1/6, .16), (3/8, .105), (2/3, .062)):
    delay = sample(lag)
    mix[delay:] += mix[:-delay, ::-1] * gain

for b in range(2, 33):
    name = roots[b]
    root = pitch(name + ('1' if name in ('G', 'A', 'Bb', 'B') else '2'))
    third = 3 if name in ('D', 'G', 'E') else 4
    chord = [0, third, 6 if name == 'E' else 7, 10 if name == 'A' or b == 22 else 12]
    rhythm(b, root, chord)
    if b not in (19, 20):
        kit(b)

for b in (2, 5, 7, 10, 11, 13, 15, 17, 21, 23, 26, 29, 31, 33):
    impact = b in (2, 10, 21, 26, 33)
    drum(b, 'crash', 1.34 if impact else .69, -.23)
    if impact:
        drum(b, 'snare', .91)
        t = clock(.88)
        p = phase(38, t, 21 * np.exp(-24 * t))
        add(b, pulse(p, .42) * np.exp(-6 * t) * envelope(t), .31, .14)

for i, n in enumerate((38, 62, 74, 81, 50, 77)):
    t = clock(.14)
    p = phase(n, t, -7 * np.exp(-37 * t))
    add(i / 6, pulse(p, .25) * envelope(t), .066 + i * .018, (-1)**i * .7)
for i in range(8):
    drum(1 + i / 8, 'snare', .16 + i * .076, .5 - .15 * i)

t = clock(1)
arc = 63 + 31 * np.sin(np.pi * (t / t[-1]) ** 1.52) + .5 * np.sin(TAU * 12 * t)
add(25, np.sin(TAU * phase(arc, t)) * envelope(t, .08, .064), .24, .33)
drum(33, 'kick', 1.53)
t = clock(3)
for n, gain, pan in ((26, .43, 0), (38, .36, 0), (45, .22, -.58), (50, .26, .51), (57, .15, .64), (65, .14, -.62)):
    p = phase(n, t, .11 * np.sin(TAU * 3.5 * t) + 4 * np.exp(-65 * t))
    tone = np.sin(TAU * p) if n <= 38 else pulse(p, .25)
    add(33, tone * np.exp(-(1.8 + n / 90) * t) * envelope(t, .004, .2), gain, pan)


def slice_at(bar, length):
    return mix[sample(bar):sample(bar + length)]


def stutter(bar, division, count):
    src = slice_at(bar, 1 / division).copy()
    src *= envelope(np.arange(len(src)) / RATE, .0015, .003)[:, None]
    for repeat in range(count):
        dest = slice_at(bar + repeat / division, 1 / division)
        size = min(len(dest), len(src))
        dest[:size] = src[:size] * (.94 ** repeat)


for edit in ((.5, 12, 4), (1.5, 24, 9), (4.75, 12, 3), (6.5, 6, 3), (8.75, 24, 6),
             (12.5, 12, 5), (15.75, 24, 6), (17.5, 12, 4), (21.75, 24, 6), (22.5, 6, 3),
             (24.75, 12, 3), (26.75, 24, 6), (28.5, 12, 6), (32.5, 24, 6), (34.5, 12, 4)):
    stutter(*edit)

for bar, length, stride in ((0, .75, 6), (1.5, .5, 9), (5.75, .25, 4), (9.5, .5, 5),
                            (16.5, .5, 7), (22.5, .5, 5), (27.5, .5, 6), (34, 1, 9)):
    part = slice_at(bar, length)
    part[:] = np.repeat(np.round(part[::stride] * 23) / 23, stride, axis=0)[:len(part)]

for bar in (3.75, 8.25, 14.75, 17.75, 21.5, 27.75, 31.75, 34.25):
    part = slice_at(bar, .25)
    part[:] = part[::-1] * envelope(np.arange(len(part)) / RATE, .002, .002)[:, None]

part = slice_at(18, 1)
x = np.linspace(0, 1, len(part))
for ch in part.T:
    ch[:] = np.interp((x - x ** 3 / 3) * len(ch), np.arange(len(ch)), ch) * (1 - x ** 12)

def filter_audio(audio, cutoff):
    freq = np.fft.rfftfreq(len(audio), 1 / RATE)
    response = (1 - np.exp(-(freq / 29) ** 4)) / (1 + (freq / cutoff) ** 6)
    for ch in audio.T:
        ch[:] = np.fft.irfft(np.fft.rfft(ch) * response, len(ch))


submerged = slice_at(19, 2)
filter_audio(submerged, 790)
submerged *= envelope(clock(2), .008, .052)[:, None]
filter_audio(mix, 12300)
side = (mix[:, 0] - mix[:, 1]) * .5
mix[:, 0] += side
mix[:, 1] -= side
for end, bars in ((2, 1/8), (10, 1/8), (26, 1/24), (33, 1/4), (36, 1/8)):
    slice_at(end - bars, bars)[:] = 0
    ramp = slice_at(end - bars - 1/24, 1/24)
    ramp *= np.linspace(1, 0, len(ramp))[:, None]
    if end < 36:
        slice_at(end, 1/24)[:40] *= np.linspace(0, 1, 40)[:, None]
mix[:100] *= np.linspace(0, 1, 100)[:, None]
master = .86 * np.tanh(mix * .695)
assert len(master) == 1323000 and np.max(np.abs(master)) <= .89
output = Path('/tmp/boat-demo/music.wav')
output.parent.mkdir(parents=True, exist_ok=True)
with wave.open(str(output), 'wb') as wav:
    wav.setparams((2, 2, RATE, len(master), 'NONE', 'not compressed'))
    wav.writeframes(np.rint(master * 32767).astype('<i2').tobytes())
