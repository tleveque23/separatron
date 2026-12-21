import Foundation
import Testing
@testable import SeparatronKit

private func shape(_ firstFret: Int, _ frets: [Int]) -> GuitarChord {
    GuitarChord(firstFret: firstFret, frets: frets, fingers: Array(repeating: 0, count: 6), barres: [])
}

@Test("Every chord has its positions, the first one as before")
func everyChordHasPositions() {
    let c = GuitarChords.positions(for: "C:maj")
    #expect(c.count >= 3)
    #expect(c.first?.frets == [-1, 3, 2, 0, 1, 0])
    #expect(GuitarChords.chord(for: "C:maj") == c.first)
    // Never the same position twice.
    for (i, a) in c.enumerated() {
        for b in c[(i + 1)...] { #expect(!a.isSamePosition(as: b)) }
    }
    // A slash chord without positions of its own gets the chord's.
    #expect(!GuitarChords.positions(for: "C:maj/3").isEmpty)
    #expect(GuitarChords.positions(for: "N").isEmpty)
}

@Test("Every position has the chord's notes, its root lowest")
func everyPositionFits() {
    let roots = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]
    for (root, name) in roots.enumerated() {
        for (quality, third) in [("maj", 4), ("min", 3), ("7", 4), ("min7", 3)] {
            let harte = "\(name):\(quality)"
            for position in GuitarChords.positions(for: harte) {
                let notes = position.notes
                #expect(notes.min().map { $0 % 12 } == root, "\(harte) \(position)")
                #expect(notes.contains { (($0 - root) % 12 + 12) % 12 == third }, "\(harte) \(position)")
            }
        }
    }
}

@Test("The search finds the chords that start with what was typed")
func chordSearch() {
    let am = ChordPicker.search("Am")
    #expect(am.first == "A:min")
    #expect(am.contains("A:min7"))
    #expect(am.contains("A:maj7"), "maj7 starts with m too")
    #expect(!am.contains("A:7"))
    let fSharp = ChordPicker.search("f#")
    #expect(fSharp.first == "F#:maj")
    #expect(fSharp.count == ChordPicker.qualities.count)
    #expect(ChordPicker.search("D/F#") == ["D:maj/3"])
    #expect(ChordPicker.search("B♭m7") == ["Bb:min7", "Bb:hdim7"])
    #expect(ChordPicker.search("Am7b5").first == "A:hdim7")
    #expect(ChordPicker.search("").isEmpty)
    #expect(ChordPicker.search("Hm").isEmpty)
}

@Test("The picker spells the root like the chord it changes")
func pickerSpelling() {
    #expect(ChordPicker.harte(root: 1, quality: "min", bass: 0, like: "Db:maj") == "Db:min")
    #expect(ChordPicker.harte(root: 1, quality: "min", bass: 0, like: "G:maj") == "C#:min")
    #expect(ChordPicker.harte(root: 2, quality: "maj", bass: 4, like: "D:maj") == "D:maj/3")
    #expect(ChordPicker.suffix("min7") == "m7")
    #expect(ChordPicker.suffix("maj") == "")
}

@Test("A song keeps one position per chord, however it is spelled")
func songPositions() {
    var song = SongGuitarChords()
    let barre = GuitarChords.positions(for: "C#:maj")[1]
    song.choose("C#:maj", barre)
    #expect(song.chosen("Db:maj") == barre)
    #expect(song.chosen("C#:min") == nil)
    song.choose("Db:maj", GuitarChords.positions(for: "C#:maj")[0])
    #expect(song.positions.count == 1)

    let library = GuitarChordLibrary()
    #expect(library.shape(for: "Db:maj", in: song) == GuitarChords.positions(for: "C#:maj").first)
    #expect(library.shape(for: "G:maj", in: song) == GuitarChords.chord(for: "G:maj"))
}

@Test("A corrected position takes the place of the database's, and Restore gives it back")
func correctedPositions() {
    var library = GuitarChordLibrary()
    let first = library.positions(for: "G:maj")[0]
    #expect(first.origin == .database)
    let fixed = shape(1, [3, 2, 0, 0, 3, 3])
    library.save(fixed, for: "G:maj", editing: first)
    let positions = library.positions(for: "G:maj")
    #expect(positions[0] == GuitarPosition(shape: fixed, origin: .corrected))
    #expect(positions.count == GuitarChords.positions(for: "G:maj").count)
    #expect(library.shape(for: "G:maj", in: SongGuitarChords()) == fixed)

    // Corrected again: still one correction.
    let again = shape(1, [3, 2, 0, 0, 0, 3])
    library.save(again, for: "G:maj", editing: positions[0])
    #expect(library.chords.count == 1)
    #expect(library.positions(for: "G:maj")[0].shape == again)

    let corrected = library.positions(for: "G:maj")[0]
    let restored = library.remove(corrected, for: "G:maj")
    #expect(restored)
    #expect(library.positions(for: "G:maj")[0] == first)
    let removedFirst = library.remove(first, for: "G:maj")
    #expect(!removedFirst, "the database's positions stay")
}

@Test("New positions come after the database's, and the file reads back")
func newPositions() throws {
    var library = GuitarChordLibrary()
    let mine = shape(9, [-1, -1, 3, 1, 1, -1])
    library.save(mine, for: "A:maj", editing: nil)
    let positions = library.positions(for: "A:maj")
    #expect(positions.last == GuitarPosition(shape: mine, origin: .mine))
    #expect(positions.count == GuitarChords.positions(for: "A:maj").count + 1)
    // One the chord already has, or one left as it was: nothing new.
    library.save(GuitarChords.positions(for: "A:maj")[0], for: "A:maj", editing: nil)
    library.save(mine, for: "A:maj", editing: nil)
    let first = library.positions(for: "A:maj")[0]
    library.save(first.shape, for: "A:maj", editing: first)
    #expect(library.positions(for: "A:maj").count == positions.count)
    #expect(library.chords.count == 1)

    let folder = FileManager.default.temporaryDirectory.appending(path: "guitar-library-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appending(path: GuitarChordLibrary.fileName)
    try library.save(to: url)
    #expect(GuitarChordLibrary.load(from: url) == library)
    let text = try String(contentsOf: url, encoding: .utf8)
    #expect(text.contains("\"firstFret\" : 9"), "\(text)")
    #expect(GuitarChordLibrary.load(from: folder.appending(path: "none.json")) == GuitarChordLibrary())
    // The Rust app's file reads too.
    let rust = #"{"chords":[{"chord":"A:maj","shape":{"firstFret":9,"frets":[-1,-1,3,1,1,-1],"fingers":[0,0,0,0,0,0],"barres":[]}}]}"#
    try Data(rust.utf8).write(to: url)
    #expect(GuitarChordLibrary.load(from: url).chords.first?.shape == mine)
}

@Test("The editor puts a dot, then fingers, then takes it away")
func editorClicks() {
    let blank = GuitarChordEditor.blank
    let dot = GuitarChordEditor.tap(blank, string: 1, row: 3)
    #expect(dot.frets == [0, 3, 0, 0, 0, 0])
    #expect(dot.fingers[1] == 0)
    var shape = dot
    for finger in 1...4 {
        shape = GuitarChordEditor.tap(shape, string: 1, row: 3)
        #expect(shape.fingers[1] == finger)
    }
    shape = GuitarChordEditor.tap(shape, string: 1, row: 3)
    #expect(shape == blank)
    // Another row moves the dot.
    #expect(GuitarChordEditor.tap(dot, string: 1, row: 2).frets[1] == 2)
    // Over the nut: open, muted, open.
    let muted = GuitarChordEditor.tapNut(blank, string: 0)
    #expect(muted.frets[0] == -1)
    #expect(GuitarChordEditor.tapNut(muted, string: 0).frets[0] == 0)
    #expect(GuitarChordEditor.tapNut(dot, string: 1).frets[1] == 0)
    #expect(GuitarChordEditor.moveFirstFret(blank, by: -1).firstFret == 1)
    #expect(GuitarChordEditor.moveFirstFret(blank, by: 4).firstFret == 5)
    var high = blank
    high.frets = [-1, -1, -1, -1, -1, 0]
    #expect(!GuitarChordEditor.isPlayable(high))
}

@Test("With Barre checked, the dots of a row are a barre")
func editorBarre() {
    // F: two clicks for the barre, the strings between them held too, then the other fingers.
    var f = GuitarChordEditor.blank
    f = GuitarChordEditor.tap(f, string: 0, row: 1, barre: true)
    #expect(f.barres == [])
    f = GuitarChordEditor.tap(f, string: 5, row: 1, barre: true)
    #expect(f.frets == [1, 1, 1, 1, 1, 1] && f.fingers == [1, 1, 1, 1, 1, 1])
    #expect(f.barres == [1] && f.barreStrings(1) == 0...5)
    #expect(GuitarChordEditor.noteNames(f, flats: false) == ["F", "A♯", "D♯", "G♯", "C", "F"])
    for (string, row) in [(3, 2), (1, 3), (2, 3)] { f = GuitarChordEditor.tap(f, string: string, row: row, barre: true) }
    #expect(f.frets == [1, 3, 3, 2, 1, 1] && f.fingers == [1, 0, 0, 0, 1, 1] && f.barres == [1])
    // The other fingers skip the barre's.
    #expect(GuitarChordEditor.tap(f, string: 3, row: 2, barre: true).fingers[3] == 2)
    // Another finger on two strings is a second barre.
    for string in [1, 2] { for _ in 0..<2 { f = GuitarChordEditor.tap(f, string: string, row: 3, barre: true) } }
    #expect(f.fingers == [1, 3, 3, 0, 1, 1] && f.barres == [1, 3])

    // Dots first, then the checkbox, and back.
    let dots = shape(1, [1, 3, 3, 2, 1, 1])
    let barred = GuitarChordEditor.setBarre(dots, true)
    #expect(barred.barres == [1] && barred.frets == dots.frets && barred.fingers == [1, 0, 0, 0, 1, 1])
    #expect(GuitarChordEditor.setBarre(barred, false) == dots)
    // Without the checkbox, no barre, whatever the fingers.
    var same = GuitarChordEditor.blank
    for string in [1, 2] { for _ in 0..<2 { same = GuitarChordEditor.tap(same, string: string, row: 2) } }
    #expect(same.fingers[1] == 1 && same.fingers[2] == 1 && same.barres == [])
    // Dots each with their own finger: still a barre when nothing else can be one.
    let own = GuitarChord(firstFret: 1, frets: [-1, -1, 0, 2, 3, 2], fingers: [0, 0, 0, 1, 3, 2], barres: [])
    #expect(GuitarChordEditor.setBarre(own, true).barres == [2])

    // A click on the barre numbers all of it, round again inside it.
    var barre = GuitarChordEditor.setBarre(shape(1, [1, 1, 1, 1, 1, 1]), true)
    for finger in [2, 3, 4, 1] {
        barre = GuitarChordEditor.tap(barre, string: 2, row: 1, barre: true)
        #expect(barre.fingers == Array(repeating: finger, count: 6))
    }
    // Over the nut: muted inside it and back, open at its end.
    let muted = GuitarChordEditor.tapNut(barre, string: 2, barre: true)
    #expect(muted.frets == [1, 1, -1, 1, 1, 1] && muted.barres == [1])
    #expect(GuitarChordEditor.tapNut(muted, string: 2, barre: true) == barre)
    #expect(GuitarChordEditor.tapNut(barre, string: 0, barre: true).frets == [0, 1, 1, 1, 1, 1])
}

@Test("A barre goes where the database's positions have it")
func barreLikeDatabase() {
    for quality in ChordPicker.qualities {
        for root in 0..<12 {
            for shape in GuitarChords.positions(for: ChordPicker.harte(root: root, quality: quality, bass: 0, like: "C:maj")) where !shape.barres.isEmpty {
                let barred = GuitarChordEditor.setBarre(shape, true)
                #expect(Set(shape.barres).isSubset(of: barred.barres), "\(shape) \(barred)")
            }
        }
    }
}

@Test("A position's barre added later shows in the songs that chose it")
func barreAdded() {
    var library = GuitarChordLibrary()
    let plain = shape(9, [-1, -1, 3, 1, 1, -1])
    library.save(plain, for: "A:maj", editing: nil)
    var song = SongGuitarChords()
    song.choose("A:maj", plain)
    let barred = GuitarChordEditor.setBarre(plain, true)
    #expect(barred.barres == [1])
    library.save(barred, for: "A:maj", editing: library.positions(for: "A:maj").last)
    #expect(library.shape(for: "A:maj", in: song) == barred)
    // Drawn again as a new one, without its barre: the same position, changed.
    library.save(plain, for: "A:maj", editing: nil)
    #expect(library.shape(for: "A:maj", in: song) == plain && library.chords.count == 1)
}

@Test("A chord changed here, or everywhere in the song")
func chordChanged() {
    let spans = [
        ChordSpan(start: 0, end: 2, chord: "G:maj"),
        ChordSpan(start: 2, end: 4, chord: "C:maj"),
        ChordSpan(start: 4, end: 6, chord: "G:maj"),
        ChordSpan(start: 6, end: 7, chord: "N"),
    ]
    #expect(ChordEdit.countSame(spans, at: 4) == 2)
    #expect(ChordEdit.countSame(spans, at: 9) == 0)
    #expect(ChordEdit.replace(spans, at: 4, with: "E:min", everywhere: false).map(\.chord) == ["G:maj", "C:maj", "E:min", "N"])
    #expect(ChordEdit.replace(spans, at: 4, with: "E:min", everywhere: true).map(\.chord) == ["E:min", "C:maj", "E:min", "N"])
    #expect(ChordEdit.replace(spans, at: 9, with: "E:min", everywhere: true) == spans)
}

@Test("Chord Edit inserts a chord on any beat and removes one") func chordEditInsertsAndRemovesAChord() {
    func span(_ start: Double, _ end: Double, _ chord: String) -> ChordSpan { ChordSpan(start: start, end: end, chord: chord) }
    let spans = [span(0, 4, "N"), span(4, 8, "D:maj"), span(8, 12, "G:maj")]
    // In the middle of D: D stops there, A plays until D would have ended.
    #expect(ChordEdit.insert(spans, at: 6, chord: "A:maj", length: 2) == [span(0, 4, "N"), span(4, 6, "D:maj"), span(6, 8, "A:maj"), span(8, 12, "G:maj")])
    // Where a chord starts, it changes; after the last one, it lasts `length`.
    #expect(ChordEdit.insert(spans, at: 8, chord: "E:min", length: 2)[2] == span(8, 12, "E:min"))
    #expect(ChordEdit.insert(spans, at: 13, chord: "C:maj", length: 2)[3] == span(13, 15, "C:maj"))
    // In a gap, until the next one.
    let gapped = [span(0, 2, "C:maj"), span(6, 8, "G:maj")]
    #expect(ChordEdit.insert(gapped, at: 3, chord: "F:maj", length: 2)[1] == span(3, 6, "F:maj"))
    // Removed: the one before plays on; the first one becomes no chord.
    #expect(ChordEdit.remove(spans, start: 8) == [span(0, 4, "N"), span(4, 12, "D:maj")])
    #expect(ChordEdit.remove(gapped, start: 6)[1] == span(6, 8, "N"))
    #expect(ChordEdit.remove(spans, start: 5) == spans)
}
