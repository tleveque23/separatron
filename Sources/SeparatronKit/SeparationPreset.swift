import Foundation

/// One model run: it reads the mix (input nil) or a track made by an
/// earlier step, and writes the listed tracks.
public struct SeparationStep: Equatable, Sendable {
    public let input: StemKind?
    /// File name of the model for audio-separator.
    /// Checked against `audio-separator --list_models` in the engine phase.
    public let model: String
    /// Model stem name, lowercased, to the track it becomes. Stems not
    /// listed are dropped (like the vocals HTDemucs finds in an instrumental).
    public let modelStems: [String: StemKind]
    /// What the step does, for the progress label.
    public let label: String

    public var outputs: [StemKind] { Array(Set(modelStems.values)).sorted { $0.sortIndex < $1.sortIndex } }

    public init(input: StemKind?, model: String, modelStems: [String: StemKind], label: String) {
        self.input = input
        self.model = model
        self.modelStems = modelStems
        self.label = label
    }
}

/// How hard to work on a song: more steps give more tracks and take longer.
public enum SeparationPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case fast, standard, maximum

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fast: String(localized: "Fast")
        case .standard: String(localized: "Standard")
        case .maximum: String(localized: "Maximum")
        }
    }

    public var summary: String {
        switch self {
        case .fast: String(localized: "6 tracks with HTDemucs. Under a minute.")
        case .standard: String(localized: "6 tracks, with better vocals from RoFormer.")
        case .maximum: String(localized: "12 tracks: lead vocals, backing vocals, and drums in detail.")
        }
    }

    static let roformerVocals = "model_bs_roformer_ep_317_sdr_12.9755.ckpt"
    static let karaoke = "mel_band_roformer_karaoke_aufr33_viperx_sdr_10.1956.ckpt"
    static let demucs6 = "htdemucs_6s.yaml"
    static let drumSep = "MDX23C-DrumSep-aufr33-jarredou.ckpt"

    public var steps: [SeparationStep] {
        let vocals = SeparationStep(input: nil, model: Self.roformerVocals,
                                    modelStems: ["vocals": .vocals, "instrumental": .instrumental],
                                    label: String(localized: "vocals and instrumental"))
        let instruments: [String: StemKind] = ["drums": .drums, "bass": .bass, "guitar": .guitar, "piano": .piano, "other": .other]
        switch self {
        case .fast:
            var all = instruments
            all["vocals"] = .vocals
            return [SeparationStep(input: nil, model: Self.demucs6, modelStems: all, label: String(localized: "6 tracks"))]
        case .standard:
            return [
                vocals,
                SeparationStep(input: .instrumental, model: Self.demucs6, modelStems: instruments, label: String(localized: "instruments")),
            ]
        case .maximum:
            return [
                vocals,
                SeparationStep(input: .vocals, model: Self.karaoke,
                               modelStems: ["vocals": .leadVocals, "instrumental": .backingVocals],
                               label: String(localized: "lead and backing vocals")),
                SeparationStep(input: .instrumental, model: Self.demucs6, modelStems: instruments, label: String(localized: "instruments")),
                SeparationStep(input: .drums, model: Self.drumSep,
                               modelStems: ["kick": .kick, "snare": .snare, "toms": .toms, "hh": .hihat, "ride": .ride, "crash": .crash],
                               label: String(localized: "drums in detail")),
            ]
        }
    }

    /// The tracks shown in the mixer: every output that no later step splits again.
    public var finalStems: [StemKind] {
        let split = Set(steps.compactMap(\.input))
        return steps.flatMap(\.outputs).filter { !split.contains($0) }.sorted { $0.sortIndex < $1.sortIndex }
    }
}

/// Where a song is in the separation process.
public enum SeparationState: String, Codable, Sendable {
    case notSeparated, queued, separating, separated, failed

    public var displayName: String {
        switch self {
        case .notSeparated: String(localized: "Not Separated")
        case .queued: String(localized: "Waiting")
        case .separating: String(localized: "Separating…")
        case .separated: String(localized: "state.separated", defaultValue: "Separated")
        case .failed: String(localized: "Failed")
        }
    }
}
