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
    #expect(LyricsEdit.chords(draft) == chords)
}

@Test func aRenamedChordKeepsItsTime() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    draft.lines[0].chords[1].name = "Em7"
    #expect(draft.isChanged && !draft.isTextChanged)
    let saved = LyricsEdit.chords(draft)
    #expect(saved.first { $0.start == 14 }?.chord == "E:min7")
    #expect(saved.count == chords.count)
}

@Test func anAddedChordStartsOnItsWord() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    // "la", the fourth word, sung at 13 s.
    draft.lines[0].chords.append(DraftChord(name: "D", word: 3))
    let saved = LyricsEdit.chords(draft)
    let added = saved.first { $0.chord == "D:maj" }
    #expect(added?.start == 13 && added?.end == 14)
    #expect(saved.first { $0.chord == "G:maj" }?.end == 13)
}

@Test func aDeletedChordLeavesItsTimeToTheOneBefore() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    draft.lines[0].chords.remove(at: 1)
    let saved = LyricsEdit.chords(draft)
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
    // An empty line at the end goes.
    draft.tidyBlankLines()
    #expect(draft.text == "une ligne de plus\nPis un bon café")
    #expect(draft.lines.count == 2)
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
    let saved = LyricsEdit.chords(draft)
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
    var saved = LyricsEdit.chords(draft)
    #expect(saved.first { $0.chord == "G:maj" }?.start == 22)
    #expect(saved.first { $0.chord == "F:maj" }?.end == 14)
    // Then after the second line: at its end.
    draft.move(g, to: .after(line: 1))
    #expect(draft.lines[1].trailing.map(\.name) == ["G"])
    saved = LyricsEdit.chords(draft)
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
    #expect(LyricsEdit.chords(draft) == chords)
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
    let saved = LyricsEdit.chords(draft)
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

@Test func correctedWordsKeepTheirTimesAndTheChordsTheirPlaces() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    // A word added between "rentre" and "à", and "maison" replaced.
    draft.setText("Je rentre enfin à la demeure", ofLine: 0)
    let timed = draft.timed
    #expect(timed[0].words.map(\.text) == ["Je", "rentre", "enfin", "à", "la", "demeure"])
    #expect(timed[0].words[3].start == 12 && timed[0].words[5].start == 14 && timed[0].words[5].end == 14.9)
    #expect(timed[0].words[2].start > 11 && timed[0].words[2].end <= 12)
    #expect(timed[0].start == 10 && timed[0].end == 14.9 && timed[1] == lyrics.lines[1])
    // A word added at the end of a line takes a short time, not the pause after it.
    draft.setText("Pis un bon café yeah", ofLine: 1)
    #expect(draft.timed[1].words[4].start == 23.9 && abs(draft.timed[1].words[4].end - 24.3) < 0.0001)
    // Every chord stays where it was.
    #expect(LyricsEdit.chords(draft) == chords)
    #expect(draft.lines[0].chords.map(\.word) == [1, 5])
}

@Test func aChordBetweenTwoWordsShowsOnTheNextOne() {
    let lines = [line(10, "Je rentre à la maison")]
    // "la" ends at 13.9, "maison" starts at 14.
    let place = LyricsLayout.place(ChordSpan(start: 13.95, end: 15, chord: "C:maj"), in: lines)
    #expect(place?.line == 0 && place?.word == 4)
}

@Test func deleteAtALineStartJoinsItToTheLineBefore() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    #expect(draft.joinLine(0) == nil)
    #expect(draft.joinLine(1) == 22)
    #expect(draft.text == "Je rentre à la maison Pis un bon café")
    // A, played between the lines, goes over "Pis", before C.
    #expect(draft.lines[0].chords.map(\.name) == ["G", "Em", "A", "C"])
    #expect(draft.lines[0].chords.map(\.word) == [1, 4, 5, 5])
    #expect(draft.lines[0].trailing.isEmpty)
    // The chords keep their times, and show where they are in the editor.
    let saved = LyricsEdit.chords(draft)
    #expect(saved == chords)
    var again = LyricsDraft(lyrics: LyricsFile(source: .lrclib, lines: draft.timed), chords: saved)
    #expect(again.lines[0].chords.map(\.name) == ["G", "Em", "A", "C"])
    #expect(again.lines[0].chords.map(\.word) == [1, 4, 5, 5])
    // Saved joined, then cut again where they met: A is between the lines again, and nothing moved.
    again.splitLine(0, text: again.lines[0].text, at: 22)
    #expect(again.lines.map(\.text) == ["Je rentre à la maison", "Pis un bon café"])
    #expect(again.lines[0].trailing.map(\.name) == ["A"] && again.lines[1].chords.map(\.name) == ["C"])
    #expect(LyricsEdit.chords(again) == chords)
}

@Test func returnCutsALineInTwo() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    let id = draft.splitLine(0, text: "Je rentre à la maison", at: 10)
    #expect(draft.lines[1].id == id)
    #expect(draft.text == "Je rentre\nà la maison\nPis un bon café")
    #expect(draft.lines[0].chords.map(\.name) == ["G"] && draft.lines[0].trailing.isEmpty)
    #expect(draft.lines[1].chords.map(\.name) == ["Em"] && draft.lines[1].chords.map(\.word) == [2])
    #expect(draft.lines[1].trailing.map(\.name) == ["A"])
    #expect(LyricsEdit.chords(draft) == chords)
    let again = LyricsDraft(lyrics: LyricsFile(source: .lrclib, lines: draft.timed), chords: LyricsEdit.chords(draft))
    #expect(again.lines.map(\.text) == ["Je rentre", "à la maison", "Pis un bon café"])
    #expect(again.lines[1].chords.map(\.name) == ["Em"] && again.lines[1].trailing.map(\.name) == ["A"])
    // Joined back: as it was.
    draft.joinLine(1)
    #expect(draft.text == "Je rentre à la maison\nPis un bon café")
    #expect(LyricsEdit.chords(draft) == chords)
}

@Test func returnInsideAWordTakesItsLettersAndTheirChords() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    let em = draft.lines[0].chords[1].id
    draft.move(em, to: .word(line: 0, word: 4, letter: 4))
    // "Je rentre à la mais|on": Em, over the "o", goes over the new line's first letter.
    draft.splitLine(0, text: "Je rentre à la maison", at: 19)
    #expect(draft.lines[0].text == "Je rentre à la mais" && draft.lines[1].text == "on")
    #expect(draft.place(of: em) == .word(line: 1, word: 0, letter: 0))
    // At a line's end: an empty line below, the chords after the line stay with it.
    draft.splitLine(2, text: "Pis un bon café", at: 15)
    #expect(draft.lines[3].text.isEmpty && draft.lines[2].chords.map(\.name) == ["C"])
}

@Test func typedTextIsCutWhereTheCaretIs() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    // Typed but not yet saved in the draft: "Je rentre chez nous".
    draft.splitLine(0, text: "Je rentre chez nous", at: 10)
    #expect(draft.lines[0].text == "Je rentre" && draft.lines[1].text == "chez nous")
    #expect(draft.lines[0].chords.map(\.name) == ["G"] && draft.lines[1].chords.map(\.name) == ["Em"])
}

@Test func aBlankLineBetweenVersesStays() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    // Return at the end of the first line: an empty line below it.
    draft.splitLine(0, text: draft.lines[0].text, at: draft.lines[0].text.count)
    #expect(draft.lines.count == 3 && draft.lines[1].text.isEmpty)
    #expect(draft.isTextChanged && draft.text == "Je rentre à la maison\n\nPis un bon café")
    draft.tidyBlankLines()
    #expect(draft.lines.count == 3)
    let timed = draft.timed
    #expect(timed.count == 3 && timed[1].words.isEmpty && timed[1].start == 14.9)
    #expect(timed[0] == lyrics.lines[0] && timed[2] == lyrics.lines[1])
    #expect(LyricsEdit.chords(draft) == chords)
    // Opened again: the paragraph is there, and the chords where they were.
    let again = LyricsDraft(lyrics: LyricsFile(source: .edited, lines: timed), chords: chords)
    #expect(again.lines.map(\.text) == ["Je rentre à la maison", "", "Pis un bon café"])
    #expect(again.lines[0].trailing.map(\.name) == ["A"] && again.lines[2].chords.map(\.name) == ["C"])
    #expect(!again.isChanged && LyricsEdit.chords(again) == chords)
    let rows = LyricsLayout.rows(lines: timed, chords: chords)
    #expect(rows.count == 4)
    if case .blank = rows[safe: 2] {} else { Issue.record("no paragraph between the lines") }
    if case .line(0, _, let trailing) = rows[safe: 1] { #expect(trailing.map(\.name) == ["A"]) } else { Issue.record("no first line") }
}

@Test func blankLinesAtTheEndsGoAndTheirChordsStay() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords)
    draft.insertLine(after: 1)
    draft.insertLine(after: 0)
    draft.insertLine(after: -1)
    let added = draft.addChord(line: 2, word: nil)
    draft.rename(added, to: "D")
    draft.tidyBlankLines()
    #expect(draft.lines.map(\.text) == ["Je rentre à la maison", "", "Pis un bon café"])
    #expect(draft.lines[0].trailing.map(\.name) == ["A", "D"])
    // Blank lines are not places for a chord.
    #expect(!draft.places.contains(.after(line: 1)))
}

@Test func lrclibStanzasKeepOneBlankLine() {
    #expect(LRCLib.tidy("\n  Un  \n\n\nDeux\nTrois\n\n") == "Un\n\nDeux\nTrois")
    #expect(LRCLib.sungText("Un\n\nDeux\nTrois") == "Un\nDeux\nTrois")
}

@Test func stanzasBecomeParagraphsEvenCutDifferently() {
    let text = "Je rentre à la maison\nPis un bon café\n\nOn s'en va, oh oui\nDemain matin"
    // The alignment cut the second stanza another way.
    let lines = [line(10, "Je rentre à la maison"), line(20, "Pis un bon café"), line(30, "on s'en va"), line(40, "oh oui Demain matin")]
    let result = LyricsLayout.paragraphs(from: text, in: lines)
    #expect(result.map(\.text) == ["Je rentre à la maison", "Pis un bon café", "", "on s'en va", "oh oui Demain matin"])
    #expect(result[2].start == lines[1].end && result[2].end == lines[1].end)
    #expect(LyricsLayout.paragraphs(from: "Je rentre\nPis", in: lines) == lines)
}

@Test func withACapoTheEditorShowsTheShapes() {
    let (lyrics, chords) = sample()
    let draft = LyricsDraft(lyrics: lyrics, chords: chords, capo: 2)
    #expect(draft.intro.map(\.name) == ["E♭"])
    #expect(draft.lines[0].chords.map(\.name) == ["F", "Dm"])
    #expect(draft.lines[0].trailing.map(\.name) == ["G"])
    #expect(draft.lines[1].chords.map(\.name) == ["B♭"])
    // Nothing changed: the chords are saved as they were, spelled the same.
    #expect(!draft.isChanged)
    #expect(LyricsEdit.chords(draft) == chords)
}

@Test func belowZeroTheEditorShowsHigherShapes() {
    let (lyrics, chords) = sample()
    let draft = LyricsDraft(lyrics: lyrics, chords: chords, capo: -2)
    #expect(draft.intro.map(\.name) == ["G"])
    #expect(draft.lines[0].trailing.map(\.name) == ["B"])
    #expect(draft.lines[1].chords.map(\.name) == ["D"])
    #expect(LyricsEdit.chords(draft) == chords)
}

@Test func withACapoATypedChordIsSavedAsItSounds() {
    let (lyrics, chords) = sample()
    var draft = LyricsDraft(lyrics: lyrics, chords: chords, capo: 2)
    // The shape Dm becomes Em7: played with the capo on 2, it sounds G♭m7 (the song is in F, with flats).
    draft.lines[0].chords[1].name = "Em7"
    draft.lines[0].chords.append(DraftChord(name: "C", word: 3))
    let saved = LyricsEdit.chords(draft)
    #expect(saved.first { $0.start == 14 }?.chord == "Gb:min7")
    #expect(saved.contains { $0.chord == "D:maj" })
    // The chords not touched keep their names.
    #expect(saved.first { $0.start == 2 }?.chord == "F:maj")
    #expect(saved.first { $0.start == 19.8 }?.chord == "C:maj")
}
