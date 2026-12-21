import Foundation

// Choosing and making the guitar positions of a song's chords: the chord picker
// and its search, the positions a song keeps (`guitar.json` in its folder), the
// person's own positions (`guitar-chords.json` beside the songs, shared by every
// song), the position editor's clicks, and the chord changed in the song.
// The Rust app's `guitar_chord_edit.rs` reads and writes the same files.

extension ChordRules {
    /// True when two Harte chords are the same chord: the same root, quality, and bass, however spelled.
    public static func isSameChord(_ a: String, _ b: String) -> Bool {
        guard let a = parts(of: a), let b = parts(of: b) else { return false }
        return a.root == b.root && a.quality == b.quality && a.bass == b.bass
    }
}

/// A chord and the position chosen or made for it.
public struct ChordPosition: Codable, Equatable, Sendable {
    /// In Harte notation, as the diagrams show it: with a capo, the shape played.
    public var chord: String
    public var shape: GuitarChord

    public init(chord: String, shape: GuitarChord) {
        self.chord = chord
        self.shape = shape
    }
}

/// The positions chosen in one song (`SongFolder.guitar`): every time a chord plays,
/// its diagram shows the position chosen for it.
public struct SongGuitarChords: Codable, Equatable, Sendable {
    public var positions: [ChordPosition] = []

    public init(positions: [ChordPosition] = []) {
        self.positions = positions
    }

    /// The song's positions; none when the file is missing or can't be read.
    public static func load(from url: URL) -> SongGuitarChords {
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(SongGuitarChords.self, from: data) else { return SongGuitarChords() }
        return file
    }

    public func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    /// The position chosen for a chord, if one was.
    public func chosen(_ harte: String) -> GuitarChord? {
        positions.first { ChordRules.isSameChord($0.chord, harte) }?.shape
    }

    /// Chooses the position of a chord, in place of the one chosen before.
    public mutating func choose(_ harte: String, _ shape: GuitarChord) {
        positions.removeAll { ChordRules.isSameChord($0.chord, harte) }
        positions.append(ChordPosition(chord: harte, shape: shape))
    }
}

/// One position of a chord, as the chord picker shows it.
public struct GuitarPosition: Equatable, Sendable {
    public enum Origin: Sendable {
        /// chords-db's, as the app has it.
        case database
        /// chords-db's, corrected by the person: theirs is shown in its place.
        case corrected
        /// Made by the person.
        case mine
    }

    public var shape: GuitarChord
    public var origin: Origin

    public init(shape: GuitarChord, origin: Origin) {
        self.shape = shape
        self.origin = origin
    }
}

/// A position the person made, or corrected.
public struct CustomGuitarChord: Codable, Equatable, Sendable {
    /// In Harte notation.
    public var chord: String
    public var shape: GuitarChord
    /// The database's position it corrects, shown in its place; nil for a new one.
    public var replaces: GuitarChord?

    public init(chord: String, shape: GuitarChord, replaces: GuitarChord? = nil) {
        self.chord = chord
        self.shape = shape
        self.replaces = replaces
    }
}

/// The person's own positions, for every song: `guitar-chords.json` beside the songs.
public struct GuitarChordLibrary: Codable, Equatable, Sendable {
    /// The file's name, in the library's root folder (beside `songs/`).
    public static let fileName = "guitar-chords.json"

    public var chords: [CustomGuitarChord] = []

    public init(chords: [CustomGuitarChord] = []) {
        self.chords = chords
    }

    public static func load(from url: URL) -> GuitarChordLibrary {
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(GuitarChordLibrary.self, from: data) else { return GuitarChordLibrary() }
        return file
    }

    public func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    /// Every position of a chord: the database's in its order, each corrected one in
    /// place of the one it corrects, then the person's own, in the order they were made.
    public func positions(for harte: String) -> [GuitarPosition] {
        let custom = chords.filter { ChordRules.isSameChord($0.chord, harte) }
        let database = GuitarChords.positions(for: harte)
        var positions = database.map { shape in
            if let fix = custom.first(where: { $0.replaces?.isSamePosition(as: shape) == true }) {
                return GuitarPosition(shape: fix.shape, origin: .corrected)
            }
            return GuitarPosition(shape: shape, origin: .database)
        }
        for chord in custom {
            let corrects = chord.replaces.map { old in database.contains { old.isSamePosition(as: $0) } } ?? false
            if !corrects { positions.append(GuitarPosition(shape: chord.shape, origin: .mine)) }
        }
        return positions
    }

    /// The position a diagram shows for a chord: the one chosen in the song, with the barre
    /// and the fingers it has now, else the first one.
    public func shape(for harte: String, in song: SongGuitarChords) -> GuitarChord? {
        let positions = positions(for: harte)
        guard let chosen = song.chosen(harte) else { return positions.first?.shape }
        return positions.first { $0.shape.isSamePosition(as: chosen) }?.shape ?? chosen
    }

    /// Saves a position made in the editor: a new one, or `edited` changed. A database
    /// position changed becomes a correction, shown in its place in every song.
    /// A position the chord already has, or one left as it was, changes nothing; a new one
    /// that only adds or takes away its barre changes the one it has.
    public mutating func save(_ shape: GuitarChord, for harte: String, editing edited: GuitarPosition?) {
        let known = positions(for: harte).first { position in
            position.shape.isSamePosition(as: shape) && !(edited?.shape.isSamePosition(as: position.shape) ?? false)
        }
        if let known {
            if edited == nil, known.shape.barres != shape.barres { save(shape, for: harte, editing: known) }
            return
        }
        if edited?.shape == shape { return }
        switch edited {
        case let edited? where edited.origin == .database:
            chords.append(CustomGuitarChord(chord: harte, shape: shape, replaces: edited.shape))
        case let edited?:
            if let index = chords.firstIndex(where: { ChordRules.isSameChord($0.chord, harte) && $0.shape.isSamePosition(as: edited.shape) }) {
                chords[index].shape = shape
            } else {
                chords.append(CustomGuitarChord(chord: harte, shape: shape))
            }
        case nil:
            chords.append(CustomGuitarChord(chord: harte, shape: shape))
        }
    }

    /// Takes away one of the person's positions; a correction gives back the database's.
    /// The database's own positions stay. Returns whether one was taken away.
    @discardableResult
    public mutating func remove(_ position: GuitarPosition, for harte: String) -> Bool {
        guard position.origin != .database else { return false }
        let count = chords.count
        chords.removeAll { ChordRules.isSameChord($0.chord, harte) && $0.shape.isSamePosition(as: position.shape) }
        return chords.count != count
    }
}

/// The chord picker: roots, qualities, basses, and the search.
public enum ChordPicker {
    /// The qualities the picker offers, in its order: the common ones first.
    public static let qualities = [
        "maj", "min", "7", "maj7", "min7", "sus2", "sus4", "maj6", "min6", "9", "maj9", "min9", "11", "13", "dim",
        "dim7", "hdim7", "aug", "minmaj7", "5",
    ]

    /// Roots as guitar players name them, without a chord to spell them like.
    private static let rootNames = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]

    /// A root's name: as `like`'s root when it is the same note ("Db" stays "Db"), else as guitar players write it.
    public static func rootName(_ root: Int, like: String) -> String {
        let root = ((root % 12) + 12) % 12
        let likeRoot = String(like.prefix { $0 != ":" && $0 != "/" })
        if ChordRules.pitch(of: likeRoot) == root { return likeRoot }
        return rootNames[root]
    }

    /// The Harte chord for a root, a quality, and a bass (semitones above the root, 0 for none),
    /// its root spelled like `like`'s.
    public static func harte(root: Int, quality: String, bass: Int, like: String) -> String {
        var harte = "\(rootName(root, like: like)):\(quality)"
        let bass = ((bass % 12) + 12) % 12
        if bass != 0 { harte += "/" + ChordRules.bassDegrees[bass] }
        return harte
    }

    /// A quality's suffix as the chord names show it: "" for major, "m7" for "min7".
    public static func suffix(_ quality: String) -> String {
        ChordRules.qualities[quality] ?? ""
    }

    /// The name of a note (0 = C), with sharps or flats.
    public static func noteName(_ pitch: Int, flats: Bool) -> String {
        (flats ? ChordRules.flats : ChordRules.sharps)[((pitch % 12) + 12) % 12]
    }

    /// The chords that start with what was typed, as Harte chords: "Am" gives Am, Am7,
    /// Am6…, "F#" every F♯ chord, "D/F#" that one chord. The chord read whole comes first.
    public static func search(_ query: String) -> [String] {
        let text = query.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "♯", with: "#").replacingOccurrences(of: "♭", with: "b")
        guard let letter = text.first.map({ Character($0.uppercased()) }), "ABCDEFG".contains(letter) else { return [] }
        var root = String(letter)
        var rest = text.dropFirst()
        if let accidental = rest.first, accidental == "#" || accidental == "b" {
            root.append(accidental)
            rest = rest.dropFirst()
        }
        var results: [String] = []
        if let whole = ChordRules.harte(from: text) { results.append(whole) }
        if rest.contains("/") { return results }
        let typed = rest.lowercased()
        for quality in qualities {
            let suffix = self.suffix(quality)
                .replacingOccurrences(of: "♭", with: "b").replacingOccurrences(of: "♯", with: "#").lowercased()
            guard suffix.hasPrefix(typed) else { continue }
            let harte = "\(root):\(quality)"
            if !results.contains(where: { ChordRules.isSameChord($0, harte) }) { results.append(harte) }
        }
        return results
    }
}

/// The clicks of the position editor.
public enum GuitarChordEditor {
    /// The highest first fret a diagram can start at.
    public static let highestFirstFret = 15

    /// A new position: every string open, at the nut.
    public static var blank: GuitarChord {
        GuitarChord(firstFret: 1, frets: Array(repeating: 0, count: 6), fingers: Array(repeating: 0, count: 6), barres: [])
    }

    /// A click on a string at a row of the diagram (1 to `GuitarChord.fretsShown`): a dot
    /// there, then each click a finger, 1 to 4, then the string open again. With `barre`
    /// (the editor's checkbox), the dots of one row are held by one finger (`withBarre`),
    /// numbered together.
    public static func tap(_ shape: GuitarChord, string: Int, row: Int, barre: Bool = false) -> GuitarChord {
        var shape = shape
        guard (0..<6).contains(string), (1...GuitarChord.fretsShown).contains(row) else { return shape }
        let held = barre ? barreRow(of: shape).flatMap { shape.barreStrings($0) } : nil
        let barreRow = held.map { shape.frets[$0.lowerBound] }
        if shape.frets[string] != row {
            shape.frets[string] = row
            shape.fingers[string] = 0
        } else if let held, row == barreRow {
            let isInside = string > held.lowerBound && string < held.upperBound
            if shape.fingers[string] < 4 || isInside {
                let finger = shape.fingers[string] % 4 + 1
                for other in held where shape.frets[other] == row { shape.fingers[other] = finger }
            } else {
                shape.frets[string] = 0
                shape.fingers[string] = 0
            }
        } else {
            var finger = shape.fingers[string] + 1
            // Not the barre's finger: it holds the barre.
            if let held, finger == shape.fingers[held.lowerBound] { finger += 1 }
            if finger <= 4 {
                shape.fingers[string] = finger
            } else {
                shape.frets[string] = 0
                shape.fingers[string] = 0
            }
        }
        return setBarre(shape, barre)
    }

    /// A click over the nut: an open string is muted, any other one is open. Under a
    /// barre no string is open: it is held by the barre, or muted.
    public static func tapNut(_ shape: GuitarChord, string: Int, barre: Bool = false) -> GuitarChord {
        var shape = shape
        guard (0..<6).contains(string) else { return shape }
        var isInside = false
        if barre, let row = barreRow(of: shape), shape.frets[string] == row, let held = shape.barreStrings(row) {
            isInside = string > held.lowerBound && string < held.upperBound
        }
        shape.frets[string] = shape.frets[string] == 0 || isInside ? -1 : 0
        shape.fingers[string] = 0
        return setBarre(shape, barre)
    }

    /// The Barre checkbox: on, the dots of one row become a barre (`withBarre`); off, they
    /// are dots again, without the finger they shared.
    public static func setBarre(_ shape: GuitarChord, _ on: Bool) -> GuitarChord {
        if on { return withBarre(shape) }
        var shape = shape
        for string in 0..<6 where shape.barres.contains(shape.frets[string]) { shape.fingers[string] = 0 }
        shape.barres = []
        return shape
    }

    /// The row a barre goes on: the lowest one with two dots or more, but rather not one
    /// whose dots were each given their own finger. Nil without two dots on a row.
    static func barreRow(of shape: GuitarChord) -> Int? {
        let rows = (1...GuitarChord.fretsShown).filter { shape.barreStrings($0) != nil }
        return rows.first { row in
            let fingers = (0..<6).filter { shape.frets[$0] == row }.map { shape.fingers[$0] }
            return fingers.contains(0) || Set(fingers).count < fingers.count
        } ?? rows.first
    }

    /// The shape with the dots of its barre's row held by one finger, the index unless they
    /// have another, the open strings between them too. Another row where one other finger
    /// holds two strings or more is a barre too. Without two dots on a row, no barre yet.
    private static func withBarre(_ shape: GuitarChord) -> GuitarChord {
        var shape = shape
        shape.barres = []
        guard let row = barreRow(of: shape), let held = shape.barreStrings(row) else { return shape }
        let finger = held.first { shape.frets[$0] == row && shape.fingers[$0] > 0 }.map { shape.fingers[$0] } ?? 1
        for string in 0..<6 {
            if held.contains(string), shape.frets[string] == 0 { shape.frets[string] = row }
            if shape.frets[string] == row {
                shape.fingers[string] = finger
            } else if shape.fingers[string] == finger {
                shape.fingers[string] = 0
            }
        }
        shape.barres = (1...GuitarChord.fretsShown).filter { row in
            (1...4).contains { finger in
                (0..<6).filter { shape.frets[$0] == row && shape.fingers[$0] == finger }.count >= 2
            }
        }
        return shape
    }

    /// The diagram starts a fret higher or lower; the dots stay on their rows.
    public static func moveFirstFret(_ shape: GuitarChord, by frets: Int) -> GuitarChord {
        var shape = shape
        shape.firstFret = min(max(shape.firstFret + frets, 1), highestFirstFret)
        return shape
    }

    /// The notes it sounds, low to high: "C E G C E".
    public static func noteNames(_ shape: GuitarChord, flats: Bool) -> [String] {
        shape.notes.map { ChordPicker.noteName($0, flats: flats) }
    }

    /// True when the position has something to play: two strings sounding or more.
    public static func isPlayable(_ shape: GuitarChord) -> Bool {
        shape.frets.filter { $0 >= 0 }.count >= 2
    }
}

/// A chord of the song changed from its diagram.
public enum ChordEdit {
    private static func isAt(_ span: ChordSpan, _ start: Double) -> Bool {
        abs(span.start - start) < 1e-6
    }

    /// How many chords of the song are the same chord as the one starting at `start`, it included.
    public static func countSame(_ spans: [ChordSpan], at start: Double) -> Int {
        guard let target = spans.first(where: { isAt($0, start) }) else { return 0 }
        return spans.filter { ChordRules.isSameChord($0.chord, target.chord) }.count
    }

    /// The chords with the one starting at `start` changed to `chord`; with `everywhere`,
    /// every one that is the same chord too.
    public static func replace(_ spans: [ChordSpan], at start: Double, with chord: String, everywhere: Bool) -> [ChordSpan] {
        guard let target = spans.first(where: { isAt($0, start) })?.chord else { return spans }
        return spans.map { span in
            let change = isAt(span, start) || (everywhere && ChordRules.isSameChord(span.chord, target))
            return change ? ChordSpan(start: span.start, end: span.end, chord: chord) : span
        }
    }

    /// The chords with `chord` from `at` (a beat of the chord grid where no chord starts): the chord playing
    /// there stops at `at`, and the new one plays until it would have ended. Where no chord plays, it lasts
    /// until the next one, or `length` at the end.
    public static func insert(_ spans: [ChordSpan], at: Double, chord: String, length: Double) -> [ChordSpan] {
        if let found = spans.first(where: { isAt($0, at) }) {
            return replace(spans, at: found.start, with: chord, everywhere: false)
        }
        var result: [ChordSpan] = []
        result.reserveCapacity(spans.count + 1)
        var placed = false
        for span in spans {
            if !placed, span.start < at, at < span.end {
                result.append(ChordSpan(start: span.start, end: at, chord: span.chord))
                result.append(ChordSpan(start: at, end: span.end, chord: chord))
                placed = true
                continue
            }
            if !placed, span.start > at {
                result.append(ChordSpan(start: at, end: span.start, chord: chord))
                placed = true
            }
            result.append(span)
        }
        if !placed { result.append(ChordSpan(start: at, end: at + max(length, 0.001), chord: chord)) }
        return result
    }

    /// The chords without the one starting at `start`: the chord before it plays on in its place, or, first or
    /// after a gap, no chord ("N").
    public static func remove(_ spans: [ChordSpan], start: Double) -> [ChordSpan] {
        guard let index = spans.firstIndex(where: { isAt($0, start) }) else { return spans }
        var result = spans
        let end = result[index].end
        if index > 0, abs(result[index - 1].end - start) < 0.05 {
            result[index - 1].end = end
            result.remove(at: index)
        } else {
            result[index].chord = "N"
        }
        return result
    }
}
