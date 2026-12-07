import Foundation
import Testing
@testable import SeparatronKit

private func line(_ start: Double, _ words: String) -> LyricLine {
    let items = words.split(separator: " ").enumerated().map { index, word in
        LyricWord(text: String(word), start: start + Double(index), end: start + Double(index) + 0.9)
    }
    return LyricLine(start: start, end: (items.last?.end ?? start), words: items)
}

@Test func theSheetHasTheLinesChordsAndParagraphsOfTheView() {
    let lines = [line(10, "Je rentre à la maison"), LyricLine(start: 14.9, end: 14.9, words: []), line(20, "Pis un bon café")]
    let chords = [
        ChordSpan(start: 2, end: 11, chord: "F:maj"),
        ChordSpan(start: 11, end: 14.45, chord: "G:maj"),
        // Over the "s" of "maison" (14 to 14.9 s, 6 letters).
        ChordSpan(start: 14.45, end: 16, chord: "E:min"),
        ChordSpan(start: 16, end: 19.8, chord: "A:maj"),
        ChordSpan(start: 19.8, end: 24, chord: "C:maj"),
    ]
    let blocks = LyricsSheet.blocks(lines: lines, chords: chords)
    #expect(blocks == [
        .chords(["F"]),
        .line(text: "Je rentre à la maison", chords: [SheetChord(name: "G", letter: 3), SheetChord(name: "Em", letter: 18)], trailing: ["A"]),
        .blank,
        .line(text: "Pis un bon café", chords: [SheetChord(name: "C", letter: 0)], trailing: []),
    ])
}

@Test func aParagraphStaysInOneColumn() {
    // Two paragraphs of two lines: the second doesn't fit under the first.
    let heights: [Double] = [10, 10, 10, 10, 10]
    let blank = [false, false, true, false, false]
    let pages = LyricsSheet.paginate(heights: heights, isBlank: blank, firstColumnHeight: 35, columnHeight: 35, columns: 2)
    #expect(pages == [[[0, 1], [3, 4]]])
    // In one column: two pages, and no page starts with the blank.
    #expect(LyricsSheet.paginate(heights: heights, isBlank: blank, firstColumnHeight: 35, columnHeight: 35, columns: 1) == [[[0, 1]], [[3, 4]]])
    // Room for both: the blank between them.
    #expect(LyricsSheet.paginate(heights: heights, isBlank: blank, firstColumnHeight: 50, columnHeight: 50, columns: 1) == [[[0, 1, 2, 3, 4]]])
}

@Test func aParagraphLongerThanAColumnIsCutBetweenLines() {
    let heights: [Double] = Array(repeating: 10, count: 6)
    let pages = LyricsSheet.paginate(heights: heights, isBlank: Array(repeating: false, count: 6), firstColumnHeight: 25,
                                     columnHeight: 25, columns: 2)
    #expect(pages == [[[0, 1], [2, 3]], [[4, 5]]])
}

@Test func theFirstPageLeavesRoomForTheTitle() {
    let pages = LyricsSheet.paginate(heights: [10, 10, 10], isBlank: [false, false, false], firstColumnHeight: 15,
                                     columnHeight: 30, columns: 1)
    #expect(pages == [[[0]], [[1, 2]]])
    #expect(LyricsSheet.paginate(heights: [], isBlank: [], firstColumnHeight: 15, columnHeight: 30, columns: 2) == [[[]]])
}
