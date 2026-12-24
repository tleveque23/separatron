import Foundation

/// A song link pasted in File > Import from YouTube.
public enum MediaLink {
    private static let hosts: Set<String> = ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be", "www.youtu.be"]

    /// The link of one YouTube or YouTube Music song, without its playlist,
    /// or nil when the text isn't one. Works without "https://" too.
    public static func youTube(_ text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        if !text.lowercased().hasPrefix("http://"), !text.lowercased().hasPrefix("https://") { text = "https://" + text }
        guard let parts = URLComponents(string: text), let host = parts.host?.lowercased(), hosts.contains(host) else { return nil }
        let path = parts.path.split(separator: "/").map(String.init)
        let id: String?
        if host.hasSuffix("youtu.be") {
            id = path.first
        } else if path.first == "watch" {
            id = parts.queryItems?.first { $0.name == "v" }?.value
        } else if path.count >= 2, ["shorts", "embed", "live", "v"].contains(path[0]) {
            id = path[1]
        } else {
            id = nil
        }
        guard let id, isVideoID(id) else { return nil }
        let site = host == "music.youtube.com" ? "music.youtube.com" : "www.youtube.com"
        return URL(string: "https://\(site)/watch?v=\(id)")
    }

    /// True when the text is a YouTube link to a whole playlist or album, with no song in it.
    public static func isPlaylistOnly(_ text: String) -> Bool {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.lowercased().hasPrefix("http://"), !text.lowercased().hasPrefix("https://") { text = "https://" + text }
        guard youTube(text) == nil, let parts = URLComponents(string: text),
              let host = parts.host?.lowercased(), hosts.contains(host) else { return false }
        return parts.queryItems?.contains { $0.name == "list" } == true || parts.path.hasPrefix("/browse")
    }

    private static func isVideoID(_ id: String) -> Bool {
        id.count == 11 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }
}

/// The browser whose YouTube session the download uses (yt-dlp's
/// --cookies-from-browser), for Premium quality and songs that need an account.
public enum CookieBrowser: String, CaseIterable, Identifiable, Sendable, Codable {
    case none, safari, chrome, firefox, edge, brave, chromium

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: String(localized: "No Account")
        case .safari: "Safari"
        case .chrome: "Chrome"
        case .firefox: "Firefox"
        case .edge: "Edge"
        case .brave: "Brave"
        case .chromium: "Chromium"
        }
    }

    /// The name yt-dlp knows, or nil for no account.
    public var ytDLPName: String? { self == .none ? nil : rawValue }
}

/// What the app sends to `separatron_download.py` (as JSON on stdin).
public struct DownloadJob: Codable, Sendable, Equatable {
    public var url: String
    public var outputDir: String
    public var cookiesFromBrowser: String?

    public init(url: URL, outputDir: URL, browser: CookieBrowser) {
        self.url = url.absoluteString
        self.outputDir = outputDir.path
        cookiesFromBrowser = browser.ytDLPName
    }
}

/// Why a download failed, as the worker classes yt-dlp's message.
public enum DownloadFailure: String, Sendable, Equatable {
    case invalid, unavailable, login, cookies, network, outdated, other

    /// What to tell people, before yt-dlp's own words.
    public var explanation: String {
        switch self {
        case .invalid: String(localized: "This link isn’t a YouTube song.")
        case .unavailable: String(localized: "This song isn’t available: it may be private, removed, or blocked in your country.")
        case .login: String(localized: "YouTube asks to sign in for this song. In Settings > Engine, choose the browser where you’re signed in to YouTube.")
        case .cookies: String(localized: "Separatron couldn’t read the YouTube session of the browser chosen in Settings > Engine. Quit that browser and try again, or choose another one.")
        case .network: String(localized: "YouTube can’t be reached. Check your internet connection.")
        case .outdated: String(localized: "YouTube changed something the downloader doesn’t know yet. Update it in Settings > Engine, or try again later.")
        case .other: String(localized: "The download failed.")
        }
    }

    /// Said after a download that went on without the account.
    public static var withoutAccount: String {
        String(localized: "Downloaded without your YouTube account: the session of the browser chosen in Settings > Engine couldn’t be read. With Safari, give Separatron Full Disk Access in System Settings > Privacy & Security.")
    }

    /// True when a newer yt-dlp may fix it: the download is tried again once after an update.
    public var mayBeFixedByUpdate: Bool { self == .outdated || self == .other }
}

/// One line `separatron_download.py` prints on stdout.
public enum DownloadEvent: Equatable, Sendable {
    case info(title: String, artist: String, duration: Double)
    /// 0...1 of the file downloaded.
    case progress(Double)
    /// Something to tell once the song is in: `.cookies` when the browser's session couldn't be
    /// read and the song was downloaded without the account.
    case notice(DownloadFailure, message: String)
    /// The stream is being decoded into a FLAC file.
    case converting
    case done(path: String)
    case failed(DownloadFailure, message: String)

    private struct Line: Decodable {
        var event: String
        var title: String?
        var artist: String?
        var duration: Double?
        var fraction: Double?
        var path: String?
        var code: String?
        var message: String?
    }

    /// Parses one stdout line. Returns nil for anything that is not an event.
    public init?(line: String) {
        guard line.hasPrefix("{"), let data = line.data(using: .utf8),
              let raw = try? JSONDecoder().decode(Line.self, from: data) else { return nil }
        switch raw.event {
        case "info":
            self = .info(title: raw.title ?? "", artist: raw.artist ?? "", duration: raw.duration ?? 0)
        case "progress":
            guard let fraction = raw.fraction else { return nil }
            self = .progress(min(max(fraction, 0), 1))
        case "notice":
            self = .notice(raw.code.flatMap(DownloadFailure.init(rawValue:)) ?? .other, message: raw.message ?? "")
        case "converting":
            self = .converting
        case "done":
            guard let path = raw.path else { return nil }
            self = .done(path: path)
        case "error":
            self = .failed(raw.code.flatMap(DownloadFailure.init(rawValue:)) ?? .other, message: raw.message ?? "")
        default:
            return nil
        }
    }
}

/// When the downloader is updated: at most once a day, before a download.
public enum DownloaderUpdates {
    public static let interval: TimeInterval = 24 * 60 * 60

    public static func isDue(lastUpdate: Date?, now: Date = .now) -> Bool {
        guard let lastUpdate else { return true }
        return now.timeIntervalSince(lastUpdate) >= interval || lastUpdate > now
    }
}
