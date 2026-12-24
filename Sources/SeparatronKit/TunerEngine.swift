import Foundation

/// How fast the tuner's needle follows the note.
public enum TunerNeedle: String, CaseIterable, Identifiable, Sendable {
    case smooth, normal, fast

    public var id: String { rawValue }

    /// The share of each new reading (about 85 ms apart) in the needle's place.
    public var smoothing: Double {
        switch self {
        case .smooth: 0.30
        case .normal: 0.50
        case .fast: 0.75
        }
    }

    /// The response of the spring that moves it, in seconds.
    public var response: Double {
        switch self {
        case .smooth: 0.45
        case .normal: 0.30
        case .fast: 0.18
        }
    }
}

/// What the tuner says under the gauge.
public enum TunerAdvice: Equatable, Sendable {
    case play, tuned, hold, low, high, close
}

/// Follows the string played and locks it once it stays in tune. From FretBinder's
/// `AudioPitchEngine.swift` and its Flutter version `tuner_engine.dart`, with the same numbers; the
/// Rust app has the same (`separatron-core/src/tuner_engine.rs`). The sound and the clock (in
/// seconds) come from outside.
public struct TunerEngine: Sendable {
    /// Below this level (RMS), silence.
    public static let silence = 0.002
    public static let toleranceRange: ClosedRange<Double> = 1.5...6
    public static let lockDelayRange: ClosedRange<Double> = 0...3
    public static let defaultTolerance = 3.5
    public static let defaultLockDelay = 1.0
    /// How long a string stays locked while its note dies away.
    static let lockHold = 2.8
    /// A frame this much louder than the one before is a new pluck.
    static let attackRatio = 1.5
    /// The readings after a pluck during which another string is taken quickly.
    static let attackWindow = 3
    /// Readings in a row before AUTO takes another string, in that window and out of it.
    static let attackSwitch = 2
    static let sustainSwitch = 5
    /// The detector's harmonic errors, folded back to the string being tuned.
    static let harmonics: [Double] = [2, 3, 4, 0.5, 1 / 3]
    static let harmonicTolerance = 35.0

    // What is shown.
    public private(set) var frequency = 0.0
    /// From the string's note, -50...50.
    public private(set) var cents = 0.0
    public private(set) var isHearing = false
    /// The string heard, or the one chosen.
    public private(set) var string: TunerString?
    /// In tune long enough: locked.
    public private(set) var isTuned = false
    /// When the note came in tune; nil when it isn't being counted.
    public private(set) var countdownStart: TimeInterval?

    public var needle = TunerNeedle.smooth
    /// How far from the note is still in tune, in cents.
    public var tolerance = defaultTolerance {
        didSet { tolerance = min(max(tolerance, Self.toleranceRange.lowerBound), Self.toleranceRange.upperBound) }
    }
    /// How long the note must stay in tune, in seconds.
    public var lockDelay = defaultLockDelay {
        didSet { lockDelay = min(max(lockDelay, Self.lockDelayRange.lowerBound), Self.lockDelayRange.upperBound) }
    }
    public var tuning = InstrumentTuning.standard {
        didSet {
            target = nil
            string = nil
            releaseLock()
        }
    }
    /// Finds the string played; off, it stays on `target`.
    public var isAuto = true {
        didSet { if isAuto { target = nil } }
    }
    /// The string chosen by the person.
    public var target: TunerString? {
        didSet {
            if let target { string = target }
            if target?.id != oldValue?.id {
                releaseLock()
                smoothed = nil
            }
        }
    }

    private var holdUntil: TimeInterval?
    private var locked: TunerString?
    private var farFrames = 0
    private var driftFrames = 0
    private var silentFrames = 0
    private var unclearFrames = 0
    private var recent: [Double] = []
    private var onset: Double?
    private var smoothed: Double?
    private var outliers = 0
    private var pending: String?
    private var pendingFrames = 0
    private var lastLevel = 0.0
    private var attackFrames = 0

    public init() {}

    /// Chooses a string: AUTO goes off.
    public mutating func choose(_ string: TunerString) {
        isAuto = false
        target = string
    }

    /// Back to silence, when the microphone stops.
    public mutating func reset() {
        endNote()
        silentFrames = 0
    }

    public var advice: TunerAdvice {
        if !isHearing { return .play }
        if isTuned { return .tuned }
        if countdownStart != nil { return .hold }
        if cents < -tolerance { return .low }
        return cents > tolerance ? .high : .close
    }

    /// How far the countdown is, 0...1; nil when the note isn't being counted.
    public func countdown(at now: TimeInterval) -> Double? {
        guard isHearing, !isTuned, let countdownStart else { return nil }
        return lockDelay > 0 ? min(max((now - countdownStart) / lockDelay, 0), 1) : 1
    }

    /// Takes a reading. True when it just locked the string: time for the bell.
    @discardableResult
    public mutating func take(_ reading: TunerReading, at now: TimeInterval) -> Bool {
        let holding = holdUntil.map { now < $0 } ?? false
        guard reading.level >= Self.silence else {
            silentFrames += 1
            // Locked, it holds while the note dies away.
            if !holding, silentFrames >= 6 { endNote() }
            return false
        }
        silentFrames = 0
        guard let heard = reading.frequency, heard.isFinite, heard > 0 else {
            guard isHearing else {
                onset = nil
                return false
            }
            if holding { return false }
            // A short gap doesn't send the needle back to the middle.
            unclearFrames += 1
            if unclearFrames >= 3 { endNote() }
            return false
        }
        return follow(heard, level: reading.level, at: now)
    }

    static func cents(_ frequency: Double, from reference: Double) -> Double {
        1200 * log2(frequency / reference)
    }

    /// The frequency divided by its ratio when it is a harmonic of the reference, or a subharmonic.
    static func folded(_ frequency: Double, to reference: Double) -> Double? {
        guard frequency > 0, reference > 0 else { return nil }
        return harmonics.first { abs(cents(frequency, from: reference * $0)) <= harmonicTolerance }.map { frequency / $0 }
    }

    private mutating func follow(_ heard: Double, level: Double, at now: TimeInterval) -> Bool {
        var note = heard
        let isNew = !isHearing
        if isNew {
            // Two readings that agree before a note is shown: no stray noise, nor the subharmonic of
            // the pick. The first, a few cents sharp, is left out.
            guard let first = onset, abs(Self.cents(note, from: first)) <= 35 else {
                onset = note
                return false
            }
            onset = nil
            recent.removeAll()
        }

        // Suddenly louder while a note rings: a new pluck, maybe on another string.
        let isAttack = !isNew && lastLevel > 0 && level > lastLevel * Self.attackRatio
        lastLevel = level
        if isNew || isAttack {
            attackFrames = Self.attackWindow
            if isAttack { recent.removeAll() }
        }
        let inAttack = attackFrames > 0
        if inAttack { attackFrames -= 1 }

        // As a string rings, the detector sometimes takes its octave (the G string above all) or a subharmonic.
        if !inAttack, let reference = (isTuned ? locked : nil) ?? string {
            note = Self.folded(note, to: reference.frequency) ?? note
        }
        isHearing = true
        unclearFrames = 0

        // Locked: the needle stays in the middle, until another string is played.
        if isTuned, let holdUntil, now < holdUntil {
            cents = 0
            if let locked {
                frequency = locked.frequency
                string = locked
                farFrames = abs(Self.cents(note, from: locked.frequency)) > 45 ? farFrames + 1 : 0
                if farFrames >= 4 { releaseLock() }
            }
            return false
        }
        farFrames = 0

        // The median of the last five readings.
        recent.append(note)
        if recent.count > 5 { recent.removeFirst() }
        let sorted = recent.sorted()
        let middle = sorted.count / 2
        let stable = sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]

        guard let next = nextString(for: stable, isNew: isNew, inAttack: inAttack) else { return false }
        if next.id != string?.id {
            pending = nil
            pendingFrames = 0
            smoothed = nil
            releaseLock()
        }
        string = next

        let raw = Self.cents(stable, from: next.frequency)
        let limited = min(max(raw, -50), 50)
        // Smoothed; one jump alone (the pick, a harmonic) is ignored.
        let place: Double
        if let smoothed, !isNew {
            if abs(limited - smoothed) > 25 && outliers < 1 {
                outliers += 1
                return false
            }
            place = smoothed + needle.smoothing * (limited - smoothed)
        } else {
            place = limited
        }
        outliers = 0
        smoothed = place
        frequency = stable
        return lock(next, place: place, raw: abs(raw), at: now)
    }

    /// The string being tuned. AUTO takes another one once it is confirmed.
    private mutating func nextString(for frequency: Double, isNew: Bool, inAttack: Bool) -> TunerString? {
        guard isAuto else { return target ?? tuning.strings.first }
        let closest = tuning.closestString(to: frequency)
        if isNew || string == nil || closest?.id == string?.id {
            pending = nil
            pendingFrames = 0
            return closest
        }
        pendingFrames = closest?.id == pending ? pendingFrames + 1 : 1
        pending = closest?.id
        return pendingFrames >= (inAttack ? Self.attackSwitch : Self.sustainSwitch) ? closest : string
    }

    /// Free, then counted, then locked. True when it just locked.
    private mutating func lock(_ next: TunerString, place: Double, raw: Double, at now: TimeInterval) -> Bool {
        if isTuned || countdownStart != nil {
            // Let go when the note moves away for two readings, a little past the tolerance.
            driftFrames = raw > tolerance * 1.6 ? driftFrames + 1 : 0
            if driftFrames >= 2 {
                releaseLock()
                cents = place
                return false
            }
        }
        if isTuned {
            cents = place
        } else if let start = countdownStart {
            // The needle sticks to the middle.
            cents = 0
            if now - start >= lockDelay {
                isTuned = true
                countdownStart = nil
                holdUntil = now + Self.lockHold
                locked = next
                frequency = next.frequency
                driftFrames = 0
                return true
            }
        } else if abs(place) <= tolerance && raw <= tolerance {
            countdownStart = now
            driftFrames = 0
            cents = 0
        } else {
            cents = place
        }
        return false
    }

    private mutating func releaseLock() {
        isTuned = false
        countdownStart = nil
        holdUntil = nil
        locked = nil
        farFrames = 0
        driftFrames = 0
    }

    private mutating func endNote() {
        isHearing = false
        frequency = 0
        cents = 0
        releaseLock()
        recent.removeAll()
        onset = nil
        smoothed = nil
        outliers = 0
        pending = nil
        pendingFrames = 0
        unclearFrames = 0
        lastLevel = 0
        attackFrames = 0
    }
}

/// Moves the needle to the last reading, frame by frame: a critically damped spring, exact, so steady
/// at any frame rate.
public struct TunerNeedleSpring: Sendable {
    public private(set) var position = 0.0
    private var velocity = 0.0
    private var last: TimeInterval?

    public init() {}

    /// At rest: nothing left to draw.
    public func isAtRest(at target: Double) -> Bool {
        abs(velocity) < 0.001 && abs(position - target) < 0.0005
    }

    public mutating func move(to target: Double, response: Double, at now: TimeInterval) -> Double {
        defer { last = now }
        guard let last else { return position }
        let dt = min(now - last, 0.25)
        guard dt > 0 else { return position }
        let omega = 2 * Double.pi / max(response, 0.05)
        let offset = position - target
        let c = velocity + omega * offset
        let decay = exp(-omega * dt)
        position = target + (offset + c * dt) * decay
        velocity = (velocity - omega * c * dt) * decay
        return position
    }
}
