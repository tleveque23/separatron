import Foundation
import Testing
@testable import SeparatronKit

@Test("Chord names as musicians write them", arguments: [
    ("C:maj", "C"),
    ("A:min", "Am"),
    ("A:min7", "Am7"),
    ("G:7", "G7"),
    ("F#:dim", "F♯dim"),
    ("Bb:maj7", "B♭maj7"),
    ("B:hdim7", "Bm7♭5"),
    ("D:sus4", "Dsus4"),
    ("G:maj/3", "G/B"),
    ("C:maj/5", "C/G"),
    ("F:maj/3", "F/A"),
    ("A:min/b3", "Am/C"),
    ("E", "E"),
])
func chordNames(_ harte: String, expected: String) {
    #expect(ChordRules.display(harte) == expected)
}

@Test func noChordHasNoName() {
    #expect(ChordRules.display("N") == nil)
    #expect(ChordRules.display("") == nil)
}

@Test func cleaningFoldsFlickerAndRepeats() {
    let spans = [
        ChordSpan(start: 0, end: 0.02, chord: "N"),
        ChordSpan(start: 0.02, end: 2, chord: "C:maj"),
        ChordSpan(start: 2, end: 2.1, chord: "A:min"),
        ChordSpan(start: 2.1, end: 4, chord: "C:maj"),
        ChordSpan(start: 4, end: 6, chord: "G:maj"),
    ]
    let clean = ChordRules.clean(spans)
    #expect(clean.map(\.chord) == ["C:maj", "G:maj"])
    #expect(clean.first?.start == 0)
    #expect(clean.first?.end == 4)
    #expect(clean.last?.end == 6)
}

@Test func findsTheChordPlaying() {
    let spans = [
        ChordSpan(start: 0, end: 2, chord: "C:maj"),
        ChordSpan(start: 2, end: 3, chord: "N"),
        ChordSpan(start: 3, end: 5, chord: "G:maj"),
    ]
    #expect(ChordRules.index(at: 1, in: spans) == 0)
    #expect(ChordRules.index(at: 3, in: spans) == 2)
    #expect(ChordRules.index(at: 9, in: spans) == nil)
    #expect(ChordRules.next(after: 0.5, in: spans)?.chord == "G:maj")
    #expect(ChordRules.next(after: 4, in: spans) == nil)
}

@Test func chordsComeFromEverythingButVocalsAndDrums() {
    let kinds: [StemKind] = [.leadVocals, .backingVocals, .kick, .snare, .bass, .guitar, .piano, .other]
    #expect(ChordRules.harmonicKinds(kinds) == [.bass, .guitar, .piano, .other])
    #expect(ChordRules.harmonicKinds([.vocals, .instrumental]) == [.instrumental])
}

@Test func chordsRoundTripThroughTheFile() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "chords-\(UUID()).json")
    let spans = [ChordSpan(start: 0, end: 1.5, chord: "E:min")]
    try ChordRules.save(spans, to: url)
    #expect(ChordRules.load(from: url) == spans)
    try? FileManager.default.removeItem(at: url)
}

@Test func chordBoxesStayReadable() {
    let spans = (0..<120).map { ChordSpan(start: Double($0) * 2, end: Double($0) * 2 + 2, chord: "C:maj") }
    // The whole 240 s song in 600 points: 5 points a chord is too narrow, so its own scale.
    let wide = ChordScale(spans: spans, window: TimelineWindow(), duration: 240, position: 100, width: 600)
    #expect(!wide.followsTimeline)
    #expect(wide.pointsPerSecond == 22)
    #expect(abs(wide.x(of: 100) - 150) < 0.0001)
    #expect(abs(wide.time(atX: 150) - 100) < 0.0001)
    // Zoomed 20 times: 50 points a chord, lined up with the waveforms.
    let window = TimelineWindow(zoom: 20, start: 60)
    let zoomed = ChordScale(spans: spans, window: window, duration: 240, position: 65, width: 600)
    #expect(zoomed.followsTimeline)
    #expect(zoomed.x(of: 60) == 0)
    #expect(zoomed.x(of: 72) == 600)
}

@Test func aChordTooShortForItsNameIsWidened() {
    let spans = [
        ChordSpan(start: 0, end: 2, chord: "G:maj"),
        ChordSpan(start: 2, end: 2.5, chord: "C:maj7"),
        ChordSpan(start: 2.5, end: 4.5, chord: "D:maj"),
        ChordSpan(start: 6, end: 8, chord: "E:min"),
    ]
    let widths = [20.0, 60, 20, 24]
    let scale = ChordScale(spans: spans, window: TimelineWindow(), duration: 8, position: 1, width: 400,
                           labelWidths: widths, allowsTimeline: false)
    // 22 points a second, but Cmaj7 gets the 60 points its name needs.
    #expect(abs(scale.x(of: 2.5) - scale.x(of: 2) - 60) < 0.0001)
    #expect(abs(scale.x(of: 2) - scale.x(of: 0) - 44) < 0.0001)
    // The gap and the times past the end stay at 22 points a second.
    #expect(abs(scale.x(of: 6) - scale.x(of: 4.5) - 33) < 0.0001)
    #expect(abs(scale.x(of: 10) - scale.x(of: 8) - 44) < 0.0001)
    #expect(abs(scale.x(of: 1) - 100) < 0.0001)
    #expect(abs(scale.time(atX: scale.x(of: 2.25)) - 2.25) < 0.0001)
    // Zoomed so a typical chord is readable, but Cmaj7 is not: its own scale.
    let zoomed = ChordScale(spans: spans, window: TimelineWindow(zoom: 2, start: 0), duration: 8, position: 1, width: 100,
                            labelWidths: widths)
    #expect(!zoomed.followsTimeline)
}
