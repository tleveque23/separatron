import Foundation
import Testing
@testable import SeparatronKit

private func spans(_ chords: [String]) -> [ChordSpan] {
    chords.enumerated().map { ChordSpan(start: Double($0) * 2, end: Double($0) * 2 + 2, chord: $1) }
}

private func keyName(_ chords: [String], movedBy semitones: Int = 0) -> String? {
    KeyRules.key(of: spans(chords)).map { KeyRules.name($0, movedBy: semitones) }
}

@Test("The key fits all the chords, not only the longest", arguments: [
    (["G:maj", "D:maj", "E:min", "C:maj"], "G"),
    // D plays longest, and the song is in G.
    (["G:maj", "D:maj", "D:7", "C:maj", "D:maj", "G:maj"], "G"),
    (["A:min", "F:maj", "G:maj", "A:min"], "Am"),
    (["A:min", "D:min", "E:7", "A:min"], "Am"),
    (["Bb:maj", "Eb:maj", "F:7", "Bb:maj"], "B♭"),
    (["N", "F#:min", "B:min", "C#:7", "F#:min"], "F♯m"),
])
func theKeyOfTheChords(_ chords: [String], expected: String) {
    #expect(keyName(chords) == expected)
}

@Test func aMovedKeyIsSpelledAsMusiciansDo() {
    let g = ["G:maj", "D:maj", "E:min", "C:maj", "G:maj"]
    #expect(keyName(g, movedBy: 2) == "A")
    #expect(keyName(g, movedBy: 3) == "B♭")
    #expect(keyName(g, movedBy: -3) == "E")
    #expect(keyName(["N"]) == nil)
    #expect(KeyRules.key(of: []) == nil)
}

@Test func theKeyStaysInItsRange() {
    #expect(KeyRules.range == -6...6)
    #expect(KeyRules.clamped(9) == 6 && KeyRules.clamped(-9) == -6 && KeyRules.clamped(3) == 3)
    #expect(KeyRules.label(2) == "+2" && KeyRules.label(-3) == "-3" && KeyRules.label(0) == "0")
}

@Test func theKeyAndTheCapoAddUp() {
    let g = spans(["G:maj", "D:maj/3", "N"])
    // Up a tone: G sounds A. With the capo on 2, it is played as G again.
    #expect(ChordRules.shapes(g, capo: -2).map(\.name) == ["A", "E/G♯", nil])
    #expect(ChordRules.shapes(g, capo: 2 - 2) == g)
}

@Test func aChordTypedInAnotherKeyIsSavedAsRecorded() {
    let lyrics = LyricsFile(source: .transcribed, lines: [LyricLine(start: 0, end: 2, words: [LyricWord(text: "Hello", start: 0, end: 2)])])
    let draft = LyricsDraft(lyrics: lyrics, chords: spans(["G:maj"]), capo: -2)
    #expect(draft.sounding("A:maj") == "G:maj")
}

@Test func onlyTheDrumsKeepTheirPitch() {
    #expect(StemKind.allCases.filter(\.keepsPitch) == [.drums, .kick, .snare, .toms, .hihat, .ride, .crash])
}
