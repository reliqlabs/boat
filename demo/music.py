from pathlib import Path
import wave

import numpy as np

RATE = 44100
BAR = RATE * 5 // 6
TAU = 2 * np.pi
rng = np.random.default_rng(1668)
mix = np.zeros((61 * BAR, 2))

# One dot holds a note for another sixteenth. A dash starts a rest.
call = 'D5... A4. F5.. E5 D5.'
answer = 'Bb4.. F4 D5... C5. Bb4.'
turn = 'C#5... A4 E4 Bb4.. A4 G4.'
score = {
    'cast': [('', ''), ('', 'A3. -. E5. -. C#5. -.')],
    'race': [('D', call), ('Bb', answer), ('G', 'G4. D5. Bb4 A4 G4. Eb5.. D5'),
             ('A', turn), ('D', 'F4. A4. D5.. A4 F5. E5.')],
    'ram': [('D', 'D4 D4 F4 D4 A4 D4 Bb4 D4 C#5 D4 E5 F5'), ('G', 'G5... D5. Bb4.. G4. -'),
            ('A', 'A4.. C#5.. E5 C#5 A4 G4..')],
    'boom': [('F', 'C5.. D5 - A4 F5.. -..'), ('D', 'A5..... F5.. D5..'), ('A', 'E5... C#5. A4.. E4..')],
    'fish': [('D', 'D5. - A4 - F5. - E5. D5.'), ('C', 'C5. G4. E5. C5 G5 E5. D5 C5'),
             ('A', 'A4 E5 C#5 Bb5 A5 G5 E5 C#5 A4 -..'), ('D', 'D5. A5 F5 D6.... D5..')],
    'storm': [('G', 'G4..... D4. Bb4...'), ('Bb', 'F4.... D4 Bb3.. D4..'),
              ('Eb', 'Eb4... Bb3. G4.. F4 Eb4.'), ('D', 'F5. D5 A4 F4. D5 A4 F5. E5 D5'),
              ('A', 'C#5 A4 E5 C#5 A5. G5 E5 Bb5 A5 G5 E5'), ('D', 'D5..... A4.. F4..'),
              ('Bb', 'D4.. Bb3. F4 C5... Bb4.'), ('G', 'G4... D5. Bb4 A4 G4. D4.'),
              ('A', 'E4.. C#4.. Bb4... A4.')],
    'gybe': [('D', 'D4.... F4. A4.. G4.'), ('Bb', 'Bb4.. A4 Bb4. C5. D5. E5 F5'),
             ('G', 'G5... -. F5... -.'), ('A', '-.. E5... C#5. A4..')],
    'capsize': [('D', 'D5... A4. F5.. E5 C#5.'), ('Eb', 'Eb5.. Bb4. G5... F5 D5.'),
                ('B', 'D#5. F#5.. B4. D#5.. C#5.'), ('A', 'A4. E5. C#5.. Bb4....')],
    'under': [('D', 'D5..... A4.. F5..'), ('Bb', 'E5... D5. Bb4... F4.')],
    'night': [('D', 'D5.... A4.. F5...'), ('Bb', 'D5... Bb4. F4.. A4..'), ('A', 'E5... C#5. A4.. -..')],
    'island': [('D', 'D5.. A4 F5. D6. C6 A5 F5.'), ('Eb', 'Eb5.. Bb4 G5. Db6. Bb5 G5 Eb5.'),
               ('G', 'D5 G5 Bb5. G5 D5 C5. Bb4 D5 G4.')],
    'fuse': [('E', 'Bb4.. - D5.. - E5. G5.'), ('A', 'Bb5. A5. C#6. -.....')],
    'smash': [('D', call), ('Bb', answer), ('A', turn)],
    'buckets': [('D', 'D5 A4 F5 E5 D5. - A5 F5 E5 D5.'),
                ('C', 'G4 E5 D5 C5. G5 E5 D5 C5.. -'),
                ('A', 'C#5. A4 E5. C#5 Bb5 A5 G5 E5 C#5.')],
    'dock': [('F', 'F5... C5. A5.. G5 F5.'), ('C', 'C5.. G4 E5... D5. C5.'),
             ('A', 'C#5.. A4 E4 A4 Bb5.. A5 G5.')],
    'peace': [('D', 'D5....... A4...'), ('Bb', 'F5......... E5.')],
    'whale': [('G', 'G4. D5 G5 Bb5 D6 G6. -...'), ('D', 'D6.. A5 F6. E6 D6 Bb4...'),
              ('A', 'E5 C#5 Bb4 G4 E4 A4 C#5.. -..')],
    'title': [('', 'D5...........'), ('', ''), ('', '')],
}
start = {}
bars = []
for section, lines in score.items():
    start[section] = len(bars)
    bars.extend((section, i, name, line) for i, (name, line) in enumerate(lines))
assert len(bars) == 61
tines = np.zeros(BAR * len(score['night']))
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


def lead(section, i, at, n, length):
    pluck = section == 'fish' and i < 3 or section == 'fuse' or section == 'boom' and i == 0 and at > start['boom']
    deep = section == 'under'
    wild = section in ('ram', 'gybe', 'capsize', 'smash', 'buckets')
    if section == 'night':
        t = clock(length + .36)
        p = phase(n, t, .055 * np.sin(TAU * 3.4 * t))
        chime = np.sin(TAU * p) + .31 * np.sin(TAU * 2.01 * p) * np.exp(-11 * t)
        add(at, chime * envelope(t, .007, .09) * np.exp(-5 * t), .136, -.34)
        add(at, np.sin(TAU * p * .502) * envelope(t, .03, .12) * np.exp(-4 * t), .069, .53)
        strike = .176 * np.sin(TAU * p * 2) * np.exp(-5 * t)
        strike += .147 * np.sin(TAU * p * 4.01) * np.exp(-8 * t)
        strike += .112 * np.sin(TAU * p * 5.39) * np.exp(-14 * t)
        offset = sample(at - start['night'])
        dest = tines[offset:offset + len(t)]
        dest += (strike * envelope(t, .002, .09))[:len(dest)]
        return
    t = clock(length * (.97 if deep else .92))
    bend = (.32 if wild else .13) * np.sin(TAU * 6.2 * t) * np.minimum(8 * t, 1)
    bend -= (2 if wild else .55) * np.exp(-t / .014)
    bend += (.29 if wild or deep else .055) * np.sin(TAU * 1.7 * (at * 5/6 + t))
    if section == 'capsize':
        bend -= (i + 1) * .8 * (t / t[-1]) ** 5
    if section == 'boom' and i:
        bend += 1.3 * np.sin(TAU * 5.4 * t)
        bend -= (9 if i == 1 else 3.5) * (t / t[-1]) ** 2
    p = phase(n, t, bend)
    env = envelope(t, .004, .019) * (.73 + .27 * np.exp(-22 * t))
    if deep:
        bell = np.sin(TAU * p) + .32 * np.sin(TAU * p * 2.013)
        add(at, bell * env * np.exp(-3 * t), .37, -.24)
        add(at, np.sin(TAU * p * .989) * env, .16, .45)
        return
    if pluck:
        env *= np.exp(-14 * t)
    if section == 'title':
        env *= np.exp(-4 * t)
    duty = .125 if pluck else (.25 if wild else .5)
    pwm = duty + .045 * np.sin(TAU * 3.2 * t)
    voice = .68 * pulse(p, pwm) + .47 * np.sin(TAU * p)
    add(at, voice * env, .27, -.08)
    twin = p * (1.012 if wild else 1.004) + .13
    add(at, pulse(twin, .25) * env, .102, .57)
    if section in ('island', 'smash', 'peace', 'whale', 'dock') or section == 'fish' and i == 3:
        add(at, pulse(p / 2, .5) * env, .082, -.63)
    if section == 'dock':
        add(at, pulse(p * 1.997, .25) * env, .065, .36)


def rhythm(b, section, i, root, chord, busy):
    fish = section == 'fish' and i < 3
    heavy = section in ('storm', 'gybe') and not busy
    fuse = section == 'fuse'
    broad = heavy or section == 'peace'
    level = .54 if fish or fuse else 1
    if section == 'night':
        for j, interval in enumerate((0, 7, chord[1] + 12)):
            t = clock(1)
            p = phase(root + 12 + interval, t)
            add(b, np.sin(TAU * p) * envelope(t, .16, .19), .032, (0, -.47, .47)[j])
        return
    if section == 'under':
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
    for tick in ([0, 6] if broad else [0, 5, 9]):
        t = clock(.47 if broad else .123)
        env = envelope(t, .008, .028) * (.52 + .48 * np.exp(-13 * t))
        if heavy:
            env *= 1 + 1.5 * t
        for j, interval in enumerate(chord[:3]):
            p = phase(root + 24 + interval, t, (j - 1) * .075)
            add(b + tick / 12, pulse(p, .5) * env, .066 * level, (.76, -.67, .22)[j])
    steps = 24 if busy or section == 'whale' and i == 1 else 12
    for i in range(steps):
        if section == 'peace' and b + i / steps > start['peace'] + .25:
            break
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


def kit(b, section, index, busy):
    if section == 'fuse':
        if index == 0:
            drum(b, 'snare', .89)
        for i in range(6):
            drum(b + i / 6, 'hat', 1.1, .5 * (-1)**i)
            drum(b + i / 6, 'tom', .4 if i % 3 == 0 else .13)
        return
    gain = .62 if section == 'fish' and index < 3 else 1
    if section == 'peace' and index:
        gain = .17
    if section in ('storm', 'gybe') and not busy:
        drum(b, 'kick' if index % 2 == 0 or index == 5 else 'snare', 1.45)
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
    if (section, index) in fills:
        for i in range(4):
            drum(b + (8 + i) / 12, 'tom', .42 + i * .13, .66 - .4 * i)


fills = {('race', 4), ('ram', 2), ('gybe', 1), ('fish', 2), ('storm', 4), ('storm', 8), ('capsize', 2), ('island', 1),
         ('smash', 2), ('buckets', 2), ('dock', 2), ('whale', 2)}
for b, (section, i, name, line) in enumerate(bars):
    tick = 0
    for token in line.split():
        beats = 1 + token.count('.')
        if token[0] != '-':
            lead(section, i, b + tick / 12, pitch(token.rstrip('.')), beats / 12)
        tick += beats
    assert tick == (12 if line else 0), b

# Keep the stereo echoes off the kit and bass.
for lag, gain in ((1/6, .16), (3/8, .105), (2/3, .062)):
    delay = sample(lag)
    mix[delay:] += mix[:-delay, ::-1] * gain

for b, (section, i, name, line) in enumerate(bars):
    if not name:
        continue
    # Pin the noise takes so rearranging earlier drums leaves the approved cuts intact.
    if b == start['boom'] + 1 or b == start['storm'] + 5:
        rng = np.random.default_rng(1668)
        rng.bit_generator.advance(886266 if section == 'boom' else 1609260)
    if section == 'boom' and i:
        if i == 1:
            drum(b, 'kick', 1.19)
            drum(b + 1/24, 'snare', .83, .6)
        else:
            t = clock(.72)
            splash = np.convolve(rng.standard_normal(len(t)), np.ones(7) / 3, 'same')
            add(b, splash * envelope(t) * np.exp(-7 * t), .26, -.3)
            for j in range(6):
                t = clock(.12)
                p = phase(60 + j * 3, t, 16 * (1 - np.exp(-24 * t)))
                add(b + j / 8, np.sin(TAU * p) * envelope(t) * np.exp(-23 * t), .21, .7 * (-1)**j)
        continue
    root = pitch(name + ('1' if name in ('G', 'A', 'Bb', 'B') else '2'))
    third = 3 if name in ('D', 'G', 'E') else 4
    seventh = name == 'A' or section == 'island' and i == 1
    chord = [0, third, 6 if name == 'E' else 7, 10 if seventh else 12]
    # Nothing keeps time while the masts come down.
    if section == 'gybe' and i > 1:
        rhythm(b, section, i, root, chord, False)
        continue
    busy = (section in ('boom', 'island', 'smash', 'buckets', 'dock') or section == 'storm' and i in (3, 4)
            or section == 'ram' and i or section == 'capsize' and i in (1, 2) or section == 'whale' and i == 0)
    rhythm(b, section, i, root, chord, busy)
    if section not in ('under', 'night'):
        kit(b, section, i, busy)

slap = start['boom'] + 1
catch = start['fish'] + 3
storm = start['storm']
thunder = storm + 5
title = start['title']
masts = [start['gybe'] + at for at in (2, 2.5, 3.25)]
impacts = {start['race'], start['ram'] + 1, *masts, slap, catch, thunder, start['island'], start['smash'], start['dock'], title}
accents = {start[s] for s in ('ram', 'boom', 'fish', 'storm', 'gybe', 'capsize', 'fuse', 'buckets', 'peace', 'whale')}
accents.update((start['race'] + 2, storm + 2, storm + 7, start['capsize'] + 2, start['smash'] + 1))
for b in sorted(impacts | accents):
    drum(b, 'crash', 1.34 if b in impacts else .82, -.23)
    if b in impacts:
        drum(b, 'snare', .91)
        t = clock(.88)
        p = phase(41 if b == start['dock'] else 38, t, 21 * np.exp(-24 * t))
        add(b, pulse(p, .42) * np.exp(-6 * t) * envelope(t), .31, .14)

weather = np.random.default_rng(1902)
for i, crest in enumerate((.75, 2, 2.875)):
    t = clock(1)
    swell = np.interp(t, t[::14], weather.standard_normal(len(t[::14])))
    swell += .34 * weather.standard_normal(len(t))
    shape = np.interp(t, (0, .5, .55, t[-1]), (0, .56, 1, 0))
    add(storm + crest - 2/3, swell * shape ** 2, .26 if i == 1 else .165, .47 * (-1)**i)

# Timber: a dry snap, splinters after it, and the weight coming down.
timber = np.random.default_rng(1805)
for at, strength in ((start['ram'] + 1, .8), *zip(masts, (1, .85, 1.1))):
    for lag, part in ((0, 1), (.045, .5), (.08, .38), (.15, .42), (.23, .2)):
        t = clock(.22)
        snap = np.diff(timber.standard_normal(len(t)), prepend=0) * np.exp(-85 * t)
        add(at + lag, snap * envelope(t, .0004), .5 * part * strength, .5 * (-1) ** round(lag * 50))
    t = clock(.8)
    p = phase(43, t, 14 * np.exp(-9 * t) - 7 * t)
    add(at, np.sin(TAU * p) * np.exp(-5 * t) * envelope(t), .5 * strength)
# A short crack followed by low, irregular rolls.
for offset, strength, length in ((0, 1, 1.55), (1, .43, 1), (2.5, 1.65, 1.15)):
    source = weather if offset else rng
    t = clock(length)
    rumble = np.interp(t, t[::232], source.standard_normal(len(t[::232])))
    roll = (1 + .53 * np.cos(TAU * 7 * t)) * np.exp(-3.9 * t)
    add(thunder + offset, rumble * roll * envelope(t), .49 * strength)
    crack = source.standard_normal(len(t)) * envelope(t, .0004) * np.exp(-20 * t)
    add(thunder + offset, crack, .53 * strength, .19 if not offset else -.19)
    if offset:
        p = phase(38, t, 21 * np.exp(-24 * t))
        add(thunder + offset, pulse(p, .42) * np.exp(-6 * t) * envelope(t), .31 * strength, .14)

for i, n in enumerate((38, 62, 74, 81, 50, 77)):
    t = clock(.14)
    p = phase(n, t, -7 * np.exp(-37 * t))
    add(i / 6, pulse(p, .25) * envelope(t), .066 + i * .018, (-1)**i * .7)
for i in range(8):
    drum(1 + i / 8, 'snare', .16 + i * .076, .5 - .15 * i)

t = clock(1)
arc = 63 + 31 * np.sin(np.pi * (t / t[-1]) ** 1.52) + .5 * np.sin(TAU * 12 * t)
add(start['fuse'] + 1, np.sin(TAU * phase(arc, t)) * envelope(t, .08, .064), .24, .33)
drum(title, 'kick', 1.53)
t = clock(3)
for n, gain, pan in ((26, .43, 0), (38, .36, 0), (45, .22, -.58), (50, .26, .51), (57, .15, .64), (65, .14, -.62)):
    p = phase(n, t, .11 * np.sin(TAU * 3.5 * t) + 4 * np.exp(-65 * t))
    tone = np.sin(TAU * p) if n <= 38 else pulse(p, .25)
    add(title, tone * np.exp(-(1.8 + n / 90) * t) * envelope(t, .004, .2), gain, pan)


def slice_at(bar, length):
    return mix[sample(bar):sample(bar + length)]


def stutter(bar, division, count):
    src = slice_at(bar, 1 / division).copy()
    src *= envelope(np.arange(len(src)) / RATE, .0015, .003)[:, None]
    for repeat in range(count):
        dest = slice_at(bar + repeat / division, 1 / division)
        size = min(len(dest), len(src))
        dest[:size] = src[:size] * (.94 ** repeat)


for section, offset, division, count in (
    ('cast', .5, 12, 4), ('cast', 1.5, 24, 9), ('race', 2.75, 12, 3), ('race', 4.5, 6, 3),
    ('ram', .5, 24, 12), ('gybe', 1.5, 12, 6), ('boom', .5, 12, 3), ('fish', 2.75, 24, 3), ('storm', 3.75, 12, 3), ('storm', 4.75, 24, 6),
    ('storm', 6.75, 24, 6), ('capsize', .75, 24, 6), ('capsize', 2.5, 12, 4),
    ('island', .75, 24, 6), ('island', 1.5, 6, 3), ('fuse', .75, 12, 3),
    ('smash', .75, 24, 6), ('smash', 2.5, 12, 6), ('buckets', .5, 24, 4),
    ('buckets', 1.75, 12, 3), ('dock', 2.75, 24, 6), ('whale', 1.75, 24, 6),
    ('whale', 2.5, 24, 6), ('title', 1.5, 12, 4),
):
    stutter(start[section] + offset, division, count)

for section, offset, length, stride in (
    ('cast', 0, .75, 6), ('cast', 1.5, .5, 9), ('race', 3.75, .25, 4),
    ('storm', 4.75, .25, 6), ('boom', 1.75, .25, 5), ('fish', 2.5, .5, 5),
    ('storm', 6.75, .25, 6), ('capsize', 1.5, .5, 7), ('island', 1.5, .5, 5),
    ('smash', 1.5, .5, 6), ('buckets', 2.5, .5, 6), ('dock', 2.75, .25, 4), ('title', 1, 1, 9),
):
    part = slice_at(start[section] + offset, length)
    part[:] = np.repeat(np.round(part[::stride] * 23) / 23, stride, axis=0)[:len(part)]

for section, offset in (
    ('race', 1.75), ('storm', 3.25), ('storm', 8.75), ('capsize', 2.75),
    ('island', .5), ('smash', 1.75), ('buckets', 1.25), ('dock', 1.75), ('whale', 1.5), ('title', 1.25),
):
    part = slice_at(start[section] + offset, .25)
    part[:] = part[::-1] * envelope(np.arange(len(part)) / RATE, .002, .002)[:, None]

part = slice_at(start['capsize'] + 3, 1)
x = np.linspace(0, 1, len(part))
for ch in part.T:
    ch[:] = np.interp((x - x ** 3 / 3) * len(ch), np.arange(len(ch)), ch) * (1 - x ** 12)

def filter_audio(audio, cutoff):
    freq = np.fft.rfftfreq(len(audio), 1 / RATE)
    response = (1 - np.exp(-(freq / 29) ** 4)) / (1 + (freq / cutoff) ** 6)
    for ch in audio.T:
        ch[:] = np.fft.irfft(np.fft.rfft(ch) * response, len(ch))


for section, cutoff in (('under', 790), ('night', 2200)):
    length = len(score[section])
    part = slice_at(start[section], length)
    filter_audio(part, cutoff)
    part *= envelope(clock(length), .008, .052)[:, None]

for section, gain in (('storm', 1.19), ('smash', 1.18), ('dock', 1.23)):
    part = slice_at(start[section], len(score[section]))
    part *= gain
bite = start['fish'] + 5/6
drum(bite, 'snare', 1.3)
drum(bite, 'tom', 1.32)
for i, offset in enumerate(np.linspace(0, 1, 33, endpoint=False)):
    at = bite + 2 * (1.58 * offset - .58 * offset ** 2)
    t = clock(.075 - .045 * offset)
    p = phase(78 + i % 3 * 3, t, 18 * np.exp(-110 * t))
    add(at, pulse(p, .125) * envelope(t) * np.exp(-47 * t), .22, (-1)**i * .46)

t = clock(.56)
spray = np.convolve(weather.standard_normal(len(t)), np.ones(6) / 3, 'same')
add(catch, spray * envelope(t) * np.exp(-9 * t), .48, -.31)
for j in range(5):
    t = clock(.13)
    p = phase(79 - j * 4, t, 13 * (1 - np.exp(-22 * t)))
    add(catch + j / 12, np.sin(TAU * p) * envelope(t) * np.exp(-15 * t), .23, .6 * (-1)**j)
t = clock(.42)
p = phase(62, t, -16 * (t / t[-1]) ** 2 + .7 * np.sin(TAU * 7 * t))
add(catch + .33, pulse(p, .25) * envelope(t, .01, .06), .22)
tag = slice_at(catch + .375, .5)
tag *= np.interp(np.linspace(0, 1, len(tag)), (0, .65, 1), (1, .31, 1))[:, None]

peace = start['peace']
whale = start['whale']
smash = whale + 1
calm = slice_at(peace, 2)
calm *= np.interp(np.linspace(0, 2, len(calm)), (0, .25, .65, 1.8, 2), (1, 1, .37, .5, .75))[:, None]
for i, notes in enumerate(((50, 57, 65, 74), (46, 53, 62, 69))):
    pickup = .25 if i == 0 else 0
    t = clock(1 - pickup)
    for j, n in enumerate(notes):
        p = phase(n, t, .062 * np.sin(TAU * (2 + .23 * j) * t))
        tone = np.sin(TAU * p) + .33 * np.sin(TAU * p * 1.995)
        add(peace + i + pickup, tone * envelope(t, .28, .17), .081, .57 * (-1)**j)

t = clock(1 + 2/3)
u = t / t[-1]
swell = phase(26, t, 19 * u ** 1.8)
add(peace + 1, (np.sin(TAU * swell) + .36 * pulse(swell * 2, .5)) * u * envelope(t, .1, .04), .35)
t = clock(.5)
rise = phase(55, t, 38 * (t / t[-1]) ** 1.6)
add(whale + 1/6, pulse(rise, .25) * envelope(t, .06, .04), .21, .43)
drum(smash, 'crash', 2.1, .25)
drum(smash, 'snare', 1.73)
t = clock(1.25)
p = phase(26, t, 31 * np.exp(-22 * t))
slam = np.sin(TAU * p) + .63 * pulse(p * 2, .5)
add(smash, slam * envelope(t) * np.exp(-4.3 * t), 1.18)
add(smash, weather.standard_normal(len(t)) * envelope(t, .0005) * np.exp(-12 * t), .76, -.3)
for i, n in enumerate((62, 57, 65, 64, 62, 69, 77, 74, 70, 67, 64, 61)):
    t = clock(1/9)
    p = phase(n, t, -6 * (t / t[-1]) ** 3)
    add(smash + i / 8, pulse(p, .25) * envelope(t), .19, (-1)**i * .7)
# Keep the release into the title intact before the zero-phase filter.
tail = slice_at(title - .5, .5)
tail *= np.interp(np.linspace(0, .5, len(tail)), (0, .25, .5), (1, .66 + .34/12, .66))[:, None]
filter_audio(mix, 12300)
# Keep the music box attack out of the low-pass and the echoes over the island cut.
slice_at(start['night'], len(score['night']))[:] += tines[:, None]
side = (mix[:, 0] - mix[:, 1]) * .5
mix[:, 0] += side
mix[:, 1] -= side
for end, gap in ((start['race'], 1/8), (start['ram'] + 1, 1/12), (masts[0], 1/6), (slap, 1/12), (catch, 1/8), (thunder, 1/24),
                 (thunder + 1, 1/24), (thunder + 2.5, 1/24), (start['island'], 1/8),
                 (start['smash'], 1/24), (smash, 1/3), (title, 1/4), (len(bars), 1/8)):
    slice_at(end - gap, gap)[:] = 0
    ramp = slice_at(end - gap - 1/24, 1/24)
    ramp *= np.linspace(1, 0, len(ramp))[:, None]
    if end < len(bars):
        slice_at(end, 1/24)[:40] *= np.linspace(0, 1, 40)[:, None]
mix[:100] *= np.linspace(0, 1, 100)[:, None]
master = .81 * np.tanh(mix * .654)
assert len(master) == len(bars) * BAR and np.max(np.abs(master)) <= .89
output = Path('/tmp/boat-demo/music.wav')
output.parent.mkdir(parents=True, exist_ok=True)
with wave.open(str(output), 'wb') as wav:
    wav.setparams((2, 2, RATE, len(master), 'NONE', 'not compressed'))
    wav.writeframes(np.rint(master * 32767).astype('<i2').tobytes())
