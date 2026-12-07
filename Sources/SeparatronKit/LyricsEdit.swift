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
    /// The lines as they were, with their times.
    private let timedLines: [LyricLine]
    /// The capo's fret: the chords are shown and typed as played with it.
    public let capo: Int
    /// How the chords are spelled with the capo, and in the song.
    private let shapeFlats: Bool
    private let songFlats: Bool

    /// `chords` as they sound; with a capo, they are shown and typed `capo` semitones lower.
    public init(lyrics: LyricsFile, chords: [ChordSpan], capo: Int = 0) {
        // Blank lines are paragraphs, between sung lines only.
        var lines = lyrics.lines
        while lines.first?.words.isEmpty == true { lines.removeFirst() }
        while lines.last?.words.isEmpty == true { lines.removeLast() }
        var intro: [DraftChord] = []
        var drafts = lines.map { DraftLine(text: $0.text) }
        let shapeFlats = ChordRules.usesFlats(chords, movedBy: -capo)
        self.capo = capo
        self.shapeFlats = shapeFlats
        songFlats = ChordRules.usesFlats(chords)
        for span in chords {
            guard let name = ChordRules.display(ChordRules.transpose(span.chord, by: -capo, flats: shapeFlats)) else { continue }
            if let (line, word) = LyricsLayout.place(span, in: lines) {
                let letter = LyricsLayout.letter(at: span.start, in: lines[line].words[word])
                drafts[line].chords.append(DraftChord(name: name, span: span, word: word, letter: letter))
            } else if let before = lines.lastIndex(where: { !$0.words.isEmpty && $0.start <= span.start }) {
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
        timedLines = lines
    }

    /// The lyrics, one line per line, blank lines between paragraphs.
    public var text: String { LyricsEdit.text(of: lines) }
    /// The lines with times, one for each line, blank ones too (`LyricsEdit.timed`).
    public var timed: [LyricLine] { LyricsEdit.timed(lines.map(\.words), from: timedLines) }
    public var isTextChanged: Bool { text != startText }
    public var isChanged: Bool { lines != startLines || intro != startIntro }

    /// A chord of the song as the editor shows it: with the capo, the shape played.
    func shapeName(_ span: ChordSpan) -> String? {
        ChordRules.display(ChordRules.transpose(span.chord, by: -capo, flats: shapeFlats))
    }

    /// A chord typed as a shape, as it sounds in the song.
    func sounding(_ harte: String) -> String {
        ChordRules.transpose(harte, by: capo, flats: songFlats)
    }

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

    /// Joins a line to the end of the line before, as Delete at its start does.
    /// Its chords stay over their letters; the chords played between the two
    /// lines go over its first word. Returns where its text starts in the
    /// joined line, in characters.
    @discardableResult
    public mutating func joinLine(_ index: Int) -> Int? {
        guard index > 0, lines.indices.contains(index) else { return nil }
        let line = lines.remove(at: index)
        let before = index - 1
        let count = lines[before].words.count
        let head = lines[before].words.joined(separator: " ")
        let tail = line.words.joined(separator: " ")
        guard !tail.isEmpty else {
            lines[before].trailing += line.trailing
            return head.count
        }
        let between = lines[before].trailing.map { chord in
            var chord = chord
            chord.word = 0
            chord.letter = 0
            return chord
        }
        lines[before].text = head.isEmpty ? tail : head + " " + tail
        lines[before].chords += (between + line.chords).map { chord in
            var chord = chord
            chord.word += count
            return chord
        }
        lines[before].trailing = line.trailing
        return head.isEmpty ? 0 : head.count + 1
    }

    /// Cuts a line in two at a place in its text (in characters), as Return
    /// does: the words after it go on a new line below, with their chords.
    /// `text`: the line's text as typed. Returns the new line's id.
    @discardableResult
    public mutating func splitLine(_ index: Int, text: String, at offset: Int) -> DraftLine.ID? {
        guard lines.indices.contains(index) else { return nil }
        setText(text, ofLine: index)
        let cut = text.index(text.startIndex, offsetBy: min(max(offset, 0), text.count))
        let left = LyricsEdit.words(of: String(text[..<cut]))
        let right = LyricsEdit.words(of: String(text[cut...]))
        // The letters before the cut, without spaces.
        let before = left.reduce(0) { $0 + $1.count }
        let words = lines[index].words
        var starts: [Int] = []
        var total = 0
        for word in words {
            starts.append(total)
            total += word.count
        }
        // When the first word after the cut starts, and whether the cut is between two words.
        let cutWord = left.count < words.count && starts[safe: left.count] == before ? left.count : nil
        let wordStart = cutWord.flatMap { word in timed[safe: index]?.words[safe: word]?.start }
        var stay: [DraftChord] = [], go: [DraftChord] = [], between: [DraftChord] = []
        for var chord in lines[index].chords {
            // Played well before that word: between the two lines, as before they were joined.
            if chord.word == cutWord, chord.letter == 0, !chord.isMoved, let start = chord.span?.start, let wordStart, start < wordStart - LyricsLayout.lead {
                between.append(chord)
                continue
            }
            let at = (starts[safe: chord.word] ?? total) + chord.letter
            let goes = at >= before
            let place = LyricsEdit.letter(goes ? at - before : at, in: goes ? right : left)
            chord.word = place.word
            chord.letter = place.letter
            if goes { go.append(chord) } else { stay.append(chord) }
        }
        let below = DraftLine(text: right.joined(separator: " "), chords: go, trailing: right.isEmpty ? [] : lines[index].trailing)
        lines[index].text = left.joined(separator: " ")
        lines[index].chords = stay
        if !right.isEmpty { lines[index].trailing = between }
        lines.insert(below, at: index + 1)
        return below.id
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
        [.intro] + lines.indices.filter { !lines[$0].words.isEmpty }.flatMap { line in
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

    /// Before saving: blank lines stay as paragraphs, but not before the first
    /// sung line or after the last. Chords left on a blank line go after the
    /// sung line before it.
    public mutating func tidyBlankLines() {
        for index in lines.indices where lines[index].words.isEmpty {
            let kept = lines[index].chords + lines[index].trailing
            guard !kept.isEmpty else { continue }
            lines[index].chords = []
            lines[index].trailing = []
            if let before = lines[..<index].lastIndex(where: { !$0.words.isEmpty }) {
                lines[before].trailing += kept
            } else {
                intro += kept
            }
        }
        while lines.first?.words.isEmpty == true { lines.removeFirst() }
        while lines.last?.words.isEmpty == true { lines.removeLast() }
    }
}

/// Saving an edit: the words' and the chords' new times.
public enum LyricsEdit {
    /// A line's words, as the lyrics view shows them.
    public static func words(of text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    static func text(of lines: [DraftLine]) -> String {
        var texts = lines.map { $0.words.joined(separator: " ") }
        while texts.first?.isEmpty == true { texts.removeFirst() }
        while texts.last?.isEmpty == true { texts.removeLast() }
        return texts.joined(separator: "\n")
    }

    /// For each old word, the new word in its place (longest common run of words).
    static func wordMap(from old: [String], to new: [String]) -> [Int] {
        var matched: [Int: Int] = [:]
        for pair in matches(old, new) { matched[pair.old] = pair.new }
        // A word changed or taken out: the word after the last one kept, as far along.
        return old.indices.map { index in
            if let found = matched[index] { return found }
            let before = matched.keys.filter { $0 < index }.max()
            let guess = before.map { matched[$0]! + (index - $0) } ?? index
            return min(guess, max(new.count - 1, 0))
        }
    }

    /// The word and the letter at a place in words, counted in letters without spaces.
    static func letter(_ offset: Int, in words: [String]) -> (word: Int, letter: Int) {
        var rest = offset
        for (index, word) in words.enumerated() {
            if rest < word.count { return (index, rest) }
            rest -= word.count
        }
        guard let last = words.indices.last else { return (0, 0) }
        return (last, max(words[last].count - 1, 0))
    }

    /// The pairs of words (old, new) kept from old to new: the longest common
    /// run of words, case ignored.
    static func matches(_ old: [String], _ new: [String]) -> [(old: Int, new: Int)] {
        let a = old.map { $0.lowercased() }, b = new.map { $0.lowercased() }
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
            }
        }
        var pairs: [(old: Int, new: Int)] = []
        var i = 0, j = 0
        while i < a.count, j < b.count {
            if a[i] == b[j] {
                pairs.append((i, j))
                i += 1
                j += 1
            } else if table[i + 1][j] >= table[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return pairs
    }

    /// Times for edited lines, from the lines as they were, without hearing
    /// the vocals again. A word kept keeps its time; words changed share the
    /// time of the words they replace, by letters; words added share the pause
    /// they are in. A line keeps the start and end of the lines its first and
    /// last words started and ended. A blank line stays, without words.
    public static func timed(_ lines: [[String]], from old: [LyricLine]) -> [LyricLine] {
        let oldWords = old.flatMap(\.words)
        let newWords = lines.flatMap { $0 }
        guard !newWords.isEmpty else { return [] }
        // A word added in a pause takes this long.
        let wordLength = 0.4
        var lineStarts = Set<Int>()
        var count = 0
        for line in lines where !line.isEmpty {
            lineStarts.insert(count)
            count += line.count
        }
        var times = [(start: Double, end: Double)](repeating: (0, 0), count: newWords.count)
        var kept = [Int?](repeating: nil, count: newWords.count)
        let pairs = matches(oldWords.map(\.text), newWords)
        for pair in pairs {
            times[pair.new] = (oldWords[pair.old].start, oldWords[pair.old].end)
            kept[pair.new] = pair.old
        }
        let bounds = [(old: -1, new: -1)] + pairs + [(old: oldWords.count, new: newWords.count)]
        for (from, to) in zip(bounds, bounds.dropFirst()) {
            let added = Array(from.new + 1 ..< to.new)
            guard !added.isEmpty else { continue }
            let replaced = from.old + 1 ..< to.old
            var start: Double, end: Double
            if !replaced.isEmpty {
                start = oldWords[replaced.lowerBound].start
                end = oldWords[replaced.upperBound - 1].end
            } else {
                let next = to.old < oldWords.count ? oldWords[to.old].start : nil
                let length = wordLength * Double(added.count)
                start = from.old >= 0 ? oldWords[from.old].end : max((next ?? 0) - length, 0)
                end = next ?? start + length
                // In a long pause (between two lines), next to the words of their line.
                if end - start > length {
                    if lineStarts.contains(added[0]) || from.new < 0 { start = end - length } else { end = start + length }
                }
                // No pause there: the second half of the word before.
                if end - start < 0.1 * Double(added.count), from.new >= 0 {
                    let word = times[from.new]
                    start = min(start, word.start + (word.end - word.start) / 2)
                    times[from.new].end = start
                }
            }
            let letters = added.map { max(newWords[$0].count, 1) }
            let total = Double(letters.reduce(0, +))
            var done = 0
            for (index, word) in added.enumerated() {
                let a = start + (end - start) * Double(done) / total
                done += letters[index]
                times[word] = (a, start + (end - start) * Double(done) / total)
            }
        }
        // The old line each old word is in, and whether it starts or ends it.
        var firstOf: [Int: Int] = [:], lastOf: [Int: Int] = [:]
        var offset = 0
        for (index, line) in old.enumerated() where !line.words.isEmpty {
            firstOf[offset] = index
            lastOf[offset + line.words.count - 1] = index
            offset += line.words.count
        }
        var result: [LyricLine] = []
        var next = 0
        for line in lines {
            // A blank line: a paragraph, at the end of the line before.
            guard !line.isEmpty else {
                let at = result.last?.end ?? times.first?.start ?? 0
                result.append(LyricLine(start: at, end: at, words: []))
                continue
            }
            let range = next ..< next + line.count
            next += line.count
            let words = range.map { LyricWord(text: newWords[$0], start: times[$0].start, end: max(times[$0].end, times[$0].start)) }
            var start = words[0].start, end = words[words.count - 1].end
            if let word = kept[range.lowerBound], let index = firstOf[word] { start = min(start, old[index].start) }
            if let word = kept[range.upperBound - 1], let index = lastOf[word] { end = max(end, old[index].end) }
            result.append(LyricLine(start: start, end: end, words: words))
        }
        return result
    }

    /// The chords after an edit, in order, with their times, from the draft's
    /// lines and their times (`LyricsDraft.timed`). A chord still shown where
    /// it was keeps its time; a chord moved, added, or no longer shown there
    /// gets the time of its place: over a letter, that letter's share of its
    /// word's time. A chord taken out leaves its time to the one before. Each
    /// chord ends where the next starts.
    public static func chords(_ draft: LyricsDraft) -> [ChordSpan] {
        let timed = draft.timed
        var points: [ChordSpan] = draft.original.filter { $0.name == nil }
        let songEnd = max(draft.original.map(\.end).max() ?? 0, timed.last?.end ?? 0)
        var previous = 0.0
        func add(_ chord: DraftChord, shownThere: (ChordSpan) -> Bool, at time: () -> Double) {
            let span = chord.span.flatMap { !chord.isMoved && shownThere($0) ? $0 : nil }
            var start = span?.start ?? time()
            // Two chords over the same letter: one after the other.
            if span == nil, !points.isEmpty, start <= previous { start = previous + 0.01 }
            let harte = chord.span.flatMap { draft.shapeName($0) == chord.name ? $0.chord : nil }
                ?? ChordRules.harte(from: chord.name).map { draft.sounding($0) } ?? chord.name
            points.append(ChordSpan(start: start, end: span?.end ?? .infinity, chord: harte))
            previous = start
        }
        let sung = timed.filter { !$0.words.isEmpty }
        for chord in draft.intro {
            let firstLine = sung.first?.start ?? songEnd
            add(chord, shownThere: { span in LyricsLayout.place(span, in: timed) == nil && !sung.contains { $0.start <= span.start } },
                at: { min(previous + 1, max(firstLine - LyricsLayout.lead - ChordRules.shortest, 0)) })
        }
        for (line, item) in draft.lines.enumerated() where !item.words.isEmpty {
            guard timed.indices.contains(line), !timed[line].words.isEmpty else { break }
            let words = timed[line].words
            let ordered = item.chords.enumerated().sorted { ($0.element.word, $0.element.letter, $0.offset) < ($1.element.word, $1.element.letter, $1.offset) }
            for chord in ordered.map(\.element) {
                let word = min(chord.word, words.count - 1)
                let letter = min(chord.letter, max(words[word].text.count - 1, 0))
                add(chord, shownThere: { span in
                    guard let place = LyricsLayout.place(span, in: timed), place.line == line, place.word == word else { return false }
                    return LyricsLayout.letter(at: span.start, in: words[word]) == letter
                }, at: { time(line: line, word: word, letter: letter, in: timed) })
            }
            let lineEnd = timed[line].end
            let limit = timed[(line + 1)...].first { !$0.words.isEmpty }.map { $0.start - LyricsLayout.lead } ?? songEnd
            for (index, chord) in item.trailing.enumerated() {
                add(chord, shownThere: { span in
                    LyricsLayout.place(span, in: timed) == nil && timed.lastIndex { !$0.words.isEmpty && $0.start <= span.start } == line
                }, at: {
                    // After the line, before the next one: one after the other.
                    index == 0 ? lineEnd : min(previous + 1, lineEnd + max(limit - lineEnd, 0) * Double(index) / Double(item.trailing.count))
                })
            }
        }
        points.sort { $0.start < $1.start }
        for index in points.indices {
            points[index].end = index + 1 < points.count ? points[index + 1].start : min(points[index].end, songEnd)
            if points[index].end == .infinity { points[index].end = songEnd }
        }
        return points.filter { $0.end > $0.start }
    }

    /// When a chord over a letter starts: the letter's share of its word's
    /// time, or the time nearest to it that the lyrics view shows over the
    /// same letter (very short words, lines sung over each other).
    static func time(line: Int, word: Int, letter: Int, in lines: [LyricLine]) -> Double {
        let item = lines[line].words[word]
        let guess = item.start + (item.end - item.start) * Double(letter) / Double(max(item.text.count, 1))
        func shown(_ time: Double) -> Bool {
            guard let place = LyricsLayout.place(ChordSpan(start: time, end: time + 1, chord: "N"), in: lines) else { return false }
            return place.line == line && place.word == word && LyricsLayout.letter(at: time, in: item) == letter
        }
        if shown(guess) { return guess }
        let from = item.start - LyricsLayout.lead, to = max(item.end, item.start + 0.01)
        let times = (0...200).map { from + (to - from) * Double($0) / 200 }.filter(shown)
        return times.min { abs($0 - guess) < abs($1 - guess) } ?? guess
    }
}

extension Array {
    public subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
