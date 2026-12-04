import Foundation

/// Every kind of track the separation models can produce.
/// The case order is the order of the tracks in the mixer.
public enum StemKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case vocals, leadVocals, backingVocals
    case instrumental
    case drums, kick, snare, toms, hihat, ride, crash
    case bass, guitar, piano, other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .vocals: String(localized: "Vocals")
        case .leadVocals: String(localized: "Lead Vocals")
        case .backingVocals: String(localized: "Backing Vocals")
        case .instrumental: String(localized: "Instrumental")
        case .drums: String(localized: "Drums")
        case .kick: String(localized: "Kick")
        case .snare: String(localized: "Snare")
        case .toms: String(localized: "Toms")
        case .hihat: String(localized: "Hi-Hat")
        case .ride: String(localized: "Ride")
        case .crash: String(localized: "Crash")
        case .bass: String(localized: "Bass")
        case .guitar: String(localized: "Guitar")
        case .piano: String(localized: "Piano")
        case .other: String(localized: "Other")
        }
    }

    /// SF Symbol name. The app self-test checks that each one exists.
    public var symbol: String {
        switch self {
        case .vocals, .leadVocals: "music.mic"
        case .backingVocals: "person.2"
        case .instrumental: "music.note.list"
        case .drums: "circle.grid.cross"
        case .kick: "circle.fill"
        case .snare: "circle.circle"
        case .toms: "circle.dotted"
        case .hihat: "line.3.horizontal"
        case .ride, .crash: "sparkle"
        case .bass: "waveform.path"
        case .guitar: "guitars"
        case .piano: "pianokeys"
        case .other: "ellipsis.circle"
        }
    }

    /// A part of the drum kit. The mixer groups these under Drums.
    public var isDrumPart: Bool {
        switch self {
        case .kick, .snare, .toms, .hihat, .ride, .crash: true
        default: false
        }
    }

    /// Position in the mixer.
    public var sortIndex: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    /// File name of the track in a song's stems folder.
    public var fileName: String { "\(rawValue).flac" }
}
