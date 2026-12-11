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

    /// Artists of the library that match what is typed, for the artist field's
    /// suggestions. One entry per name (case and accents ignored). Names with a
    /// word starting with the text come first, then names that contain it.
    /// Nothing while the field is empty or already holds the exact name.
    public static func artistSuggestions(for typed: String, among artists: [String], limit: Int = 8) -> [String] {
        let text = cleanText(typed)
        guard !text.isEmpty else { return [] }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        func key(_ name: String) -> String { name.folding(options: options, locale: nil) }
        var seen = Set<String>()
        var starts: [String] = []
        var contains: [String] = []
        for name in artists.map(cleanText) where !name.isEmpty && seen.insert(key(name)).inserted {
            if key(name) == key(text) { return [] }
            let words = name.split(whereSeparator: \.isWhitespace)
            if words.contains(where: { $0.range(of: text, options: options.union(.anchored)) != nil })
                || name.range(of: text, options: options.union(.anchored)) != nil {
                starts.append(name)
            } else if name.range(of: text, options: options) != nil {
                contains.append(name)
            }
        }
        let order: (String, String) -> Bool = { $0.localizedStandardCompare($1) == .orderedAscending }
        return Array((starts.sorted(by: order) + contains.sorted(by: order)).prefix(limit))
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
///   <root>/songs/<uuid>/chords.json
///   <root>/songs/<uuid>/lyrics.json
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
    /// The chords found in the song, as [ChordSpan] JSON.
    public var chords: URL { url.appending(path: "chords.json") }
    /// The lyrics, timed word by word, as LyricsFile JSON.
    public var lyrics: URL { url.appending(path: "lyrics.json") }
    /// The beats found in the song, as a BeatsFile.
    public var beats: URL { url.appending(path: "beats.json") }
    /// The chords and lyrics as found, kept at the first edit for Revert to Original.
    public var chordsOriginal: URL { url.appending(path: "chords.original.json") }
    public var lyricsOriginal: URL { url.appending(path: "lyrics.original.json") }

    public func stem(_ kind: StemKind) -> URL { stems.appending(path: kind.fileName) }
    public func peaks(_ kind: StemKind) -> URL { peaks.appending(path: "\(kind.rawValue).bin") }
}

/// A release of the app on GitHub: its tag ("v0.5.2") and its page, where it is downloaded.
public struct AppRelease: Decodable, Equatable, Sendable {
    public let tag: String
    public let page: URL

    enum CodingKeys: String, CodingKey {
        case tag = "tag_name"
        case page = "html_url"
    }

    public init(tag: String, page: URL) {
        self.tag = tag
        self.page = page
    }
}

/// When Help > What's New opens by itself: at the first launch of a version newer than the one last
/// seen. Someone who never saw it (before this window existed) but has songs used an older version;
/// a new install, without songs, has nothing to compare.
public enum WhatsNewRules {
    public static func showsAtLaunch(lastSeen: String?, installed: String, hasSongs: Bool) -> Bool {
        guard let lastSeen else { return hasSongs }
        return UpdateRules.isNewer(installed, than: lastSeen)
    }
}

/// Whether a newer version of the app is out.
public enum UpdateRules {
    /// The app's repository on GitHub.
    public static let repository = "tleveque23/separatron"

    /// GitHub's answer for the latest release.
    public static var latestReleaseURL: URL {
        URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    }

    /// The numbers of a version or a tag: "v0.5.2" and "0.5.2" are [0, 5, 2]. Nil when it isn't one.
    public static func version(_ text: String) -> [Int]? {
        var text = text.trimmingCharacters(in: .whitespaces)
        if text.first == "v" || text.first == "V" { text.removeFirst() }
        // A pre-release ("0.6-beta") counts as its numbers.
        guard let numbers = text.split(whereSeparator: { $0 == "-" || $0 == "+" }).first else { return nil }
        let parts = numbers.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        return parts.compactMap { $0 }
    }

    /// True when the release `tag` is newer than the `installed` version. 0.5 and 0.5.0 are the same.
    public static func isNewer(_ tag: String, than installed: String) -> Bool {
        guard var tag = version(tag), var installed = version(installed) else { return false }
        let length = max(tag.count, installed.count)
        tag += Array(repeating: 0, count: length - tag.count)
        installed += Array(repeating: 0, count: length - installed.count)
        return installed.lexicographicallyPrecedes(tag)
    }

    /// A release worth telling about: newer than the app, and its page on GitHub.
    public static func newer(_ release: AppRelease, than installed: String) -> Bool {
        release.page.host() == "github.com" && isNewer(release.tag, than: installed)
    }
}
