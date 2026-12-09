import Foundation
import Testing
@testable import SeparatronKit

private func line(_ text: String, _ chords: [(String, Int)], _ trailing: [String] = []) -> SheetBlock {
    .line(text: text, chords: chords.map { SheetChord(name: $0.0, letter: $0.1) }, trailing: trailing)
}

@Test func eachChordStandsOverItsLetter() {
    #expect(LyricsDocx.rows(line("Je rentre à la maison", [("G", 3), ("Em", 18)], ["A"]), width: 40)
        == [.chords("   G              Em   A"), .words("Je rentre à la maison")])
    // Sharps and flats as # and b.
    #expect(LyricsDocx.rows(line("Pis un bon café", [("C♯m", 0), ("B♭", 4)]), width: 40) == [.chords("C#m Bb"), .words("Pis un bon café")])
}

@Test func chordsTooCloseMoveOneSpaceAfterTheOneBefore() {
    #expect(LyricsDocx.rows(line("ab cd", [("Am7", 0), ("G", 1)]), width: 40) == [.chords("Am7 G"), .words("ab cd")])
}

@Test func aLineTooWideIsCutAtAWordWithItsChords() {
    #expect(LyricsDocx.rows(line("one two three four", [("C", 0), ("D", 9), ("E", 14)]), width: 10)
        == [.chords("C"), .words("one two"), .chords(" D    E"), .words("three four")])
}

@Test func aRowOfChordsWiderThanTheColumnCutsTheLineEarlier() {
    #expect(LyricsDocx.rows(line("aa bb cc", [("Cmaj7", 0), ("Dmaj7", 3), ("Emaj7", 6)]), width: 12)
        == [.chords("Cmaj7 Dmaj7"), .words("aa bb"), .chords("Emaj7"), .words("cc")])
}

@Test func trailingChordsGoAfterTheWordsOrAllUnderThem() {
    let block = line("la la", [], ["G", "D"])
    #expect(LyricsDocx.rows(block, width: 20) == [.chords("       G D"), .words("la la")])
    #expect(LyricsDocx.rows(block, width: 9) == [.words("la la"), .chords("G D")])
}

@Test func chordsAloneWrapAndBlanksStay() {
    #expect(LyricsDocx.rows(.chords(["Am", "F", "C", "G"]), width: 7) == [.chords("Am F C"), .chords("G")])
    #expect(LyricsDocx.rows(.blank, width: 8) == [.blank])
}

@Test func theColumnsHoldAsManyLettersAsFit() {
    // 504 points of text in letters of 7.2 points.
    #expect(LyricsDocxOptions(columns: 1, fontSize: 12).lettersPerColumn == 69)
    #expect(LyricsDocxOptions(columns: 2, fontSize: 12).lettersPerColumn == 33)
}

@Test func theDocumentIsAZipWithTheWordParts() {
    let blocks = [line("Hello <world> & you", [("C", 0)]), .blank, line("bye", [])]
    let data = LyricsDocx.document(title: "Song", artist: "Band", capo: 2, capoLabel: "Capo 2", blocks: blocks, options: LyricsDocxOptions())
    #expect(data.prefix(4) == Data([0x50, 0x4B, 0x03, 0x04]))
    let text = String(decoding: data, as: UTF8.self)
    for part in ["[Content_Types].xml", "word/document.xml", "word/styles.xml", "word/footer1.xml"] {
        #expect(text.contains(part))
    }
    #expect(text.contains("Hello &lt;world&gt; &amp; you"))
    #expect(text.contains("<w:cols w:num=\"2\""))
    #expect(text.contains("Capo 2"))
    #expect(text.contains("Courier New"))
    // The same lyrics make the same file.
    #expect(data == LyricsDocx.document(title: "Song", artist: "Band", capo: 2, capoLabel: "Capo 2", blocks: blocks, options: LyricsDocxOptions()))
}

@Test func theZipChecksumIsCRC32() {
    #expect(ZipWriter.crc32(Data("123456789".utf8)) == 0xCBF4_3926)
}
