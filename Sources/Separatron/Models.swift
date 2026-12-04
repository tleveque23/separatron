import AppKit
import SwiftData
import UniformTypeIdentifiers
import SeparatronKit

/// A song in the library. Its files live in `SongFolder(root: Store.libraryRoot, id: uuid)`.
@Model
final class Song {
    /// A stable id for the song folder, links, and the agent CLI.
    var uuid: UUID = UUID()
    var title: String
    var artist: String = ""
    var notes: String = ""
    var createdAt: Date = Date.now
    /// Name of the file the person imported, kept for display.
    var sourceFileName: String = ""
    /// Extension of `original.<ext>` in the song folder.
    var sourceExtension: String = ""
    /// Length in seconds.
    var duration: Double = 0
    var stateRaw: String = SeparationState.notSeparated.rawValue
    var presetRaw: String?
    var lastError: String?
    var processingSeconds: Double?
    @Relationship(deleteRule: .cascade, inverse: \Stem.song) var stems: [Stem] = []

    init(title: String) {
        self.title = title
    }

    var state: SeparationState {
        get { SeparationState(rawValue: stateRaw) ?? .notSeparated }
        set { stateRaw = newValue.rawValue }
    }

    var preset: SeparationPreset? {
        get { presetRaw.flatMap(SeparationPreset.init(rawValue:)) }
        set { presetRaw = newValue?.rawValue }
    }

    var folder: SongFolder { SongFolder(root: Store.libraryRoot, id: uuid) }

    /// Tracks in mixer order.
    var orderedStems: [Stem] {
        stems.sorted { ($0.kind?.sortIndex ?? .max) < ($1.kind?.sortIndex ?? .max) }
    }
}

/// One separated track of a song, with its mixer settings.
@Model
final class Stem {
    var kindRaw: String
    /// 0...1
    var volume: Double = 1
    /// -1 (left) ... 1 (right)
    var pan: Double = 0
    var isMuted: Bool = false
    var isSoloed: Bool = false
    var song: Song?

    init(kind: StemKind) {
        kindRaw = kind.rawValue
    }

    var kind: StemKind? { StemKind(rawValue: kindRaw) }
    var title: String { kind?.displayName ?? kindRaw }
}

/// The library filters at the top of the sidebar. Snapshot mode walks through every case.
enum SidebarItem: String, CaseIterable, Identifiable {
    case all, recent, separated

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "Tous"
        case .recent: "Récents"
        case .separated: "Séparés"
        }
    }

    var symbol: String {
        switch self {
        case .all: "music.note.list"
        case .recent: "clock"
        case .separated: "square.3.layers.3d"
        }
    }

    func includes(_ song: Song, now: Date = .now) -> Bool {
        switch self {
        case .all: true
        case .recent: song.createdAt > now.addingTimeInterval(-7 * 24 * 3_600)
        case .separated: song.state == .separated
        }
    }
}

/// App-wide state that menus, toolbars, and views share.
@Observable
final class AppModel {
    let container: ModelContainer
    var sidebar: SidebarItem? = .all
    var selection: PersistentIdentifier?
    var searchText = ""
    var showInspector = false
    /// The song whose title is being edited in the list.
    var renaming: PersistentIdentifier?
    /// The song waiting for the person to confirm its deletion.
    var pendingDeletion: Song?
    /// Number of files still being copied in.
    var importsInProgress = 0
    /// Names of the files the last import could not read.
    var importFailures: [String] = []
    /// Settings reopens on the last tab. Test and snapshot runs leave it alone.
    var settingsTab: SettingsTab = SettingsTab(rawValue: UserDefaults.standard.string(forKey: "settings.tab") ?? "") ?? .general {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(settingsTab.rawValue, forKey: "settings.tab") } }
    }

    let engine: EngineRuntime
    let separation: SeparationQueue
    let player = MultitrackPlayer()
    let peaks = PeakStore()
    /// The part of the song the waveforms show. Reset when another song loads.
    var timeline = TimelineWindow()
    /// Width of a waveform lane in points, for scroll and zoom.
    @ObservationIgnored var laneWidth: CGFloat = 600

    /// Zooms around the playhead when it is in view, else around the middle.
    func zoom(by factor: Double) {
        let duration = player.duration
        let visible = timeline.fraction(of: player.position, duration: duration)
        let anchor = (0...1).contains(visible) ? player.position : timeline.time(atFraction: 0.5, duration: duration)
        timeline.zoom(by: factor, anchor: anchor, duration: duration)
    }

    init(container: ModelContainer) {
        self.container = container
        engine = EngineRuntime()
        separation = SeparationQueue(container: container, engine: engine)
        separation.resetInterrupted()
    }

    /// The preset chosen in Settings.
    var defaultPreset: SeparationPreset {
        SeparationPreset(rawValue: UserDefaults.standard.string(forKey: "defaultPreset") ?? "") ?? .standard
    }

    private var context: ModelContext { container.mainContext }

    var selectedSong: Song? {
        guard let selection else { return nil }
        let song = context.registeredModel(for: selection) as Song?
        return song?.isDeleted == false ? song : nil
    }

    // MARK: Import

    /// Shows the open panel and imports the chosen files and folders.
    func chooseFilesToImport() {
        let panel = NSOpenPanel()
        panel.title = "Importer des morceaux"
        panel.prompt = "Importer"
        panel.allowedContentTypes = [.audio, .folder]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.begin { response in
            guard response == .OK else { return }
            let urls = panel.urls
            Task { @MainActor in _ = await self.importFiles(urls) }
        }
    }

    /// Copies audio files into the library and adds a song for each.
    /// Folders are searched. Selects the last song added.
    @discardableResult
    func importFiles(_ urls: [URL]) async -> [Song] {
        let files = LibraryFiles.audioFiles(in: urls)
        let skipped = urls.filter { !LibraryRules.isAudioFile($0) && !$0.hasDirectoryPath && !files.contains($0) }
        var failures = skipped.map(\.lastPathComponent)
        var added: [Song] = []
        importsInProgress += files.count
        defer { importsInProgress -= files.count }
        for file in files {
            let song = Song(title: LibraryRules.title(fromFileName: file.lastPathComponent))
            song.sourceFileName = file.lastPathComponent
            song.sourceExtension = file.pathExtension.lowercased()
            let destination = song.folder.original(extension: song.sourceExtension)
            do {
                try await LibraryFiles.copy(file, to: destination)
                let info = try await LibraryFiles.info(for: destination)
                song.duration = info.duration
                if let title = info.title { song.title = LibraryRules.cleanTitle(title) }
                if let artist = info.artist { song.artist = artist }
                context.insert(song)
                added.append(song)
            } catch {
                LibraryFiles.discard(song.folder.url)
                failures.append(file.lastPathComponent)
            }
        }
        try? context.save()
        if let last = added.last {
            if let page = sidebar, !page.includes(last) { sidebar = .all }
            searchText = ""
            selection = last.id
        }
        importFailures = failures
        return added
    }

    // MARK: Edit

    func rename(_ song: Song, to title: String) {
        song.title = LibraryRules.cleanTitle(title)
        renaming = nil
        try? context.save()
    }

    /// Asks first when Settings say so, then deletes.
    func requestDelete(_ song: Song) {
        let confirm = UserDefaults.standard.object(forKey: "confirmDelete") as? Bool ?? true
        if confirm { pendingDeletion = song } else { delete(song) }
    }

    /// Deletes a song, its tracks, and its folder (to the Trash). Clears the
    /// selection first, so no view reads a deleted song.
    func delete(_ song: Song) {
        separation.cancel(song)
        if player.songID == song.id { player.load(nil) }
        let folder = song.folder.url
        if selection == song.id { selection = nil }
        if renaming == song.id { renaming = nil }
        pendingDeletion = nil
        context.delete(song)
        try? context.save()
        LibraryFiles.discard(folder)
    }

    // MARK: Export

    /// The song whose export sheet is open.
    var exporting: Song?

    func canExport(_ song: Song?) -> Bool {
        guard let song else { return false }
        return song.state == .separated && !song.stems.isEmpty
    }

    /// One file per track in a new folder inside `parent`. Returns the folder.
    func exportTracks(of song: Song, kinds: [StemKind], into parent: URL, format: ExportFormat,
                      progress: @escaping @MainActor (Double) -> Void) async -> Result<URL, Error> {
        let folder = Exporter.unique(ExportNaming.folder(song: song.title), in: parent)
        let title = song.title
        let sources = kinds.map { (song.folder.stem($0), ExportNaming.trackFile(song: title, track: $0.displayName, format: format)) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (index, (source, name)) in sources.enumerated() {
                progress(Double(index) / Double(max(sources.count, 1)))
                try await Exporter.convert(source, to: folder.appending(path: name), format: format)
            }
            progress(1)
            return .success(folder)
        } catch {
            if error is CancellationError { try? FileManager.default.removeItem(at: folder) }
            return .failure(error)
        }
    }

    /// The tracks as they sound now (volume, pan, mute, solo) in one file.
    func exportMix(of song: Song, to url: URL, format: ExportFormat,
                   progress: @escaping @MainActor (Double) -> Void) async -> Result<URL, Error> {
        let anySolo = song.stems.contains(where: \.isSoloed)
        let tracks = song.orderedStems.compactMap { stem -> Exporter.MixTrack? in
            guard let kind = stem.kind else { return nil }
            let gain = MixRules.gain(volume: stem.volume, isMuted: stem.isMuted, isSoloed: stem.isSoloed, anySolo: anySolo)
            return Exporter.MixTrack(url: song.folder.stem(kind), gain: Float(gain), pan: Float(stem.pan))
        }
        do {
            try await Exporter.renderMix(tracks, to: url, format: format) { value in
                Task { @MainActor in progress(value) }
            }
            return .success(url)
        } catch {
            try? FileManager.default.removeItem(at: url)
            return .failure(error)
        }
    }

    func revealInFinder(_ song: Song) {
        let original = song.folder.original(extension: song.sourceExtension)
        let target = FileManager.default.fileExists(atPath: original.path) ? original : song.folder.url
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }
}
