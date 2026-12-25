#!/usr/bin/env python3
"""Breeds names for fish that do not exist out of the names of all that do. Writes assets/fish_names.json.

The names come from Wikidata (every species with a FishBase number, CC0) and ITIS (public domain).
Every new fish has two real parents. One gives the describing words and the species name, the other the
kind of fish and the genus, so that both names still speak of the same fish: spotted and maculatus, goby
and -gobius. Then some words are cut at the seams the real names share, and the front is swapped.
"""
import collections
import json
import math
import pathlib
import random
import re
import sqlite3
import tempfile
import unicodedata
import urllib.parse
import urllib.request
import zipfile

OUT = pathlib.Path(__file__).parent.parent / "assets/fish_names.json"
WORK = pathlib.Path(tempfile.gettempdir()) / "fish_names"
COUNT = 10000
ITIS = "https://www.itis.gov/downloads/itisSqlite.zip"
WIKIDATA = "https://query.wikidata.org/sparql?"
AGENT = {"User-Agent": "boat-fish-names/1.0 (https://github.com/reliqlabs/boat)", "Accept": "application/json"}
FISH = ("Actinopterygii", "Chondrichthyes", "Cephalaspidomorphi", "Myxini", "Dipnoi", "Coelacanthi")
# Old names for fish hold slurs, and a splice could make a new one.
FOUL = re.compile(r"nigger|negr[oa]\b|\bjew(fish)?\b|squaw|kaff?ir|caff?(er|r)|hottentot|cooli|chinam|gyps|darkie|"
                  r"mongol|savage|cripple|\babo\b|cunt|\brape|\bcum|\btit|\bfag|\bpoo[fp]|mulatt")
# In a real name, one of these gives way to any word of ODD, dull things that only sound rude. Drawn by lot: a fixed
# partner would come to stand for the slur. Look up a new word's other meanings before adding it.
SLUR = re.compile(r"\b(jew|squaw|coolie|hottentot|nigger|chinaman|darkie|mulatto)(?=(fish)?\b)")
ODD = ("baggywrinkle", "binnacle", "blunderbuss", "bumbershoot", "crumhorn", "firkin", "flummery", "futtock", "garboard",
       "grommet", "gusset", "kerfuffle", "nurdle", "parbuckle", "sackbut", "scupper", "scuttlebutt", "spurtle", "syllabub",
       "widdershins")
# Beside one of these, even a dull word reads as an insult to somebody, and so does a sailor's "bastard".
PEOPLE = re.compile(r"(an|ese|[^f]ish)\b|\b(arab|creole|dutch|french|greek|malay|maori|thai|zulu|black|brown|red|white|yellow)\b")
ENDINGS = (("us", "a", "um"), ("is", "is", "e"))  # of an adjective, by gender


def fetch(url, name):
    path = WORK / name
    if not path.exists():
        WORK.mkdir(exist_ok=True)
        with urllib.request.urlopen(urllib.request.Request(url, headers=AGENT)) as reply:
            path.with_suffix(".part").write_bytes(reply.read())
        path.with_suffix(".part").rename(path)
    return path


def wikidata(what, where, name):
    query = f"SELECT {what} WHERE {{ ?f wdt:P938 ?id; wdt:P225 ?n. {where} }}"
    rows = json.loads(fetch(WIKIDATA + urllib.parse.urlencode({"query": query}), name).read_text())
    return [{k: v["value"] for k, v in row.items()} for row in rows["results"]["bindings"]]


def itis():
    path = WORK / "ITIS.sqlite"
    if not path.exists():
        with zipfile.ZipFile(fetch(ITIS, "itis.zip")) as z:
            inside = next(n for n in z.namelist() if n.endswith("ITIS.sqlite"))
            path.write_bytes(z.read(inside))
    return sqlite3.connect(path).execute(f"""
        WITH RECURSIVE fish(tsn, name, rank) AS (
            SELECT tsn, complete_name, rank_id FROM taxonomic_units
                WHERE name_usage = 'valid' AND complete_name IN {FISH}
            UNION SELECT u.tsn, u.complete_name, u.rank_id FROM taxonomic_units u JOIN fish f ON u.parent_tsn = f.tsn
                WHERE u.name_usage = 'valid' AND u.rank_id <= 220)
        SELECT name, vernacular_name FROM fish LEFT JOIN vernaculars v
            ON v.tsn = fish.tsn AND v.language IN ('English', 'unspecified') WHERE rank = 220""").fetchall()


def plain(text):
    return unicodedata.normalize("NFKD", text.replace("’", "'")).encode("ascii", "ignore").decode().lower().strip()


# All real fish: {scientific name: {common names}}, in lower case.
def real_fish():
    fish = collections.defaultdict(set)
    for row in wikidata("?n", "", "species.json"):
        fish[plain(row["n"])]
    for row in wikidata("?n ?c", 'wdt:P1843 ?c. FILTER(LANG(?c) = "en")'.replace("wdt", "?f wdt", 1), "common.json"):
        fish[plain(row["n"])].add(plain(row["c"]))
    for name, common in itis():
        fish[plain(name)].update([plain(common)] if common else [])
    return {n: c for n, c in fish.items() if re.fullmatch(r"[a-z]+ [a-z-]+", n)}


# {word: (front, back)} for each word whose halves both turn up in many others: black|fin, para|gobius.
def seams(words, least):
    cuts = {w: [(w[:i], w[i:]) for i in range(3, len(w) - 2)] for w in words}
    chosen = {cut for c in cuts.values() for cut in c}
    best = {}
    for _ in range(3):
        fronts = collections.Counter(f for f, _ in chosen)
        backs = collections.Counter(b for _, b in chosen)
        best = {}
        for word, c in cuts.items():
            good = [(math.log(fronts[f] * backs[b]) + 0.35 * min(len(f), len(b)), f, b)
                    for f, b in c if fronts[f] >= least and backs[b] >= least]
            if good:
                best[word] = max(good)[1:]
        chosen = set(best.values())
    return best


# {species name: (stem, which ENDINGS)} for the ones seen in more than one gender.
def adjectives(epithets):
    found = {}
    for word in epithets:
        for i, forms in enumerate(ENDINGS):
            for end in set(forms):
                stem = word.removesuffix(end)
                if stem != word and len(stem) > 3 and len({stem + e for e in forms} & epithets) > 1:
                    found[word] = (stem, i)
    return found


def breed(fish, rng):
    genera = {n.split()[0] for n in fish}
    known = {c for names in fish.values() for c in names}
    bends = adjectives({n.split()[1] for n in fish})
    cut_genus = seams(genera, 3)
    genus_fronts = sorted(f for f, _ in cut_genus.values())

    genders = collections.defaultdict(collections.Counter)
    for name in fish:
        genus, epithet = name.split()
        if epithet in bends:
            stem, i = bends[epithet]
            for gender, end in enumerate(ENDINGS[i]):
                genders[genus][gender] += epithet == stem + end

    rows = []
    for name in sorted(fish):
        for common in sorted(fish[name]):
            common = SLUR.sub(lambda _: rng.choice(ODD), common)
            words = common.split()
            if re.fullmatch(r"[a-z' -]+", common) and 2 <= len(words) <= 3 and not FOUL.search(common + " " + name):
                rows.append((words[:-1], words[-1], *name.split()))
    heads = collections.Counter(head for _, head, _, _ in rows)
    traits = collections.Counter(w for words, _, _, _ in rows for w in words)
    odd = {w + end for w in ODD for end in ("", "fish")}
    rows = [r for r in rows if (heads[r[1]] >= 5 or r[1] in odd) and all(traits[w] >= 2 or w in odd for w in r[0])
            and genders[r[2]]]
    cut_word = seams(set(heads) | {w for w in traits if w.isalpha()}, 4)
    head_fronts = sorted({cut_word[h][0] for _, h, _, _ in rows if h in cut_word})
    trait_fronts = sorted({cut_word[w][0] for r in rows for w in r[0] if w in cut_word})

    made = {}
    while len(made) < COUNT:
        words, _, _, epithet = rng.choice(rows)
        _, head, genus, _ = rng.choice(rows)
        words = [rng.choice(trait_fronts) + cut_word[w][1] if w in cut_word and rng.random() < 0.4 else w for w in words]
        if head in cut_word and rng.random() < 0.4:
            head = rng.choice(head_fronts) + cut_word[head][1]
        common = " ".join(words + [head])

        front = rng.choice(genus_fronts)
        back = cut_genus[genus][1] if genus in cut_genus else genus
        if front[-1] in "aeiouy" and back[0] in "aeiouy":
            front = front[:-1]
        elif front[-1] not in "aeiouy" and back[0] not in "aeiouy":
            front += "o"
        if epithet in bends:
            stem, i = bends[epithet]
            epithet = stem + ENDINGS[i][genders[genus].most_common(1)[0][0]]
        latin = f"{front}{back} {epithet}"

        parts = words + [head]
        slight = (odd | {"bastard"}) & set(parts) and PEOPLE.search(common)
        echo = any(a != b and a[:4] in b for a in parts for b in parts) or len(set(parts)) < len(parts)
        if (common in known or front + back in genera or common in made or echo or slight or len(front + back) > 16
                or len(common) > 28 or len(latin) > 32 or FOUL.search(common + " " + latin)):
            continue
        made[common] = latin
    return sorted(made.items())


if __name__ == "__main__":
    fish = real_fish()
    print(len(fish), "species,", len({c for names in fish.values() for c in names}), "common names")
    names = breed(fish, random.Random(1))
    OUT.write_text("[\n" + ",\n".join(json.dumps(pair) for pair in names) + "\n]\n")
    print(len(names), "new fish in", OUT)
