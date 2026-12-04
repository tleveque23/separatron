import Foundation

/// One model run: it reads the mix (input nil) or a track made by an
/// earlier step, and writes the listed tracks.
public struct SeparationStep: Equatable, Sendable {
    public let input: StemKind?
    /// File name of the model for audio-separator.
    /// Checked against `audio-separator --list_models` in the engine phase.
    public let model: String
    public let outputs: [StemKind]

    public init(input: StemKind?, model: String, outputs: [StemKind]) {
        self.input = input
        self.model = model
        self.outputs = outputs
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
        let instruments: [StemKind] = [.drums, .bass, .guitar, .piano, .other]
        switch self {
        case .fast:
            return [SeparationStep(input: nil, model: Self.demucs6, outputs: [.vocals] + instruments)]
        case .standard:
            return [
                SeparationStep(input: nil, model: Self.roformerVocals, outputs: [.vocals, .instrumental]),
                SeparationStep(input: .instrumental, model: Self.demucs6, outputs: instruments),
            ]
        case .maximum:
            return [
                SeparationStep(input: nil, model: Self.roformerVocals, outputs: [.vocals, .instrumental]),
                SeparationStep(input: .vocals, model: Self.karaoke, outputs: [.leadVocals, .backingVocals]),
                SeparationStep(input: .instrumental, model: Self.demucs6, outputs: instruments),
                SeparationStep(input: .drums, model: Self.drumSep, outputs: [.kick, .snare, .toms, .hihat, .ride, .crash]),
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
