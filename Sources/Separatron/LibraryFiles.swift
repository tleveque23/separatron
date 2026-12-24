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
        for item in metadata where item.commonKey == .commonKeyTitle || item.commonKey == .commonKeyArtist {
            let value = try? await item.load(.stringValue)
            let text = value?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let text, !text.isEmpty else { continue }
            if item.commonKey == .commonKeyTitle { info.title = text }
            if item.commonKey == .commonKeyArtist { info.artist = text }
        }
        return info
    }

    /// Removes a song folder and returns where it went, for undo. It goes to
    /// the Trash. Test runs (APP_STORE) move it to a `.trash` folder next to
    /// the library instead, so they never touch the real Trash.
    @discardableResult
    static func discard(_ folder: URL) -> URL? {
        guard FileManager.default.fileExists(atPath: folder.path) else { return nil }
        if Store.isOverridden {
            let bin = Store.libraryRoot.deletingLastPathComponent().appending(path: Store.libraryRoot.lastPathComponent + ".trash")
            try? FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            let target = bin.appending(path: folder.lastPathComponent)
            try? FileManager.default.removeItem(at: target)
            if (try? FileManager.default.moveItem(at: folder, to: target)) != nil { return target }
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
        var trashed: NSURL?
        if (try? FileManager.default.trashItem(at: folder, resultingItemURL: &trashed)) != nil { return trashed as URL? }
        try? FileManager.default.removeItem(at: folder)
        return nil
    }
}
