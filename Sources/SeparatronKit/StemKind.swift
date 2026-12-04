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
        case .vocals: "Voix"
        case .leadVocals: "Voix principale"
        case .backingVocals: "Chœurs"
        case .instrumental: "Instrumental"
        case .drums: "Batterie"
        case .kick: "Grosse caisse"
        case .snare: "Caisse claire"
        case .toms: "Toms"
        case .hihat: "Charleston"
        case .ride: "Ride"
        case .crash: "Crash"
        case .bass: "Basse"
        case .guitar: "Guitare"
        case .piano: "Piano"
        case .other: "Autres"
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

    /// Position in the mixer.
    public var sortIndex: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    /// File name of the track in a song's stems folder.
    public var fileName: String { "\(rawValue).flac" }
}
