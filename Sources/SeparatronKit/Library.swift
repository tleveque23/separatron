import Foundation

/// Rules for the song library: titles, accepted files, and where files live.
public enum LibraryRules {
    /// Audio files the app imports.
    public static let audioExtensions: Set<String> = ["mp3", "wav", "aif", "aiff", "m4a", "flac", "caf"]

    public static func isAudioFile(_ url: URL) -> Bool {
        audioExtensions.contains(url.pathExtension.lowercased())
    }

    /// Title from a file name: no extension, underscores as spaces, single spaces.
    /// "01_My  Song.mp3" gives "01 My Song". Empty gives "Sans titre".
    public static func title(fromFileName name: String) -> String {
        let base = (name as NSString).deletingPathExtension.replacingOccurrences(of: "_", with: " ")
        return cleanTitle(base)
    }

    /// True when every word of the query is in the title or the artist,
    /// ignoring case and accents. An empty query matches everything.
    public static func matches(_ query: String, title: String, artist: String) -> Bool {
        let haystack = "\(title) \(artist)"
        return query.split(whereSeparator: \.isWhitespace).allSatisfy {
            haystack.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    /// An artist or other optional text: trimmed, single spaces, empty when blank.
    public static func cleanText(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// `base`, or `base 2`, `base 3`… when that name is taken.
    public static func uniqueName(_ base: String, taken: [String]) -> String {
        let used = Set(taken.map { $0.lowercased() })
        guard used.contains(base.lowercased()) else { return base }
        var number = 2
        while used.contains("\(base) \(number)".lowercased()) { number += 1 }
        return "\(base) \(number)"
    }

    /// Trims spaces, collapses inner runs, and falls back to "Untitled".
    public static func cleanTitle(_ text: String) -> String {
        let words = text.split(whereSeparator: \.isWhitespace)
        return words.isEmpty ? String(localized: "Untitled") : words.joined(separator: " ")
    }
}

/// Folder layout of one song inside the library root:
///   <root>/songs/<uuid>/original.<ext>
///   <root>/songs/<uuid>/stems/<kind>.flac
///   <root>/songs/<uuid>/peaks/<kind>.bin
public struct SongFolder: Sendable, Equatable {
    public let url: URL

    public init(root: URL, id: UUID) {
        url = root.appending(path: "songs", directoryHint: .isDirectory)
            .appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    public func original(extension ext: String) -> URL {
        url.appending(path: "original.\(ext.lowercased())")
    }

    public var stems: URL { url.appending(path: "stems", directoryHint: .isDirectory) }
    public var peaks: URL { url.appending(path: "peaks", directoryHint: .isDirectory) }

    public func stem(_ kind: StemKind) -> URL { stems.appending(path: kind.fileName) }
    public func peaks(_ kind: StemKind) -> URL { peaks.appending(path: "\(kind.rawValue).bin") }
}
