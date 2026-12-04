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
        case .fast: "Rapide"
        case .standard: "Standard"
        case .maximum: "Maximum"
        }
    }

    public var summary: String {
        switch self {
        case .fast: "6 pistes avec HTDemucs. Moins d'une minute."
        case .standard: "6 pistes, voix de meilleure qualité avec RoFormer."
        case .maximum: "12 pistes : voix principale, chœurs et batterie en détail."
        }
    }

    static let roformerVocals = "model_bs_roformer_ep_317_sdr_12.9755.ckpt"
    static let karaoke = "mel_band_roformer_karaoke_aufr33_viperx_sdr_10.1956.ckpt"
    static let demucs6 = "htdemucs_6s.yaml"
    static let drumSep = "MDX23C-DrumSep-aufr33-jarredou.ckpt"

    public var steps: [SeparationStep] {
        let vocals = SeparationStep(input: nil, model: Self.roformerVocals,
                                    modelStems: ["vocals": .vocals, "instrumental": .instrumental],
                                    label: "voix et instrumental")
        let instruments: [String: StemKind] = ["drums": .drums, "bass": .bass, "guitar": .guitar, "piano": .piano, "other": .other]
        switch self {
        case .fast:
            var all = instruments
            all["vocals"] = .vocals
            return [SeparationStep(input: nil, model: Self.demucs6, modelStems: all, label: "6 pistes")]
        case .standard:
            return [
                vocals,
                SeparationStep(input: .instrumental, model: Self.demucs6, modelStems: instruments, label: "instruments"),
            ]
        case .maximum:
            return [
                vocals,
                SeparationStep(input: .vocals, model: Self.karaoke,
                               modelStems: ["vocals": .leadVocals, "instrumental": .backingVocals],
                               label: "voix principale et chœurs"),
                SeparationStep(input: .instrumental, model: Self.demucs6, modelStems: instruments, label: "instruments"),
                SeparationStep(input: .drums, model: Self.drumSep,
                               modelStems: ["kick": .kick, "snare": .snare, "toms": .toms, "hh": .hihat, "ride": .ride, "crash": .crash],
                               label: "batterie en détail"),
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
        case .notSeparated: "Non séparé"
        case .queued: "En attente"
        case .separating: "Séparation…"
        case .separated: "Séparé"
        case .failed: "Échec"
        }
    }
}
