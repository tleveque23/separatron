import Foundation

/// One chord of a song, from `start` to `end` in seconds. `chord` is in
/// Harte notation as the chord model writes it: "C:maj", "A:min7", "G:maj/3",
/// or "N" when no chord plays.
public struct ChordSpan: Codable, Sendable, Equatable {
    public var start: Double
    public var end: Double
    public var chord: String

    public init(start: Double, end: Double, chord: String) {
        self.start = start
        self.end = end
        self.chord = chord
    }

    /// The chord as musicians write it ("Am7", "G/B"), nil when no chord plays.
    public var name: String? { ChordRules.display(chord) }
}

/// Reading, cleaning, and finding the chords of a song.
public enum ChordRules {
    /// Chords shorter than this are folded into the one before (or after).
    public static let shortest = 0.3

    /// Tracks the chords are found in: everything but vocals and drums.
    /// The bass helps with roots and inversions; drums and vocals only add noise.
    public static func harmonicKinds(_ kinds: [StemKind]) -> [StemKind] {
        kinds.filter { kind in
            switch kind {
            case .vocals, .leadVocals, .backingVocals, .drums: false
            default: !kind.isDrumPart
            }
        }
    }

    // MARK: Names

    static let sharps = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
    static let flats = ["C", "D♭", "D", "E♭", "E", "F", "G♭", "G", "A♭", "A", "B♭", "B"]
    private static let naturals: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
    private static let degrees: [Int: Int] = [1: 0, 2: 2, 3: 4, 4: 5, 5: 7, 6: 9, 7: 11, 9: 2, 11: 5, 13: 9]
    static let qualities: [String: String] = [
        "maj": "", "min": "m", "7": "7", "maj7": "maj7", "min7": "m7", "dim": "dim", "aug": "aug",
        "dim7": "dim7", "hdim7": "m7♭5", "minmaj7": "m(maj7)", "maj6": "6", "min6": "m6",
        "9": "9", "maj9": "maj9", "min9": "m9", "11": "11", "13": "13",
        "sus2": "sus2", "sus4": "sus4", "1": "", "5": "5",
    ]

    /// "C:maj" → "C", "A:min7" → "Am7", "Bb:maj/3" → "B♭/D", "N" → nil.
    public static func display(_ harte: String) -> String? {
        let text = harte.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, text != "N", text != "X" else { return nil }
        let (main, bass) = split(text, at: "/")
        let (rootText, qualityText) = split(main, at: ":")
        guard let root = pitch(of: rootText) else { return text }
        let useFlats = rootText.contains("b") || rootText == "F"
        let names = useFlats ? flats : sharps
        let quality = qualityText ?? "maj"
        let suffix = qualities[quality] ?? quality
        var name = names[root] + suffix
        if let bass, let interval = semitones(of: bass) {
            let note = names[(root + interval) % 12]
            if interval != 0 { name += "/" + note }
        }
        return name
    }

    /// Suffixes as people type them, to Harte qualities. Display's own names, and common spellings.
    private static let typedQualities: [String: String] = {
        var table: [String: String] = ["": "maj"]
        for (quality, suffix) in qualities where !["1", "maj"].contains(quality) {
            table[suffix.replacing("♭", with: "b")] = quality
        }
        let spellings = ["M": "maj", "maj": "maj", "min": "min", "mi": "min", "-": "min", "M7": "maj7", "Δ": "maj7", "Δ7": "maj7",
                         "min7": "min7", "-7": "min7", "ø": "hdim7", "ø7": "hdim7", "m7-5": "hdim7", "°": "dim", "o": "dim",
                         "°7": "dim7", "o7": "dim7", "+": "aug", "mmaj7": "minmaj7", "mM7": "minmaj7", "sus": "sus4", "min6": "min6",
                         "m9": "min9", "M9": "maj9"]
        table.merge(spellings) { old, _ in old }
        return table
    }()

    /// Degrees for the bass, by semitones above the root.
    static let bassDegrees = ["1", "b2", "2", "b3", "3", "4", "b5", "5", "b6", "6", "b7", "7"]

    /// A chord as people write it, in Harte notation: "Am7" → "A:min7",
    /// "G/B" → "G:maj/3", "B♭" → "Bb:maj". Nil when it can't be read.
    public static func harte(from typed: String) -> String? {
        let text = typed.trimmingCharacters(in: .whitespaces).replacing("♯", with: "#").replacing("♭", with: "b")
        let (main, bassText) = split(text, at: "/")
        guard let letter = main.first?.uppercased(), let first = letter.first, naturals[first] != nil else { return nil }
        var rest = main.dropFirst()
        var root = letter
        while let accidental = rest.first, accidental == "#" || accidental == "b", root.count < 3 {
            root.append(accidental)
            rest = rest.dropFirst()
        }
        guard let quality = typedQualities[String(rest)], let rootPitch = pitch(of: root) else { return nil }
        var harte = "\(root):\(quality)"
        if let bassText {
            guard let bassLetter = bassText.first?.uppercased(), let bassFirst = bassLetter.first, naturals[bassFirst] != nil,
                  bassText.dropFirst().allSatisfy({ $0 == "#" || $0 == "b" }),
                  let bassPitch = pitch(of: bassLetter + bassText.dropFirst()) else { return nil }
            let interval = (bassPitch - rootPitch + 12) % 12
            if interval != 0 { harte += "/" + bassDegrees[interval] }
        }
        return harte
    }

    /// The root (0...11), the Harte quality, and the bass in semitones above the root (0 without one):
    /// "G:maj/3" → (7, "maj", 4). Nil for "N", "X", and what can't be read.
    public static func parts(of harte: String) -> (root: Int, quality: String, bass: Int)? {
        let text = harte.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, text != "N", text != "X" else { return nil }
        let (main, bassText) = split(text, at: "/")
        let (rootText, quality) = split(main, at: ":")
        guard let root = pitch(of: rootText) else { return nil }
        let bass = bassText.flatMap { semitones(of: $0) } ?? 0
        return (root, quality ?? "maj", bass)
    }

    static func split(_ text: String, at separator: Character) -> (String, String?) {
        guard let index = text.firstIndex(of: separator) else { return (text, nil) }
        return (String(text[..<index]), String(text[text.index(after: index)...]))
    }

    /// 0...11 for "C", "F#", "Bb".
    static func pitch(of root: String) -> Int? {
        guard let letter = root.first, let base = naturals[letter] else { return nil }
        let shift = root.dropFirst().reduce(0) { $0 + ($1 == "#" ? 1 : $1 == "b" ? -1 : 0) }
        return ((base + shift) % 12 + 12) % 12
    }

    /// Semitones above the root for a degree: "3" → 4, "b7" → 10.
    private static func semitones(of degree: String) -> Int? {
        let shift = degree.reduce(0) { $0 + ($1 == "#" ? 1 : $1 == "b" ? -1 : 0) }
        guard let number = Int(degree.filter(\.isNumber)), let base = degrees[number] else { return nil }
        return ((base + shift) % 12 + 12) % 12
    }

    // MARK: Cleaning

    /// In order, no flicker: chords shorter than `shortest` join their
    /// neighbor, and the same chord twice in a row becomes one.
    public static func clean(_ spans: [ChordSpan], shortest: Double = shortest) -> [ChordSpan] {
        let sorted = spans.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        var kept: [ChordSpan] = []
        var carry: Double?
        for var span in sorted {
            if let start = carry {
                span.start = start
                carry = nil
            }
            if span.end - span.start < shortest {
                if kept.isEmpty { carry = span.start } else { kept[kept.count - 1].end = span.end }
                continue
            }
            kept.append(span)
        }
        if let start = carry, !kept.isEmpty { kept[kept.count - 1].end = max(kept[kept.count - 1].end, start) }
        var merged: [ChordSpan] = []
        for span in kept {
            if let last = merged.last, last.name == span.name {
                merged[merged.count - 1].end = span.end
            } else {
                merged.append(span)
            }
        }
        return merged
    }

    // MARK: Finding

    /// Index of the chord playing at `time`, nil in a gap or outside the song.
    public static func index(at time: Double, in spans: [ChordSpan]) -> Int? {
        var low = 0, high = spans.count - 1
        while low <= high {
            let middle = (low + high) / 2
            let span = spans[middle]
            if time < span.start { high = middle - 1 } else if time >= span.end { low = middle + 1 } else { return middle }
        }
        return nil
    }

    /// The next real chord (not "N") that starts after `time`.
    public static func next(after time: Double, in spans: [ChordSpan]) -> ChordSpan? {
        spans.first { $0.start > time && $0.name != nil }
    }

    // MARK: Capo

    /// The frets a capo can go on: 0 is no capo. Below 0, a guitar tuned that many semitones lower,
    /// so the shapes are higher than the chords as they sound.
    public static let capoFrets = -4...11

    private static let sharpRoots = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    private static let flatRoots = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]
    /// Keys written with flats, by their tonic: F, B♭, E♭, A♭, D♭ major; D, G, C, F, B♭ minor.
    static let flatMajors: Set<Int> = [1, 3, 5, 8, 10]
    static let flatMinors: Set<Int> = [0, 2, 5, 7, 10]

    /// The chord `semitones` higher (lower when negative), its root spelled
    /// with flats or sharps. The bass is a degree, so it follows. "N", "X",
    /// and what can't be read stay as they are, and so does every chord at 0.
    public static func transpose(_ harte: String, by semitones: Int, flats: Bool) -> String {
        let text = harte.trimmingCharacters(in: .whitespaces)
        guard semitones % 12 != 0, !text.isEmpty, text != "N", text != "X" else { return harte }
        let (rootText, rest) = text.firstIndex { $0 == ":" || $0 == "/" }.map { (String(text[..<$0]), String(text[$0...])) } ?? (text, "")
        guard let root = pitch(of: rootText) else { return harte }
        let shifted = ((root + semitones) % 12 + 12) % 12
        return (flats ? flatRoots : sharpRoots)[shifted] + rest
    }

    /// The key of the song as the chord that plays longest in all: its root
    /// (0...11) and whether it is minor. Nil without a chord.
    public static func key(of spans: [ChordSpan]) -> (root: Int, minor: Bool)? {
        var time: [Int: Double] = [:]
        var order: [Int] = []
        for span in spans where span.name != nil {
            let text = span.chord.trimmingCharacters(in: .whitespaces)
            let (main, _) = split(text, at: "/")
            let (rootText, quality) = split(main, at: ":")
            guard let root = pitch(of: rootText) else { continue }
            let minor = quality?.hasPrefix("min") == true
            let id = root * 2 + (minor ? 1 : 0)
            if time[id] == nil { order.append(id) }
            time[id, default: 0] += span.end - span.start
        }
        // The first one heard wins a tie.
        var best: Int?
        for id in order where best.map({ time[id, default: 0] > time[$0, default: 0] }) ?? true { best = id }
        guard let best else { return nil }
        return (best / 2, best % 2 == 1)
    }

    /// True when the key of `spans`, moved by `semitones`, is written with flats.
    public static func usesFlats(_ spans: [ChordSpan], movedBy semitones: Int = 0) -> Bool {
        guard let key = key(of: spans) else { return false }
        let tonic = ((key.root + semitones) % 12 + 12) % 12
        return key.minor ? flatMinors.contains(tonic) : flatMajors.contains(tonic)
    }

    /// The chords as played with a capo on `capo`: each one `capo` semitones
    /// lower (higher below 0), spelled in the key they make. With no capo, as they are.
    /// In another key (`KeyRules`), `capo` is the capo's fret less the semitones the song is moved up.
    public static func shapes(_ spans: [ChordSpan], capo: Int) -> [ChordSpan] {
        guard capo % 12 != 0 else { return spans }
        let flats = usesFlats(spans, movedBy: -capo)
        return spans.map { ChordSpan(start: $0.start, end: $0.end, chord: transpose($0.chord, by: -capo, flats: flats)) }
    }

    // MARK: File

    public static func load(from url: URL) -> [ChordSpan]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode([ChordSpan].self, from: data)
    }

    public static func save(_ spans: [ChordSpan], to url: URL) throws {
        try JSONEncoder().encode(spans).write(to: url, options: .atomic)
    }
}

/// Where the chord boxes go across the lane. Lined up with the waveforms
/// when the view is zoomed in enough to read every chord; otherwise its own,
/// readable scale that scrolls with the playhead, a quarter in from the left.
/// On its own scale, a chord too short for its name is widened to fit it.
public struct ChordScale: Equatable, Sendable {
    /// Points per second, outside the widened chords.
    public var pointsPerSecond: Double
    /// True when the boxes line up with the waveforms above.
    public var followsTimeline: Bool
    /// Times and where they are, in order: linear between two, and at
    /// `pointsPerSecond` before the first and after the last.
    var times: [Double]
    var xs: [Double]

    /// Whether the timeline zoom is wide enough for every chord name to fit without scrolling on its own scale.
    /// Independent of `position`, so views can decide layout without tracking 30 Hz playhead updates.
    public static func canFollowTimeline(
        spans: [ChordSpan],
        window: TimelineWindow,
        duration: Double,
        width: Double,
        minimumBox: Double = 44,
        labelWidths: [Double] = []
    ) -> Bool {
        let visible = window.length(duration: duration)
        let timeline = visible > 0 && width > 0 ? width / visible : 0
        let lengths = spans.filter { $0.name != nil }.map { $0.end - $0.start }.sorted()
        let typical = lengths.isEmpty ? 2 : max(lengths[lengths.count / 2], 0.5)
        let readable = minimumBox / typical
        guard timeline >= readable else { return false }
        return spans.indices.allSatisfy { index in
            let needed = spans[index].name != nil && index < labelWidths.count ? labelWidths[index] : 0
            return (spans[index].end - spans[index].start) * timeline >= needed
        }
    }

    /// A typical chord gets at least `minimumBox` points. `labelWidths[i]`:
    /// the points chord i needs to show its name. With `allowsTimeline`
    /// false, always its own scale (a lane wider than the waveforms).
    public init(spans: [ChordSpan], window: TimelineWindow, duration: Double, position: Double,
                width: Double, minimumBox: Double = 44, labelWidths: [Double] = [], allowsTimeline: Bool = true) {
        let visible = window.length(duration: duration)
        let timeline = visible > 0 && width > 0 ? width / visible : 0
        let lengths = spans.filter { $0.name != nil }.map { $0.end - $0.start }.sorted()
        let typical = lengths.isEmpty ? 2 : max(lengths[lengths.count / 2], 0.5)
        let readable = minimumBox / typical
        func needed(_ index: Int) -> Double {
            spans[index].name != nil && index < labelWidths.count ? labelWidths[index] : 0
        }
        let everyNameFits = spans.indices.allSatisfy { (spans[$0].end - spans[$0].start) * timeline >= needed($0) }
        if allowsTimeline, timeline >= readable, everyNameFits {
            pointsPerSecond = timeline
            followsTimeline = true
            times = [window.start]
            xs = [0]
            return
        }
        pointsPerSecond = readable
        followsTimeline = false
        var times: [Double] = []
        var xs: [Double] = []
        for (index, span) in spans.enumerated() {
            let start = max(span.start, times.last ?? span.start)
            guard span.end > start else { continue }
            if let last = times.last, let x = xs.last {
                if start > last {
                    times.append(start)
                    xs.append(x + (start - last) * readable)
                }
            } else {
                times.append(start)
                xs.append(0)
            }
            times.append(span.end)
            xs.append((xs.last ?? 0) + max((span.end - start) * readable, needed(index)))
        }
        if times.isEmpty {
            times = [position]
            xs = [0]
        }
        self.times = times
        self.xs = xs
        // The playhead a quarter in from the left.
        let shift = width / 4 - x(of: position)
        self.xs = xs.map { $0 + shift }
    }

    public func x(of time: Double) -> Double {
        guard time.isFinite, let first = times.first, let last = times.last, let firstX = xs.first, let lastX = xs.last else { return 0 }
        if time <= first { return firstX + (time - first) * pointsPerSecond }
        if time >= last { return lastX + (time - last) * pointsPerSecond }
        guard times.count >= 2 else { return firstX }
        let index = Self.upperBound(times, for: time) - 1
        let span = times[index + 1] - times[index]
        return xs[index] + (span > 0 ? (time - times[index]) / span : 0) * (xs[index + 1] - xs[index])
    }

    public func time(atX x: Double) -> Double {
        let speed = max(pointsPerSecond, 0.0001)
        guard x.isFinite, let first = times.first, let last = times.last, let firstX = xs.first, let lastX = xs.last else { return 0 }
        if x <= firstX { return first + (x - firstX) / speed }
        if x >= lastX { return last + (x - lastX) / speed }
        guard xs.count >= 2 else { return first }
        let index = Self.upperBound(xs, for: x) - 1
        let span = xs[index + 1] - xs[index]
        return times[index] + (span > 0 ? (x - xs[index]) / span : 0) * (times[index + 1] - times[index])
    }

    /// Binary search: first index where `array[index] > value` (clamped to `1..<array.count`).
    private static func upperBound(_ array: [Double], for value: Double) -> Int {
        var low = 0
        var high = array.count
        while low < high {
            let mid = (low + high) / 2
            if array[mid] <= value {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return min(max(low, 1), array.count - 1)
    }
}

/// What the app sends to `separatron_chords.py` (as JSON on stdin).
public struct ChordJob: Codable, Sendable, Equatable {
    /// Audio files mixed together before the chords are found.
    public var inputs: [String]
    /// Where the chords are written, as [ChordSpan] JSON.
    public var output: String

    public init(inputs: [URL], output: URL) {
        self.inputs = inputs.map(\.path)
        self.output = output.path
    }
}
