import Foundation

/// A chord in the lyrics editor: its name as written, and the chord of the
/// song it came from.
public struct DraftChord: Sendable, Equatable, Identifiable {
    public let id: UUID
    /// "Am7", as typed or as shown.
    public var name: String
    /// The chord in the song's chords, nil for a chord added in the editor.
    public var span: ChordSpan?
    /// The word it starts on, in a line's chords (not in the intro or after a line).
    public var word: Int
    /// The letter of that word it starts over: 0 at the word's start.
    public var letter: Int
    /// True when it was moved to another place: it starts there, not at its old time.
    public var isMoved: Bool

    public init(name: String, span: ChordSpan? = nil, word: Int = 0, letter: Int = 0, isMoved: Bool = false, id: UUID = UUID()) {
        self.id = id
        self.name = name
        self.span = span
        self.word = word
        self.letter = letter
        self.isMoved = isMoved
    }

    /// True when the name can be saved.
    public var isValid: Bool { ChordRules.harte(from: name) != nil }
}

/// Where a chord is in the lyrics editor.
public enum ChordPlace: Sendable, Equatable {
    /// Before the first line.
    case intro
    /// Over a letter of a word of a line (0: the word's start).
    case word(line: Int, word: Int, letter: Int = 0)
    /// After a line, before the next one.
    case after(line: Int)
}

/// A sung line in the lyrics editor.
public struct DraftLine: Sendable, Equatable, Identifiable {
    public let id: UUID
    public var text: String
    /// The chords on its words, in order.
    public var chords: [DraftChord]
    /// The chords played after it, before the next line.
    public var trailing: [DraftChord]

    public init(text: String, chords: [DraftChord] = [], trailing: [DraftChord] = [], id: UUID = UUID()) {
        self.id = id
        self.text = text
        self.chords = chords
        self.trailing = trailing
    }

    public var words: [String] { LyricsEdit.words(of: text) }
}

/// The lyrics and chords of a song while they are edited. Nothing is written
/// until it is saved; dropping it is Cancel.
public struct LyricsDraft: Sendable, Equatable {
    /// The chords before the first line.
    public var intro: [DraftChord]
    public var lines: [DraftLine]
    /// The chords as they were, cleaned, with the times without a chord ("N").
    public let original: [ChordSpan]
    private let startIntro: [DraftChord]
    private let startLines: [DraftLine]
    private let startText: String

    public init(lyrics: LyricsFile, chords: [ChordSpan]) {
        let lines = lyrics.lines.filter { !$0.words.isEmpty }
        var intro: [DraftChord] = []
        var drafts = lines.map { DraftLine(text: $0.text) }
        for span in chords {
            guard let name = span.name else { continue }
            if let (line, word) = LyricsLayout.place(span, in: lines) {
                let letter = LyricsLayout.letter(at: span.start, in: lines[line].words[word])
                drafts[line].chords.append(DraftChord(name: name, span: span, word: word, letter: letter))
            } else if let before = lines.lastIndex(where: { $0.start <= span.start }) {
                drafts[before].trailing.append(DraftChord(name: name, span: span))
            } else {
                intro.append(DraftChord(name: name, span: span))
            }
        }
        self.intro = intro
        self.lines = drafts
        original = chords
        startIntro = intro
        startLines = drafts
        startText = LyricsEdit.text(of: drafts)
    }

    /// The lyrics to align, one line per line, without empty lines.
    public var text: String { LyricsEdit.text(of: lines) }
    public var isTextChanged: Bool { text != startText }
    public var isChanged: Bool { lines != startLines || intro != startIntro }
    /// True when every chord name can be read.
    public var isValid: Bool {
        intro.allSatisfy(\.isValid) && lines.allSatisfy { $0.chords.allSatisfy(\.isValid) && $0.trailing.allSatisfy(\.isValid) }
    }

    /// Changes the words of a line. Its chords stay on the same words when
    /// they are still there, else on the word in their place.
    public mutating func setText(_ text: String, ofLine index: Int) {
        guard lines.indices.contains(index) else { return }
        let old = lines[index].words
        let new = LyricsEdit.words(of: text)
        lines[index].text = new.joined(separator: " ")
        guard !new.isEmpty else { return }
        let map = LyricsEdit.wordMap(from: old, to: new)
        for chord in lines[index].chords.indices {
            let word = map[safe: lines[index].chords[chord].word] ?? new.count - 1
            lines[index].chords[chord].word = word
            lines[index].chords[chord].letter = min(lines[index].chords[chord].letter, max(new[word].count - 1, 0))
        }
        lines[index].chords.sort { ($0.word, $0.letter) < ($1.word, $1.letter) }
    }

    /// An empty line after the line, to type in.
    public mutating func insertLine(after index: Int) {
        lines.insert(DraftLine(text: ""), at: min(index + 1, lines.count))
    }

    /// Takes a line out. Its chords stay, after the line before (or in the intro).
    public mutating func deleteLine(_ index: Int) {
        guard lines.indices.contains(index) else { return }
        let line = lines.remove(at: index)
        let kept = line.chords + line.trailing
        if index > 0 {
            lines[index - 1].trailing += kept
        } else {
            intro += kept
        }
    }

    // MARK: Chords

    /// Where a chord is: in the intro, or a line's words or its trailing chords.
    private enum Slot { case intro(Int), word(Int, Int), trailing(Int, Int) }

    private func slot(of id: DraftChord.ID) -> Slot? {
        if let index = intro.firstIndex(where: { $0.id == id }) { return .intro(index) }
        for (line, item) in lines.enumerated() {
            if let index = item.chords.firstIndex(where: { $0.id == id }) { return .word(line, index) }
            if let index = item.trailing.firstIndex(where: { $0.id == id }) { return .trailing(line, index) }
        }
        return nil
    }

    /// The chord with this id, wherever it is.
    public func chord(_ id: DraftChord.ID) -> DraftChord? {
        switch slot(of: id) {
        case .intro(let index): intro[index]
        case .word(let line, let index): lines[line].chords[index]
        case .trailing(let line, let index): lines[line].trailing[index]
        case nil: nil
        }
    }

    /// Gives a chord another name.
    public mutating func rename(_ id: DraftChord.ID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        switch slot(of: id) {
        case .intro(let index): intro[index].name = name
        case .word(let line, let index): lines[line].chords[index].name = name
        case .trailing(let line, let index): lines[line].trailing[index].name = name
        case nil: break
        }
    }

    /// Takes a chord out.
    public mutating func remove(_ id: DraftChord.ID) {
        switch slot(of: id) {
        case .intro(let index): intro.remove(at: index)
        case .word(let line, let index): lines[line].chords.remove(at: index)
        case .trailing(let line, let index): lines[line].trailing.remove(at: index)
        case nil: break
        }
    }

    /// A new chord, still without a name: on a word of a line, or after the
    /// line (`word` nil), or in the intro (`line` nil).
    public mutating func addChord(line: Int?, word: Int?) -> DraftChord.ID {
        let chord = DraftChord(name: "", word: word ?? 0)
        if let line, lines.indices.contains(line) {
            if word != nil {
                lines[line].chords.append(chord)
                lines[line].chords.sort { ($0.word, $0.letter) < ($1.word, $1.letter) }
            } else {
                lines[line].trailing.append(chord)
            }
        } else {
            intro.append(chord)
        }
        return chord.id
    }

    /// Where a chord is.
    public func place(of id: DraftChord.ID) -> ChordPlace? {
        switch slot(of: id) {
        case .intro: .intro
        case .word(let line, let index): .word(line: line, word: lines[line].chords[index].word, letter: lines[line].chords[index].letter)
        case .trailing(let line, _): .after(line: line)
        case nil: nil
        }
    }

    /// Moves a chord to another place: there it starts on its word (or after
    /// the line, or before the first line). Back in its first place, it gets
    /// its first time back.
    public mutating func move(_ id: DraftChord.ID, to place: ChordPlace) {
        guard var chord = chord(id), let from = self.place(of: id), from != place else { return }
        switch place {
        case .intro: break
        case .word(let line, let word, let letter):
            guard lines.indices.contains(line), let text = lines[line].words[safe: word], letter >= 0, letter < text.count else { return }
        case .after(let line): guard lines.indices.contains(line) else { return }
        }
        remove(id)
        if case .word(_, let word, let letter) = place {
            chord.word = word
            chord.letter = letter
        } else {
            chord.word = 0
            chord.letter = 0
        }
        chord.isMoved = startPlace(of: id) != place
        switch place {
        case .intro:
            intro.append(chord)
        case .word(let line, let word, let letter):
            // In order, after a chord already over the same letter.
            let at = lines[line].chords.lastIndex { ($0.word, $0.letter) <= (word, letter) }.map { $0 + 1 } ?? 0
            lines[line].chords.insert(chord, at: at)
        case .after(let line):
            lines[line].trailing.append(chord)
        }
    }

    /// The places a chord can go, in the order they are sung.
    public var places: [ChordPlace] {
        [.intro] + lines.indices.flatMap { line in
            lines[line].words.indices.map { ChordPlace.word(line: line, word: $0) } + [.after(line: line)]
        }
    }

    /// Moves a chord to the place before (-1) or after (+1) its own.
    public mutating func step(_ id: DraftChord.ID, by delta: Int) {
        guard var from = place(of: id) else { return }
        let all = places
        // Over a letter inside a word: left goes to the word's start.
        if case .word(let line, let word, let letter) = from, letter > 0 {
            if delta < 0 { return move(id, to: .word(line: line, word: word)) }
            from = .word(line: line, word: word)
        }
        guard let index = all.firstIndex(of: from), all.indices.contains(index + delta) else { return }
        move(id, to: all[index + delta])
    }

    /// Where a chord was when the edit started.
    private func startPlace(of id: DraftChord.ID) -> ChordPlace? {
        if startIntro.contains(where: { $0.id == id }) { return .intro }
        for item in startLines {
            // The same line, with the same words: the same place.
            guard let line = lines.firstIndex(where: { $0.id == item.id }), lines[line].text == item.text else { continue }
            if let chord = item.chords.first(where: { $0.id == id }) { return .word(line: line, word: chord.word, letter: chord.letter) }
            if item.trailing.contains(where: { $0.id == id }) { return .after(line: line) }
        }
        return nil
    }

    /// Lines left empty are taken out, keeping their chords.
    public mutating func removeEmptyLines() {
        for index in lines.indices.reversed() where lines[index].words.isEmpty {
            deleteLine(index)
        }
    }
}

/// Saving an edit: the text to align and the chords' new times.
public enum LyricsEdit {
    /// A line's words, as the lyrics view shows them.
    public static func words(of text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    static func text(of lines: [DraftLine]) -> String {
        lines.map { $0.words.joined(separator: " ") }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// For each old word, the new word in its place (longest common run of words).
    static func wordMap(from old: [String], to new: [String]) -> [Int] {
        let a = old.map { $0.lowercased() }, b = new.map { $0.lowercased() }
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var matched: [Int: Int] = [:]
        var i = 0, j = 0
        while i < a.count, j < b.count {
            if a[i] == b[j] {
                matched[i] = j
                i += 1
                j += 1
            } else if table[i + 1][j] >= table[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        // A word changed or taken out: the word after the last one kept, as far along.
        return old.indices.map { index in
            if let found = matched[index] { return found }
            let before = matched.keys.filter { $0 < index }.max()
            let guess = before.map { matched[$0]! + (index - $0) } ?? index
            return min(guess, max(new.count - 1, 0))
        }
    }

    /// The chords after an edit, in order, with their times. `timed`: the
    /// lyrics the draft's text gives (as they were when only chords changed,
    /// else aligned on the vocals again). A chord kept keeps its time; a chord
    /// added starts on its word; a chord taken out leaves its time to the one
    /// before. Each chord ends where the next starts.
    public static func chords(_ draft: LyricsDraft, timed: [LyricLine]) -> [ChordSpan] {
        let find = WordFinder(timed)
        var points: [ChordSpan] = draft.original.filter { $0.name == nil }
        let songEnd = max(draft.original.map(\.end).max() ?? 0, timed.last?.end ?? 0)
        var offset = 0
        var lastTime = 0.0
        func add(_ chord: DraftChord, at time: Double) {
            let span = chord.isMoved ? nil : chord.span
            let start = span?.start ?? time
            let harte = chord.span.flatMap { $0.name == chord.name ? $0.chord : nil } ?? ChordRules.harte(from: chord.name) ?? chord.name
            points.append(ChordSpan(start: start, end: span?.end ?? .infinity, chord: harte))
            lastTime = max(lastTime, start)
        }
        for chord in draft.intro {
            let firstLine = timed.first?.start ?? songEnd
            add(chord, at: min(lastTime + 1, max(firstLine - ChordRules.shortest, 0)))
        }
        for line in draft.lines {
            let words = line.words
            guard !words.isEmpty else { continue }
            var starts: [Int] = []
            for word in words {
                starts.append(offset)
                offset += word.count
            }
            for chord in line.chords.sorted(by: { ($0.word, $0.letter) < ($1.word, $1.letter) }) {
                let word = min(chord.word, starts.count - 1)
                add(chord, at: find.time(at: starts[word] + min(chord.letter, max(words[word].count - 1, 0))) ?? lastTime)
            }
            let lineEnd = find.word(at: starts[starts.count - 1])?.end ?? lastTime
            for chord in line.trailing {
                // A chord added after the line: at its end, or a second after the chord before.
                add(chord, at: chord.id == line.trailing.first?.id ? lineEnd : max(lineEnd, lastTime + 1))
            }
        }
        points.sort { $0.start < $1.start }
        for index in points.indices {
            points[index].end = index + 1 < points.count ? points[index + 1].start : min(points[index].end, songEnd)
            if points[index].end == .infinity { points[index].end = songEnd }
        }
        return points.filter { $0.end > $0.start }
    }

    /// Finds the timed word at a place in the text, counted in letters
    /// without spaces: Whisper may cut words differently ("l'Amérique" → "l 'Amérique").
    struct WordFinder {
        private var starts: [Int] = []
        private var words: [LyricWord] = []

        init(_ lines: [LyricLine]) {
            var offset = 0
            for word in lines.flatMap(\.words) {
                starts.append(offset)
                words.append(word)
                offset += word.text.filter { !$0.isWhitespace }.count
            }
        }

        func word(at offset: Int) -> LyricWord? {
            guard let index = starts.lastIndex(where: { $0 <= offset }) else { return words.first }
            return words[index]
        }

        /// When the letter at this place is sung: its share of its word's time.
        func time(at offset: Int) -> Double? {
            guard let index = starts.lastIndex(where: { $0 <= offset }) else { return words.first?.start }
            let word = words[index]
            let letters = word.text.filter { !$0.isWhitespace }.count
            guard letters > 0, offset > starts[index] else { return word.start }
            return word.start + (word.end - word.start) * Double(min(offset - starts[index], letters - 1)) / Double(letters)
        }
    }
}

extension Array {
    public subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
