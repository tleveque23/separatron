import Foundation

/// File formats for exported tracks and mixes.
public enum ExportFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case wav, flac, aac

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .wav: "WAV 24 bits"
        case .flac: "FLAC (sans perte, plus léger)"
        case .aac: "AAC 256 kb/s (pour partager)"
        }
    }

    public var fileExtension: String {
        switch self {
        case .wav: "wav"
        case .flac: "flac"
        case .aac: "m4a"
        }
    }
}

/// What to export.
public enum ExportKind: String, CaseIterable, Sendable, Identifiable {
    /// One file per chosen track, in a new folder.
    case tracks
    /// One file with the tracks as they sound in the mixer.
    case mix

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .tracks: "Pistes séparées"
        case .mix: "Mixage actuel"
        }
    }
}

/// File and folder names for exports, safe for the Finder.
public enum ExportNaming {
    /// No slashes, colons, or control characters, single spaces, at most 120 characters.
    public static func safe(_ text: String) -> String {
        let cleaned = text.unicodeScalars.map { scalar -> String in
            if CharacterSet.controlCharacters.contains(scalar) || scalar == "/" || scalar == ":" { return " " }
            return String(scalar)
        }.joined()
        let words = cleaned.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let trimmed = words.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return trimmed.isEmpty ? "Sans titre" : String(trimmed.prefix(120))
    }

    /// "Hotel California - Basse.wav"
    public static func trackFile(song: String, track: String, format: ExportFormat) -> String {
        "\(safe(song)) - \(safe(track)).\(format.fileExtension)"
    }

    /// "Hotel California (mixage).wav"
    public static func mixFile(song: String, format: ExportFormat) -> String {
        "\(safe(song)) (mixage).\(format.fileExtension)"
    }

    /// "Hotel California - pistes"
    public static func folder(song: String) -> String {
        "\(safe(song)) - pistes"
    }
}

extension SeparationPreset {
    /// The model files the preset needs.
    public var modelFiles: [String] {
        var seen: [String] = []
        for step in steps where !seen.contains(step.model) { seen.append(step.model) }
        return seen
    }

    /// Approximate download size of each model, in bytes.
    public static let modelSizes: [String: Int64] = [
        roformerVocals: 640_000_000,
        karaoke: 913_000_000,
        demucs6: 55_000_000,
        drumSep: 438_000_000,
    ]

    /// Bytes still to download before the first separation, given the model files on disk.
    public func downloadSize(present: Set<String>) -> Int64 {
        modelFiles.filter { !present.contains($0) }.reduce(0) { $0 + (Self.modelSizes[$1] ?? 0) }
    }
}
