import Foundation

/// The count before the song starts ("4, 3, 2, 1"): its clicks, in seconds as they are heard, and how
/// long after the first one the song starts.
public struct CountIn: Sendable, Equatable {
    public struct Click: Sendable, Equatable {
        /// Seconds after the first click.
        public var time: Double
        /// What is counted: the beats left in the bar, down to 1.
        public var number: Int
        /// The last click before the song, louder.
        public var isLast: Bool
    }

    public private(set) var clicks: [Click]
    /// Seconds from the first click to the start of the song.
    public private(set) var length: Double

    /// How many bars people can count.
    public static let barChoices = [1, 2]
    /// The volumes in the count's menu; its slider has the ones between.
    public static let volumeChoices = [1, 0.8, 0.6, 0.4, 0.2]
    /// Without beats, one count a second.
    static let plainPeriod = 1.0
    /// A beat this close before the playhead is the one it is on.
    static let tolerance = 0.03

    /// The count before playing from `position`: `bars` bars of the song's beats (`TempoRules.grid`), so its
    /// next beat falls one beat after the last click, at the speed played. Between two beats the song starts
    /// between the last click and that beat, where the band is. Without beats, four counts, one a second.
    public init(beats: [Beat], position: Double, rate: Double, bars: Int) {
        guard let period = Self.period(of: beats, at: position), rate > 0 else {
            self.init(count: 4, bars: bars, period: Self.plainPeriod, lead: 0)
            return
        }
        // How long before the next beat the song starts, less than a beat: the beats go on at the same
        // pulse before the first one and after the last one.
        let index = TempoRules.firstIndex(atOrAfter: position - Self.tolerance, in: beats)
        let next = beats[min(index, beats.count - 1)].time
        var lead = (next - position).truncatingRemainder(dividingBy: period)
        if lead < -Self.tolerance { lead += period }
        if lead >= period - Self.tolerance, next - position >= period - Self.tolerance { lead -= period }
        self.init(count: Self.counts(in: beats), bars: bars, period: period / rate, lead: lead / rate)
    }

    private init(count: Int, bars: Int, period: Double, lead: Double) {
        let total = count * max(bars, 1)
        clicks = (0..<total).map {
            Click(time: Double($0) * period, number: count - $0 % count, isLast: $0 == total - 1)
        }
        length = Double(total) * period - lead
    }

    /// The number to show `elapsed` seconds after the first click; nil once the song plays.
    public func number(at elapsed: Double) -> Int? {
        guard elapsed < length else { return nil }
        return (clicks.last { $0.time <= elapsed } ?? clicks.first)?.number
    }

    /// The gap between the beats around `position`: the median of the next eight (the last ones near the end).
    static func period(of beats: [Beat], at position: Double) -> Double? {
        guard beats.count >= 2 else { return nil }
        let first = min(TempoRules.firstIndex(atOrAfter: position, in: beats), max(beats.count - 9, 0))
        let near = beats[first..<min(first + 9, beats.count)]
        let gaps = zip(near.dropFirst(), near).map { $0.time - $1.time }.filter { $0 > 0 }.sorted()
        return gaps.isEmpty ? nil : gaps[gaps.count / 2]
    }

    /// How many beats are counted: a bar, as most of the song's bars are; two bars when they have two beats;
    /// 4 when unknown.
    static func counts(in beats: [Beat]) -> Int {
        let bars = beats.indices.filter { beats[$0].isDownbeat }
        var found: [Int: Int] = [:]
        for (start, end) in zip(bars, bars.dropFirst()) { found[end - start, default: 0] += 1 }
        let meter = found.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key ?? 4
        return meter == 2 ? 4 : (3...12).contains(meter) ? meter : 4
    }

    /// The count's sound: two drumsticks hit together, unlike the metronome's sounds. Mono, at `rate`
    /// samples a second; the last count is louder and higher. The Rust app makes the same one.
    public static func samples(rate: Double, last: Bool) -> [Float] {
        let length = 0.07
        let pitch = last ? 1.2 : 1.0
        let partials: [(frequency: Double, level: Double, decay: Double)] = [
            (1_850, 0.40, 0.014), (3_130, 0.30, 0.009), (4_710, 0.18, 0.006), (7_350, 0.12, 0.003),
        ]
        return (0..<max(Int(length * rate), 1)).map { index in
            let t = Double(index) / rate
            let value = partials.reduce(0) { $0 + $1.level * sin(2 * .pi * $1.frequency * pitch * t) * exp(-t / $1.decay) }
            return Float(value * min(t / 0.0004, 1) * (last ? 0.95 : 0.65))
        }
    }
}
