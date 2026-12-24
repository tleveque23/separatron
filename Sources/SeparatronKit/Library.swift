import Foundation

/// Rules for the song library: titles, accepted files, and where files live.
public enum LibraryRules {
    /// Audio files the app imports.
    public static let audioExtensions: Set<String> = ["mp3", "wav", "aif", "aiff", "m4a", "flac", "caf"]

    public static func isAudioFile(_ url: URL) -> Bool {
        audioExtensions.contains(url.pathExtension.lowercased())
    }

    /// Title from a file name: no extension, no CD track number in front, underscores as spaces,
    /// single spaces. "01_My  Song.mp3" gives "My Song". Empty gives "Untitled".
    public static func title(fromFileName name: String) -> String {
        let base = withoutTrackNumber((name as NSString).deletingPathExtension)
        return cleanTitle(base.replacingOccurrences(of: "_", with: " "))
    }

    /// The name without the track number a CD rip puts in front: "01 Song", "01 - Song", "1. Song",
    /// "03_Song", "12 Song", and the disc's number too, "1-02 Song". A number that belongs to the
    /// title stays: one digit and a space ("7 Seconds"), four digits ("1979"), a number in a number
    /// ("2-4-6-8 Motorway", "1.5 Miles"), and a name that is only a number.
    public static func withoutTrackNumber(_ name: String) -> String {
        let separators: Set<Character> = [" ", ".", "_", "-", ")"]
        var rest = Substring(name.drop { $0.isWhitespace })
        // The disc's number: one digit and a dash right before the track's number.
        if rest.count > 2, rest.first!.isASCIIDigit,
           rest.dropFirst().first == "-", rest.dropFirst(2).first!.isASCIIDigit {
            rest = rest.dropFirst(2)
        }
        let digits = rest.prefix { $0.isASCIIDigit }.count
        guard (1...3).contains(digits) else { return name }
        let afterNumber = rest.dropFirst(digits)
        let separator = afterNumber.prefix { separators.contains($0) }
        let title = afterNumber.dropFirst(separator.count)
        let marks = separator.filter { $0 != " " }
        guard !separator.isEmpty,
              digits > 1 || !marks.isEmpty,
              separator.contains(" ") || !(title.first?.isASCIIDigit ?? false),
              title.contains(where: \.isLetter)
        else { return name }
        return String(title)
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

/// What a list of songs is sorted by (View > Sort By, and the sort menu over the list).
/// Recent is always the newest first.
public enum SongSortField: String, CaseIterable, Sendable {
    case dateAdded, title, artist, duration

    /// The order a field starts in when it is chosen: the newest first, the others A to Z or
    /// the shortest first.
    public var startsAscending: Bool { self != .dateAdded }
}

/// What a song is sorted on.
public struct SongSortKey: Sendable {
    public var title: String
    public var artist: String
    public var duration: Double
    public var createdAt: Date

    public init(title: String, artist: String, duration: Double, createdAt: Date) {
        self.title = title
        self.artist = artist
        self.duration = duration
        self.createdAt = createdAt
    }
}

public enum SongSortRules {
    /// The songs in the order of `field`, ascending or not. Text is compared as people read it
    /// (case and accents ignored, "Song 2" before "Song 10"); songs without an artist come last
    /// either way; equal songs go by title, then the newest first.
    public static func sorted<T>(_ items: [T], by field: SongSortField, ascending: Bool,
                                 key: (T) -> SongSortKey) -> [T] {
        let keyed = items.map { (key($0), $0) }
        return keyed.sorted { inOrder($0.0, $1.0, by: field, ascending: ascending) }.map(\.1)
    }

    /// True when `a` comes before `b`.
    public static func inOrder(_ a: SongSortKey, _ b: SongSortKey, by field: SongSortField, ascending: Bool) -> Bool {
        func text(_ x: String, _ y: String) -> ComparisonResult { x.localizedStandardCompare(y) }
        func value<V: Comparable>(_ x: V, _ y: V) -> ComparisonResult {
            x < y ? .orderedAscending : x > y ? .orderedDescending : .orderedSame
        }
        var first: ComparisonResult
        switch field {
        case .dateAdded: first = value(a.createdAt, b.createdAt)
        case .title: first = text(a.title, b.title)
        case .duration: first = value(a.duration, b.duration)
        case .artist:
            let aEmpty = a.artist.trimmingCharacters(in: .whitespaces).isEmpty
            let bEmpty = b.artist.trimmingCharacters(in: .whitespaces).isEmpty
            if aEmpty != bEmpty { return bEmpty }
            first = text(a.artist, b.artist)
        }
        if first != .orderedSame { return (first == .orderedAscending) == ascending }
        let byTitle = text(a.title, b.title)
        if byTitle != .orderedSame { return byTitle == .orderedAscending }
        return a.createdAt > b.createdAt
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
    /// The guitar positions chosen for the song's chords, as SongGuitarChords.
    public var guitar: URL { url.appending(path: "guitar.json") }
    /// The sections the person set or changed in the chord grid, as a SectionsFile.
    public var sections: URL { url.appending(path: "sections.json") }
    /// How loud the parts of the split guitar track are (`GuitarSplit`).
    public var guitarSplit: URL { url.appending(path: "guitar-split.json") }
    /// The chords and lyrics as found, kept at the first edit for Revert to Original.
    public var chordsOriginal: URL { url.appending(path: "chords.original.json") }
    public var lyricsOriginal: URL { url.appending(path: "lyrics.original.json") }

    public func stem(_ kind: StemKind) -> URL { stems.appending(path: kind.fileName) }
    public func peaks(_ kind: StemKind) -> URL { peaks.appending(path: "\(kind.rawValue).bin") }
}

/// One version's release notes shown in the update dialog.
public struct ReleaseNote: Equatable, Sendable, Identifiable {
    public var id: String { version }
    public let version: String
    public let body: String

    public init(version: String, body: String) {
        self.version = version
        self.body = body
    }
}

/// A release of the app on GitHub: its tag ("v0.5.2"), its page, and its release notes.
public struct AppRelease: Decodable, Equatable, Sendable, Identifiable {
    public var id: String { tag }
    public let tag: String
    public let page: URL
    public let body: String
    public let draft: Bool
    public let prerelease: Bool
    /// Combined notes to show in the update dialog (newest first; for a patch release like 1.5.1,
    /// includes 1.5.1 and the earlier releases in the same 1.5.x series down to 1.5.0).
    public var notes: [ReleaseNote]

    public var versionString: String {
        String(tag.drop { $0 == "v" || $0 == "V" })
    }

    enum CodingKeys: String, CodingKey {
        case tag = "tag_name"
        case page = "html_url"
        case body
        case draft
        case prerelease
    }

    public init(tag: String, page: URL, body: String = "", draft: Bool = false, prerelease: Bool = false, notes: [ReleaseNote] = []) {
        self.tag = tag
        self.page = page
        self.body = body
        self.draft = draft
        self.prerelease = prerelease
        self.notes = notes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tag = try container.decode(String.self, forKey: .tag)
        page = try container.decode(URL.self, forKey: .page)
        body = (try? container.decodeIfPresent(String.self, forKey: .body)) ?? ""
        draft = (try? container.decodeIfPresent(Bool.self, forKey: .draft)) ?? false
        prerelease = (try? container.decodeIfPresent(Bool.self, forKey: .prerelease)) ?? false
        notes = []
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

    /// GitHub's recent releases, newest first, so a patch release can also show the earlier notes in its x.y series.
    public static var releasesURL: URL {
        URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=10")!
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
        release.page.scheme == "https" && release.page.host() == "github.com" && isNewer(release.tag, than: installed)
    }

    /// Keeps the "What's New" part of a GitHub release body, stopping before install tables or known limits.
    /// A body in two languages has the English first, then a line `---`, then the French.
    public static func extractNotes(from body: String, french: Bool = false) -> String {
        let stopPrefixes = ["## install", "## installer", "## download", "## télécharger", "## known", "## limites"]
        var kept: [String] = []
        var lines = body.components(separatedBy: .newlines)[...]
        if let middle = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
            lines = french ? lines[(middle + 1)...] : lines[..<middle]
        }
        for raw in lines {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            let lower = trimmed.lowercased()
            if stopPrefixes.contains(where: { lower.hasPrefix($0) }) { break }
            kept.append(raw)
        }
        return kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// True when a heading of the notes names this version ("## New in 1.5.0").
    static func hasHeading(_ notes: String, for version: String) -> Bool {
        notes.split(whereSeparator: \.isNewline).contains { line in
            line.hasPrefix("#") && line.split(separator: " ").contains { $0 == version }
        }
    }

    /// Picks the latest published release newer than `installed` and attaches its release notes.
    /// For a patch/minor update (e.g. 1.5.1), includes the notes of that version followed by the earlier
    /// releases in the same major.minor series (e.g. 1.5.0), newest first.
    public static func update(from releases: [AppRelease], installed: String, french: Bool = false) -> AppRelease? {
        let published = releases.filter { !$0.draft && !$0.prerelease && $0.page.scheme == "https" && $0.page.host() == "github.com" }
        let sorted = published.compactMap { release -> (AppRelease, [Int])? in
            guard let v = version(release.tag) else { return nil }
            return (release, v)
        }.sorted { lhs, rhs in
            let len = max(lhs.1.count, rhs.1.count)
            let a = lhs.1 + Array(repeating: 0, count: len - lhs.1.count)
            let b = rhs.1 + Array(repeating: 0, count: len - rhs.1.count)
            return b.lexicographicallyPrecedes(a)
        }
        guard let (latest, latestVer) = sorted.first, isNewer(latest.tag, than: installed) else { return nil }
        let padded = latestVer + Array(repeating: 0, count: max(0, 3 - latestVer.count))
        let isPatch = padded[2] > 0
        var notes: [ReleaseNote] = []
        for (release, ver) in sorted {
            let v = ver + Array(repeating: 0, count: max(0, 3 - ver.count))
            let include = release.tag == latest.tag
                || (isPatch && v[0] == padded[0] && v[1] == padded[1] && v[2] < padded[2])
            guard include else { continue }
            // Notes that already have the earlier versions, each under its heading: not twice.
            if notes.contains(where: { hasHeading($0.body, for: release.versionString) }) { continue }
            let text = extractNotes(from: release.body, french: french)
            if !text.isEmpty {
                notes.append(ReleaseNote(version: release.versionString, body: text))
            }
        }
        var result = latest
        result.notes = notes
        return result
    }
}

private extension Character {
    /// 0 to 9 only, not the other scripts' digits.
    var isASCIIDigit: Bool { isASCII && isNumber }
}
