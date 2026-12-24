import AppKit
import SwiftData
import SwiftUI
import SeparatronKit

// Separatron
//   Separatron                      the app
//   APP_STORE=<file> Separatron     use another database (tests, experiments)
//   APP_SNAPSHOT=<dir> Separatron   save a PNG of every sidebar page and Settings tab in light and dark mode, then quit
//   APP_SEED=1 Separatron           fill an empty /tmp store with sample songs (tools/snap.sh)
//   Separatron --selftest           run the self-test on a /tmp store and quit with 0 or 1 (tools/selftest.sh)
//   APP_ACCENT=<id> Separatron      run with another accent from Theme.all (UI/Theme.swift)
//   APP_GRID=1 Separatron           draw the 8 pt grid and the layout probes over the window

@main
struct SeparatronApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel(container: Store.makeContainer())

    var body: some Scene {
        Window("Separatron", id: "main") {
            ContentView()
                .environment(model)
                .themed()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .frame(minWidth: 960, minHeight: 560)
        }
        .modelContainer(model.container)
        .defaultSize(width: 1360, height: 860)
        .windowToolbarStyle(.unified)
        .commands {
            HelpCommands()
            SidebarCommands()
            ToolbarCommands()
            CommandGroup(replacing: .newItem) {
                Button("Import…") { model.chooseFilesToImport() }
                    .keyboardShortcut("o")
                Button("Import from YouTube…") { model.startYouTubeImport() }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                    .disabled(model.youTubeImport != nil)
                Button("New Playlist") { model.newPlaylist() }
                    .keyboardShortcut("n")
                Button("Add Songs to Playlist…") { model.addingSongsTo = model.selectedPlaylist }
                    .keyboardShortcut("a", modifiers: [.command, .shift])
                    .disabled(model.selectedPlaylist == nil)
                Button("Delete Playlist…") { model.pendingPlaylistDeletion = model.selectedPlaylist }
                    .disabled(model.selectedPlaylist == nil)
            }
            CommandGroup(after: .importExport) {
                Button("Export…") { model.exporting = model.selectedSong }
                    .keyboardShortcut("e")
                    .disabled(!model.canExport(model.selectedSong))
                Button("Export Lyrics as PDF or Word…") { model.exportingLyricsPDF = model.selectedSong }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(!model.canExportLyricsPDF(model.selectedSong))
                Button("Export Chord Grid as PDF…") { model.exportingChordGridPDF = model.selectedSong }
                    .keyboardShortcut("p", modifiers: [.command, .option])
                    .disabled(!model.canExportChordGridPDF(model.selectedSong))
            }
            CommandGroup(after: .pasteboard) {
                Divider()
                Button("Find Songs") { model.searchFocusRequest += 1 }
                    .keyboardShortcut("f")
                Button("Edit Song…") {
                    model.editingSong = model.selectedSong
                }
                .keyboardShortcut("i")
                .disabled(model.selectedSong == nil)
                Button("Delete Song…") {
                    // Command-Delete in a text field deletes to the start of the line.
                    if let text = NSApp.keyWindow?.firstResponder as? NSTextView {
                        text.deleteToBeginningOfLine(nil)
                    } else if let song = model.selectedSong {
                        model.requestDelete(song)
                    }
                }
                .keyboardShortcut(.delete)
                .disabled(model.selectedSong == nil)
                Button("Show in Finder") {
                    if let song = model.selectedSong { model.revealInFinder(song) }
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(model.selectedSong == nil)
                Divider()
                AddToPlaylistMenu(songs: model.selectedSong.map { [$0] } ?? [])
                    .environment(model)
                Button("Remove from Playlist") {
                    if let song = model.selectedSong, let playlist = model.selectedPlaylist { model.remove(song, from: playlist) }
                }
                .keyboardShortcut(.delete, modifiers: [.command, .option])
                .disabled(model.selectedSong == nil || model.selectedPlaylist == nil)
            }
            CommandMenu("Playback") {
                Button(model.player.isPlaying ? "Pause" : "Play") {
                    // Space in a text field types a space.
                    if let text = NSApp.keyWindow?.firstResponder as? NSTextView {
                        text.insertText(" ", replacementRange: text.selectedRange())
                    } else {
                        model.player.togglePlayback()
                    }
                }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(!model.player.hasTracks)
                Button("Go to Start") {
                    if let text = NSApp.keyWindow?.firstResponder as? NSTextView {
                        text.moveToBeginningOfLine(nil)
                    } else {
                        model.player.returnToStart()
                    }
                }
                .keyboardShortcut(.leftArrow)
                .disabled(!model.player.hasTracks)
                Button("Back 5 Seconds") { model.player.skip(by: -5) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                    .disabled(!model.player.hasTracks)
                Button("Forward 5 Seconds") { model.player.skip(by: 5) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                    .disabled(!model.player.hasTracks)
                Divider()
                Button("Louder") { model.player.masterVolume += 0.1 }
                    .keyboardShortcut(.upArrow)
                    .disabled(model.player.masterVolume >= MixRules.maxMasterVolume)
                Button("Softer") { model.player.masterVolume -= 0.1 }
                    .keyboardShortcut(.downArrow)
                    .disabled(model.player.masterVolume <= 0)
                Divider()
                Button("Slower") { model.player.rate = PlaybackSpeed.slower(than: model.player.rate) }
                    .keyboardShortcut("[")
                    .disabled(model.player.rate <= PlaybackSpeed.range.lowerBound)
                Button("Faster") { model.player.rate = PlaybackSpeed.faster(than: model.player.rate) }
                    .keyboardShortcut("]")
                    .disabled(model.player.rate >= PlaybackSpeed.range.upperBound)
                Button("Normal Speed") { model.player.rate = PlaybackSpeed.normal }
                    .keyboardShortcut("0", modifiers: [.command, .option])
                    .disabled(model.player.rate == PlaybackSpeed.normal)
                Divider()
                Toggle("Loop", isOn: Binding(get: { model.player.isLooping }, set: { model.player.isLooping = $0 }))
                    .keyboardShortcut("l")
                Button("Set Loop Start") {
                    // I in a text field types an I.
                    if !TextInput.type("i") { model.setLoopEdge(start: true) }
                }
                .keyboardShortcut("i", modifiers: [])
                .disabled(!model.player.hasTracks)
                Button("Set Loop End") {
                    if !TextInput.type("o") { model.setLoopEdge(start: false) }
                }
                .keyboardShortcut("o", modifiers: [])
                .disabled(!model.player.hasTracks)
                Button("Clear Loop") { model.clearLoop() }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                    .disabled(model.player.loopRegion == nil)
                Divider()
                Toggle("Metronome", isOn: Binding(get: { model.player.metronomeOn }, set: { model.player.metronomeOn = $0 }))
                    .keyboardShortcut("b")
                Toggle("Count-In", isOn: Binding(get: { model.player.countInOn }, set: { model.player.countInOn = $0 }))
                    .keyboardShortcut("b", modifiers: [.command, .option, .shift])
                Menu("Count-In Options") { CountInOptions(player: model.player) }
            }
            CommandMenu("Track") {
                Button("Previous Track") { model.moveStemSelection(by: -1) }
                    .keyboardShortcut(.upArrow, modifiers: [.option])
                    .disabled(model.selectedSong?.state != .separated)
                Button("Next Track") { model.moveStemSelection(by: 1) }
                    .keyboardShortcut(.downArrow, modifiers: [.option])
                    .disabled(model.selectedSong?.state != .separated)
                Divider()
                Toggle("Track On", isOn: Binding(
                    get: { !(model.selectedStemRecord?.isMuted ?? true) },
                    set: { value in
                        // M in a text field types an M.
                        if !TextInput.type("m") { model.selectedStemRecord?.isMuted = !value }
                    }))
                    .keyboardShortcut("m", modifiers: [])
                    .disabled(model.selectedStemRecord == nil)
                Button("Solo Track") {
                    // S in a text field types an S.
                    if !TextInput.type("s"), let stem = model.selectedStemRecord { model.solo([stem]) }
                }
                .keyboardShortcut("s", modifiers: [])
                .disabled(model.selectedStemRecord == nil)
                Divider()
                Button("Rename Track…") {
                    if let stem = model.selectedStemRecord { model.startRenaming(stem) }
                }
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(model.selectedStemRecord == nil)
                Button(model.canGroupSelection && model.selectedStemRecord?.group == nil
                       ? "Put Track Back in Group" : "Take Track Out of Group") { model.toggleGrouping() }
                    .keyboardShortcut("j", modifiers: [.command, .shift, .option])
                    .disabled(!model.canGroupSelection)
                Divider()
                Button(model.canJoinGuitars ? "Join the Guitars" : "Split the Guitars…") { model.splitOrJoinGuitars() }
                    .keyboardShortcut("g", modifiers: [.command, .shift, .option])
                    .disabled(!model.canJoinGuitars && !model.canSplitGuitars)
                Button(model.guitarsExpanded ? "Hide Guitar Tracks" : "Show Guitar Tracks") {
                    withAnimation { model.guitarsExpanded.toggle() }
                }
                .keyboardShortcut("j", modifiers: [.command, .shift])
                .disabled(model.selectedSong?.parts(of: .guitars).isEmpty ?? true)
                Button(model.drumsExpanded ? "Hide Drum Tracks" : "Show Drum Tracks") {
                    withAnimation { model.drumsExpanded.toggle() }
                }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(model.selectedSong?.parts(of: .drums).isEmpty ?? true)
                Toggle("Drum Tracks On", isOn: Binding(
                    get: { model.drumParts.contains { !$0.isMuted } },
                    set: { model.setDrums(on: $0) }))
                    .keyboardShortcut("d", modifiers: [.command, .shift, .option])
                    .disabled(model.drumParts.isEmpty)
                Divider()
                Button("Turn All Tracks Off") { model.muteAll() }
                    .keyboardShortcut("m", modifiers: [.command, .shift, .option])
                    .disabled(!model.hasUnmutedTrack)
                Button("Turn All Tracks On") { model.unmuteAll() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                    .disabled(!model.hasMutedTrack)
            }
            CommandMenu("Song") {
                Button("Separate") {
                    if let song = model.selectedSong {
                        model.separation.separate(song, preset: song.preset ?? model.defaultPreset)
                    }
                }
                .keyboardShortcut(.return)
                .disabled(model.selectedSong.map { model.separation.isBusy(with: $0) } ?? true)
                Menu("Separate With") {
                    ForEach(SeparationPreset.allCases) { preset in
                        Button(preset.displayName) {
                            if let song = model.selectedSong { model.separation.separate(song, preset: preset) }
                        }
                    }
                }
                .disabled(model.selectedSong.map { model.separation.isBusy(with: $0) } ?? true)
                Button("Cancel Separation") {
                    if let song = model.selectedSong { model.separation.cancel(song) }
                }
                .keyboardShortcut(".")
                .disabled(!(model.selectedSong.map { model.separation.isBusy(with: $0) } ?? false))
                Divider()
                Button("Find Chords Again") {
                    if let song = model.selectedSong { model.findChordsAgain(song) }
                }
                .keyboardShortcut("k", modifiers: [.command, .option])
                .disabled(model.isEditingLyrics || !(model.selectedSong.map { $0.state == .separated && !model.separation.isFindingChords($0) && !model.separation.isBusy(with: $0) } ?? false))
                Button("Find Lyrics Again") {
                    if let song = model.selectedSong { model.separation.findLyrics(song) }
                }
                .keyboardShortcut("l", modifiers: [.command, .option])
                .disabled(model.isEditingLyrics || !(model.selectedSong.map { $0.state == .separated && !model.separation.isFindingLyrics($0) && !model.separation.isBusy(with: $0) } ?? false))
                Button("Find Tempo Again") {
                    if let song = model.selectedSong { model.separation.findTempo(song) }
                }
                .keyboardShortcut("b", modifiers: [.command, .option])
                .disabled(model.isEditingLyrics || !model.canFindTempo(model.selectedSong))
                Button("Set Tempo…") { model.showingTempo = true }
                    .keyboardShortcut("b", modifiers: [.command, .shift])
                    .disabled(model.selectedSong?.state != .separated)
                Button("Change Chord…") { model.changeChord() }
                    .keyboardShortcut("g", modifiers: [.command, .option])
                    .disabled(!model.canChangeChord(model.selectedSong))
                Menu("Sections") { SectionMenu().environment(model) }
                    .disabled(!model.canChangeSections(model.selectedSong))
                Divider()
                Menu("Key") {
                    KeyPicker(song: model.selectedSong)
                        .environment(model)
                }
                .disabled(!model.canSetKey(model.selectedSong))
                Button("Raise Key") { model.moveKey(by: 1) }
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option, .shift])
                    .disabled(!model.canMoveKey(by: 1))
                Button("Lower Key") { model.moveKey(by: -1) }
                    .keyboardShortcut(.downArrow, modifiers: [.command, .option, .shift])
                    .disabled(!model.canMoveKey(by: -1))
                Button("Original Key") { model.setKey(0) }
                    .keyboardShortcut("0", modifiers: [.command, .option, .shift])
                    .disabled(!model.canSetKey(model.selectedSong) || model.selectedSong?.keyShift == 0)
                Divider()
                Menu("Capo") {
                    // The menu bar has no window environment: the picker gets the model here.
                    CapoPicker(song: model.selectedSong)
                        .environment(model)
                }
                .disabled(!model.canSetCapo(model.selectedSong))
                Button("Raise Capo") { model.moveCapo(by: 1) }
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                    .disabled(!model.canMoveCapo(by: 1))
                Button("Lower Capo") { model.moveCapo(by: -1) }
                    .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                    .disabled(!model.canMoveCapo(by: -1))
                Divider()
                Button("Edit Lyrics and Chords") { model.startEditingLyrics() }
                    .keyboardShortcut("e", modifiers: [.command, .option])
                    .disabled(!model.canEditLyrics(model.selectedSong))
                Button("Save Lyrics and Chords") { model.saveLyricsEdit() }
                    .keyboardShortcut("s")
                    .disabled(!model.isEditingLyrics || model.lyricsDraft?.isValid != true)
                Button("Cancel Editing") { model.cancelLyricsEdit() }
                    .keyboardShortcut(".", modifiers: [.command, .option])
                    .disabled(!model.isEditingLyrics)
                Button("Move Chord Left") { model.moveOpenChord(by: -1) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                    .disabled(!model.isEditingLyrics || model.openDraftChord == nil)
                Button("Move Chord Right") { model.moveOpenChord(by: 1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                    .disabled(!model.isEditingLyrics || model.openDraftChord == nil)
                Button("Revert to Original Lyrics and Chords…") { model.pendingRevert = model.selectedSong }
                    .keyboardShortcut("e", modifiers: [.command, .option, .shift])
                    .disabled(!(model.selectedSong.map { model.separation.hasOriginal($0) } ?? false))
            }
            ToolsCommands()
            CommandGroup(after: .toolbar) {
                Toggle("Tracks", isOn: Binding(get: { model.detailMode == .tracks }, set: { if $0 { model.detailMode = .tracks } }))
                    .keyboardShortcut("1")
                Toggle("Lyrics", isOn: Binding(get: { model.detailMode == .lyrics }, set: { if $0 { model.detailMode = .lyrics } }))
                    .keyboardShortcut("2")
                Toggle("Chord Grid", isOn: Binding(get: { model.detailMode == .grid }, set: { if $0 { model.detailMode = .grid } }))
                    .keyboardShortcut("3")
                Button("Track Controls") { model.showingTrackControls.toggle() }
                    .keyboardShortcut("t")
                    .disabled(model.detailMode == .tracks || model.selectedSong?.state != .separated || !model.player.hasTracks)
                Divider()
                Toggle("Show Chords", isOn: Binding(get: { model.showsChords }, set: { model.showsChords = $0 }))
                    .keyboardShortcut("k", modifiers: [.command, .shift])
                Toggle("Show Chord Diagrams", isOn: Binding(get: { model.showsChordDiagrams }, set: { model.showsChordDiagrams = $0 }))
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                    // Only with the chords shown, under which they go (always in the chord grid).
                    .disabled(!model.showsChords && model.detailMode != .grid)
                Divider()
                Menu("Sort By") { SongSortMenu(model: model) }
                    .disabled(!(model.sidebar?.isSortable ?? false))
                Divider()
                Button("Zoom In") { model.zoom(by: 2) }
                    .keyboardShortcut("+")
                    .disabled(!model.player.hasTracks)
                Button("Zoom Out") { model.zoom(by: 0.5) }
                    .keyboardShortcut("-")
                    .disabled(model.timeline.zoom <= 1)
                Button("Show Whole Song") { model.timeline.showAll() }
                    .keyboardShortcut("0")
                    .disabled(model.timeline.zoom <= 1)
            }
            CommandGroup(after: .sidebar) {
                Button(model.showInspector ? "Hide Inspector" : "Show Inspector") {
                    model.showInspector.toggle()
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
            }
        }

        Settings {
            SettingsView()
                .environment(model)
                .themed()
        }
        .windowResizability(.contentSize)

        Window("Tuner", id: "tuner") {
            TunerView()
                .environment(model)
                .themed()
        }
        .defaultSize(width: 480, height: 720)
        .windowLevel(.floating)
        // Never open by itself at launch: it turns the microphone on.
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.suppressed)
        // In the Tools menu, not twice.
        .commandsRemoved()

        Window("Separatron Help", id: "help") {
            HelpView()
                .themed()
        }
        .defaultSize(width: 720, height: 760)

        Window("Keyboard Shortcuts", id: "shortcuts") {
            ShortcutsView()
                .themed()
        }
        .defaultSize(width: 480, height: 720)

        Window("What’s New in Separatron", id: "whatsnew") {
            WhatsNewView()
                .themed()
        }
        .defaultSize(width: 560, height: 560)
        .windowResizability(.contentMinSize)

        Window("About Separatron", id: "about") {
            AboutView()
                .themed()
        }
        .windowResizability(.contentSize)
    }
}

/// Plain-letter shortcuts give the letter back to a text field being edited.
enum TextInput {
    /// Types `text` when a text field has focus and returns true.
    static func type(_ text: String) -> Bool {
        guard let field = NSApp.keyWindow?.firstResponder as? NSTextView else { return false }
        field.insertText(text, replacementRange: field.selectedRange())
        return true
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Started from a terminal, the process is not a foreground app yet.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        ProcessRunner.terminateAll()
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }
}

/// Where the data lives:
///   ~/Library/Application Support/Separatron/Separatron.store   the database
///   ~/Library/Application Support/Separatron/songs/<uuid>/      audio files (SongFolder)
/// With APP_STORE=/tmp/x.store the audio files go to /tmp/x-library/.
nonisolated enum Store {
    /// True when APP_STORE points somewhere else (tests, snapshots, seed data).
    static var isOverridden: Bool {
        !(ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty
    }

    static var url: URL {
        if let path = ProcessInfo.processInfo.environment["APP_STORE"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        let dir = URL.applicationSupportDirectory.appending(path: "Separatron", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "Separatron.store")
    }

    /// Folder for audio files, runtime, and models.
    static var libraryRoot: URL {
        let root = isOverridden
            ? url.deletingPathExtension().appendingPathExtension("library")
            : url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    /// App Support folder for things that are not user data (runtime, models).
    /// Always the real one, so test runs share the 1 GB runtime.
    static var supportRoot: URL {
        let dir = URL.applicationSupportDirectory.appending(path: "Separatron", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @MainActor
    static func makeContainer() -> ModelContainer {
        do {
            return try ModelContainer(for: Song.self, Stem.self, Playlist.self, configurations: ModelConfiguration(url: url))
        } catch {
            let isAutomated = SelfTest.requested || !(ProcessInfo.processInfo.environment["APP_SNAPSHOT"] ?? "").isEmpty
            if !isAutomated {
                let alert = NSAlert()
                alert.alertStyle = .critical
                alert.messageText = String(localized: "Separatron couldn’t open its library database.")
                alert.informativeText = error.localizedDescription
                alert.addButton(withTitle: String(localized: "Continue Temporarily"))
                alert.addButton(withTitle: String(localized: "Show in Finder"))
                if alert.runModal() == .alertSecondButtonReturn {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }
            // Fall back to an in-memory container rather than crashing with fatalError.
            return try! ModelContainer(for: Song.self, Stem.self, Playlist.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
    }
}
