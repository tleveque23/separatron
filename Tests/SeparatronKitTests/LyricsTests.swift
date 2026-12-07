import Foundation
import Testing
@testable import SeparatronKit

private func line(_ start: Double, _ words: String) -> LyricLine {
    let items = words.split(separator: " ").enumerated().map { index, word in
        LyricWord(text: String(word), start: start + Double(index), end: start + Double(index) + 0.9)
    }
    return LyricLine(start: start, end: (items.last?.end ?? start), words: items)
}

@Test func chordsSitOnTheWordSungWhenTheyStart() {
    let lines = [line(10, "meilleure mine yeah"), line(20, "Pis un bon café")]
    let chords = [
        ChordSpan(start: 2, end: 6, chord: "F:maj"),
        ChordSpan(start: 6, end: 9.8, chord: "C:maj"),
        ChordSpan(start: 9.8, end: 11.5, chord: "G:maj"),
        ChordSpan(start: 11.5, end: 12, chord: "E:maj"),
        ChordSpan(start: 12, end: 21, chord: "A:min"),
    ]
    let rows = LyricsLayout.rows(lines: lines, chords: chords)
    #expect(rows.count == 3)
    // The intro: chords with no words.
    #expect(rows[0] == .chords([chords[0], chords[1]]))
    // G just before the line lands on its first word, E on the second, Am on the third.
    guard case .line(0, let cells, let trailing) = rows[1] else { Issue.record("no first line"); return }
    #expect(cells.map(\.chord) == ["G", "E", "Am"])
    #expect(trailing.isEmpty)
    guard case .line(1, let next, _) = rows[2] else { Issue.record("no second line"); return }
    #expect(next.allSatisfy { $0.chord == nil })
}

@Test func chordsBetweenTwoLinesGoAfterTheFirst() {
    let lines = [line(0, "jouer avec les enfants"), line(10, "Tu disais")]
    let pause = [ChordSpan(start: 5, end: 7, chord: "A:maj"), ChordSpan(start: 7, end: 9, chord: "E:min")]
    let rows = LyricsLayout.rows(lines: lines, chords: pause)
    #expect(rows.count == 2)
    guard case .line(0, _, let trailing) = rows[0] else { Issue.record("no first line"); return }
    #expect(trailing == pause)
}

@Test func twoChordsOnOneWordShowSideBySide() {
    let lines = [line(0, "long")]
    let chords = [ChordSpan(start: 0, end: 0.4, chord: "G:maj"), ChordSpan(start: 0.4, end: 0.9, chord: "E:min")]
    guard case .line(_, let cells, _) = LyricsLayout.rows(lines: lines, chords: chords).first else { Issue.record("no line"); return }
    #expect(cells.first?.chord == "G Em")
}

@Test func chordsAfterTheLastLineAndNoChordsAtAll() {
    let lines = [line(0, "one two")]
    let outro = ChordSpan(start: 30, end: 34, chord: "D:maj")
    let rows = LyricsLayout.rows(lines: lines, chords: [ChordSpan(start: 0, end: 30, chord: "N"), outro])
    #expect(rows.count == 1)
    guard case .line(0, _, let trailing) = rows[0] else { Issue.record("no line"); return }
    #expect(trailing == [outro])
    #expect(LyricsLayout.rows(lines: lines, chords: []).count == 1)
    #expect(LyricsLayout.rows(lines: [LyricLine(start: 0, end: 1, words: [])], chords: []).isEmpty)
}

@Test func followsTheLineAndTheWordsSung() {
    let lines = [line(10, "a b c"), line(20, "d e")]
    #expect(LyricsLayout.lineIndex(at: 5, in: lines) == nil)
    #expect(LyricsLayout.lineIndex(at: 15, in: lines) == 0)
    #expect(LyricsLayout.lineIndex(at: 20.5, in: lines) == 1)
    #expect(LyricsLayout.wordsSung(at: 11.2, in: lines[0]) == 2)
}

@Test func lyricsRoundTripThroughTheFile() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "lyrics-\(UUID()).json")
    let file = LyricsFile(source: .lrclib, language: "fr", lines: [line(1, "J'prends le Florida")])
    try file.save(to: url)
    #expect(LyricsFile.load(from: url) == file)
    try? FileManager.default.removeItem(at: url)
}

@Test("Titles searched on LRCLIB", arguments: [
    ("01 Pigs On The Wing 1", "Pigs On The Wing 1"),
    ("03 - L'amérique pleure", "L'amérique pleure"),
    ("1999", "1999"),
    ("Hotel California", "Hotel California"),
])
func searchTitles(_ title: String, expected: String) {
    #expect(LRCLib.searchTitle(title) == expected)
}

@Test func searchURLHasTheTitleAndArtist() {
    let url = LRCLib.searchURL(title: "01 L'amérique pleure", artist: "Les Cowboys Fringants")
    #expect(url?.absoluteString == "https://lrclib.net/api/search?track_name=L'am%C3%A9rique%20pleure&artist_name=Les%20Cowboys%20Fringants")
}

@Test func picksTheResultAsLongAsTheSong() {
    let results = [
        LRCLib.Result(duration: 300, plainLyrics: "Live version"),
        LRCLib.Result(duration: 283, instrumental: true),
        LRCLib.Result(duration: 284, plainLyrics: nil, syncedLyrics: "[00:12.34] J'tire une coupe\n[00:15.00]\n[00:16.10]Pis un bon café"),
    ]
    // The empty timed line is a break between stanzas.
    #expect(LRCLib.pick(results, duration: 283) == "J'tire une coupe\n\nPis un bon café")
    #expect(LRCLib.pick([results[0]], duration: 283) == nil)
}
