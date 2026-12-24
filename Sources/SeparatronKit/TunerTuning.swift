import Foundation

/// The instruments the tuner tunes.
public enum TunerInstrument: String, CaseIterable, Sendable {
    case guitar, ukulele
}

/// One string of a tuning, with the pitch it is tuned to.
public struct TunerString: Identifiable, Hashable, Sendable {
    /// 1 is the highest string, up to 6 (guitar) or 4 (ukulele).
    public let number: Int
    /// "E", "F♯", "B♭".
    public let note: String
    public let octave: Int
    /// In Hz, with A4 at 440.
    public let frequency: Double

    public var id: String { "\(number)_\(note)\(octave)" }

    init(_ number: Int, _ note: String, _ octave: Int, _ frequency: Double) {
        self.number = number
        self.note = note
        self.octave = octave
        self.frequency = frequency
    }
}

/// A tuning of the guitar or the ukulele. From FretBinder's `InstrumentTuning.swift`;
/// the Rust app has the same (`separatron-core/src/tuner_tuning.rs`).
public struct InstrumentTuning: Identifiable, Hashable, Sendable {
    /// Kept in the settings.
    public let id: String
    public let instrument: TunerInstrument
    /// In English; the app translates it.
    public let name: String
    /// The notes, lowest string first: "EADGBE". Empty when the name says them.
    public let notes: String
    /// From string 6 (or 4) to string 1.
    public let strings: [TunerString]

    init(_ id: String, _ instrument: TunerInstrument, _ name: String, _ notes: String, _ strings: [TunerString]) {
        self.id = id
        self.instrument = instrument
        self.name = name
        self.notes = notes
        self.strings = strings
    }

    /// The string whose pitch is nearest to a frequency, in cents.
    public func closestString(to frequency: Double) -> TunerString? {
        guard frequency > 20 else { return nil }
        return strings.min { abs(log2($0.frequency / frequency)) < abs(log2($1.frequency / frequency)) }
    }

    public static let standard = InstrumentTuning("guitar_standard", .guitar, "Standard", "EADGBE", [
        .init(6, "E", 2, 82.4069), .init(5, "A", 2, 110), .init(4, "D", 3, 146.8324),
        .init(3, "G", 3, 195.9977), .init(2, "B", 3, 246.9417), .init(1, "E", 4, 329.6276),
    ])

    public static let guitar: [InstrumentTuning] = [
        standard,
        .init("guitar_drop_d", .guitar, "Drop D", "DADGBE", [
            .init(6, "D", 2, 73.4162), .init(5, "A", 2, 110), .init(4, "D", 3, 146.8324),
            .init(3, "G", 3, 195.9977), .init(2, "B", 3, 246.9417), .init(1, "E", 4, 329.6276),
        ]),
        .init("guitar_double_drop_d", .guitar, "Double Drop D", "DADGBD", [
            .init(6, "D", 2, 73.4162), .init(5, "A", 2, 110), .init(4, "D", 3, 146.8324),
            .init(3, "G", 3, 195.9977), .init(2, "B", 3, 246.9417), .init(1, "D", 4, 293.6648),
        ]),
        .init("guitar_dadgad", .guitar, "DADGAD", "", [
            .init(6, "D", 2, 73.4162), .init(5, "A", 2, 110), .init(4, "D", 3, 146.8324),
            .init(3, "G", 3, 195.9977), .init(2, "A", 3, 220), .init(1, "D", 4, 293.6648),
        ]),
        .init("guitar_open_d", .guitar, "Open D", "DADF♯AD", [
            .init(6, "D", 2, 73.4162), .init(5, "A", 2, 110), .init(4, "D", 3, 146.8324),
            .init(3, "F♯", 3, 184.9972), .init(2, "A", 3, 220), .init(1, "D", 4, 293.6648),
        ]),
        .init("guitar_open_g", .guitar, "Open G", "DGDGBD", [
            .init(6, "D", 2, 73.4162), .init(5, "G", 2, 97.9989), .init(4, "D", 3, 146.8324),
            .init(3, "G", 3, 195.9977), .init(2, "B", 3, 246.9417), .init(1, "D", 4, 293.6648),
        ]),
        .init("guitar_open_e", .guitar, "Open E", "EBEG♯BE", [
            .init(6, "E", 2, 82.4069), .init(5, "B", 2, 123.4708), .init(4, "E", 3, 164.8138),
            .init(3, "G♯", 3, 207.6523), .init(2, "B", 3, 246.9417), .init(1, "E", 4, 329.6276),
        ]),
        .init("guitar_open_a", .guitar, "Open A", "EAEAC♯E", [
            .init(6, "E", 2, 82.4069), .init(5, "A", 2, 110), .init(4, "E", 3, 164.8138),
            .init(3, "A", 3, 220), .init(2, "C♯", 4, 277.1826), .init(1, "E", 4, 329.6276),
        ]),
        .init("guitar_half_step_down", .guitar, "Half Step Down", "E♭A♭D♭G♭B♭E♭", [
            .init(6, "E♭", 2, 77.7817), .init(5, "A♭", 2, 103.8262), .init(4, "D♭", 3, 138.5913),
            .init(3, "G♭", 3, 184.9972), .init(2, "B♭", 3, 233.0819), .init(1, "E♭", 4, 311.1270),
        ]),
        .init("guitar_full_step_down", .guitar, "Full Step Down", "DGCFAD", [
            .init(6, "D", 2, 73.4162), .init(5, "G", 2, 97.9989), .init(4, "C", 3, 130.8128),
            .init(3, "F", 3, 174.6141), .init(2, "A", 3, 220), .init(1, "D", 4, 293.6648),
        ]),
        .init("guitar_drop_c", .guitar, "Drop C", "CGCFAD", [
            .init(6, "C", 2, 65.4064), .init(5, "G", 2, 97.9989), .init(4, "C", 3, 130.8128),
            .init(3, "F", 3, 174.6141), .init(2, "A", 3, 220), .init(1, "D", 4, 293.6648),
        ]),
        .init("guitar_open_c", .guitar, "Open C", "CGCGCE", [
            .init(6, "C", 2, 65.4064), .init(5, "G", 2, 97.9989), .init(4, "C", 3, 130.8128),
            .init(3, "G", 3, 195.9977), .init(2, "C", 4, 261.6256), .init(1, "E", 4, 329.6276),
        ]),
    ]

    public static let ukulele: [InstrumentTuning] = [
        .init("ukulele_standard", .ukulele, "Standard (High G)", "GCEA", [
            .init(4, "G", 4, 391.9954), .init(3, "C", 4, 261.6256), .init(2, "E", 4, 329.6276), .init(1, "A", 4, 440),
        ]),
        .init("ukulele_low_g", .ukulele, "Low G", "GCEA", [
            .init(4, "G", 3, 195.9977), .init(3, "C", 4, 261.6256), .init(2, "E", 4, 329.6276), .init(1, "A", 4, 440),
        ]),
        .init("ukulele_d_tuning", .ukulele, "D Tuning (Canadian)", "ADF♯B", [
            .init(4, "A", 4, 440), .init(3, "D", 4, 293.6648), .init(2, "F♯", 4, 369.9944), .init(1, "B", 4, 493.8833),
        ]),
        .init("ukulele_baritone", .ukulele, "Baritone", "DGBE", [
            .init(4, "D", 3, 146.8324), .init(3, "G", 3, 195.9977), .init(2, "B", 3, 246.9417), .init(1, "E", 4, 329.6276),
        ]),
    ]

    public static let all = guitar + ukulele

    public static func tunings(for instrument: TunerInstrument) -> [InstrumentTuning] {
        instrument == .guitar ? guitar : ukulele
    }

    /// The tuning with this id, the guitar's standard one without it.
    public static func named(_ id: String?) -> InstrumentTuning {
        all.first { $0.id == id } ?? standard
    }
}
