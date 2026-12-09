import Foundation

/// One sung word, with when it is sung, in seconds.
public struct LyricWord: Codable, Sendable, Equatable {
    public var text: String
    public var start: Double
    public var end: Double

    public init(text: String, start: Double, end: Double) {
        self.text = text
        self.start = start
        self.end = end
    }
}

/// One line of the lyrics.
public struct LyricLine: Codable, Sendable, Equatable {
    public var start: Double
    public var end: Double
    public var words: [LyricWord]

    public init(start: Double, end: Double, words: [LyricWord]) {
        self.start = start
        self.end = end
        self.words = words
    }

    public var text: String { words.map(\.text).joined(separator: " ") }
}

/// The parts of a song's lyrics that can be put back as they were found.
public enum LyricsPart: Sendable, CaseIterable {
    case words, chords
}

/// A song's lyrics as `separatron_lyrics.py` writes them (`<song>/lyrics.json`).
public struct LyricsFile: Codable, Sendable, Equatable {
    public enum Source: String, Codable, Sendable {
        /// The text came from LRCLIB and was aligned on the vocals.
        case lrclib
        /// The text was heard in the vocals (Whisper).
        case transcribed
        /// The text was corrected in the app: its words keep the times they had.
        case edited
    }

    public var source: Source
    public var language: String?
    public var lines: [LyricLine]

    public init(source: Source, language: String? = nil, lines: [LyricLine]) {
        self.source = source
        self.language = language
        self.lines = lines
    }

    public static func load(from url: URL) -> LyricsFile? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(LyricsFile.self, from: data)
    }

    public func save(to url: URL) throws {
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}

/// A word with the chord that starts on it, for the lyrics view.
public struct LyricCell: Sendable, Equatable {
    public var text: String
    /// "G", or "G E" when two chords start on the same word.
    public var chord: String?
    /// Index of the word in its line.
    public var word: Int
    /// The letter of the word the (first) chord starts over: 0 at its start.
    public var letter: Int

    public init(text: String, chord: String?, word: Int, letter: Int = 0) {
        self.text = text
        self.chord = chord
        self.word = word
        self.letter = letter
    }
}

/// A row of the lyrics view: a sung line with its chords above the words, or
/// the chords played before the first line (the intro).
public enum LyricRow: Sendable, Equatable {
    /// `trailing`: the chords played after the line, before the next one
    /// (a pause, a solo, the outro), shown after its last word.
    case line(index: Int, cells: [LyricCell], trailing: [ChordSpan])
    case chords([ChordSpan])
    /// A line without words between two sung lines: a new paragraph.
    case blank
}

/// Puts each chord above the word sung when it starts.
public enum LyricsLayout {
    /// A chord this early before a line still belongs to its first word.
    public static let lead = 0.5

    /// The rows of the lyrics view, in order. `chords` should be cleaned.
    public static func rows(lines: [LyricLine], chords: [ChordSpan]) -> [LyricRow] {
        let named = chords.filter { $0.name != nil }
        var onWord: [Int: [Int: [String]]] = [:]
        var letters: [Int: [Int: Int]] = [:]
        // Chords before line i (and after line i - 1): gaps[i]; after the last line: gaps[lines.count].
        var gaps: [Int: [ChordSpan]] = [:]
        for chord in named {
            if let (index, word) = place(chord, in: lines) {
                if onWord[index]?[word] == nil { letters[index, default: [:]][word] = letter(at: chord.start, in: lines[index].words[word]) }
                onWord[index, default: [:]][word, default: []].append(chord.name ?? "")
            } else {
                let gap = lines.firstIndex { !$0.words.isEmpty && $0.start > chord.start } ?? lines.count
                gaps[gap, default: []].append(chord)
            }
        }
        var rows: [LyricRow] = []
        // Chords with no line before them yet: the intro.
        var waiting: [ChordSpan] = []
        let lastSung = lines.lastIndex { !$0.words.isEmpty } ?? -1
        for index in 0...lines.count {
            let spans = gaps[index] ?? []
            // Chords after a line go after its last word, paragraphs or not.
            let last = rows.lastIndex { if case .line = $0 { true } else { false } }
            if !spans.isEmpty, let last, case .line(let previous, let cells, let trailing) = rows[last] {
                rows[last] = .line(index: previous, cells: cells, trailing: trailing + spans)
            } else {
                waiting += spans
            }
            guard index < lines.count else { continue }
            if lines[index].words.isEmpty {
                // Between two sung lines only.
                if last != nil, index < lastSung { rows.append(.blank) }
                continue
            }
            if !waiting.isEmpty {
                rows.append(.chords(waiting))
                waiting = []
            }
            let cells = lines[index].words.enumerated().map { word, item in
                LyricCell(text: item.text, chord: onWord[index]?[word].map { $0.joined(separator: " ") }, word: word,
                          letter: letters[index]?[word] ?? 0)
            }
            rows.append(.line(index: index, cells: cells, trailing: []))
        }
        if !waiting.isEmpty { rows.append(.chords(waiting)) }
        return rows
    }

    /// The line and the word a chord starts on, nil when it plays between lines.
    public static func place(_ chord: ChordSpan, in lines: [LyricLine]) -> (line: Int, word: Int)? {
        guard let index = lines.firstIndex(where: { chord.start >= $0.start - lead && chord.start < $0.end && !$0.words.isEmpty }) else {
            return nil
        }
        let words = lines[index].words
        var word = words.lastIndex { $0.start <= chord.start + 0.15 } ?? 0
        // Between two words, after one is sung: on the next one.
        if chord.start >= words[word].end, words[word].end > words[word].start, word + 1 < words.count { word += 1 }
        return (index, word)
    }

    /// Aligned lines with the paragraphs of the text they were aligned from:
    /// a line without words before the line where each stanza starts. The
    /// words are matched, case and punctuation aside, so lines cut
    /// differently by the alignment still find their stanza.
    public static func paragraphs(from text: String, in lines: [LyricLine]) -> [LyricLine] {
        let sung = lines.filter { !$0.words.isEmpty }
        var textWords: [String] = [], stanzas: [Int] = []
        var blank = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let words = LyricsEdit.words(of: String(line))
            if words.isEmpty {
                blank = true
                continue
            }
            if blank, !textWords.isEmpty { stanzas.append(textWords.count) }
            blank = false
            textWords += words
        }
        guard !stanzas.isEmpty else { return sung }
        func plain(_ word: String) -> String { word.lowercased().filter { $0.isLetter || $0.isNumber } }
        var lineOf: [Int] = [], firstOfLine: Set<Int> = []
        for (index, line) in sung.enumerated() {
            firstOfLine.insert(lineOf.count)
            lineOf += Array(repeating: index, count: line.words.count)
        }
        var matched: [Int: Int] = [:]
        for pair in LyricsEdit.matches(textWords.map(plain), sung.flatMap(\.words).map { plain($0.text) }) { matched[pair.old] = pair.new }
        var breaks = Set<Int>()
        for start in stanzas {
            // The first word of the stanza heard: before its line, or after it when inside one.
            guard let word = (start..<textWords.count).lazy.compactMap({ matched[$0] }).first else { continue }
            let line = firstOfLine.contains(word) ? lineOf[word] : lineOf[word] + 1
            if line > 0, line < sung.count { breaks.insert(line) }
        }
        var result: [LyricLine] = []
        for (index, line) in sung.enumerated() {
            if breaks.contains(index), let before = result.last { result.append(LyricLine(start: before.end, end: before.end, words: [])) }
            result.append(line)
        }
        return result
    }

    /// The letter of a word sung at `time`: its share of the word's time, in
    /// letters. A chord saved over a letter starts at that share (`LyricsEdit.chords`).
    public static func letter(at time: Double, in word: LyricWord) -> Int {
        let count = word.text.count
        guard count > 1, word.end > word.start else { return 0 }
        let share = (time - word.start) / (word.end - word.start)
        return min(max(Int((share * Double(count)).rounded()), 0), count - 1)
    }

    /// The line being sung or last sung at `time`, nil before the first.
    public static func lineIndex(at time: Double, in lines: [LyricLine]) -> Int? {
        lines.lastIndex { $0.start <= time && !$0.words.isEmpty }
    }

    /// How many words of a line are sung at `time`.
    public static func wordsSung(at time: Double, in line: LyricLine) -> Int {
        line.words.filter { $0.start <= time }.count
    }
}

/// When a line of the lyrics is sung, in seconds (from LRCLIB's synced lyrics).
public struct LineTime: Codable, Sendable, Equatable {
    public var start: Double
    public var end: Double

    public init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }
}

/// LRCLIB (lrclib.net): free lyrics, looked up by title and artist.
public enum LRCLib {
    public struct Result: Decodable, Sendable, Equatable {
        public var trackName: String?
        public var artistName: String?
        public var duration: Double?
        public var instrumental: Bool?
        public var plainLyrics: String?
        public var syncedLyrics: String?

        public init(trackName: String? = nil, artistName: String? = nil, duration: Double? = nil, instrumental: Bool? = nil,
                    plainLyrics: String? = nil, syncedLyrics: String? = nil) {
            self.trackName = trackName
            self.artistName = artistName
            self.duration = duration
            self.instrumental = instrumental
            self.plainLyrics = plainLyrics
            self.syncedLyrics = syncedLyrics
        }
    }

    /// Results this far from the song's length are another version.
    public static let tolerance = 3.0

    /// The search for a song. A track number in front of the title is left out.
    public static func searchURL(title: String, artist: String) -> URL? {
        var parts = URLComponents(string: "https://lrclib.net/api/search")
        parts?.queryItems = [URLQueryItem(name: "track_name", value: searchTitle(title))]
        let artist = LibraryRules.cleanText(artist)
        if !artist.isEmpty { parts?.queryItems?.append(URLQueryItem(name: "artist_name", value: artist)) }
        return parts?.url
    }

    /// "01 Pigs On The Wing 1" → "Pigs On The Wing 1", "03 - Song" → "Song".
    public static func searchTitle(_ title: String) -> String {
        let cleaned = title.replacing(/^\d{1,3}\s*[-.)]?\s+/, with: "")
        return LibraryRules.cleanText(cleaned.isEmpty ? title : cleaned)
    }

    /// Lyrics found on LRCLIB: the text, and when each of its sung lines is sung when LRCLIB knows.
    public struct Found: Sendable, Equatable {
        public var text: String
        /// One for each sung line of `text` (its lines that aren't empty).
        public var lineTimes: [LineTime]?

        public init(text: String, lineTimes: [LineTime]? = nil) {
            self.text = text
            self.lineTimes = lineTimes
        }
    }

    /// The lyrics of the first result about as long as the song, as plain lines, with when each
    /// sung line starts and ends when the result has them (its synced lyrics).
    public static func pick(_ results: [Result], duration: Double) -> Found? {
        let close = results.filter { result in
            guard let length = result.duration else { return duration <= 0 }
            return duration <= 0 || abs(length - duration) <= tolerance
        }
        for result in close where result.instrumental != true {
            let timed = result.syncedLyrics.map { timedLines(fromSynced: $0, duration: duration) }
            if let plain = result.plainLyrics, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let text = tidy(plain)
                return Found(text: text, lineTimes: timed.flatMap { times(of: text, timed: $0) })
            }
            if let synced = result.syncedLyrics, !synced.isEmpty {
                let text = plainText(fromSynced: synced)
                if !text.isEmpty { return Found(text: text, lineTimes: timed.flatMap { times(of: text, timed: $0) }) }
            }
        }
        return nil
    }

    /// The sung lines of synced lyrics with when each starts and ends: the next time tag, even
    /// on an empty line (the end of a line, a break); the last one ends with the song.
    public static func timedLines(fromSynced synced: String, duration: Double) -> [(text: String, time: LineTime)] {
        // A line sung more than once has a tag for each time.
        var marks: [(start: Double, text: String)] = []
        for line in synced.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            guard let tags = line.prefixMatch(of: /(\[\d+:\d+(?:[.:]\d+)?\])+\s*/) else { continue }
            let text = LibraryRules.cleanText(String(line[tags.range.upperBound...]))
            for tag in line[tags.range].matches(of: /\[(\d+):(\d+(?:[.:]\d+)?)\]/) {
                guard let minutes = Double(tag.1), let seconds = Double(tag.2.replacing(":", with: ".")) else { continue }
                marks.append((minutes * 60 + seconds, text))
            }
        }
        marks.sort { $0.start < $1.start }
        return marks.indices.filter { !marks[$0].text.isEmpty }.map { index in
            let start = marks[index].start
            let end = index + 1 < marks.count ? marks[index + 1].start : (duration > start ? duration : start + 10)
            return (marks[index].text, LineTime(start: start, end: max(end, start)))
        }
    }

    /// The times of the sung lines of a text, when they are the synced lines, in the same order.
    static func times(of text: String, timed: [(text: String, time: LineTime)]) -> [LineTime]? {
        let sung = text.split(separator: "\n").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard sung.count == timed.count, zip(sung, timed).allSatisfy({ sameWords($0, $1.text) }) else { return nil }
        return timed.map(\.time)
    }

    /// The same letters and digits, whatever the case, spaces and punctuation.
    static func sameWords(_ left: String, _ right: String) -> Bool {
        func letters(_ value: String) -> String { String(value.lowercased().filter { $0.isLetter || $0.isNumber }) }
        return letters(left) == letters(right)
    }

    /// "[00:12.34] Words" lines → "Words" lines.
    public static func plainText(fromSynced text: String) -> String {
        tidy(text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { String($0).replacing(/^(\[\d+:\d+(?:[.:]\d+)?\])+\s*/, with: "") }
            .joined(separator: "\n"))
    }

    /// Lines without extra spaces, one blank line between stanzas, none at the ends.
    static func tidy(_ text: String) -> String {
        var lines: [String] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false).map({ LibraryRules.cleanText(String($0)) }) {
            if line.isEmpty, lines.last?.isEmpty ?? true { continue }
            lines.append(line)
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    /// The sung lines of a text, without its blank lines: what is aligned on the vocals.
    public static func sungText(_ text: String) -> String {
        text.split(separator: "\n").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: "\n")
    }
}

/// What the app sends to `separatron_lyrics.py` (as JSON on stdin).
public struct LyricsJob: Codable, Sendable, Equatable {
    /// The vocals track.
    public var vocals: String
    /// Lyrics to align on the vocals, one line per line. Nil: transcribe them.
    public var text: String?
    /// When each line of `text` is sung, when LRCLIB knows: each line is aligned in its own time.
    public var lineTimes: [LineTime]?
    public var modelDir: String
    public var output: String

    public init(vocals: URL, text: String?, lineTimes: [LineTime]? = nil, modelDir: URL, output: URL) {
        self.vocals = vocals.path
        self.text = text
        self.lineTimes = lineTimes
        self.modelDir = modelDir.path
        self.output = output.path
    }
}
