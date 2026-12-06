import Foundation
import Testing
@testable import SeparatronKit

private func line(_ start: Double, _ words: String) -> LyricLine {
    let items = words.split(separator: " ").enumerated().map { index, word in
        LyricWord(text: String(word), start: start + Double(index), end: start + Double(index) + 0.9)
    }
    return LyricLine(start: start, end: (items.last?.end ?? start), words: items)
}

/// Two lines, chords on "rentre" and "maison", A then Em after the first line, an intro F.
private func sample() -> (LyricsFile, [ChordSpan]) {
    let lyrics = LyricsFile(source: .lrclib, lines: [line(10, "Je rentre à la maison"), line(20, "Pis un bon café")])
    let chords = [
        ChordSpan(start: 0, end: 2, chord: "N"),
        ChordSpan(start: 2, end: 11, chord: "F:maj"),
        ChordSpan(start: 11, end: 14, chord: "G:maj"),
        ChordSpan(start: 14, end: 16, chord: "E:min"),
        ChordSpan(start: 16, end: 19.8, chord: "A:maj"),
        ChordSpan(start: 19.8, end: 24, chord: "C:maj"),
    ]
    return (lyrics, chords)
}

@Test("Chord names as people type them", arguments: [
    ("Am7", "A:min7"), ("G/B", "G:maj/3"), ("B♭", "Bb:maj"), ("Bb", "Bb:maj"), ("F#m7b5", "F#:hdim7"),
    ("F♯m7♭5", "F#:hdim7"), ("C", "C:maj"), ("cmaj7", "C:maj7"), ("Dsus4", "D:sus4"), ("E7/G#", "E:7/3"),
])
func typedChordNames(_ typed: String, expected: String) {
    #expect(ChordRules.harte(from: typed) == expected)
}

@Test func typedNamesShowAsTheyWereWritten() {
    for name in ["Am7", "G/B", "B♭", "F♯m7♭5", "Cmaj7", "Dsus4", "E♭m", "D/F♯"] {
        #expect(ChordRules.harte(from: name).flatMap(ChordRules.display) == name)
    }
}

@Test func unreadableChordNamesAreRefused() {
    for name in ["", "H", "Cxyz", "C/Q", "123"] {
        #expect(ChordRules.harte(from: name) == nil)
    }
}

@Test func theDraftHasEachChordWhereTheViewShowsIt() {
    let (lyrics, chords) = sample()
    let draft = LyricsDraft(lyrics: lyrics, chords: chords)
    #expect(draft.intro.map(\.name) == ["F"])
    #expect(draft.lines[0].chords.map(\.name) == ["G", "Em"])
    #expect(draft.lines[0].chords.map(\.word) == [1, 4])
    #expect(draft.lines[0].trailing.map(\.name) == ["A"])
    #expect(draft.lines[1].chords.map(\.name) == ["C"])
    #expect(!draft.isChanged && !draft.isTextChanged)
    #expect(draft.text == "Je rentre à la maison\nPis un bon café")
}

@Test func nothingChangedGivesTheSameChords() {
    let (lyrics, chords) = sample()
    let draft = LyricsDraft(lyrics: lyrics, chords: chords)
    #expect(LyricsEdit.chords(draft, timed: lyrics.lines) == chords)
}

@Test func aRenamedChordKeepsItsTime() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    draft.lines[0].chords[1].name = "Em7"
    #expect(draft.isChanged && !draft.isTextChanged)
    let saved = LyricsEdit.chords(draft, timed: lyrics.lines)
    #expect(saved.first { $0.start == 14 }?.chord == "E:min7")
    #expect(saved.count == chords.count)
}

@Test func anAddedChordStartsOnItsWord() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    // "la", the fourth word, sung at 13 s.
    draft.lines[0].chords.append(DraftChord(name: "D", word: 3))
    let saved = LyricsEdit.chords(draft, timed: lyrics.lines)
    let added = saved.first { $0.chord == "D:maj" }
    #expect(added?.start == 13 && added?.end == 14)
    #expect(saved.first { $0.chord == "G:maj" }?.end == 13)
}

@Test func aDeletedChordLeavesItsTimeToTheOneBefore() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    draft.lines[0].chords.remove(at: 1)
    let saved = LyricsEdit.chords(draft, timed: lyrics.lines)
    #expect(!saved.contains { $0.chord == "E:min" })
    #expect(saved.first { $0.chord == "G:maj" }?.end == 16)
}

@Test func editedWordsKeepTheirChords() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    draft.setText("Je rentre enfin à la maison", ofLine: 0)
    #expect(draft.isTextChanged)
    #expect(draft.lines[0].chords.map(\.word) == [1, 5])
    draft.setText("Je reviens à la maison", ofLine: 0)
    #expect(draft.lines[0].chords.map(\.word) == [1, 4])
}

@Test func chordsFollowWordsCutDifferentlyByTheAlignment() {
    let lyrics = LyricsFile(source: .lrclib, lines: [line(10, "Je vois l'Amérique qui pleure")])
    var draft = LyricsDraft(lyrics: lyrics, chords: [ChordSpan(start: 0, end: 30, chord: "N")])
    // A chord on "qui", in a text Whisper cut as "l 'Amérique".
    draft.lines[0].chords.append(DraftChord(name: "G", word: 3))
    let aligned = [LyricLine(start: 10, end: 16, words: [
        LyricWord(text: "Je", start: 10, end: 10.5), LyricWord(text: "vois", start: 10.5, end: 11),
        LyricWord(text: "l", start: 11, end: 11.2), LyricWord(text: "'Amérique", start: 11.2, end: 12.5),
        LyricWord(text: "qui", start: 12.6, end: 13), LyricWord(text: "pleure", start: 13, end: 16),
    ])]
    #expect(LyricsEdit.chords(draft, timed: aligned).first { $0.chord == "G:maj" }?.start == 12.6)
}

@Test func linesAddedAndTakenOut() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    draft.insertLine(after: 0)
    draft.setText("  une ligne   de plus ", ofLine: 1)
    #expect(draft.text == "Je rentre à la maison\nune ligne de plus\nPis un bon café")
    draft.insertLine(after: 2)
    draft.deleteLine(0)
    // The chords of the line taken out go to the intro.
    #expect(draft.intro.map(\.name) == ["F", "G", "Em", "A"])
    draft.removeEmptyLines()
    #expect(draft.text == "une ligne de plus\nPis un bon café")
    #expect(draft.lines.count == 2)
}

@Test func editedLyricsRoundTripThroughTheJob() throws {
    let job = LyricsJob(vocals: URL(fileURLWithPath: "/v.wav"), text: "a\nb", modelDir: URL(fileURLWithPath: "/m"),
                        output: URL(fileURLWithPath: "/o.json"), alignOnly: true)
    let data = try JSONEncoder().encode(job)
    #expect(try JSONDecoder().decode(LyricsJob.self, from: data) == job)
    #expect(String(decoding: data, as: UTF8.self).contains("\"alignOnly\":true"))
}

@Test func chordsAreRenamedAddedAndRemovedById() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    let g = draft.lines[0].chords[0].id
    draft.rename(g, to: " G7 ")
    #expect(draft.chord(g)?.name == "G7")
    let added = draft.addChord(line: 0, word: 0)
    #expect(draft.lines[0].chords.first?.id == added)
    #expect(!draft.isValid)
    draft.rename(added, to: "D")
    #expect(draft.isValid)
    let after = draft.addChord(line: 1, word: nil)
    #expect(draft.lines[1].trailing.map(\.id) == [after])
    draft.remove(after)
    draft.remove(draft.intro[0].id)
    #expect(draft.intro.isEmpty && draft.chord(after) == nil)
}

@Test func aMovedChordStartsOnItsNewWord() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    // Em, on "maison" (14 s), goes to "la" (13 s).
    let em = draft.lines[0].chords[1].id
    draft.move(em, to: .word(line: 0, word: 3))
    #expect(draft.place(of: em) == .word(line: 0, word: 3))
    #expect(draft.isChanged)
    let saved = LyricsEdit.chords(draft, timed: lyrics.lines)
    #expect(saved.first { $0.chord == "E:min" }?.start == 13)
    #expect(saved.first { $0.chord == "G:maj" }?.end == 13)
    #expect(saved.first { $0.chord == "E:min" }?.end == 16)
}

@Test func aChordMovedToAnotherLineOrAfterIt() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    let g = draft.lines[0].chords[0].id
    // G goes to "bon", the third word of the second line (22 s).
    draft.move(g, to: .word(line: 1, word: 2))
    #expect(draft.lines[0].chords.map(\.name) == ["Em"])
    #expect(draft.lines[1].chords.map(\.name) == ["C", "G"])
    var saved = LyricsEdit.chords(draft, timed: lyrics.lines)
    #expect(saved.first { $0.chord == "G:maj" }?.start == 22)
    #expect(saved.first { $0.chord == "F:maj" }?.end == 14)
    // Then after the second line: at its end.
    draft.move(g, to: .after(line: 1))
    #expect(draft.lines[1].trailing.map(\.name) == ["G"])
    saved = LyricsEdit.chords(draft, timed: lyrics.lines)
    #expect(saved.first { $0.chord == "G:maj" }?.start == 23.9)
}

@Test func aChordMovedBackGetsItsTimeBack() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    let em = draft.lines[0].chords[1].id
    draft.step(em, by: -1)
    #expect(draft.place(of: em) == .word(line: 0, word: 3))
    draft.step(em, by: 1)
    #expect(draft.place(of: em) == .word(line: 0, word: 4))
    #expect(draft.chord(em)?.isMoved == false)
    #expect(!draft.isChanged)
    #expect(LyricsEdit.chords(draft, timed: lyrics.lines) == chords)
}

@Test func chordsStepThroughEveryPlace() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    // A: after the first line, then the first word of the second, then back twice.
    let a = draft.lines[0].trailing[0].id
    draft.step(a, by: 1)
    #expect(draft.place(of: a) == .word(line: 1, word: 0))
    draft.step(a, by: -1)
    draft.step(a, by: -1)
    #expect(draft.place(of: a) == .word(line: 0, word: 4))
    // The intro's F can't go before the intro.
    let f = draft.intro[0].id
    draft.step(f, by: -1)
    #expect(draft.place(of: f) == .intro)
    draft.step(f, by: 1)
    #expect(draft.place(of: f) == .word(line: 0, word: 0))
    // A place that isn't there changes nothing.
    draft.move(f, to: .word(line: 0, word: 9))
    #expect(draft.place(of: f) == .word(line: 0, word: 0))
}

@Test func aChordOverALetterStartsThatFarIntoItsWord() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    // Em goes over the "s" of "maison" (14 to 14.9 s, 6 letters): half way in.
    let em = draft.lines[0].chords[1].id
    draft.move(em, to: .word(line: 0, word: 4, letter: 3))
    #expect(draft.place(of: em) == .word(line: 0, word: 4, letter: 3))
    let saved = LyricsEdit.chords(draft, timed: lyrics.lines)
    let start = saved.first { $0.chord == "E:min" }?.start ?? 0
    #expect(abs(start - 14.45) < 0.0001)
    // Opened again, it is over the same letter, and the lyrics view shows it there.
    let again = LyricsDraft(lyrics: lyrics, chords: saved)
    #expect(again.lines[0].chords.first { $0.name == "Em" }.map { [$0.word, $0.letter] } == [4, 3])
    let cells = LyricsLayout.rows(lines: lyrics.lines, chords: saved).compactMap { row -> [LyricCell]? in
        if case .line(_, let cells, _) = row { return cells } else { return nil }
    }
    #expect(cells.first?[4].chord == "Em" && cells.first?[4].letter == 3)
    // A letter that isn't there changes nothing.
    draft.move(em, to: .word(line: 0, word: 4, letter: 6))
    #expect(draft.place(of: em) == .word(line: 0, word: 4, letter: 3))
}

@Test func lettersFollowTheTime() {
    let word = LyricWord(text: "harbor", start: 10, end: 11.2)
    #expect(LyricsLayout.letter(at: 9.9, in: word) == 0)
    #expect(LyricsLayout.letter(at: 10.05, in: word) == 0)
    #expect(LyricsLayout.letter(at: 10.6, in: word) == 3)
    #expect(LyricsLayout.letter(at: 12, in: word) == 5)
    #expect(LyricsLayout.letter(at: 10.5, in: LyricWord(text: "a", start: 10, end: 11)) == 0)
}

@Test func aChordInsideAWordStepsToItsStartThenOn() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    let em = draft.lines[0].chords[1].id
    draft.move(em, to: .word(line: 0, word: 4, letter: 2))
    draft.step(em, by: -1)
    #expect(draft.place(of: em) == .word(line: 0, word: 4))
    draft.move(em, to: .word(line: 0, word: 4, letter: 2))
    draft.step(em, by: 1)
    #expect(draft.place(of: em) == .after(line: 0))
    // Shorter words keep the chord over their last letter.
    draft.move(em, to: .word(line: 0, word: 1, letter: 5))
    draft.setText("Je va à la maison", ofLine: 0)
    #expect(draft.place(of: em) == .word(line: 0, word: 1, letter: 1))
}
