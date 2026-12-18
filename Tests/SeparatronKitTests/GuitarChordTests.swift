import Foundation
import Testing
@testable import SeparatronKit

/// The notes each Harte quality may have, and those it must have, above the root.
private let qualities: [String: (allowed: Set<Int>, required: Set<Int>)] = [
    "maj": ([0, 4, 7], [0, 4]), "min": ([0, 3, 7], [0, 3]), "7": ([0, 4, 7, 10], [0, 4, 10]),
    "maj7": ([0, 4, 7, 11], [0, 4, 11]), "min7": ([0, 3, 7, 10], [0, 3, 10]), "dim": ([0, 3, 6], [0, 3, 6]),
    "aug": ([0, 4, 8], [0, 4, 8]), "dim7": ([0, 3, 6, 9], [0, 3, 6, 9]), "hdim7": ([0, 3, 6, 10], [0, 3, 6, 10]),
    "minmaj7": ([0, 3, 7, 11], [0, 3, 11]), "maj6": ([0, 4, 7, 9], [0, 4, 9]), "min6": ([0, 3, 7, 9], [0, 3, 9]),
    "9": ([0, 2, 4, 7, 10], [0, 2, 4, 10]), "maj9": ([0, 2, 4, 7, 11], [0, 2, 4, 11]),
    "min9": ([0, 2, 3, 7, 10], [0, 2, 3, 10]), "11": ([0, 2, 4, 5, 7, 10], [0, 5, 10]),
    "13": ([0, 2, 4, 5, 7, 9, 10], [0, 4, 9, 10]), "sus2": ([0, 2, 7], [0, 2]), "sus4": ([0, 5, 7], [0, 5]),
    "5": ([0, 7], [0, 7]), "1": ([0, 7], [0]),
]
private let roots = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]

@Test("Every chord the app shows has a guitar shape with its notes, its root lowest")
func everyChordHasAShape() throws {
    for (root, rootName) in roots.enumerated() {
        for (quality, notes) in qualities {
            let chord = try #require(GuitarChords.chord(for: "\(rootName):\(quality)"), "\(rootName):\(quality)")
            let sounding = chord.notes
            let pitches = Set(sounding.map { $0 % 12 })
            let allowed = Set(notes.allowed.map { ($0 + root) % 12 })
            let required = Set(notes.required.map { ($0 + root) % 12 })
            #expect(pitches.isSubset(of: allowed), "\(rootName):\(quality)")
            #expect(required.isSubset(of: pitches), "\(rootName):\(quality)")
            #expect(sounding.min().map { $0 % 12 } == root, "\(rootName):\(quality)")
            #expect(chord.frets.count == 6 && chord.fingers.count == 6)
            let fretted = chord.frets.filter { $0 > 0 }
            #expect(fretted.allSatisfy { $0 <= GuitarChord.fretsShown }, "\(rootName):\(quality)")
        }
    }
}

@Test("Slash chords have their bass lowest, when the table has them")
func slashChords() throws {
    for (root, rootName) in roots.enumerated() {
        for quality in ["maj", "min", "7", "min7"] {
            for (degree, semitones) in [("3", 4), ("b3", 3), ("5", 7), ("b7", 10), ("7", 11)] {
                guard let chord = GuitarChords.chord(for: "\(rootName):\(quality)/\(degree)") else {
                    Issue.record("\(rootName):\(quality)/\(degree)")
                    continue
                }
                let lowest = try #require(chord.notes.min())
                let plain = try #require(GuitarChords.chord(for: "\(rootName):\(quality)"))
                // Its own shape, bass lowest, or the chord without its bass.
                #expect(lowest % 12 == (root + semitones) % 12 || chord == plain, "\(rootName):\(quality)/\(degree)")
            }
        }
    }
}

@Test("The shapes guitarists know", arguments: [
    ("C:maj", 1, [-1, 3, 2, 0, 1, 0]),
    ("G:maj", 1, [3, 2, 0, 0, 0, 3]),
    ("A:min", 1, [-1, 0, 2, 2, 1, 0]),
    ("E:min", 1, [0, 2, 2, 0, 0, 0]),
    ("D:maj", 1, [-1, -1, 0, 2, 3, 2]),
    ("B:min", 1, [-1, 2, 4, 4, 3, 2]),
    ("F:maj", 1, [1, 3, 3, 2, 1, 1]),
    ("G:maj/3", 1, [-1, 2, 0, 0, 3, 3]),
    ("D:maj/3", 1, [2, 0, 0, 2, 3, 2]),
    ("A:min/b7", 1, [3, 0, 2, 2, 1, 0]),
    ("C:maj/5", 1, [3, 3, 2, 0, 1, 0]),
])
func knownShapes(_ harte: String, firstFret: Int, frets: [Int]) throws {
    let chord = try #require(GuitarChords.chord(for: harte))
    #expect(chord.firstFret == firstFret)
    #expect(chord.frets == frets)
}

@Test("A barre covers the strings from the first held at its fret to the last")
func barres() throws {
    let f = try #require(GuitarChords.chord(for: "F:maj"))
    #expect(f.barres == [1])
    #expect(f.barreStrings(1) == 0...5)
    let bm = try #require(GuitarChords.chord(for: "B:min"))
    #expect(bm.barreStrings(2) == 1...5)
}

@Test("Up the neck, the diagram starts at the first fret held")
func upTheNeck() throws {
    // The power chord on the A string, third fret.
    let chord = try #require(GuitarChords.chord(for: "C:5"))
    #expect(chord.firstFret == 3)
    #expect(chord.frets == [-1, 1, 3, 3, -1, -1])
    #expect(chord.notes == [48, 55, 60])
}

@Test("No shape for no chord, and a slash chord with no shape falls back to its chord")
func noShape() throws {
    #expect(GuitarChords.chord(for: "N") == nil)
    #expect(GuitarChords.chord(for: "C:weird") == nil)
    let parts = try #require(ChordRules.parts(of: "G:maj/3"))
    #expect(parts.root == 7 && parts.quality == "maj" && parts.bass == 4)
    let plain = try #require(ChordRules.parts(of: "A"))
    #expect(plain.root == 9 && plain.quality == "maj" && plain.bass == 0)
}

@Test("The middle of the row follows the chords and slides to the next one")
func stripFocus() {
    let spans = [
        ChordSpan(start: 0, end: 2, chord: "C:maj"),
        ChordSpan(start: 2, end: 3, chord: "N"),
        ChordSpan(start: 3, end: 5, chord: "G:maj"),
        ChordSpan(start: 5, end: 8, chord: "A:min"),
    ]
    let chords = ChordDiagramStrip.chords(spans)
    #expect(chords.map(\.chord) == ["C:maj", "G:maj", "A:min"])
    #expect(ChordDiagramStrip.focus(at: -1, in: chords) == 0)
    #expect(ChordDiagramStrip.focus(at: 1, in: chords) == 0)
    // In the gap, the last chord stays in the middle.
    #expect(ChordDiagramStrip.focus(at: 2.5, in: chords) == 0)
    // The chord playing: from its very start, not while the row slides to it.
    #expect(ChordDiagramStrip.playing(at: -1, in: chords) == 0)
    #expect(ChordDiagramStrip.playing(at: 2.5, in: chords) == 0)
    #expect(ChordDiagramStrip.playing(at: 3, in: chords) == 1)
    #expect(ChordDiagramStrip.playing(at: 20, in: chords) == 2)
    // Half way through the slide to G, which is in the middle when it starts (a click on it goes there).
    #expect(abs(ChordDiagramStrip.focus(at: 3 - ChordDiagramStrip.slide / 2, in: chords) - 0.5) < 0.0001)
    #expect(ChordDiagramStrip.focus(at: 3, in: chords) == 1)
    #expect(ChordDiagramStrip.focus(at: 5, in: chords) == 2)
    #expect(ChordDiagramStrip.focus(at: 4, in: chords) == 1)
    #expect(ChordDiagramStrip.focus(at: 20, in: chords) == 2)
    // A chord shorter than the slide too.
    let short = [ChordSpan(start: 0, end: 1, chord: "C:maj"), ChordSpan(start: 1, end: 1.1, chord: "G:maj"), ChordSpan(start: 1.1, end: 2, chord: "A:min")]
    #expect(ChordDiagramStrip.focus(at: 1, in: short) == 1)
    #expect(ChordDiagramStrip.focus(at: 1.1, in: short) == 2)
    #expect(ChordDiagramStrip.focus(at: 1, in: []) == 0)
}

@Test("Diagrams fade away from the middle")
func stripOpacity() {
    #expect(ChordDiagramStrip.opacity(distance: 0) == 1)
    #expect(ChordDiagramStrip.opacity(distance: -1) == 0.55)
    #expect(ChordDiagramStrip.opacity(distance: 2) == 0.3)
    #expect(abs(ChordDiagramStrip.opacity(distance: 0.5) - 0.775) < 0.0001)
    #expect(ChordDiagramStrip.opacity(distance: 3) == 0.15)
    #expect(ChordDiagramStrip.opacity(distance: 4) == 0)
    let shown = ChordDiagramStrip.visible(focus: 5, count: 20, room: 2)
    #expect(shown.map(\.index) == [3, 4, 5, 6, 7])
    #expect(ChordDiagramStrip.visible(focus: 0, count: 3, room: 10).map(\.index) == [0, 1, 2])
    #expect(ChordDiagramStrip.visible(focus: 0, count: 0, room: 3).isEmpty)
}
