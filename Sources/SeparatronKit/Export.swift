import Foundation

/// File formats for exported tracks and mixes.
public enum ExportFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case wav, flac, aac

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .wav: String(localized: "WAV 24-bit")
        case .flac: String(localized: "FLAC (lossless, smaller)")
        case .aac: String(localized: "AAC 256 kbps (for sharing)")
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
    /// An Audacity project: one track per chosen track, with the mixer's settings.
    case audacity
    /// A SoundCraft session, in a new folder with its audio.
    case soundCraft

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .tracks: String(localized: "Separate Tracks")
        case .mix: String(localized: "Current Mix")
        case .audacity: "Audacity"
        case .soundCraft: "SoundCraft"
        }
    }

    /// Whether the person chooses the tracks: every kind but the mix, which takes what is heard.
    public var choosesTracks: Bool { self != .mix }
}

/// File and folder names for exports, safe for the Finder.
public enum ExportNaming {
    /// The tracks' names, each one different as a file name: a second "Solo" is "Solo 2".
    /// Two tracks can have the same name once the person renames them.
    public static func unique(_ names: [String]) -> [String] {
        names.reduce(into: []) { taken, name in taken.append(LibraryRules.uniqueName(safe(name), taken: taken)) }
    }

    /// No slashes, colons, or control characters, single spaces, at most 120 characters.
    public static func safe(_ text: String) -> String {
        let cleaned = text.unicodeScalars.map { scalar -> String in
            if CharacterSet.controlCharacters.contains(scalar) || scalar == "/" || scalar == ":" { return " " }
            return String(scalar)
        }.joined()
        let words = cleaned.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let trimmed = words.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return trimmed.isEmpty ? String(localized: "Untitled") : String(trimmed.prefix(120))
    }

    /// "Hotel California - Bass.wav"
    public static func trackFile(song: String, track: String, format: ExportFormat) -> String {
        "\(safe(song)) - \(safe(track)).\(format.fileExtension)"
    }

    /// "Hotel California (mix).wav"
    public static func mixFile(song: String, format: ExportFormat) -> String {
        String(localized: "\(safe(song)) (mix)") + ".\(format.fileExtension)"
    }

    /// "Hotel California.aup3", an Audacity project or a SoundCraft session.
    public static func projectFile(song: String, extension ext: String) -> String {
        "\(safe(song)).\(ext)"
    }

    /// "Bass.wav", a track's file in a SoundCraft session.
    public static func sessionTrackFile(track: String) -> String {
        "\(safe(track)).wav"
    }

    /// "Hotel California - tracks"
    public static func folder(song: String) -> String {
        String(localized: "\(safe(song)) - tracks")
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
