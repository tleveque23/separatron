import AppKit
import AVFoundation
import SeparatronKit

/// What the app reads from an audio file when it is imported.
nonisolated struct AudioFileInfo: Sendable {
    var duration: Double
    var title: String?
    var artist: String?
}

/// File work for the library, off the main thread.
nonisolated enum LibraryFiles {
    enum Failure: Error {
        case unreadable
    }

    /// The audio files among `urls`. Folders are searched, hidden files skipped.
    static func audioFiles(in urls: [URL]) -> [URL] {
        urls.flatMap { url -> [URL] in
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else { return [] }
            guard isFolder.boolValue else { return [url] }
            let items = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants])
            return (items?.allObjects as? [URL] ?? []).filter(LibraryRules.isAudioFile).sorted { $0.path < $1.path }
        }
    }

    /// Copies a file into the library, making the folders it needs.
    @concurrent
    static func copy(_ source: URL, to destination: URL) async throws {
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: source, to: destination)
    }

    /// Length, title, and artist. Throws when the file is not playable audio.
    @concurrent
    static func info(for url: URL) async throws -> AudioFileInfo {
        let asset = AVURLAsset(url: url)
        let (duration, playable, metadata) = try await asset.load(.duration, .isPlayable, .commonMetadata)
        let seconds = duration.seconds
        guard playable, seconds.isFinite, seconds > 0 else { throw Failure.unreadable }
        var info = AudioFileInfo(duration: seconds)
        for item in metadata {
            let value = try? await item.load(.stringValue)
            let text = value?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let text, !text.isEmpty else { continue }
            if item.commonKey == .commonKeyTitle { info.title = text }
            if item.commonKey == .commonKeyArtist { info.artist = text }
        }
        return info
    }

    /// Removes a song folder. It goes to the Trash, so it can be put back,
    /// except in test runs (APP_STORE), which delete it for good.
    static func discard(_ folder: URL) {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        if Store.isOverridden {
            try? FileManager.default.removeItem(at: folder)
        } else if (try? FileManager.default.trashItem(at: folder, resultingItemURL: nil)) == nil {
            try? FileManager.default.removeItem(at: folder)
        }
    }
}
