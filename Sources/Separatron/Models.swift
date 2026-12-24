import AppKit
import SwiftData
import SwiftUI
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
    /// The fret the capo is on, 0 without one, below 0 for a guitar tuned lower (ChordRules.capoFrets): the chords are shown as the shapes played with it.
    var capo: Int = 0
    /// How far the song is transposed as it plays, in semitones (KeyRules.range); 0: as recorded. The chords shown follow.
    var keyShift: Int = 0
    /// The tempo the person set, in beats per minute; nil: the tempo found (beats.json).
    var bpm: Double?
    /// The names the person gave the tracks, by kind, as JSON; nil without any. With the song and not
    /// the tracks: a split or a new separation keeps them.
    var trackNamesJSON: String?
    /// The kinds of the tracks taken out of their group (Drums, Guitars), with commas between; nil without any.
    var ungroupedTracks: String?
    @Relationship(deleteRule: .cascade, inverse: \Stem.song) var stems: [Stem] = []
    /// The person's playlists this song is in.
    var playlists: [Playlist] = []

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

    /// The chords from chords.json, cleaned, as they sound. Nil without the file.
    func chords() -> [ChordSpan]? {
        ChordRules.load(from: folder.chords).map { ChordRules.clean($0) }
    }

    /// How far under the recorded chords the ones shown are: the capo, less the key change.
    var chordOffset: Int { capo - keyShift }

    /// The chords as they are shown: in the song's key, and with the capo, the shapes played.
    func shownChords() -> [ChordSpan]? {
        chords().map { ChordRules.shapes($0, capo: chordOffset) }
    }

    /// Printed under the artist: "Transposed +2 · Capo 3"; empty with neither.
    var printedDetails: String {
        var details: [String] = []
        if keyShift != 0 { details.append(String(localized: "Transposed \(KeyRules.label(keyShift))")) }
        if capo != 0 { details.append(String(localized: "Capo \(capo)")) }
        return details.joined(separator: " · ")
    }

    /// The beats found in the song, nil until they are.
    func beatsFound() -> BeatsFile? {
        TempoRules.load(from: folder.beats)
    }

    /// Tracks in mixer order.
    var orderedStems: [Stem] {
        stems.sorted { ($0.kind?.sortIndex ?? .max) < ($1.kind?.sortIndex ?? .max) }
    }

    /// The tracks under a group's row, in mixer order: without those taken out of it.
    func parts(of group: TrackGroup) -> [Stem] {
        orderedStems.filter { $0.group == group }
    }

    /// Every track that belongs to a group, taken out of it or not.
    func allParts(of group: TrackGroup) -> [Stem] {
        orderedStems.filter { TrackGroup.of($0.kind) == group }
    }

    private var ungrouped: Set<String> {
        Set((ungroupedTracks ?? "").split(separator: ",").map(String.init))
    }

    func isUngrouped(_ kind: StemKind) -> Bool { ungrouped.contains(kind.rawValue) }

    /// Takes tracks out of their group, or puts them back. Like a name, it stays with the song.
    func setGrouped(_ kinds: [StemKind], _ grouped: Bool) {
        let raws = Set(kinds.map(\.rawValue))
        let out = grouped ? ungrouped.subtracting(raws) : ungrouped.union(raws)
        ungroupedTracks = out.isEmpty ? nil : out.sorted().joined(separator: ",")
    }

    /// The lines of the mixer: a group's row and its tracks, then those taken out of it.
    var mixerLines: [MixerLine] {
        var done: Set<TrackGroup> = []
        return orderedStems.flatMap { stem -> [MixerLine] in
            guard let group = TrackGroup.of(stem.kind) else { return [.track(stem)] }
            guard done.insert(group).inserted else { return [] }
            let parts = parts(of: group)
            let out = allParts(of: group).filter { $0.group == nil }
            return (parts.isEmpty ? [] : [.group(group)]) + (parts + out).map(MixerLine.track)
        }
    }

    @Transient private var cachedTrackNamesJSON: String?
    @Transient private var cachedTrackNames: [String: String] = [:]

    private var trackNames: [String: String] {
        if cachedTrackNamesJSON == trackNamesJSON { return cachedTrackNames }
        let decoded = trackNamesJSON.flatMap { try? JSONDecoder().decode([String: String].self, from: Data($0.utf8)) } ?? [:]
        cachedTrackNamesJSON = trackNamesJSON
        cachedTrackNames = decoded
        return decoded
    }

    /// The name the person gave this kind of track, nil for its own.
    func trackName(_ kind: StemKind) -> String? { trackNames[kind.rawValue] }

    /// Names a track; an empty name gives it its own name back. At most 60 letters.
    func renameTrack(_ kind: StemKind, to name: String) {
        let clean = String(LibraryRules.cleanText(name).prefix(60)).trimmingCharacters(in: .whitespaces)
        var names = trackNames
        names[kind.rawValue] = clean.isEmpty ? nil : clean
        trackNamesJSON = names.isEmpty ? nil : (try? JSONEncoder().encode(names)).map { String(decoding: $0, as: UTF8.self) }
    }

    /// Splits the guitar track: these parts take its place, each with its volume, pan, and switch, so
    /// the song sounds the same. False for a song without a guitar track.
    @discardableResult
    func splitGuitar(into parts: [StemKind]) -> Bool {
        guard let guitar = stems.first(where: { $0.kind == .guitar }), let first = parts.first else { return false }
        for part in parts.dropFirst() {
            let stem = Stem(kind: part)
            stem.volume = guitar.volume
            stem.pan = guitar.pan
            stem.isMuted = guitar.isMuted
            modelContext?.insert(stem)
            stem.song = self
        }
        guitar.kindRaw = first.rawValue
        return true
    }

    /// Joins the parts of a split guitar track: the guitar track is back. It keeps their volume and pan
    /// when they all have the same, and is off only when they all are.
    @MainActor @discardableResult
    func joinGuitars() -> Bool {
        let parts = allParts(of: .guitars)
        guard let guitar = parts.first else { return false }
        let same = parts.allSatisfy { $0.volume == guitar.volume && $0.pan == guitar.pan }
        let isMuted = parts.allSatisfy(\.isMuted)
        // Split again, they are all in their group.
        setGrouped(GuitarSplit.parts, true)
        for part in parts.dropFirst() {
            part.song = nil
            // Out of the song first, deleted a second later: a row still on screen can't read a deleted track.
            let context = modelContext
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                context?.delete(part)
                try? context?.save()
            }
        }
        guitar.kindRaw = StemKind.guitar.rawValue
        guitar.isMuted = isMuted
        if !same {
            guitar.volume = 1
            guitar.pan = 0
        }
        return true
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
    /// The person's name for the track, else its own.
    var title: String { kind.flatMap { song?.trackName($0) } ?? kind?.displayName ?? kindRaw }
    /// The same in the mixer, where the group's row says the rest: "Acoustic" under Guitars.
    /// Out of the group, its whole name.
    var mixerTitle: String { group == nil ? title : kind.flatMap { song?.trackName($0) } ?? kind?.mixerName ?? kindRaw }
    /// The group it is under now: nil once the person took it out.
    var group: TrackGroup? {
        guard let kind, song?.isUngrouped(kind) != true else { return nil }
        return TrackGroup.of(kind)
    }
}

/// A line of the mixer.
enum MixerLine: Identifiable {
    case group(TrackGroup)
    case track(Stem)

    var id: AnyHashable {
        switch self {
        case .group(let group): group
        case .track(let stem): stem.persistentModelID
        }
    }
}

/// Tracks shown under one row that folds: the parts of the drum kit, or of a split guitar track.
nonisolated enum TrackGroup: CaseIterable {
    case drums, guitars

    static func of(_ kind: StemKind?) -> TrackGroup? {
        guard let kind else { return nil }
        return kind.isDrumPart ? .drums : kind.isGuitarPart ? .guitars : nil
    }

    /// The kind whose name is the group's: the track these come from.
    var whole: StemKind {
        switch self {
        case .drums: .drums
        case .guitars: .guitar
        }
    }
}

/// What the window asks or says about a song's guitars.
enum GuitarQuestion {
    /// Split them? With what it does.
    case split(Song)
    /// The split found this sort of guitar only.
    case single(Song, StemKind?)
    case failed(Song, String)
}

/// A list of songs the person makes. Deleting it keeps the songs.
@Model
final class Playlist {
    var name: String
    var createdAt: Date = Date.now
    @Relationship(inverse: \Song.playlists) var songs: [Song] = []

    init(name: String) {
        self.name = name
    }
}

/// A file waiting in the import sheet, with the title and artist the person can change.
struct ImportDraft: Identifiable {
    let id = UUID()
    let url: URL
    var title: String
    var artist: String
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
    let trackNamesJSON: String?
    let ungroupedTracks: String?
    let playlistIDs: [PersistentIdentifier]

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
        trackNamesJSON = song.trackNamesJSON
        ungroupedTracks = song.ungroupedTracks
        playlistIDs = song.playlists.map(\.persistentModelID)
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
        song.trackNamesJSON = trackNamesJSON
        song.ungroupedTracks = ungroupedTracks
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

/// The pages of the sidebar: the library filters, then the person's playlists.
enum SidebarItem: Hashable {
    case all, recent
    case playlist(PersistentIdentifier)

    /// The library filters at the top. Snapshot mode walks through them.
    static let filters: [SidebarItem] = [.all, .recent]

    /// A short name, for snapshot files.
    var name: String {
        switch self {
        case .all: "all"
        case .recent: "recent"
        case .playlist: "playlist"
        }
    }

    /// The title of a filter. A playlist shows its own name.
    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .recent: String(localized: "Recent")
        case .playlist: String(localized: "Playlist")
        }
    }

    var symbol: String {
        switch self {
        case .all: "music.note.list"
        case .recent: "clock"
        case .playlist: "music.note.square.stack"
        }
    }

    func includes(_ song: Song, now: Date = .now) -> Bool {
        switch self {
        case .all: true
        case .recent: song.createdAt > now.addingTimeInterval(-7 * 24 * 3_600)
        case .playlist(let id): song.playlists.contains { $0.persistentModelID == id }
        }
    }

    /// Recent is always the newest first; the other lists follow View > Sort By.
    var isSortable: Bool { self != .recent }
}

/// App-wide state that menus, toolbars, and views share.
@Observable
final class AppModel {
    let container: ModelContainer
    var sidebar: SidebarItem? = .all
    var selection: PersistentIdentifier? {
        didSet {
            leaveLyricsEdit(unless: selection == lyricsDraftSong)
            forgetSectionsUndo(unless: selection)
        }
    }
    var searchText = ""
    /// What the songs are sorted by, everywhere but Recent (View > Sort By), kept in UserDefaults.
    var songSort = SongSortField(rawValue: UserDefaults.standard.string(forKey: "songs.sort") ?? "") ?? .dateAdded {
        didSet { UserDefaults.standard.set(songSort.rawValue, forKey: "songs.sort") }
    }
    var songSortAscending = UserDefaults.standard.object(forKey: "songs.sortAscending") as? Bool ?? false {
        didSet { UserDefaults.standard.set(songSortAscending, forKey: "songs.sortAscending") }
    }
    /// A newer release on GitHub, found at launch: the window offers to download it.
    var availableRelease: AppRelease?
    /// Edit > Find (⌘F) adds one: the search field above the songs takes the focus.
    var searchFocusRequest = 0
    var showInspector = false
    /// The song open in the Edit Song sheet.
    var editingSong: Song?
    /// The song waiting for the person to confirm its deletion.
    var pendingDeletion: Song?
    /// Number of files still being copied in.
    var importsInProgress = 0
    /// Names of the files the last import could not read.
    var importFailures: [String] = []
    /// The Import from YouTube sheet, while it is open.
    var youTubeImport: YouTubeImport?
    /// Settings > Engine: the downloader's explanation, open.
    var showingDownloaderHelp = false
    @ObservationIgnored var youTubeTask: Task<Void, Never>?
    /// Shown once a song is in, when it was downloaded without the YouTube account.
    var youTubeNotice: String?
    /// Settings reopens on the last tab. Test and snapshot runs leave it alone.
    var settingsTab: SettingsTab = SettingsTab(rawValue: UserDefaults.standard.string(forKey: "settings.tab") ?? "") ?? .general {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(settingsTab.rawValue, forKey: "settings.tab") } }
    }

    let engine: EngineRuntime
    let separation: SeparationQueue
    let player = MultitrackPlayer()
    /// Tools > Tuner.
    let tuner = TunerModel()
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
        separation.findsChordsAfterSeparating = { [weak self] in self?.showsChords ?? false }
        tuner.chimeVolume = { [weak self] in self?.player.masterVolume ?? 1 }
        separation.searchesLyricsOnline = { UserDefaults.standard.object(forKey: "lyrics.online") as? Bool ?? true }
    }

    // MARK: Lyrics

    /// What the song's page shows: its tracks, or its lyrics with the chords above.
    enum DetailMode: String, CaseIterable, Identifiable {
        case tracks, lyrics, grid
        var id: String { rawValue }
    }

    /// Kept between launches.
    var detailMode: DetailMode = Store.isOverridden ? .tracks
        : DetailMode(rawValue: UserDefaults.standard.string(forKey: "detail.mode") ?? "") ?? .tracks {
        didSet {
            if !Store.isOverridden { UserDefaults.standard.set(detailMode.rawValue, forKey: "detail.mode") }
            leaveLyricsEdit(unless: detailMode == .lyrics)
        }
    }

    // MARK: Editing the lyrics

    /// The lyrics and chords being edited, and their song. Nil when not editing.
    var lyricsDraft: LyricsDraft?
    private(set) var lyricsDraftSong: PersistentIdentifier?
    /// The first line on screen in the lyrics, counted from the first sung line:
    /// the editor opens there. Not observed: it changes as the lyrics scroll.
    @ObservationIgnored var lyricsTopLine: (song: PersistentIdentifier, line: Int)?
    /// The first line on screen in the editor: the lyrics come back there when it closes.
    @ObservationIgnored var editorTopLine: (song: PersistentIdentifier, line: Int)?
    /// The chord of the draft whose popover is open.
    var openDraftChord: DraftChord.ID?
    /// The line of the draft whose words are being typed, and the words so far.
    var lyricsTyping: DraftLine.ID?
    var lyricsTyped = ""
    /// The line that takes the keyboard next (a line just inserted, cut, or
    /// joined), and where its caret goes, in characters (nil: at the end).
    var lyricsFocusRequest: DraftLine.ID?
    var lyricsFocusCaret: Int?

    func startLyricsTyping(_ line: DraftLine) {
        commitLyricsTyping()
        lyricsTyped = line.text
        lyricsTyping = line.id
    }

    /// Song > Move Chord Left or Right: the chord whose popover is open goes
    /// to the word before or after.
    func moveOpenChord(by delta: Int) {
        guard let id = openDraftChord else { return }
        lyricsDraft?.step(id, by: delta)
    }

    /// The words of a line as they are typed.
    func typeLyrics(_ text: String, inLine id: DraftLine.ID) {
        if lyricsTyping != id {
            commitLyricsTyping()
            lyricsTyping = id
        }
        lyricsTyped = text
    }

    /// The words typed go into the draft. Nothing once the draft is gone.
    func commitLyricsTyping() {
        guard let id = lyricsTyping else { return }
        lyricsTyping = nil
        guard let index = lyricsDraft?.lines.firstIndex(where: { $0.id == id }) else { return }
        lyricsDraft?.setText(lyricsTyped, ofLine: index)
    }
    /// True while asking whether to save the edit of a song left with changes.
    var askingToSaveLyricsEdit = false
    /// The song waiting for the person to confirm Revert to Original.
    var pendingRevert: Song?

    /// True while the selected song's lyrics are edited.
    var isEditingLyrics: Bool { lyricsDraft != nil && lyricsDraftSong == selection }

    func canEditLyrics(_ song: Song?) -> Bool {
        guard let song, lyricsDraft == nil else { return false }
        return separation.canEdit(song)
    }

    /// Song > Edit Lyrics and Chords: the lyrics view turns into the editor.
    func startEditingLyrics() {
        guard let song = selectedSong, canEditLyrics(song), let lyrics = LyricsFile.load(from: song.folder.lyrics) else { return }
        let chords = song.chords() ?? []
        lyricsDraftSong = song.id
        lyricsDraft = LyricsDraft(lyrics: lyrics, chords: chords, capo: song.chordOffset)
        detailMode = .lyrics
    }

    func saveLyricsEdit() {
        // The line being typed counts, even if Save is clicked before it ends.
        commitLyricsTyping()
        guard let draft = lyricsDraft, draft.isValid, let id = lyricsDraftSong,
              let song = context.registeredModel(for: id) as Song?, !song.isDeleted else { return }
        if draft.isChanged { separation.saveEdit(draft, of: song) }
        lyricsTyping = nil
        lyricsFocusRequest = nil
        openDraftChord = nil
        lyricsDraft = nil
        lyricsDraftSong = nil
    }

    func cancelLyricsEdit() {
        lyricsTyping = nil
        lyricsFocusRequest = nil
        openDraftChord = nil
        lyricsDraft = nil
        lyricsDraftSong = nil
    }

    /// Song > Revert to Original Lyrics and Chords, once the parts are chosen.
    func revertLyrics(_ song: Song, _ parts: [LyricsPart] = LyricsPart.allCases) {
        if lyricsDraftSong == song.id { cancelLyricsEdit() }
        separation.revert(parts, of: song)
    }

    /// Leaving the song or the lyrics while editing: an edit without changes
    /// just ends; one with changes asks first (Save, Don't Save, Cancel).
    private func leaveLyricsEdit(unless staying: Bool) {
        guard !staying, lyricsDraft != nil else { return }
        commitLyricsTyping()
        guard let draft = lyricsDraft else { return }
        if draft.isChanged {
            askingToSaveLyricsEdit = true
        } else {
            cancelLyricsEdit()
        }
    }

    /// Cancel in that question: back to the song and its edit.
    func returnToLyricsEdit() {
        guard let id = lyricsDraftSong else { return }
        selection = id
        detailMode = .lyrics
    }

    /// The name of the song being edited, for that question.
    var lyricsDraftTitle: String {
        lyricsDraftSong.flatMap { context.registeredModel(for: $0) as Song? }?.title ?? ""
    }

    /// Finds the lyrics of a separated song shown in lyrics mode, once, and its chords if missing.
    func findLyricsIfNeeded(_ song: Song) {
        guard song.state == .separated else { return }
        let files = FileManager.default
        if separation.lyricsErrors[song.id] == nil, !files.fileExists(atPath: song.folder.lyrics.path) {
            separation.findLyrics(song)
        }
        if separation.chordErrors[song.id] == nil, !files.fileExists(atPath: song.folder.chords.path) {
            separation.findChords(song)
        }
    }

    // MARK: Chords

    /// The chord lane under the tracks. Kept between launches; off by default.
    var showsChords: Bool = Store.isOverridden ? false : UserDefaults.standard.bool(forKey: "chords.shown") {
        didSet {
            if !Store.isOverridden { UserDefaults.standard.set(showsChords, forKey: "chords.shown") }
            if let song = selectedSong { findChordsIfNeeded(song) }
        }
    }

    /// The guitar chord diagrams under the tracks, offered only while the chords show. Kept between launches; off by default.
    var showsChordDiagrams: Bool = Store.isOverridden ? false : UserDefaults.standard.bool(forKey: "chordDiagrams.shown") {
        didSet {
            if !Store.isOverridden { UserDefaults.standard.set(showsChordDiagrams, forKey: "chordDiagrams.shown") }
        }
    }

    @ObservationIgnored private var heightSaveTask: Task<Void, Never>?

    /// The height of the chord diagrams, set with the mouse. Kept between launches.
    var chordDiagramsHeight: Double = {
        let saved = Store.isOverridden ? 0 : UserDefaults.standard.double(forKey: "chordDiagrams.height")
        return saved > 0 ? saved : ChordDiagramPanel.defaultHeight
    }() {
        didSet {
            guard !Store.isOverridden else { return }
            let value = chordDiagramsHeight
            heightSaveTask?.cancel()
            heightSaveTask = Task {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                UserDefaults.standard.set(value, forKey: "chordDiagrams.height")
            }
        }
    }

    /// Where the time ruler is on screen, so the chord lane lines up with the waveforms.
    var rulerFrame: CGRect = .zero
    /// Where the last lane (the metronome's) ends on screen: the playhead line stops there.
    var lanesBottom: CGFloat = .infinity

    /// Finds the chords of a separated song shown with the option on, once.
    func findChordsIfNeeded(_ song: Song) {
        guard showsChords, song.state == .separated, separation.chordErrors[song.id] == nil,
              !FileManager.default.fileExists(atPath: song.folder.chords.path) else { return }
        separation.findChords(song)
    }

    // MARK: Change Chord

    /// The person's own guitar positions (`guitar-chords.json` beside the songs), for every song.
    var guitarLibrary = GuitarChordLibrary.load(from: Store.libraryRoot.appending(path: GuitarChordLibrary.fileName)) {
        didSet { guitarLibraryVersion += 1 }
    }
    /// Changes at each change of `guitarLibrary`, so the diagrams are drawn again.
    private(set) var guitarLibraryVersion = 0
    /// Change Chord, open on a chord of the diagrams.
    var changingChord: ChordChange?
    /// The song whose changed chords Find Chords Again would lose, while asking.
    var pendingFindChords: Song?
    /// Snapshots only: Change Chord opens on New Position, a few fingers down.
    var chordPickerSample = false

    func saveGuitarLibrary() {
        try? guitarLibrary.save(to: Store.libraryRoot.appending(path: GuitarChordLibrary.fileName))
    }

    /// The chords of the diagrams: with a name, with the capo the shapes played.
    func diagramChords(of song: Song) -> [ChordSpan] {
        song.shownChords().map(ChordDiagramStrip.chords) ?? []
    }

    @ObservationIgnored private var chordPresenceCache: (key: String, hasChords: Bool) = ("", false)
    @ObservationIgnored private var chordGridPresenceCache: (key: String, canExport: Bool) = ("", false)
    @ObservationIgnored private var lyricsPresenceCache: (key: String, hasLyrics: Bool) = ("", false)

    /// Change Chord can open: the chords and their diagrams shown (or the chord grid), not being found or edited.
    func canChangeChord(_ song: Song?) -> Bool {
        guard let song, song.state == .separated, showsChords || detailMode == .grid, lyricsDraft == nil,
              !separation.isFindingChords(song) else { return false }
        let key = "\(song.id.hashValue)-\(separation.chordsVersion)-\(song.chordOffset)"
        if chordPresenceCache.key == key { return chordPresenceCache.hasChords }
        let hasChords = !diagramChords(of: song).isEmpty
        chordPresenceCache = (key, hasChords)
        return hasChords
    }

    /// Song > Change Chord…, or a double click in the chord lane: the chord at `index` of the diagrams,
    /// or the one playing.
    func changeChord(at index: Int? = nil) {
        guard let song = selectedSong, canChangeChord(song) else { return }
        let chords = diagramChords(of: song)
        let index = index ?? ChordDiagramStrip.playing(at: player.position, in: chords)
        guard chords.indices.contains(index) else { return }
        let span = chords[index]
        changingChord = ChordChange(song: song.id, guitar: song.folder.guitar, start: span.start, chord: span.chord,
                                    same: ChordEdit.countSame(song.shownChords() ?? [], at: span.start))
    }

    /// The chord written on a beat of the chord grid: of the chords whose start is nearest to that beat, the
    /// longest (as the grid writes it). Nil on an empty cell.
    func gridChord(atBeat beat: Int) -> Int? {
        guard let song = selectedSong else { return nil }
        let beats = chordGrid(of: song).beats
        guard beats.indices.contains(beat) else { return nil }
        let chords = diagramChords(of: song)
        return chords.indices.filter { ChordGridRules.nearestBeat(to: chords[$0].start, in: beats) == beat }
            .max { chords[$0].end - chords[$0].start < chords[$1].end - chords[$1].start }
    }

    /// A double click on a cell of the chord grid, or Change Chord… and Add Chord… from a right click: Change
    /// Chord on the chord written there, or, on an empty cell, a chord added from that beat on.
    func editGridChord(atBeat beat: Int) {
        guard let song = selectedSong, canChangeChord(song) else { return }
        if let index = gridChord(atBeat: beat) {
            changeChord(at: index)
            return
        }
        let beats = chordGrid(of: song).beats
        guard beats.indices.contains(beat) else { return }
        let time = beats[beat].time
        let length = beats.indices.contains(beat + 1) ? beats[beat + 1].time - time : (beat > 0 ? time - beats[beat - 1].time : 0.5)
        let chords = diagramChords(of: song)
        let playing = chords.last { $0.start <= time + 0.001 && time < $0.end }?.chord ?? "C:maj"
        changingChord = ChordChange(song: song.id, guitar: song.folder.guitar, start: time, chord: playing, same: 0,
                                    adding: true, length: length)
    }

    /// Remove Chord, from a right click on a cell of the chord grid: the chord before plays on in its place.
    func removeGridChord(atBeat beat: Int) {
        guard let song = selectedSong, canChangeChord(song), let index = gridChord(atBeat: beat),
              let found = song.chords() else { return }
        separation.saveChordChange(ChordEdit.remove(found, start: diagramChords(of: song)[index].start), position: nil, of: song)
    }

    /// Saves a chord chosen in Change Chord: the chord in the song (as recorded, whatever the capo and the key),
    /// here or everywhere, and its position when it isn't the one its diagrams would show anyway.
    func saveChordChange(_ change: ChordChange, chord: String, shape: GuitarChord?, everywhere: Bool) {
        guard let song = context.registeredModel(for: change.song) as Song?, !song.isDeleted else { return }
        var spans: [ChordSpan]?
        if !ChordRules.isSameChord(chord, change.chord) || change.adding, let found = song.chords() {
            let sounding = ChordRules.transpose(chord, by: song.chordOffset, flats: ChordRules.usesFlats(found))
            spans = change.adding
                ? ChordEdit.insert(found, at: change.start, chord: sounding, length: change.length)
                : ChordEdit.replace(found, at: change.start, with: sounding, everywhere: everywhere)
        }
        let shown = guitarLibrary.shape(for: chord, in: SongGuitarChords.load(from: change.guitar))
        var position: ChordPosition?
        if let shape, shown.map({ !$0.isSamePosition(as: shape) }) ?? true {
            position = ChordPosition(chord: chord, shape: shape)
        }
        if spans != nil || position != nil {
            separation.saveChordChange(spans, position: position, of: song)
        }
    }

    /// Song > Find Chords Again: asks first when the chords were changed.
    func findChordsAgain(_ song: Song) {
        if FileManager.default.fileExists(atPath: song.folder.chordsOriginal.path) {
            pendingFindChords = song
        } else {
            separation.findChords(song)
        }
    }

    // MARK: Chord grid and sections

    /// Changes when a song's sections are saved or guessed again, so the grid reads them again.
    private(set) var sectionsVersion = 0
    /// Rename Section…, open on a section of the song shown.
    var renamingSection: SectionRename?
    @ObservationIgnored private var gridCache: (key: String, grid: ChordGridData)?

    /// The chord grid of the song shown: its beats (the metronome's), bars, and sections, the ones the
    /// person set or else the ones guessed from the lyrics.
    func chordGrid(of song: Song) -> ChordGridData {
        // Read whatever the song: a grid drawn before its beats are read observes them, and is drawn again with them.
        let found = player.metronomeBeats
        let beats = song.id == beatsSong ? found : []
        let key = "\(song.id.hashValue) \(separation.chordsVersion) \(separation.lyricsVersion) \(song.chordOffset) \(sectionsVersion) "
            + "\(beats.count) \(beats.first?.time ?? 0) \(beats.last?.time ?? 0) \(separation.isFindingChords(song))"
        if let gridCache, gridCache.key == key { return gridCache.grid }
        let chords = separation.isFindingChords(song) ? nil : song.shownChords()
        let meter = ChordGridRules.meter(of: beats)
        let bars = ChordGridRules.bars(beats: beats, chords: chords ?? [], meter: meter)
        let saved = SectionRules.load(from: song.folder.sections)
        let sections = saved ?? SectionRules.guess(lines: LyricsFile.load(from: song.folder.lyrics)?.lines ?? [], bars: bars)
        let grid = ChordGridData(beats: beats, meter: meter, bars: bars, hasChords: chords != nil, sections: sections,
                                 titles: SectionRules.titles(sections), sectionsSaved: saved != nil)
        gridCache = (key, grid)
        return grid
    }

    /// The bar playing, in the chord grid.
    func gridBarPlaying(of song: Song) -> Int? {
        ChordGridRules.bar(at: player.position, in: chordGrid(of: song).bars)
    }

    /// The sections can change: the grid shown, with its bars.
    func canChangeSections(_ song: Song?) -> Bool {
        guard let song, detailMode == .grid, song.state == .separated, lyricsDraft == nil else { return false }
        return !chordGrid(of: song).bars.isEmpty
    }

    /// Saves the song's sections in `sections.json`: from now on they are the person's, not guessed.
    /// Edit > Undo puts back the ones before (`action` names it).
    func saveSections(_ sections: [SongSection], of song: Song, action: String = String(localized: "Change Sections")) {
        setSections(sections, of: song, action: action)
    }

    /// The song's sections: saved, or nil to remove `sections.json` and show the guessed ones. Undoable.
    private func setSections(_ sections: [SongSection]?, of song: Song, action: String) {
        let url = song.folder.sections
        let before = SectionRules.load(from: url)
        guard before != sections.map(SectionRules.sorted) else { return }
        if let sections {
            try? SectionRules.save(sections, to: url)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
        sectionsVersion += 1
        forgetSectionsUndo(unless: song.id)
        undoManager?.registerUndo(withTarget: sectionsUndo) { [weak self] _ in
            MainActor.assumeIsolated { self?.setSections(before, of: song, action: action) }
        }
        undoManager?.setActionName(action)
    }

    /// The target of the sections' undo steps: they are forgotten when another song is shown.
    @ObservationIgnored private let sectionsUndo = SectionsUndo()
    @ObservationIgnored private var sectionsUndoSong: PersistentIdentifier?

    /// Another song shown: the undo steps of the sections of the one before go.
    func forgetSectionsUndo(unless song: PersistentIdentifier?) {
        guard song != sectionsUndoSong else { return }
        sectionsUndoSong = song
        undoManager?.removeAllActions(withTarget: sectionsUndo)
    }

    /// Song > Sections > a kind, or a right click on a bar: a section of that kind from the bar on (by
    /// default the bar playing).
    func startSection(_ kind: SectionKind, atBar bar: Int? = nil) {
        guard let song = selectedSong, canChangeSections(song) else { return }
        let grid = chordGrid(of: song)
        guard let bar = bar ?? gridBarPlaying(of: song) else { return }
        saveSections(SectionRules.starting(kind, atBar: bar, in: grid.sections, bars: grid.bars), of: song)
    }

    /// The section a bar is in (by default the bar playing).
    func section(atBar bar: Int? = nil) -> Int? {
        guard let song = selectedSong, canChangeSections(song) else { return nil }
        let grid = chordGrid(of: song)
        guard let bar = bar ?? gridBarPlaying(of: song) else { return nil }
        return SectionRules.section(containingBar: bar, sections: grid.sections, bars: grid.bars)
    }

    func changeSection(_ index: Int, to kind: SectionKind) {
        guard let song = selectedSong, canChangeSections(song) else { return }
        saveSections(SectionRules.changing(index, to: kind, in: chordGrid(of: song).sections), of: song)
    }

    /// Song > Sections > Split Section Here, or a right click on a bar: the section is cut in two at the bar
    /// (by default the bar playing).
    func splitSection(atBar bar: Int? = nil) {
        guard let song = selectedSong, canChangeSections(song) else { return }
        let grid = chordGrid(of: song)
        guard let bar = bar ?? gridBarPlaying(of: song) else { return }
        saveSections(SectionRules.splitting(bar: bar, in: grid.sections, bars: grid.bars), of: song,
                     action: String(localized: "Split Section"))
    }

    func canSplitSection(atBar bar: Int? = nil) -> Bool {
        guard let song = selectedSong, canChangeSections(song) else { return false }
        let grid = chordGrid(of: song)
        guard let bar = bar ?? gridBarPlaying(of: song) else { return false }
        return grid.bars.indices.contains(bar) && !SectionRules.starts(atBar: bar, sections: grid.sections, bars: grid.bars)
    }

    /// The section and the one before (or after) become one.
    func mergeSection(_ index: Int, withNext: Bool) {
        guard let song = selectedSong, canChangeSections(song) else { return }
        let sections = chordGrid(of: song).sections
        let merged = withNext ? SectionRules.mergingWithNext(index, in: sections) : SectionRules.mergingWithPrevious(index, in: sections)
        saveSections(merged, of: song, action: String(localized: "Merge Sections"))
    }

    func canMergeSection(_ index: Int?, withNext: Bool) -> Bool {
        guard let index, let song = selectedSong, canChangeSections(song) else { return false }
        let count = chordGrid(of: song).sections.count
        return withNext ? index + 1 < count : index > 0 && index < count
    }

    /// The section starts on another bar, kept between its neighbors (a drag of its first bar's line).
    func moveSection(_ index: Int, toBar bar: Int) {
        guard let song = selectedSong, canChangeSections(song) else { return }
        let grid = chordGrid(of: song)
        saveSections(SectionRules.moving(index, bar: bar, in: grid.sections, bars: grid.bars), of: song,
                     action: String(localized: "Move Section"))
    }

    /// Opens Rename Section on a section.
    func renameSection(_ index: Int) {
        guard let song = selectedSong, canChangeSections(song) else { return }
        let grid = chordGrid(of: song)
        guard grid.sections.indices.contains(index) else { return }
        renamingSection = SectionRename(song: song.id, index: index, title: grid.titles[index])
    }

    func saveSectionName(_ name: String, for rename: SectionRename) {
        guard let song = selectedSong, song.id == rename.song else { return }
        saveSectionName(name, ofSection: rename.index)
    }

    func saveSectionName(_ name: String, ofSection index: Int) {
        guard let song = selectedSong, canChangeSections(song) else { return }
        saveSections(SectionRules.renaming(index, to: name, in: chordGrid(of: song).sections), of: song,
                     action: String(localized: "Rename Section"))
    }

    /// Guess Sections Again, waiting for the person's answer: their sections would go.
    var pendingGuessSections: Song?

    /// Song > Sections > Guess Sections Again: asks first, then the person's sections go and the guessed
    /// ones come back (Edit > Undo brings them back).
    func guessSectionsAgain() {
        guard let song = selectedSong else { return }
        pendingGuessSections = song
    }

    func confirmGuessSectionsAgain() {
        guard let song = pendingGuessSections else { return }
        pendingGuessSections = nil
        setSections(nil, of: song, action: String(localized: "Guess Sections Again"))
    }

    // MARK: Capo

    /// The capo can move on a song, but not while its lyrics are edited.
    func canSetCapo(_ song: Song?) -> Bool {
        song != nil && lyricsDraft == nil
    }

    /// Song > Capo: puts the capo on a fret (0 takes it off, below 0 the guitar is tuned lower).
    func setCapo(_ fret: Int, of song: Song? = nil) {
        guard let song = song ?? selectedSong, canSetCapo(song) else { return }
        song.capo = min(max(fret, ChordRules.capoFrets.lowerBound), ChordRules.capoFrets.upperBound)
        try? context.save()
    }

    /// Song > Raise Capo (+1) and Lower Capo (-1).
    func moveCapo(by frets: Int) {
        guard let song = selectedSong, canMoveCapo(by: frets) else { return }
        setCapo(song.capo + frets, of: song)
    }

    func canMoveCapo(by frets: Int) -> Bool {
        guard let song = selectedSong, canSetCapo(song) else { return false }
        return ChordRules.capoFrets.contains(song.capo + frets)
    }

    // MARK: Key

    /// The key can change on a song, but not while its lyrics are edited: the editor shows chords in it.
    func canSetKey(_ song: Song?) -> Bool { canSetCapo(song) }

    /// Song > Key: transposes the song, its chords with it (0: as recorded). It plays on in the new key.
    func setKey(_ semitones: Int, of song: Song? = nil) {
        guard let song = song ?? selectedSong, canSetKey(song) else { return }
        song.keyShift = KeyRules.clamped(semitones)
        if player.songID == song.id { player.key = song.keyShift }
        try? context.save()
    }

    /// Song > Raise Key (+1) and Lower Key (-1).
    func moveKey(by semitones: Int) {
        guard let song = selectedSong, canMoveKey(by: semitones) else { return }
        setKey(song.keyShift + semitones, of: song)
    }

    func canMoveKey(by semitones: Int) -> Bool {
        guard let song = selectedSong, canSetKey(song) else { return false }
        return KeyRules.range.contains(song.keyShift + semitones)
    }

    @ObservationIgnored private var keyCache: (id: String, key: (root: Int, minor: Bool)?) = ("", nil)

    /// The key the song was recorded in, guessed from its chords; nil without them.
    func recordedKey(of song: Song) -> (root: Int, minor: Bool)? {
        let id = "\(song.id.hashValue)-\(separation.chordsVersion)"
        if keyCache.id != id { keyCache = (id, song.chords().flatMap(KeyRules.key)) }
        return keyCache.key
    }

    // MARK: Tempo, loop, and metronome

    /// The beats found in the song shown, read again when its tempo is found.
    private(set) var beatsFound: BeatsFile?
    /// The song the beats are of, so another song reads its own.
    @ObservationIgnored private var beatsSong: PersistentIdentifier?
    /// The tempo popover in the transport bar (Song > Set Tempo…).
    var showingTempo = false

    /// The tempo found in the song shown, nil until it is found.
    var foundTempo: Double? { beatsFound.flatMap(TempoRules.foundBPM) }

    /// The song's tempo: the one set, else the one found.
    func tempo(of song: Song?) -> Double? {
        guard let song else { return nil }
        return song.bpm ?? (song.id == beatsSong ? foundTempo : song.beatsFound().flatMap(TempoRules.foundBPM))
    }

    /// Reads the beats of the song shown, and gives the metronome its beats. Called when the
    /// song loads, when its tempo is found, and when the tempo is set.
    func refreshBeats() {
        let song = selectedSong
        beatsSong = song?.id
        let found = song?.beatsFound()
        if found != beatsFound { beatsFound = found }
        let grid = song.map { TempoRules.grid(found, bpm: $0.bpm, duration: max(player.duration, $0.duration)) } ?? []
        if grid != player.metronomeBeats { player.metronomeBeats = grid }
    }

    /// Sets the song's tempo (nil goes back to the one found).
    func setTempo(_ bpm: Double?, of song: Song? = nil) {
        guard let song = song ?? selectedSong else { return }
        let value = bpm.map(TempoRules.clamp)
        // The tempo found, set again, is not a change: the clicks keep following the band.
        song.bpm = value == foundTempo && song.id == beatsSong ? nil : value
        try? context.save()
        refreshBeats()
    }

    /// Song > Find Tempo: a song with tracks, not already being looked at.
    func canFindTempo(_ song: Song?) -> Bool {
        guard let song else { return false }
        return song.state == .separated && !separation.isBusy(with: song) && !separation.isFindingTempo(song)
    }

    /// Sets where the loop starts (I) or ends (O) at the playhead, keeping the other end.
    func setLoopEdge(start: Bool) {
        let duration = player.duration
        guard player.hasTracks, duration > 0 else { return }
        let here = player.position
        let current = player.loopRegion ?? LoopRegion(from: 0, to: duration, duration: duration)
        let other = start ? (current?.end ?? duration) : (current?.start ?? 0)
        // An edge past the other one: the loop starts or ends here, to the end or from the start.
        let region = start
            ? LoopRegion(from: here, to: here < other ? other : duration, duration: duration)
            : LoopRegion(from: here > other ? other : 0, to: here, duration: duration)
        guard let region else { return }
        player.loopRegion = region
        player.isLooping = true
    }

    /// Playback > Clear Loop: the whole song loops again.
    func clearLoop() {
        player.loopRegion = nil
    }

    /// The preset chosen in Settings.
    /// Sorts the lists by `field`, in the order it starts in; the same field keeps its order.
    func sortSongs(by field: SongSortField) {
        guard field != songSort else { return }
        songSort = field
        songSortAscending = field.startsAscending
    }

    /// The songs of a list in its order: Recent the newest first, the others as View > Sort By says.
    func ordered(_ songs: [Song], on page: SidebarItem) -> [Song] {
        guard page.isSortable else { return songs.sorted { $0.createdAt > $1.createdAt } }
        return SongSortRules.sorted(songs, by: songSort, ascending: songSortAscending) {
            SongSortKey(title: $0.title, artist: $0.artist, duration: $0.duration, createdAt: $0.createdAt)
        }
    }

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
        let kinds = shownKinds(of: song)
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
            if !drumsExpanded, selectedStemRecord?.group == .drums { selectedStem = nil }
        }
    }

    /// The split guitars shown under their group. Kept between launches.
    var guitarsExpanded: Bool = UserDefaults.standard.object(forKey: "guitars.expanded") as? Bool ?? true {
        didSet {
            if !Store.isOverridden { UserDefaults.standard.set(guitarsExpanded, forKey: "guitars.expanded") }
            if !guitarsExpanded, selectedStemRecord?.group == .guitars { selectedStem = nil }
        }
    }

    func isExpanded(_ group: TrackGroup) -> Bool {
        switch group {
        case .drums: drumsExpanded
        case .guitars: guitarsExpanded
        }
    }

    func toggle(_ group: TrackGroup) {
        switch group {
        case .drums: drumsExpanded.toggle()
        case .guitars: guitarsExpanded.toggle()
        }
    }

    /// False for a track under a folded group.
    func isShown(_ stem: Stem) -> Bool {
        stem.group.map(isExpanded) ?? true
    }

    /// The tracks on screen, in the mixer's order.
    private func shownKinds(of song: Song) -> [StemKind] {
        song.mixerLines.compactMap { line in
            if case .track(let stem) = line, isShown(stem) { stem.kind } else { nil }
        }
    }

    /// Takes tracks out of their group (Drums, Guitars), or puts them back.
    func setGrouped(_ kinds: [StemKind], _ grouped: Bool, in song: Song) {
        withAnimation { song.setGrouped(kinds, grouped) }
        if let stem = selectedStemRecord, !isShown(stem) { selectedStem = nil }
        try? context.save()
    }

    /// Track > Take Track Out of Group, or Put Track Back in Group.
    func toggleGrouping() {
        guard let stem = selectedStemRecord, let song = stem.song, let kind = stem.kind, canGroupSelection else { return }
        setGrouped([kind], stem.group == nil, in: song)
    }

    /// True when the chosen track belongs to a group, taken out of it or not.
    var canGroupSelection: Bool { TrackGroup.of(selectedStemRecord?.kind) != nil }

    // MARK: Guitars

    /// The question or the news about the guitars on screen.
    var guitarQuestion: GuitarQuestion?
    /// The explanation beside the guitar track, open.
    var showingGuitarSplit = false

    /// True when the selected song's guitar track can be split.
    var canSplitGuitars: Bool {
        guard let song = selectedSong, song.state == .separated, !separation.isBusy(with: song) else { return false }
        return !separation.isSplittingGuitars(song) && song.stems.contains { $0.kind == .guitar }
    }

    var canJoinGuitars: Bool {
        guard let song = selectedSong, song.state == .separated, !separation.isBusy(with: song) else { return false }
        return !song.allParts(of: .guitars).isEmpty
    }

    /// Splits guitars split before, at once. False when the model has to run: explain it first.
    func splitSavedGuitars(of song: Song) -> Bool {
        switch GuitarSplit.saved(in: song.folder)?.result {
        case .split(let parts):
            song.splitGuitar(into: parts)
            try? context.save()
            return true
        case .single(let kind):
            guitarQuestion = .single(song, kind)
            return true
        case nil:
            return false
        }
    }

    /// Track > Split the Guitars, or Join the Guitars once they are split.
    func splitOrJoinGuitars() {
        guard let song = selectedSong else { return }
        if canJoinGuitars {
            joinGuitars(of: song)
        } else if canSplitGuitars, !splitSavedGuitars(of: song) {
            guitarQuestion = .split(song)
        }
    }

    func startSplittingGuitars(of song: Song) {
        showingGuitarSplit = false
        separation.splitGuitars(song)
    }

    /// Splits though the split found one sort of guitar only.
    func splitGuitarsAnyway(of song: Song) {
        guard let split = GuitarSplit.saved(in: song.folder) else { return }
        song.splitGuitar(into: split.shownParts)
        try? context.save()
    }

    func joinGuitars(of song: Song) {
        song.joinGuitars()
        try? context.save()
    }

    /// Whether splitting the guitars downloads the model first.
    var guitarModelIsMissing: Bool {
        !FileManager.default.fileExists(atPath: EngineRuntime.models.appending(path: GuitarSplit.model).path)
    }

    // MARK: Track names

    /// The track being renamed, and the name so far.
    var renamingTrack: RenamedTrack?
    var trackNameDraft = ""

    /// What is being renamed: a track, or a group's row.
    struct RenamedTrack {
        let song: Song
        let kind: StemKind
        /// Its own name, shown in the empty field.
        let ownName: String
        let isGroup: Bool
    }

    func startRenaming(_ stem: Stem) {
        guard let kind = stem.kind, let song = stem.song else { return }
        trackNameDraft = song.trackName(kind) ?? ""
        renamingTrack = RenamedTrack(song: song, kind: kind, ownName: kind.displayName, isGroup: false)
    }

    func startRenaming(_ group: TrackGroup, of song: Song) {
        trackNameDraft = song.trackName(group.whole) ?? ""
        renamingTrack = RenamedTrack(song: song, kind: group.whole, ownName: group.ownName, isGroup: true)
    }

    func finishRenamingTrack() {
        if let track = renamingTrack { track.song.renameTrack(track.kind, to: trackNameDraft) }
        renamingTrack = nil
        try? context.save()
    }

    /// The drum parts of the selected song, empty when it has a single drum track.
    var drumParts: [Stem] {
        selectedSong?.orderedStems.filter { $0.kind?.isDrumPart == true } ?? []
    }

    /// Turns every drum part of the selected song on or off.
    func setDrums(on: Bool) {
        for stem in drumParts { stem.isMuted = !on }
    }

    /// The master volume slider, in a popover under the speaker.
    var showingMasterVolume = false
    /// The tracks popover of the player under the lyrics.
    var showingTrackControls = false

    /// Solo: turns these tracks on and every other track of the song off.
    /// When they are already the only ones on, turns every track back on.
    func solo(_ stems: [Stem]) {
        guard let song = selectedSong, !stems.isEmpty else { return }
        if isSolo(stems) {
            unmuteAll()
        } else {
            for stem in song.stems { stem.isMuted = !stems.contains { $0 === stem } }
        }
    }

    /// True when these tracks are on and every other track of the song is off.
    func isSolo(_ stems: [Stem]) -> Bool {
        guard let song = selectedSong, !stems.isEmpty, stems.count < song.stems.count else { return false }
        return song.stems.allSatisfy { stem in stem.isMuted != stems.contains { $0 === stem } }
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

    /// Files in the import sheet. The sheet shows while this is not empty.
    var importDrafts: [ImportDraft] = []
    /// The preset the import sheet separates with.
    var importPreset: SeparationPreset = .standard
    /// Files that could not be read, shown once the import sheet closes.
    @ObservationIgnored private var draftFailures: [String] = []

    /// Shows the open panel, then the import sheet for the chosen files and folders.
    func chooseFilesToImport() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Import Songs")
        panel.prompt = String(localized: "Choose")
        panel.allowedContentTypes = [.audio, .folder]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.begin { response in
            guard response == .OK else { return }
            let urls = panel.urls
            Task { @MainActor in await self.requestImport(urls) }
        }
    }

    /// Reads the files and folders, then opens the import sheet: title,
    /// artist, and preset, filled from each file.
    func requestImport(_ urls: [URL]) async {
        let (drafts, failures) = await makeDrafts(urls)
        guard !drafts.isEmpty else {
            importFailures = failures
            return
        }
        draftFailures = failures
        importPreset = defaultPreset
        importDrafts = drafts
    }

    /// A draft per audio file, titled from its tags or its file name.
    func makeDrafts(_ urls: [URL]) async -> (drafts: [ImportDraft], failures: [String]) {
        let files = LibraryFiles.audioFiles(in: urls)
        let skipped = urls.filter { !LibraryRules.isAudioFile($0) && !$0.hasDirectoryPath && !files.contains($0) }
        var failures = skipped.map(\.lastPathComponent)
        var drafts: [ImportDraft] = []
        for file in files {
            do {
                let info = try await LibraryFiles.info(for: file)
                let title = info.title.map(LibraryRules.cleanTitle) ?? LibraryRules.title(fromFileName: file.lastPathComponent)
                drafts.append(ImportDraft(url: file, title: title, artist: info.artist ?? ""))
            } catch {
                failures.append(file.lastPathComponent)
            }
        }
        return (drafts, failures)
    }

    /// The import sheet's Import button: adds the songs, then separates each one.
    /// Imports the drafts as the sheet edited them, then separates them.
    /// The sheet passes its own copy: emptying `importDrafts` closes it, and a
    /// field still bound into that list would read past its end.
    func confirmImport(_ edited: [ImportDraft]? = nil) {
        let drafts = edited ?? importDrafts
        let preset = importPreset
        importDrafts = []
        Task {
            let songs = await importFiles(drafts, preset: preset)
            for song in songs { separation.separate(song, preset: preset) }
            importFailures = draftFailures + importFailures
            draftFailures = []
        }
    }

    func cancelImport() {
        // Import empties the drafts first: the sheet closing then is not a cancel.
        guard !importDrafts.isEmpty else { return }
        importDrafts = []
        importFailures = draftFailures
        draftFailures = []
    }

    /// Imports files with the title and artist they carry, without the sheet
    /// and without separating. For tests and snapshots.
    @discardableResult
    func importFiles(_ urls: [URL]) async -> [Song] {
        let (drafts, failures) = await makeDrafts(urls)
        importFailures = []
        let songs = await importFiles(drafts)
        importFailures = failures + importFailures
        return songs
    }

    /// Copies the files into the library and adds a song for each, with the
    /// drafts' title and artist. Added to the playlist on screen, if any.
    /// Selects the last song added.
    @discardableResult
    func importFiles(_ drafts: [ImportDraft], preset: SeparationPreset? = nil) async -> [Song] {
        var failures: [String] = []
        var added: [Song] = []
        importsInProgress += drafts.count
        defer { importsInProgress -= drafts.count }
        for draft in drafts {
            let file = draft.url
            let song = Song(title: LibraryRules.cleanTitle(draft.title))
            song.artist = LibraryRules.cleanText(draft.artist)
            song.preset = preset
            song.sourceFileName = file.lastPathComponent
            song.sourceExtension = file.pathExtension.lowercased()
            let destination = song.folder.original(extension: song.sourceExtension)
            do {
                try await LibraryFiles.copy(file, to: destination)
                let info = try await LibraryFiles.info(for: destination)
                song.duration = info.duration
                context.insert(song)
                added.append(song)
            } catch {
                LibraryFiles.discard(song.folder.url)
                failures.append(file.lastPathComponent)
            }
        }
        try? context.save()
        if let playlist = selectedPlaylist { add(added, to: playlist) }
        if let last = added.last {
            if let page = sidebar, !page.includes(last) { sidebar = .all }
            // A new song opens on its tracks, whatever the last song showed.
            detailMode = .tracks
            searchText = ""
            selection = last.id
        }
        importFailures += failures
        return added
    }

    // MARK: Playlists

    /// The playlist whose name is being edited in the sidebar.
    var renamingPlaylist: PersistentIdentifier?
    /// The playlist waiting for the person to confirm its deletion.
    var pendingPlaylistDeletion: Playlist?
    /// The playlist whose Add Songs sheet is open.
    var addingSongsTo: Playlist?

    /// Library songs that are not in the playlist yet, by title.
    func songsMissing(from playlist: Playlist) -> [Song] {
        let inList = Set(playlist.songs.map(\.persistentModelID))
        let all = (try? context.fetch(FetchDescriptor<Song>())) ?? []
        return all.filter { !inList.contains($0.persistentModelID) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// The playlist on screen, when the sidebar shows one.
    var selectedPlaylist: Playlist? {
        guard case .playlist(let id) = sidebar else { return nil }
        let playlist = context.registeredModel(for: id) as Playlist?
        return playlist?.isDeleted == false ? playlist : nil
    }

    /// Every playlist, by name.
    var playlists: [Playlist] {
        (try? context.fetch(FetchDescriptor<Playlist>(sortBy: [SortDescriptor(\.name)]))) ?? []
    }

    /// Adds an empty playlist, shows it, and starts editing its name.
    @discardableResult
    func newPlaylist(with songs: [Song] = []) -> Playlist {
        let name = LibraryRules.uniqueName(String(localized: "Untitled Playlist"), taken: playlists.map(\.name))
        let playlist = Playlist(name: name)
        context.insert(playlist)
        playlist.songs = songs
        try? context.save()
        sidebar = .playlist(playlist.persistentModelID)
        renamingPlaylist = playlist.persistentModelID
        return playlist
    }

    /// A blank name keeps the old one.
    func rename(_ playlist: Playlist, to name: String) {
        renamingPlaylist = nil
        let clean = LibraryRules.cleanText(name)
        guard !clean.isEmpty else { return }
        playlist.name = clean
        try? context.save()
    }

    /// Deletes the playlist. Its songs stay in the library.
    func delete(_ playlist: Playlist) {
        if case .playlist(let id) = sidebar, id == playlist.persistentModelID { sidebar = .all }
        if renamingPlaylist == playlist.persistentModelID { renamingPlaylist = nil }
        pendingPlaylistDeletion = nil
        context.delete(playlist)
        try? context.save()
    }

    /// Adds songs that are not in the playlist yet, at its end.
    func add(_ songs: [Song], to playlist: Playlist) {
        for song in songs where !playlist.songs.contains(where: { $0.persistentModelID == song.persistentModelID }) {
            playlist.songs.append(song)
        }
        try? context.save()
    }

    /// Takes the song out of the playlist. It stays in the library.
    func remove(_ song: Song, from playlist: Playlist) {
        playlist.songs.removeAll { $0.persistentModelID == song.persistentModelID }
        try? context.save()
    }

    /// The songs a drag carries, as uuid strings.
    func songs(withIDs ids: [String]) -> [Song] {
        let uuids = Set(ids.compactMap(UUID.init(uuidString:)))
        let all = (try? context.fetch(FetchDescriptor<Song>())) ?? []
        return all.filter { uuids.contains($0.uuid) }
    }

    // MARK: Edit

    /// Saves the title and artist typed in the Edit Song sheet, cleaned.
    func edit(_ song: Song, title: String, artist: String) {
        song.title = LibraryRules.cleanTitle(title)
        song.artist = LibraryRules.cleanText(artist)
        editingSong = nil
        try? context.save()
    }

    /// Every artist in the library, for the artist field's suggestions.
    var artists: [String] {
        let songs = (try? context.fetch(FetchDescriptor<Song>())) ?? []
        return songs.map(\.artist)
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
        if editingSong === song { editingSong = nil }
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
        if let trashed {
            guard FileManager.default.fileExists(atPath: trashed.path) else { return }
            do {
                try FileManager.default.moveItem(at: trashed, to: song.folder.url)
            } catch {
                return
            }
        }
        context.insert(song)
        for stem in saved.makeStems() {
            context.insert(stem)
            stem.song = song
        }
        for id in saved.playlistIDs {
            if let playlist = context.registeredModel(for: id) as Playlist?, !playlist.isDeleted {
                playlist.songs.append(song)
            }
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
    /// The song whose lyrics are being put in a PDF.
    var exportingLyricsPDF: Song?

    /// True when the song has lyrics, and they are not being edited.
    /// File > Export Chord Grid as PDF, open on a song.
    var exportingChordGridPDF: Song?

    /// The chord grid can be exported: the song shown, with its beats and its chords.
    func canExportChordGridPDF(_ song: Song?) -> Bool {
        guard let song, song.id == selectedSong?.id, song.state == .separated, lyricsDraft == nil else { return false }
        let key = "\(song.id.hashValue)-\(separation.chordsVersion)-\(separation.tempoVersion)-\(separation.lyricsVersion)-\(song.chordOffset)-\(song.bpm ?? -1)"
        if chordGridPresenceCache.key == key { return chordGridPresenceCache.canExport }
        let grid = chordGrid(of: song)
        let canExport = !grid.bars.isEmpty && grid.hasChords
        chordGridPresenceCache = (key, canExport)
        return canExport
    }

    func canExportLyricsPDF(_ song: Song?) -> Bool {
        guard let song, lyricsDraftSong != song.id else { return false }
        let key = "\(song.id.hashValue)-\(separation.lyricsVersion)"
        if lyricsPresenceCache.key == key { return lyricsPresenceCache.hasLyrics }
        let hasLyrics = FileManager.default.fileExists(atPath: song.folder.lyrics.path)
        lyricsPresenceCache = (key, hasLyrics)
        return hasLyrics
    }

    func canExport(_ song: Song?) -> Bool {
        guard let song else { return false }
        return song.state == .separated && !song.stems.isEmpty
    }

    /// One file per track in a new folder inside `parent`, transposed by `key` semitones, the drums as
    /// they are. Returns the folder.
    func exportTracks(of song: Song, kinds: [StemKind], into parent: URL, format: ExportFormat, key: Int = 0,
                      progress: @escaping @MainActor (Double) -> Void) async -> Result<URL, Error> {
        let folder = Exporter.unique(ExportNaming.folder(song: song.title), in: parent)
        let title = song.title
        let names = ExportNaming.unique(kinds.map { song.trackName($0) ?? $0.displayName })
        let sources = zip(kinds, names).map { ($0.keepsPitch ? 0 : key, song.folder.stem($0), ExportNaming.trackFile(song: title, track: $1, format: format)) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (index, (key, source, name)) in sources.enumerated() {
                progress(Double(index) / Double(max(sources.count, 1)))
                let target = folder.appending(path: name)
                if key == 0 {
                    try await Exporter.convert(source, to: target, format: format)
                } else {
                    let moved = Exporter.temporaryFile()
                    defer { try? FileManager.default.removeItem(at: moved) }
                    try await Exporter.transpose(source, by: key, to: moved) { value in
                        Task { @MainActor in progress((Double(index) + value * 0.9) / Double(max(sources.count, 1))) }
                    }
                    try await Exporter.convert(moved, to: target, format: format)
                }
            }
            progress(1)
            return .success(folder)
        } catch {
            if error is CancellationError { try? FileManager.default.removeItem(at: folder) }
            return .failure(error)
        }
    }

    /// The tracks as they sound now (volume, pan, tracks on or off) in one file, transposed by `key` semitones.
    func exportMix(of song: Song, to url: URL, format: ExportFormat, key: Int = 0,
                   progress: @escaping @MainActor (Double) -> Void) async -> Result<URL, Error> {
        let tracks = song.orderedStems.compactMap { stem -> Exporter.MixTrack? in
            guard let kind = stem.kind else { return nil }
            let gain = MixRules.gain(volume: stem.volume, isMuted: stem.isMuted)
            return Exporter.MixTrack(url: song.folder.stem(kind), gain: Float(gain), pan: Float(stem.pan), keepsPitch: kind.keepsPitch)
        }
        do {
            try await Exporter.renderMix(tracks, to: url, format: format, key: key) { value in
                Task { @MainActor in progress(value) }
            }
            return .success(url)
        } catch {
            try? FileManager.default.removeItem(at: url)
            return .failure(error)
        }
    }

    /// What an Audacity project or a SoundCraft session of the tracks holds besides the audio: the
    /// mixer's settings, the tempo, and the chords (as shown with the capo, in the
    /// key exported) and lyrics when `labels`.
    func dawProject(of song: Song, stems: [Stem], labels: Bool, key: Int = 0) -> DAWProject {
        let tempo = song.bpm ?? song.beatsFound().flatMap { TempoRules.bpm(of: $0.beats) }
        let chords = labels ? song.chords() ?? [] : []
        let lyrics = labels ? LyricsFile.load(from: song.folder.lyrics)?.lines ?? [] : []
        let known = stems.filter { $0.kind != nil }
        let names = ExportNaming.unique(known.map(\.title))
        return DAWProject(
            title: song.title, sampleRate: 0, bpm: tempo,
            tracks: zip(known, names).compactMap { stem, name in
                stem.kind.map { DAWTrack(name: name, kind: $0, volume: stem.volume, pan: stem.pan, muted: stem.isMuted) }
            },
            chords: DAWProject.chordLabels(chords, capo: song.capo - key),
            lyrics: DAWProject.lyricLabels(lyrics))
    }

    /// The chosen tracks as an Audacity project at `url`, or a SoundCraft session in a new folder in
    /// `url`, transposed by `key` semitones, the drums as they are. Returns the project file or the session's folder.
    func exportProject(of song: Song, stems: [Stem], kind: ExportKind, version: AudacityVersion, labels: Bool, to url: URL, key: Int = 0,
                       progress: @escaping @MainActor (Double) -> Void) async -> Result<URL, Error> {
        let chosen = stems.filter { $0.kind != nil }
        let project = dawProject(of: song, stems: chosen, labels: labels, key: key)
        let kinds = chosen.compactMap(\.kind)
        var files = kinds.map { song.folder.stem($0) }
        // The transposed tracks are made first, in files of their own.
        let moving = key == 0 ? [] : kinds.indices.filter { !kinds[$0].keepsPitch }
        let share = moving.isEmpty ? 0 : 0.7
        var temporary: [URL] = []
        defer { for file in temporary { try? FileManager.default.removeItem(at: file) } }
        let report: @Sendable (Double) -> Void = { value in Task { @MainActor in progress(share + value * (1 - share)) } }
        do {
            for (done, index) in moving.enumerated() {
                let moved = Exporter.temporaryFile()
                temporary.append(moved)
                try await Exporter.transpose(files[index], by: key, to: moved) { value in
                    Task { @MainActor in progress(share * (Double(done) + value) / Double(moving.count)) }
                }
                files[index] = moved
            }
            if kind == .soundCraft {
                return .success(try await DAWExporter.soundCraft(project, tracks: files, in: url, progress: report))
            }
            try await DAWExporter.audacity(project, tracks: files, to: url, version: version, progress: report)
            return .success(url)
        } catch {
            return .failure(error)
        }
    }

    func revealInFinder(_ song: Song) {
        let original = song.folder.original(extension: song.sourceExtension)
        let target = FileManager.default.fileExists(atPath: original.path) ? original : song.folder.url
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }
}

extension AppModel {
    /// The version of this build, as people see it.
    static var installedVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// The version whose What's New was last seen.
    private static let whatsNewKey = "whatsNew.lastSeen"

    /// At launch: true at the first launch of a newer version (Help > What's New opens), and remembers
    /// this one. Never in a test, snapshot, or self-test run (APP_STORE).
    func takeWhatsNewAtLaunch() -> Bool {
        guard !Store.isOverridden else { return false }
        let installed = Self.installedVersion
        let lastSeen = UserDefaults.standard.string(forKey: Self.whatsNewKey)
        let hasSongs = ((try? context.fetchCount(FetchDescriptor<Song>())) ?? 0) > 0
        UserDefaults.standard.set(installed, forKey: Self.whatsNewKey)
        return WhatsNewRules.showsAtLaunch(lastSeen: lastSeen, installed: installed, hasSongs: hasSongs)
    }

    /// At launch, the latest release on GitHub. Nothing shows offline, or in a test, snapshot,
    /// or self-test run (APP_STORE).
    func checkForUpdate() async {
        guard !Store.isOverridden else { return }
        var request = URLRequest(url: UpdateRules.releasesURL, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let releases = try? JSONDecoder().decode([AppRelease].self, from: data),
              let release = UpdateRules.update(from: releases, installed: Self.installedVersion, french: HelpText.isFrench) else { return }
        availableRelease = release
    }
}

/// The chord grid of a song (`AppModel.chordGrid`).
struct ChordGridData: Equatable {
    var beats: [Beat]
    var meter: Int
    var bars: [ChordGridBar]
    /// False without chords.json (or while the chords are found again).
    var hasChords: Bool
    var sections: [SongSection]
    var titles: [String]
    /// The sections are the person's (`sections.json`), not guessed.
    var sectionsSaved: Bool
}

/// What the sections' undo steps are registered on.
final class SectionsUndo {}

/// Rename Section, open on a section of a song.
struct SectionRename: Identifiable, Equatable {
    let id = UUID()
    let song: PersistentIdentifier
    let index: Int
    let title: String
}

/// Change Chord, open on one chord of a song.
struct ChordChange: Identifiable, Equatable {
    let id = UUID()
    let song: PersistentIdentifier
    /// The positions chosen in the song, `SongFolder.guitar`.
    let guitar: URL
    /// Where the chord starts in the song.
    let start: Double
    /// The chord as the diagram showed it: with a capo, the shape played.
    let chord: String
    /// How many chords of the song are the same, it included.
    let same: Int
    /// Add Chord: a chord from `start` (an empty cell of the chord grid), `length` long at the end of the song.
    var adding = false
    var length = 0.0
}
