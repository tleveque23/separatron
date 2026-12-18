#!/usr/bin/env python3
"""Makes the guitar chord table of both apps from chords-db's guitar.json.

chords-db (MIT, David Rubert, https://github.com/tombatossals/chords-db) has
about four positions for 529 guitar chords. For every chord the apps can show
(12 roots, the Harte qualities of ChordRules, any bass), this keeps every
position that fits, up to MAX_POSITIONS, the one shown first being the first
position (for a slash chord, the one nearest the nut on the most strings) whose notes are the chord's and whose lowest note
is its bass (the root without one), its lowest strings muted when they must be. A slash chord chords-db lacks is the chord's position with
the bass added on a lower string; a chord with no such position takes a
movable one of another root; a power chord (5, 1) is made here.

    curl -sO https://registry.npmjs.org/@tombatossals/chords-db/-/chords-db-0.5.1.tgz
    tar xzf chords-db-0.5.1.tgz
    python3 tools/make_guitar_chords.py package/lib/guitar.json \
        --swift Sources/SeparatronKit/GuitarChordTable.swift \
        --text ../separatronRust/crates/separatron-core/src/guitar_chords.txt

Each line is one position, the positions of a chord in a row, the first one
shown first, then the others up the neck: root (0 = C), Harte quality, bass (semitones above the root),
first fret, frets from the low E (x muted, 0 open, 1 = the first fret),
fingers (0 none), barres (frets, as the frets) or "-".
"""

import argparse
import json

TUNING = [40, 45, 50, 55, 59, 64]  # E2 A2 D3 G3 B3 E4

# Harte quality: (chords-db suffix, notes allowed, notes required), in semitones above the root.
QUALITIES = {
    "maj": ("major", {0, 4, 7}, {0, 4}),
    "min": ("minor", {0, 3, 7}, {0, 3}),
    "7": ("7", {0, 4, 7, 10}, {0, 4, 10}),
    "maj7": ("maj7", {0, 4, 7, 11}, {0, 4, 11}),
    "min7": ("m7", {0, 3, 7, 10}, {0, 3, 10}),
    "dim": ("dim", {0, 3, 6}, {0, 3, 6}),
    "aug": ("aug", {0, 4, 8}, {0, 4, 8}),
    "dim7": ("dim7", {0, 3, 6, 9}, {0, 3, 6, 9}),
    "hdim7": ("m7b5", {0, 3, 6, 10}, {0, 3, 6, 10}),
    "minmaj7": ("mmaj7", {0, 3, 7, 11}, {0, 3, 11}),
    "maj6": ("6", {0, 4, 7, 9}, {0, 4, 9}),
    "min6": ("m6", {0, 3, 7, 9}, {0, 3, 9}),
    "9": ("9", {0, 4, 7, 10, 2}, {0, 4, 10, 2}),
    "maj9": ("maj9", {0, 4, 7, 11, 2}, {0, 4, 11, 2}),
    "min9": ("m9", {0, 3, 7, 10, 2}, {0, 3, 10, 2}),
    "11": ("11", {0, 4, 7, 10, 2, 5}, {0, 10, 5}),
    "13": ("13", {0, 4, 7, 10, 2, 5, 9}, {0, 4, 10, 9}),
    "sus2": ("sus2", {0, 2, 7}, {0, 2}),
    "sus4": ("sus4", {0, 5, 7}, {0, 5}),
    "5": (None, {0, 7}, {0, 7}),
    "1": (None, {0, 7}, {0}),
}
# The most positions kept for one chord.
MAX_POSITIONS = 8
KEYS = ["C", "Csharp", "D", "Eb", "E", "F", "Fsharp", "G", "Ab", "A", "Bb", "B"]
NOTE_NAMES = {"C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5, "F#": 6, "Gb": 6,
              "G": 7, "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11}


def absolute(position):
    """chords-db frets (1 = baseFret) to frets from the nut, -1 muted."""
    base = position["baseFret"]
    frets = [f if f <= 0 else f + base - 1 for f in position["frets"]]
    barres = [b + base - 1 for b in position.get("barres", [])]
    return frets, list(position["fingers"]), barres


def valid(frets, root, quality, bass):
    _, allowed, required = QUALITIES[quality]
    allowed = {(root + n) % 12 for n in allowed} | {(root + bass) % 12}
    required = {(root + n) % 12 for n in required} | {(root + bass) % 12}
    notes = [TUNING[s] + f for s, f in enumerate(frets) if f >= 0]
    if len(notes) < (2 if quality in ("5", "1") else 3):
        return False
    pitches = {n % 12 for n in notes}
    fretted = [f for f in frets if f > 0]
    if fretted and max(fretted) - min(fretted) > 3:
        return False
    return pitches <= allowed and required <= pitches and min(notes) % 12 == (root + bass) % 12


def with_bass(frets, fingers, barres, root, bass):
    """The position with the bass on a lower string, or None."""
    note = (root + bass) % 12
    for string in range(3):
        for fret in range(0, 13):
            if (TUNING[string] + fret) % 12 != note:
                continue
            new = [-1] * string + [fret] + frets[string + 1:]
            new_fingers = [0] * string + [0] + fingers[string + 1:]
            fretted = [f for f in new if f > 0]
            if fretted and max(fretted) - min(fretted) > 3:
                continue
            kept = [b for b in barres if sum(1 for f in new if f == b) >= 2]
            if kept != barres:
                new_fingers = [0] * 6
            return new, new_fingers, kept
    return None


def muted_low(frets, fingers, barres):
    """The position without its lowest strings, one more each time."""
    shapes = []
    for string in range(1, 4):
        new = [-1] * string + frets[string:]
        new_fingers = [0] * string + fingers[string:]
        kept = [b for b in barres if sum(1 for f in new if f == b) >= 2]
        shapes.append((new, new_fingers if kept == barres else [0] * 6, kept))
    return shapes


def power_chords(root):
    """Power chords on the low E and A strings."""
    shapes = []
    for string in (0, 1):
        fret = (root - TUNING[string]) % 12
        frets = [-1] * 6
        frets[string], frets[string + 1], frets[string + 2] = fret, fret + 2, fret + 2
        fingers = [0] * 6
        if fret == 0:
            fingers[string + 1], fingers[string + 2] = 1, 2
        else:
            fingers[string], fingers[string + 1], fingers[string + 2] = 1, 3, 4
        shapes.append((frets, fingers, []))
    return sorted(shapes, key=lambda s: max(s[0]))


def relative(frets, fingers, barres):
    fretted = [f for f in frets if f > 0]
    base = 1 if not fretted or max(fretted) <= 4 else min(fretted)
    rel = [f if f <= 0 else f - base + 1 for f in frets]
    text = "".join("x" if f < 0 else str(f) for f in rel)
    finger_text = "".join(str(f) for f in fingers)
    barre_text = ",".join(str(b - base + 1) for b in barres) or "-"
    return f"{base} {text} {finger_text} {barre_text}"


def positions(fitting):
    """Every position kept for a chord: the one chosen first, then the others up the neck.
    The same position twice, or one that only mutes strings of another, is left out."""
    kept = []
    for frets, fingers, barres in fitting:
        if any(frets == other[0] for other in kept):
            continue
        kept.append((frets, fingers, barres))
    kept = [c for c in kept
            if not any(o is not c and all(f == -1 or f == g for f, g in zip(c[0], o[0])) for o in kept)]
    first, rest = kept[0], kept[1:]
    rest.sort(key=lambda c: (min((f for f in c[0] if f > 0), default=0), max(c[0])))
    return [first] + rest[:MAX_POSITIONS - 1]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("guitar_json")
    parser.add_argument("--swift")
    parser.add_argument("--text")
    args = parser.parse_args()
    chords = json.load(open(args.guitar_json))["chords"]

    lines = []
    missing = []
    for root, key in enumerate(KEYS):
        by_suffix = {c["suffix"]: c["positions"] for c in chords[key]}
        for quality, (suffix, _, _) in QUALITIES.items():
            plain = [absolute(p) for p in by_suffix.get(suffix, [])] if suffix else power_chords(root)
            for bass in range(12):
                candidates = []
                if bass and quality in ("maj", "min"):
                    for name, pitch in NOTE_NAMES.items():
                        if pitch == (root + bass) % 12:
                            prefix = "" if quality == "maj" else "m"
                            candidates += [absolute(p) for p in by_suffix.get(f"{prefix}/{name}", [])]
                for position in plain:
                    candidates += [position] + muted_low(*position)
                if bass:
                    candidates += [s for s in (with_bass(*p, root, bass) for p in plain) if s]
                fitting = [c for c in candidates if valid(c[0], root, quality, bass)]
                # chords-db's order for a chord; for a slash chord, the one nearest the nut on the most strings.
                if bass:
                    fitting.sort(key=lambda c: max(c[0]) + 3 * sum(1 for f in c[0] if f < 0))
                if not fitting and bass == 0:
                    # A movable shape (no open string) of another root, moved to this one.
                    for other, other_key in enumerate(KEYS):
                        others = {c["suffix"]: c["positions"] for c in chords[other_key]}.get(suffix, [])
                        for position in map(absolute, others):
                            shift = (root - other) % 12
                            if all(f != 0 for f in position[0]):
                                for move in (shift, shift - 12):
                                    frets = [f if f < 0 else f + move for f in position[0]]
                                    if min((f for f in frets if f >= 0), default=0) >= 1:
                                        fitting.append((frets, position[1], [b + move for b in position[2]]))
                    fitting = [c for c in fitting if valid(c[0], root, quality, 0)]
                    fitting.sort(key=lambda c: max(c[0]))
                if fitting:
                    for position in positions(fitting):
                        lines.append(f"{root} {quality} {bass} {relative(*position)}")
                elif bass == 0:
                    missing.append(f"{key}:{quality}")
    if missing:
        print("no position:", ", ".join(missing))
    print(len(lines), "chords")

    header = ("# Guitar chords, standard tuning, made by tools/make_guitar_chords.py from chords-db\n"
              "# (https://github.com/tombatossals/chords-db), MIT License, Copyright (c) 2016 David Rubert.\n"
              "# root quality bass firstFret frets fingers barres\n")
    text = header + "\n".join(lines) + "\n"
    if args.text:
        open(args.text, "w").write(text)
    if args.swift:
        open(args.swift, "w").write(
            "// Made by tools/make_guitar_chords.py from chords-db (MIT License,\n"
            "// Copyright (c) 2016 David Rubert, https://github.com/tombatossals/chords-db). Don't edit.\n\n"
            "enum GuitarChordTable {\n    static let text = \"\"\"\n" + text + "\"\"\"\n}\n")


if __name__ == "__main__":
    main()
