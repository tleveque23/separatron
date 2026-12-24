import Foundation

/// The beats found in a song (`beats.json`): every beat, and the first beat of each bar, in seconds.
public struct BeatsFile: Codable, Sendable, Equatable {
    public var beats: [Double]
    public var downbeats: [Double]

    public init(beats: [Double], downbeats: [Double]) {
        self.beats = beats
        self.downbeats = downbeats
    }
}

/// One click of the metronome: a time in the song, and whether it starts a bar (accented).
public struct Beat: Sendable, Equatable {
    public var time: Double
    public var isDownbeat: Bool

    public init(time: Double, isDownbeat: Bool) {
        self.time = time
        self.isDownbeat = isDownbeat
    }
}

/// The tempo of a song in beats per minute, and the beats the metronome clicks on.
public enum TempoRules {
    /// The tempos people can set.
    public static let range = 30.0...300.0

    // MARK: File

    public static func load(from url: URL) -> BeatsFile? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(BeatsFile.self, from: data)
    }

    public static func save(_ file: BeatsFile, to url: URL) throws {
        try JSONEncoder().encode(file).write(to: url, options: .atomic)
    }

    // MARK: Tempo

    /// The tempo of the beats: the median gap between them, then the mean of the gaps
    /// near it (finer than one gap, which the model gives to 20 ms), to 0.1 BPM. Nil under 4 beats.
    public static func bpm(of beats: [Double]) -> Double? {
        guard beats.count >= 4 else { return nil }
        let gaps = zip(beats.dropFirst(), beats).map { $0 - $1 }.filter { $0 > 0 }
        guard !gaps.isEmpty else { return nil }
        let sorted = gaps.sorted()
        let median = sorted[sorted.count / 2]
        let near = gaps.filter { abs($0 - median) <= median * 0.15 }
        let mean = near.reduce(0, +) / Double(max(near.count, 1))
        guard mean > 0 else { return nil }
        return clamp(60 / mean)
    }

    /// The tempo of the beats found, with their bars: when the model heard the song at half speed for most of it
    /// (two beats a bar, at a pulse it also heard twice as fast for a while), the faster pulse, which gives bars
    /// of four beats as people count them ("Au pays des sapins géants": 68 BPM found, 136 played).
    public static func foundBPM(_ file: BeatsFile) -> Double? {
        guard let bpm = bpm(of: file.beats) else { return nil }
        let period = 60 / bpm
        let bars = zip(file.downbeats.dropFirst(), file.downbeats).map { $0 - $1 }.filter { $0 > 0 }.sorted()
        guard bars.count >= 4 else { return bpm }
        // The bar as found where the model missed no first beat: the shorter ones.
        let beatsInBar = bars[bars.count / 4] / period
        let gaps = zip(file.beats.dropFirst(), file.beats).map { $0 - $1 }
        let doubled = gaps.filter { abs($0 - period / 2) <= period * 0.1 }.count
        if (1.7...2.3).contains(beatsInBar), Double(doubled) >= Double(gaps.count) * 0.15, bpm * 2 <= range.upperBound {
            return clamp(bpm * 2)
        }
        return bpm
    }

    /// A tempo people can set: in the range, to 0.1 BPM.
    public static func clamp(_ bpm: Double) -> Double {
        let rounded = (bpm * 10).rounded() / 10
        return min(max(rounded, range.lowerBound), range.upperBound)
    }

    /// "120", "92.5": the tempo as people read it, without a useless ".0".
    public static func label(_ bpm: Double) -> String {
        let rounded = (bpm * 10).rounded() / 10
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
    }

    /// A typed tempo ("120", "92,5", "92.5 bpm"), nil when it is not one people can set.
    public static func parse(_ text: String) -> Double? {
        let digits = text.lowercased().replacingOccurrences(of: "bpm", with: "")
            .replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let value = Double(digits), range.contains(value) else { return nil }
        return clamp(value)
    }

    /// How many beats a bar has: the most common count between two first beats, 4 when unknown.
    public static func beatsPerBar(_ file: BeatsFile) -> Int {
        guard file.downbeats.count >= 2 else { return 4 }
        var counts: [Int: Int] = [:]
        let beats = file.beats
        var beatIndex = 0
        for (start, end) in zip(file.downbeats, file.downbeats.dropFirst()) {
            let low = start - 0.05
            let high = end - 0.05
            while beatIndex < beats.count, beats[beatIndex] < low { beatIndex += 1 }
            var cursor = beatIndex
            var count = 0
            while cursor < beats.count, beats[cursor] < high {
                count += 1
                cursor += 1
            }
            if (2...12).contains(count) { counts[count, default: 0] += 1 }
        }
        return counts.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key ?? 4
    }

    /// Tap tempo: the tempo of the last taps (seconds), from 2 taps on. A pause of more
    /// than 2 seconds starts over.
    public static func tapped(_ taps: [Double]) -> Double? {
        var recent: [Double] = []
        for tap in taps {
            if let last = recent.last, tap - last > 2 { recent = [] }
            recent.append(tap)
        }
        recent = Array(recent.suffix(8))
        guard recent.count >= 2, let first = recent.first, let last = recent.last, last > first else { return nil }
        return clamp(60 / ((last - first) / Double(recent.count - 1)))
    }

    // MARK: Beats

    /// The beats the metronome clicks on. With the tempo found (no `bpm` set), the beats found at
    /// one steady pulse (`steady`), so the clicks follow the band without holes. With a tempo set, even beats at that tempo, from the first
    /// beat of a bar found (or the start), with a bar as long as the one found.
    public static func grid(_ file: BeatsFile?, bpm: Double?, duration: Double) -> [Beat] {
        if let bpm, bpm.isFinite, bpm > 0 {
            let safeBpm = clamp(bpm)
            let period = 60 / safeBpm
            let anchor = file?.downbeats.first ?? file?.beats.first ?? 0
            let meter = file.map(beatsPerBar) ?? 4
            let end = max(duration.isFinite ? duration : 0, file?.beats.last ?? 0)
            guard end.isFinite else { return [] }
            var index = -Int((anchor / period).rounded(.down))
            var beats: [Beat] = []
            while true {
                let time = anchor + Double(index) * period
                if time > end { break }
                if time >= 0 {
                    let place = ((index % meter) + meter) % meter
                    beats.append(Beat(time: (time * 1000).rounded() / 1000, isDownbeat: place == 0))
                }
                index += 1
            }
            return beats
        }
        guard let file else { return [] }
        let times = Self.foundBPM(file).map { steady(file.beats, period: 60 / $0) } ?? file.beats
        let downbeats = file.downbeats
        var next = 0
        let found = times.map { time in
            while next < downbeats.count, downbeats[next] < time - 0.05 { next += 1 }
            return next < downbeats.count && abs(downbeats[next] - time) <= 0.05
        }
        guard let first = found.firstIndex(of: true) else {
            return times.map { Beat(time: $0, isDownbeat: false) }
        }
        // Every bar as long as the one found, from each first beat of a bar found: a bar the model
        // missed is still accented.
        let meter = beatsPerBar(file)
        var place = ((-first % meter) + meter) % meter
        var beats: [Beat] = []
        for (time, isFound) in zip(times, found) {
            if isFound { place = 0 }
            beats.append(Beat(time: time, isDownbeat: place == 0))
            place = (place + 1) % meter
        }
        return beats
    }

    /// The beats found, at one steady pulse: a beat the model missed (a gap of two beats or more)
    /// is put back between its neighbors, and a beat too close to the one before (under ¾ of a beat,
    /// as when the model hears the song twice as fast for a while) is left out. The clicks still
    /// follow the band, without holes.
    public static func steady(_ beats: [Double], period: Double) -> [Double] {
        guard period > 0, var last = beats.first else { return beats }
        var result = [last]
        for time in beats.dropFirst() {
            let gap = time - last
            if gap < period * 0.75 { continue }
            let count = max(Int((gap / period).rounded()), 1)
            for step in 1..<count {
                result.append(((last + gap * Double(step) / Double(count)) * 1000).rounded() / 1000)
            }
            result.append(time)
            last = time
        }
        return result
    }

    /// The index of the first beat at or after `time`, in beats sorted by time.
    public static func firstIndex(atOrAfter time: Double, in beats: [Beat]) -> Int {
        var low = 0, high = beats.count
        while low < high {
            let middle = (low + high) / 2
            if beats[middle].time < time { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// The beats from `start` (included) to `end` (not included).
    public static func beats(from start: Double, to end: Double, in beats: [Beat]) -> ArraySlice<Beat> {
        guard end > start else { return [] }
        let first = firstIndex(atOrAfter: start, in: beats)
        let last = firstIndex(atOrAfter: end, in: beats)
        return beats[first..<max(first, last)]
    }

    /// The time of the beat nearest `time`, or `time` without beats.
    public static func snap(_ time: Double, to beats: [Beat]) -> Double {
        guard !beats.isEmpty else { return time }
        let index = firstIndex(atOrAfter: time, in: beats)
        let candidates = [index - 1, index].filter { beats.indices.contains($0) }.map { beats[$0].time }
        return candidates.min { abs($0 - time) < abs($1 - time) } ?? time
    }
}

/// A part of the song played over and over, from `start` to `end` in seconds.
public struct LoopRegion: Sendable, Equatable, Codable {
    /// A loop is at least this long.
    public static let shortest = 0.25

    public private(set) var start: Double
    public private(set) var end: Double

    /// The part between two times, in either order, inside the song; nil when too short.
    public init?(from first: Double, to second: Double, duration: Double) {
        let low = max(0, min(first, second))
        let high = min(max(first, second), duration)
        guard high - low >= Self.shortest else { return nil }
        start = low
        end = high
    }

    public var length: Double { end - start }

    public func contains(_ time: Double) -> Bool { time >= start && time < end }

    /// Where playback is after playing on to `time` without stopping: past the end, it went
    /// back to the start as many times as needed.
    public func wrap(_ time: Double) -> Double {
        guard time >= end, length > 0 else { return time }
        return start + (time - end).truncatingRemainder(dividingBy: length)
    }

    /// "1:02 – 1:18".
    public var label: String { "\(MixRules.timecode(start)) – \(MixRules.timecode(end))" }
}

/// What the app sends to `separatron_beats.py` (as JSON on stdin).
public struct TempoJob: Codable, Sendable, Equatable {
    /// The song's own audio file.
    public var input: String
    public var modelDir: String
    /// Where the beats are written, as a BeatsFile.
    public var output: String

    public init(input: URL, modelDir: URL, output: URL) {
        self.input = input.path
        self.modelDir = modelDir.path
        self.output = output.path
    }
}

/// The metronome's sounds, made by the app (the Rust app makes the same ones).
public enum MetronomeSound: String, CaseIterable, Sendable, Identifiable {
    case click, woodblock, beep

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .click: String(localized: "Click")
        case .woodblock: String(localized: "Wood Block")
        case .beep: String(localized: "Beep")
        }
    }

    /// One click, mono, at `rate` samples a second. The first beat of a bar is higher and louder.
    public func samples(rate: Double, accent: Bool) -> [Float] {
        let (length, gain): (Double, Double) = switch self {
        case .click: (0.03, accent ? 0.9 : 0.65)
        case .woodblock: (0.08, accent ? 0.9 : 0.65)
        case .beep: (0.07, accent ? 0.6 : 0.42)
        }
        let count = max(Int(length * rate), 1)
        return (0..<count).map { index in
            let t = Double(index) / rate
            let value: Double = switch self {
            case .click:
                sin(2 * .pi * (accent ? 3000 : 2000) * t) * exp(-t / 0.004)
            case .woodblock:
                (0.6 * sin(2 * .pi * (accent ? 1000 : 800) * t) + 0.4 * sin(2 * .pi * (accent ? 1560 : 1250) * t))
                    * exp(-t / 0.015) * min(t / 0.001, 1)
            case .beep:
                sin(2 * .pi * (accent ? 1760 : 880) * t) * min(t / 0.005, 1, (length - t) / 0.005)
            }
            return Float(value * gain)
        }
    }
}
