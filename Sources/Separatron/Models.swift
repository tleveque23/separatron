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
    /// No longer used: the app has no solo. Kept so existing libraries open unchanged.
    var isSoloed: Bool = false
    var song: Song?

    init(kind: StemKind) {
        kindRaw = kind.rawValue
    }

    var kind: StemKind? { StemKind(rawValue: kindRaw) }
    var title: String { kind?.displayName ?? kindRaw }
}

/// A deleted song's fields, kept so Edit > Undo can put it back.
struct DeletedSong {
    struct Track {
        let kindRaw: String
        let volume: Double
        let pan: Double
        let isMuted: Bool
    }

    let uuid: UUID
    let title: String
    let artist: String
    let notes: String
    let createdAt: Date
    let sourceFileName: String
    let sourceExtension: String
    let duration: Double
    let stateRaw: String
    let presetRaw: String?
    let lastError: String?
    let processingSeconds: Double?
    let tracks: [Track]

    init(_ song: Song) {
        uuid = song.uuid
        title = song.title
        artist = song.artist
        notes = song.notes
        createdAt = song.createdAt
        sourceFileName = song.sourceFileName
        sourceExtension = song.sourceExtension
        duration = song.duration
        // A separation stopped by the deletion comes back as not separated.
        let state = song.state
        stateRaw = (state == .queued || state == .separating ? SeparationState.notSeparated : state).rawValue
        presetRaw = song.presetRaw
        lastError = song.lastError
        processingSeconds = song.processingSeconds
        tracks = song.stems.map { Track(kindRaw: $0.kindRaw, volume: $0.volume, pan: $0.pan, isMuted: $0.isMuted) }
    }

    func makeSong() -> Song {
        let song = Song(title: title)
        song.uuid = uuid
        song.artist = artist
        song.notes = notes
        song.createdAt = createdAt
        song.sourceFileName = sourceFileName
        song.sourceExtension = sourceExtension
        song.duration = duration
        song.stateRaw = stateRaw
        song.presetRaw = presetRaw
        song.lastError = lastError
        song.processingSeconds = processingSeconds
        return song
    }

    func makeStems() -> [Stem] {
        tracks.compactMap { track in
            guard let kind = StemKind(rawValue: track.kindRaw) else { return nil }
            let stem = Stem(kind: kind)
            stem.volume = track.volume
            stem.pan = track.pan
            stem.isMuted = track.isMuted
            return stem
        }
    }
}

/// The library filters at the top of the sidebar. Snapshot mode walks through every case.
enum SidebarItem: String, CaseIterable, Identifiable {
    case all, recent, separated

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .recent: String(localized: "Recent")
        case .separated: String(localized: "Separated")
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
    /// The track the Track menu and the M and S keys act on.
    var selectedStem: StemKind?
    /// The window's undo manager, for undoing a deletion.
    @ObservationIgnored weak var undoManager: UndoManager?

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

    // MARK: Tracks

    /// The selected track of the selected song, when it has tracks.
    var selectedStemRecord: Stem? {
        guard let kind = selectedStem, let song = selectedSong, song.state == .separated else { return nil }
        return song.stems.first { $0.kind == kind }
    }

    /// Selects the track above (-1) or below (+1). Starts at the first one.
    func moveStemSelection(by offset: Int) {
        guard let song = selectedSong, song.state == .separated else { return }
        let kinds = song.orderedStems.compactMap(\.kind).filter { drumsExpanded || !$0.isDrumPart }
        guard !kinds.isEmpty else { return }
        if let current = selectedStem, let index = kinds.firstIndex(of: current) {
            selectedStem = kinds[min(max(index + offset, 0), kinds.count - 1)]
        } else {
            selectedStem = offset < 0 ? kinds.last : kinds.first
        }
    }

    /// Drum parts (kick, snare...) shown under their group. Kept between launches.
    var drumsExpanded: Bool = UserDefaults.standard.object(forKey: "drums.expanded") as? Bool ?? true {
        didSet {
            if !Store.isOverridden { UserDefaults.standard.set(drumsExpanded, forKey: "drums.expanded") }
            // A hidden track can't stay chosen.
            if !drumsExpanded, selectedStem?.isDrumPart == true { selectedStem = nil }
        }
    }

    /// The drum parts of the selected song, empty when it has a single drum track.
    var drumParts: [Stem] {
        selectedSong?.orderedStems.filter { $0.kind?.isDrumPart == true } ?? []
    }

    /// Turns every drum part of the selected song on or off.
    func setDrums(on: Bool) {
        for stem in drumParts { stem.isMuted = !on }
    }

    /// Turns every track of the selected song on.
    func unmuteAll() {
        for stem in selectedSong?.stems ?? [] { stem.isMuted = false }
    }

    /// Turns every track of the selected song off.
    func muteAll() {
        for stem in selectedSong?.stems ?? [] { stem.isMuted = true }
    }

    /// True when the selected song has a track that is not muted.
    var hasUnmutedTrack: Bool {
        selectedSong?.stems.contains { !$0.isMuted } ?? false
    }

    /// True when the selected song has a track that is off.
    var hasMutedTrack: Bool {
        selectedSong?.stems.contains(where: \.isMuted) ?? false
    }

    // MARK: Import

    /// Shows the open panel and imports the chosen files and folders.
    func chooseFilesToImport() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Import Songs")
        panel.prompt = String(localized: "Import")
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
    /// selection first, so no view reads a deleted song. Edit > Undo puts it back.
    func delete(_ song: Song) {
        separation.cancel(song)
        if player.songID == song.id { player.load(nil) }
        let saved = DeletedSong(song)
        let folder = song.folder.url
        if selection == song.id { selection = nil }
        if renaming == song.id { renaming = nil }
        pendingDeletion = nil
        context.delete(song)
        try? context.save()
        let trashed = LibraryFiles.discard(folder)
        undoManager?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { model.restore(saved, from: trashed) }
        }
        undoManager?.setActionName(String(localized: "Delete “\(saved.title)”"))
    }

    /// Puts a deleted song back, with its folder from the Trash.
    func restore(_ saved: DeletedSong, from trashed: URL?) {
        let song = saved.makeSong()
        if let trashed, FileManager.default.fileExists(atPath: trashed.path) {
            try? FileManager.default.moveItem(at: trashed, to: song.folder.url)
        }
        context.insert(song)
        for stem in saved.makeStems() {
            context.insert(stem)
            stem.song = song
        }
        try? context.save()
        selection = song.id
        undoManager?.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { model.delete(song) }
        }
        undoManager?.setActionName(String(localized: "Delete “\(saved.title)”"))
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

    /// The tracks as they sound now (volume, pan, tracks on or off) in one file.
    func exportMix(of song: Song, to url: URL, format: ExportFormat,
                   progress: @escaping @MainActor (Double) -> Void) async -> Result<URL, Error> {
        let tracks = song.orderedStems.compactMap { stem -> Exporter.MixTrack? in
            guard let kind = stem.kind else { return nil }
            let gain = MixRules.gain(volume: stem.volume, isMuted: stem.isMuted)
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
