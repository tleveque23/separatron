import Foundation

/// The level meter beside the tracks: how loud what is heard is, in decibels, with a red zone above
/// full scale. The Rust app has the same rules (`separatron-core/src/level_meter.rs`).
///
/// The audio side only keeps the highest sample since the screen last looked (a peak, 0...). These rules
/// turn that into what the meter draws: a bar that rises at once and falls smoothly, a mark that holds the
/// highest level a moment, and the red light that stays on a while after the sound went over.
public enum LevelMeterRules {
    /// The bottom of the scale: softer is shown as nothing.
    public static let floorDB: Double = -48
    /// The top of the scale: above full scale, room for the red zone (the master volume goes to +12 dB).
    public static let topDB: Double = 6
    /// Where yellow starts.
    public static let highDB: Double = -6
    /// Where red starts: full scale.
    public static let overDB: Double = 0
    /// The marks of the scale, top to bottom.
    public static let ticks: [Double] = [6, 0, -6, -12, -24, -48]
    /// How fast the bar falls, in dB a second.
    public static let fallDBPerSecond: Double = 24
    /// How long the mark stays at the highest level before it falls with the bar.
    public static let holdSeconds: Double = 1.5
    /// How long the red light stays on after the sound went over full scale.
    public static let overSeconds: Double = 2

    /// Decibels of an amplitude (1 is full scale); silence is -infinity.
    public static func decibels(_ amplitude: Double) -> Double {
        amplitude > 0 ? 20 * log10(amplitude) : -.infinity
    }

    /// The amplitude of a level in decibels.
    public static func amplitude(_ decibels: Double) -> Double {
        pow(10, decibels / 20)
    }

    /// Where a level sits on the meter: 0 at the bottom, 1 at the top, even in decibels.
    public static func fraction(_ decibels: Double) -> Double {
        guard decibels > floorDB else { return 0 }
        return min((decibels - floorDB) / (topDB - floorDB), 1)
    }

    /// The zone of a level.
    public static func zone(_ decibels: Double) -> LevelZone {
        if decibels > overDB { return .over }
        if decibels >= highDB { return .high }
        return .normal
    }

    /// The tick's label: "+6", "0", "-12".
    public static func tickLabel(_ decibels: Double) -> String {
        let rounded = Int(decibels.rounded())
        return rounded > 0 ? "+\(rounded)" : "\(rounded)"
    }
}

/// The colors of the meter's zones.
public enum LevelZone: Sendable {
    /// Green: room to spare.
    case normal
    /// Yellow: close to full scale.
    case high
    /// Red: over full scale; the sound is squeezed by the limiter, or would distort without it.
    case over
}

/// One channel of the meter as it is drawn, updated about 30 times a second with the highest sample heard
/// since the last update.
public struct MeterChannel: Equatable, Sendable {
    /// The bar, in dB.
    public private(set) var level: Double = -.infinity
    /// The mark at the highest recent level, in dB.
    public private(set) var hold: Double = -.infinity
    /// Seconds (any clock) until the mark starts to fall.
    private var holdUntil: Double = -.infinity
    /// Seconds until the red light goes off.
    private var overUntil: Double = -.infinity
    /// When the channel was last updated, nil before the first update.
    private var last: Double?

    public init() {}

    /// Takes the highest sample (an amplitude) heard since the last update, at `now` in seconds.
    public mutating func update(peak: Double, now: Double) {
        let elapsed = last.map { max(now - $0, 0) } ?? 0
        last = now
        let safePeak = peak.isFinite ? peak : 0
        let heard = LevelMeterRules.decibels(safePeak)
        let fallen = level - LevelMeterRules.fallDBPerSecond * elapsed
        level = Self.quietBelowFloor(max(heard, fallen))
        if heard >= hold {
            hold = heard
            holdUntil = now + LevelMeterRules.holdSeconds
        } else if now >= holdUntil {
            hold = Self.quietBelowFloor(max(hold - LevelMeterRules.fallDBPerSecond * elapsed, level))
        }
        if heard > LevelMeterRules.overDB { overUntil = now + LevelMeterRules.overSeconds }
    }

    /// Whether the red light is on at `now`.
    public func isOver(at now: Double) -> Bool { now < overUntil }

    /// Turns the red light off (a click on it).
    public mutating func clearOver() { overUntil = -.infinity }

    /// Whether the meter shows nothing: below the scale, no mark, no red light.
    public func isQuiet(at now: Double) -> Bool {
        level == -.infinity && hold == -.infinity && !isOver(at: now)
    }

    private static func quietBelowFloor(_ decibels: Double) -> Double {
        decibels > LevelMeterRules.floorDB ? decibels : -.infinity
    }
}
