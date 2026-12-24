import AppKit
import PDFKit
import IOKit.pwr_mgt
import SwiftData
import SwiftUI
import SeparatronKit

/// Screenshot mode for agents.
///   APP_STORE=/tmp/test.store APP_SNAPSHOT=/tmp/shots ~/Applications/Separatron.app/Contents/MacOS/Separatron
/// writes <page>-light.png and <page>-dark.png for every sidebar page, and
/// settings-<tab>-light.png and settings-<tab>-dark.png for every Settings tab, then quits.
/// Each PNG gets a <page>-<mode>-layout.json with the grid probes (tools/check-layout.swift).
/// APP_SNAPSHOT_PAGES=all,starred limits the pages. Add "settings" to include Settings,
/// "export" for the export sheet, "youtube" for the Import from YouTube sheet (link, downloading, failed), "importsheet" for the import sheet, "addsongs" for a playlist's Add Songs sheet, "editsong" for the Edit Song sheet and its artist suggestions, "volume" for the master volume popover, "tempo" for the tempo popover, "guitars" for the explanation beside the guitar track and Rename Track, "countin" for the count before the song over each page (silent), "changechord" for Change Chord and a new position (with APP_SEED_CHORDS=on), "trackcontrols" for the tracks popover under the lyrics, "lyricsedit" for the lyrics editor, a line with the caret (lyricstyping), a chord's popover, and the Revert to Original choice (printed), "gridpdf" for the chord grid and the Export Chord Grid as PDF window, "lyricspdf" for the Export Lyrics as PDF window and page 1 of the PDF (one and two columns, two sizes), "lyricsclicks" to drive the lyrics editor with real clicks and drags and print CHECK lines, "spacekey" to press Space four times and print whether it plays, "muteprobe" to click a track's switch while playing and print how fast it answers, "playlist" for the first playlist, "tuner" for Tools > Tuner with a string too low, then in tune (no microphone), "help" for Help > Separatron Help and Keyboard Shortcuts (help-light.png, shortcuts-dark.png…). APP_SNAPSHOT_IMPORT=<audio file> imports it and captures the list. APP_SNAPSHOT_SEPARATE=<audio file> imports it with Fast, separates it, and captures the song.
/// Add APP_ACCENT=<id> to see the pages in another accent, APP_SNAPSHOT_SIZE=<width>x<height> for the window's size,
/// APP_SNAPSHOT_SIDEBAR=hidden to fold the sidebar. Opened with `open --env …`, the window is active, as people see it.
enum Snapshot {
    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction, openWindow: OpenWindowAction) {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["APP_SNAPSHOT"], !dir.isEmpty else { return }
        // Snapshots never run against the real database.
        guard Store.isOverridden else {
            print("SNAPSHOT refused: set APP_STORE to a file in /tmp")
            NSApp.terminate(nil)
            return
        }
        // One line at a time, so a log file shows how far a stuck run got.
        setvbuf(stdout, nil, _IOLBF, 0)
        let only = env["APP_SNAPSHOT_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
        Task {
            // A sleeping display gives screencapture nothing. Declaring user
            // activity wakes it; the assertion keeps it on until the run quits.
            var activity: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("Snapshots" as CFString, kIOPMUserActiveLocal, &activity)
            var awake: IOPMAssertionID = 0
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), "Snapshots" as CFString, &awake)
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            // APP_SNAPSHOT_SIZE=1360x1000: the window's size, whatever this Mac remembers.
            if let size = env["APP_SNAPSHOT_SIZE"]?.split(separator: "x").compactMap({ Double($0) }), size.count == 2,
               let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) {
                window.setContentSize(NSSize(width: size[0], height: size[1]))
                window.center()
                // On a Retina display when there is one, for shots at twice the size.
                if (window.screen?.backingScaleFactor ?? 2) < 2,
                   let retina = NSScreen.screens.first(where: { $0.backingScaleFactor >= 2 }) {
                    let area = retina.visibleFrame
                    window.setFrameOrigin(NSPoint(x: area.midX - window.frame.width / 2, y: area.midY - window.frame.height / 2))
                }
            }
            // APP_SNAPSHOT_SIDEBAR=hidden folds the sidebar, as in the README's screenshots.
            if env["APP_SNAPSHOT_SIDEBAR"] == "hidden" {
                // Folded, whatever the window remembers (a toggle would open it again).
                let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet })
                for split in splitViews(in: window?.contentView) {
                    (split.delegate as? NSSplitViewController)?.splitViewItems
                        .first { $0.behavior == .sidebar }?.isCollapsed = true
                }
                // The song list has the focus, as after a click on a song: its selection in the accent color.
                try? await Task.sleep(for: .seconds(0.5))
                if let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }),
                   let list = tables(in: window.contentView).first(where: { $0.visibleRect.width > 0 }) {
                    window.makeFirstResponder(list)
                }
            }
            try? await Task.sleep(for: .seconds(1.5))
            for mode in ["light", "dark"] {
                NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                // The filters, then the first playlist of the seed data.
                let pages = SidebarItem.filters + model.playlists.prefix(1).map { SidebarItem.playlist($0.persistentModelID) }
                for page in pages where only?.contains(page.name) ?? true {
                    model.sidebar = page
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/\(page.name)-\(mode).png")
                }
            }
            // A song just imported, at the top of the list (APP_SNAPSHOT_IMPORT=<audio file>).
            if let file = env["APP_SNAPSHOT_IMPORT"], !file.isEmpty {
                model.sidebar = .all
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    await model.importFiles([URL(fileURLWithPath: file)])
                    try? await Task.sleep(for: .seconds(1.5))
                    capture(to: "\(dir)/import-\(mode).png")
                }
            }
            // APP_SNAPSHOT_SEPARATE=<audio file>: the whole import, as a person does it.
            // The sheet with the file, Fast, Import, then the separation to the end.
            if let file = env["APP_SNAPSHOT_SEPARATE"], !file.isEmpty {
                model.sidebar = .all
                await model.requestImport([URL(fileURLWithPath: file)])
                model.importPreset = .fast
                try? await Task.sleep(for: .seconds(1))
                model.confirmImport()
                var waited = 0
                while waited < 600 {
                    try? await Task.sleep(for: .seconds(2))
                    waited += 2
                    let songs = (try? model.container.mainContext.fetch(FetchDescriptor<Song>())) ?? []
                    if let song = songs.first(where: { $0.sourceFileName == URL(fileURLWithPath: file).lastPathComponent }) {
                        if model.selection != song.id { model.selection = song.id }
                        if song.state == .separated || song.state == .failed {
                            print("SNAPSHOT separation ended: \(song.state) \(song.lastError ?? "")")
                            break
                        }
                    }
                }
                try? await Task.sleep(for: .seconds(3))
                capture(to: "\(dir)/separate.png")
            }
            // The import sheet, with two files.
            if only?.contains("importsheet") == true {
                model.sidebar = .all
                model.importPreset = model.defaultPreset
                model.importDrafts = [
                    ImportDraft(url: URL(fileURLWithPath: "/Music/05 La Fin Du Show.flac"), title: "La Fin Du Show", artist: "Les Cowboys Fringants"),
                    ImportDraft(url: URL(fileURLWithPath: "/Music/demo_take_3.wav"), title: "demo take 3", artist: ""),
                ]
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/importsheet-\(mode).png", window: NSApp.windows.first(where: \.isSheet))
                }
                // Import closes the sheet while a field is being edited.
                // The app must survive it (it once crashed with Index out of range).
                if let sheet = NSApp.windows.first(where: \.isSheet),
                   let artist = textFields(in: sheet.contentView).dropFirst().first {
                    sheet.makeFirstResponder(artist)
                    (sheet.firstResponder as? NSTextView)?.insertText("e", replacementRange: NSRange(location: NSNotFound, length: 0))
                    try? await Task.sleep(for: .seconds(0.5))
                }
                print("SNAPSHOT typed in the artist field")
                // Down arrow and Return pick the first suggestion.
                if let sheet = NSApp.windows.first(where: \.isSheet) {
                    press(125, "\u{F701}", in: sheet)
                    try? await Task.sleep(for: .seconds(0.5))
                    press(36, "\r", in: sheet)
                    try? await Task.sleep(for: .seconds(0.5))
                    let artist = textFields(in: sheet.contentView).dropFirst().first?.stringValue ?? "?"
                    print("SNAPSHOT artist after picking a suggestion: \(artist)")
                }
                // Import empties the drafts while the artist field is still being edited.
                model.confirmImport()
                try? await Task.sleep(for: .seconds(1))
                print("SNAPSHOT after Import: drafts \(model.importDrafts.count), visible sheets \(NSApp.windows.filter { $0.isSheet && $0.isVisible }.map { "\($0.className) \($0.frame.size)" })")
            }
            // The Add Songs sheet of the first playlist.
            if only?.contains("addsongs") == true, let playlist = model.playlists.first {
                model.sidebar = .playlist(playlist.persistentModelID)
                model.addingSongsTo = playlist
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/addsongs-\(mode).png", window: NSApp.windows.first(where: \.isSheet))
                }
                model.addingSongsTo = nil
                try? await Task.sleep(for: .seconds(0.5))
            }
            // The Edit Song sheet on the selected song, then its artist suggestions after typing "e".
            if only?.contains("editsong") == true, let song = model.selectedSong {
                model.sidebar = .all
                model.editingSong = song
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/editsong-\(mode).png", window: NSApp.windows.first(where: \.isSheet))
                }
                if let sheet = NSApp.windows.first(where: \.isSheet),
                   let artist = textFields(in: sheet.contentView).dropFirst().first {
                    sheet.makeFirstResponder(artist)
                    if let editor = sheet.firstResponder as? NSTextView {
                        editor.selectAll(nil)
                        editor.insertText("e", replacementRange: editor.selectedRange())
                    }
                    try? await Task.sleep(for: .seconds(1))
                    // The suggestions open in a window of their own.
                    let popup = NSApp.windows.first { $0.isVisible && $0 !== sheet && !$0.canBecomeMain && $0.frame.maxY <= sheet.frame.maxY && $0.frame.height > 20 }
                    print("SNAPSHOT suggestions window: \(popup.map { "\($0.className) \($0.frame)" } ?? "none")")
                    if let popup { capture(to: "\(dir)/editsong-suggestions.png", window: popup) }
                }
                model.editingSong = nil
                try? await Task.sleep(for: .seconds(0.5))
            }
            // The master volume popover under the speaker in the play bar.
            if only?.contains("volume") == true {
                model.sidebar = .all
                model.player.masterVolume = 0.7
                model.showingMasterVolume = true
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    let popover = NSApp.windows.first { $0.isVisible && $0.className.contains("Popover") }
                    print("SNAPSHOT volume popover: \(popover.map { "\($0.frame)" } ?? "none")")
                    capture(to: "\(dir)/volume-\(mode).png", window: popover)
                }
                model.showingMasterVolume = false
                try? await Task.sleep(for: .seconds(0.5))
            }
            // Change Chord, on the chord playing (with APP_SEED_CHORDS=on): the picker, then a new position being drawn.
            if only?.contains("changechord") == true {
                model.sidebar = .all
                model.showsChords = true
                model.showsChordDiagrams = true
                try? await Task.sleep(for: .seconds(1))
                model.changeChord()
                print("SNAPSHOT change chord: \(model.changingChord.map { "\($0.chord), \($0.same) alike" } ?? "none")")
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/changechord-\(mode).png", window: NSApp.windows.first(where: \.isSheet))
                }
                // Again, on New Position with a few fingers down.
                model.changingChord = nil
                try? await Task.sleep(for: .seconds(0.8))
                model.chordPickerSample = true
                model.changeChord()
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/changechord-new-\(mode).png", window: NSApp.windows.first(where: \.isSheet))
                }
                model.chordPickerSample = false
                model.changingChord = nil
                try? await Task.sleep(for: .seconds(0.5))
            }
            // The tempo popover beside the speed in the play bar.
            if only?.contains("tempo") == true {
                model.sidebar = .all
                model.showingTempo = true
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    let popover = NSApp.windows.first { $0.isVisible && $0.className.contains("Popover") }
                    print("SNAPSHOT tempo popover: \(popover.map { "\($0.frame)" } ?? "none")")
                    capture(to: "\(dir)/tempo-\(mode).png", window: popover)
                }
                model.showingTempo = false
                try? await Task.sleep(for: .seconds(0.5))
            }
            // The explanation beside the guitar track, then Rename Track.
            if only?.contains("guitars") == true {
                model.sidebar = .all
                model.drumsExpanded = false
                model.showingGuitarSplit = true
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    let popover = NSApp.windows.first { $0.isVisible && $0.className.contains("Popover") }
                    print("SNAPSHOT guitars popover: \(popover.map { "\($0.frame)" } ?? "none")")
                    capture(to: "\(dir)/guitars-\(mode).png", window: popover)
                }
                model.showingGuitarSplit = false
                try? await Task.sleep(for: .seconds(0.5))
                if let guitar = model.selectedSong?.stems.first(where: { $0.kind == .guitar }) {
                    model.startRenaming(guitar)
                    try? await Task.sleep(for: .seconds(1))
                    captureOnScreen(to: "\(dir)/renametrack-dark.png", window: NSApp.windows.first(where: \.isSheet))
                    model.renamingTrack = nil
                    try? await Task.sleep(for: .seconds(0.5))
                }
            }
            // The count before the song, over the tracks, the lyrics, and the chord grid.
            if only?.contains("countin") == true {
                model.sidebar = .all
                let player = model.player
                let volume = player.masterVolume
                player.masterVolume = 0
                player.countInOn = true
                player.countInBars = 2
                for page in [AppModel.DetailMode.tracks, .lyrics, .grid] {
                    model.detailMode = page
                    for mode in ["light", "dark"] {
                        NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                        try? await Task.sleep(for: .seconds(1))
                        player.seek(to: 21)
                        player.togglePlayback()
                        try? await Task.sleep(for: .seconds(0.8))
                        print("SNAPSHOT countin \(page.rawValue): \(player.countNumber.map(String.init) ?? "none")")
                        capture(to: "\(dir)/countin-\(page.rawValue)-\(mode).png")
                        player.pause()
                    }
                }
                player.countInOn = false
                player.countInBars = 1
                player.masterVolume = volume
                model.detailMode = .tracks
            }
            // The chord grid, a few bars in, with a loop; then Rename Section.
            if only?.contains("grid") == true {
                model.sidebar = .all
                model.detailMode = .grid
                model.showsChordDiagrams = false
                try? await Task.sleep(for: .seconds(1))
                model.player.seek(to: 21)
                model.player.loopRegion = LoopRegion(from: 24, to: 32, duration: model.player.duration)
                model.player.isLooping = true
                try? await Task.sleep(for: .seconds(1))
                if let song = model.selectedSong {
                    let grid = model.chordGrid(of: song)
                    print("SNAPSHOT grid: \(grid.bars.count) bars of \(grid.meter), sections \(grid.titles)")
                }
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/grid-\(mode).png")
                }
                model.renameSection(1)
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/renamesection-\(mode).png", window: NSApp.windows.first(where: \.isSheet))
                }
                model.renamingSection = nil
                model.player.loopRegion = nil
                model.detailMode = .tracks
                try? await Task.sleep(for: .seconds(0.5))
            }
            // The chord grid where the playhead is (APP_SEED_POSITION), then File > Export Chord Grid as PDF.
            if only?.contains("gridpdf") == true {
                model.sidebar = .all
                model.detailMode = .grid
                model.showsChordDiagrams = false
                try? await Task.sleep(for: .seconds(2))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/gridview-\(mode).png")
                }
                model.exportingChordGridPDF = model.selectedSong
                try? await Task.sleep(for: .seconds(1.5))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/gridpdf-\(mode).png", window: NSApp.windows.first(where: \.isSheet))
                }
                model.exportingChordGridPDF = nil
                model.detailMode = .tracks
                try? await Task.sleep(for: .seconds(0.5))
            }
            // The tracks popover of the player under the lyrics.
            if only?.contains("trackcontrols") == true {
                model.sidebar = .all
                model.detailMode = .lyrics
                // The button must be there first, or its popover sometimes doesn't open.
                try? await Task.sleep(for: .seconds(0.8))
                model.showingTrackControls = true
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    let popover = NSApp.windows.first { $0.isVisible && $0.className.contains("Popover") }
                    print("SNAPSHOT track controls popover: \(popover.map { "\($0.frame)" } ?? "none")")
                    capture(to: "\(dir)/trackcontrols-\(mode).png", window: popover)
                }
                model.showingTrackControls = false
                try? await Task.sleep(for: .seconds(0.5))
            }
            // The lyrics being edited, then a chord's popover.
            if only?.contains("lyricsedit") == true {
                model.sidebar = .all
                model.detailMode = .lyrics
                try? await Task.sleep(for: .seconds(1))
                model.startEditingLyrics()
                // A corrected chord, and one with a name that can't be read.
                if var draft = model.lyricsDraft, draft.lines.count > 1 {
                    if let first = draft.lines[0].chords.first { draft.rename(first.id, to: "Cmaj7") }
                    let added = draft.addChord(line: 1, word: 0)
                    draft.rename(added, to: "Hm")
                    model.lyricsDraft = draft
                }
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/lyricsedit-\(mode).png")
                }
                // The second line with the caret in it: nothing moves.
                model.lyricsFocusRequest = model.lyricsDraft?.lines[safe: 1]?.id
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/lyricstyping-\(mode).png")
                }
                let responder = NSApp.windows.compactMap { $0.firstResponder as? LyricLineTextView }.first
                print("SNAPSHOT typing: \(responder.map { "caret at \($0.selectedRange().location) in \"\($0.string)\"" } ?? "no line has the keyboard"), typing \(model.lyricsTyping == model.lyricsDraft?.lines[safe: 1]?.id)")
                NSApp.keyWindow?.makeFirstResponder(nil)
                model.openDraftChord = model.lyricsDraft?.lines.first?.chords.first?.id
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    let popover = NSApp.windows.first { $0.isVisible && $0.className.contains("Popover") }
                    print("SNAPSHOT chord popover: \(popover.map { "\($0.frame)" } ?? "none")")
                    capture(to: "\(dir)/chordpopover-\(mode).png", window: popover)
                }
                model.cancelLyricsEdit()
                try? await Task.sleep(for: .seconds(0.5))
                // Words and chords saved, then Revert to Original: which to put back.
                model.startEditingLyrics()
                if var draft = model.lyricsDraft, let song = model.selectedSong, let first = draft.lines.first?.chords.first {
                    draft.setText(draft.lines[0].text + " yeah", ofLine: 0)
                    draft.step(first.id, by: 1)
                    model.lyricsDraft = draft
                    model.saveLyricsEdit()
                    model.pendingRevert = song
                    try? await Task.sleep(for: .seconds(1))
                    // An alert draws itself on screen only: its words and buttons, as text.
                    @MainActor func texts(_ view: NSView) -> [String] {
                        let own = (view as? NSButton).map { ["[\($0.title)]"] } ?? (view as? NSTextField).map { [$0.stringValue] } ?? []
                        return own + view.subviews.flatMap(texts)
                    }
                    let sheet = NSApp.windows.first { $0.isVisible && $0.isSheet }
                    print("SNAPSHOT revert dialog says: \(sheet?.contentView.map(texts) ?? [])")
                    model.pendingRevert = nil
                    model.revertLyrics(song)
                    try? await Task.sleep(for: .seconds(0.5))
                }
            }
            // The lyrics editor driven with real clicks, drags, and keys (EditorProbe).
            if only?.contains("lyricsclicks") == true {
                await EditorProbe.run(model: model, dir: dir)
            }
            // A track's switch clicked while the song plays: how fast it answers (MuteProbe).
            if only?.contains("muteprobe") == true {
                await MuteProbe.run(model: model)
            }
            // Space plays and pauses, whatever has focus: a song in the list, a waveform click, a track's switch.
            if only?.contains("spacekey") == true, let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) {
                model.sidebar = .all
                NSApp.activate()
                window.makeKeyAndOrderFront(nil)
                try? await Task.sleep(for: .seconds(1))
                for step in 1...4 {
                    // Posted, not sent: through the event queue like a real key, so key monitors see it.
                    for type in [NSEvent.EventType.keyDown, .keyUp] {
                        if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil, characters: " ",
                                                        charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49) {
                            NSApp.postEvent(event, atStart: false)
                        }
                    }
                    try? await Task.sleep(for: .seconds(0.5))
                    print("SNAPSHOT space \(step): playing \(model.player.isPlaying)")
                }
                model.player.pause()
            }
            // Lyrics as a PDF: the export window, and page 1 of the PDF in one
            // and two columns, at a small and a large size, with paragraphs.
            if only?.contains("lyricspdf") == true, let song = model.selectedSong {
                model.sidebar = .all
                model.detailMode = .lyrics
                if var lyrics = LyricsFile.load(from: song.folder.lyrics) {
                    let text = stride(from: 0, to: lyrics.lines.count, by: 4).map { start in
                        lyrics.lines[start ..< min(start + 4, lyrics.lines.count)].map(\.text).joined(separator: "\n")
                    }.joined(separator: "\n\n")
                    lyrics.lines = LyricsLayout.paragraphs(from: text, in: lyrics.lines)
                    try? lyrics.save(to: song.folder.lyrics)
                }
                let lines = LyricsFile.load(from: song.folder.lyrics)?.lines ?? []
                let chords = song.chords() ?? []
                // The Word document too (lyrics-word.docx), and its preview (lyricsword-…).
                var docxOptions = LyricsPDFOptions(columns: 2, fontSize: 10, boldChords: true)
                docxOptions.word = true
                try? LyricsPDF.makeDocx(title: song.title, artist: song.artist, lines: lines, chords: chords, capo: song.chordOffset, details: song.printedDetails, options: docxOptions)
                    .write(to: URL(fileURLWithPath: "\(dir)/lyrics-word.docx"))
                for (columns, size, margin, word) in [(1, 10.0, 54.0, false), (2, 10.0, 54.0, false), (2, 18.0, 54.0, false), (2, 10.0, 144.0, false),
                                                      (1, 12.0, 54.0, true), (2, 10.0, 54.0, true)] {
                    var options = LyricsPDFOptions(columns: columns, fontSize: size, boldChords: true)
                    options.topMargin = margin
                    options.bottomMargin = margin
                    options.word = word
                    let pdf = LyricsPDF.make(title: song.title, artist: song.artist, lines: lines, chords: chords, capo: song.chordOffset, details: song.printedDetails, options: options)
                    let name = "\(dir)/\(word ? "lyricsword" : "lyricspdf")-\(columns)col-\(Int(size))pt" + (margin == 54 ? "" : "-margins\(Int(margin))")
                    try? pdf.data.write(to: URL(fileURLWithPath: name + ".pdf"))
                    if let page = PDFDocument(data: pdf.data)?.page(at: 0) {
                        let bounds = page.bounds(for: .mediaBox)
                        let image = page.thumbnail(of: NSSize(width: bounds.width * 2, height: bounds.height * 2), for: .mediaBox)
                        if let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                            try? png.write(to: URL(fileURLWithPath: name + ".png"))
                        }
                    }
                    print("SNAPSHOT lyrics PDF \(columns) column(s), \(Int(size)) pt: \(pdf.pages) page(s)")
                }
                model.exportingLyricsPDF = song
                try? await Task.sleep(for: .seconds(1.5))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/lyricspdf-\(mode).png", window: NSApp.windows.first(where: \.isSheet))
                }
                // ⌘0: a whole page in the preview, then ⌘- once.
                if let sheet = NSApp.windows.first(where: \.isSheet) {
                    for key in ["0", "-"] {
                        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                                        windowNumber: sheet.windowNumber, context: nil, characters: key,
                                                        charactersIgnoringModifiers: key, isARepeat: false, keyCode: key == "0" ? 29 : 27) {
                            NSApp.sendEvent(event)
                        }
                        try? await Task.sleep(for: .seconds(0.8))
                        for mode in key == "0" ? ["dark", "light"] : ["light"] {
                            NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                            try? await Task.sleep(for: .seconds(0.8))
                            capture(to: "\(dir)/lyricspdf-\(key == "0" ? "wholepage" : "zoomout")-\(mode).png", window: sheet)
                        }
                    }
                }
                model.exportingLyricsPDF = nil
                try? await Task.sleep(for: .seconds(0.5))
                // The window with Word chosen.
                UserDefaults.standard.set(true, forKey: "lyricsExportWord")
                model.exportingLyricsPDF = song
                try? await Task.sleep(for: .seconds(1.5))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/lyricsword-\(mode).png", window: NSApp.windows.first(where: \.isSheet))
                }
                UserDefaults.standard.set(false, forKey: "lyricsExportWord")
                model.exportingLyricsPDF = nil
                try? await Task.sleep(for: .seconds(0.5))
            }
            // The export sheet, on the selected song (APP_SEED_SELECT picks it).
            if only?.contains("export") == true {
                model.sidebar = .all
                model.exporting = model.selectedSong
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    try? await Task.sleep(for: .seconds(0.8))
                    // With APP_SNAPSHOT_SIZE (the README's shots), the window with the sheet over it.
                    if env["APP_SNAPSHOT_SIZE"] != nil {
                        captureWithSheet(to: "\(dir)/export-\(mode).png")
                    } else {
                        capture(to: "\(dir)/export-\(mode).png", window: NSApp.windows.first(where: \.isSheet))
                    }
                }
                model.exporting = nil
                try? await Task.sleep(for: .seconds(0.5))
            }
            // File > Import from YouTube: the link, a download under way, a failure.
            if only?.contains("youtube") == true {
                model.sidebar = .all
                var downloading = YouTubeImport(link: "https://music.youtube.com/watch?v=dQw4w9WgXcQ", preset: .standard)
                downloading.phase = .downloading(0.42)
                downloading.title = "Never Gonna Give You Up"
                downloading.artist = "Rick Astley"
                var failed = YouTubeImport(link: "https://music.youtube.com/watch?v=dQw4w9WgXcQ", preset: .standard)
                failed.phase = .failed(DownloadFailure.login.explanation)
                let states = [("link", YouTubeImport(link: "https://music.youtube.com/watch?v=dQw4w9WgXcQ", preset: .standard)),
                              ("downloading", downloading), ("failed", failed)]
                for (name, state) in states {
                    model.youTubeImport = state
                    try? await Task.sleep(for: .seconds(1))
                    for mode in ["light", "dark"] {
                        NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                        try? await Task.sleep(for: .seconds(0.8))
                        capture(to: "\(dir)/youtube-\(name)-\(mode).png", window: NSApp.windows.first(where: \.isSheet))
                    }
                }
                model.youTubeImport = nil
                try? await Task.sleep(for: .seconds(0.5))
            }
            if only == nil || only?.contains("settings") == true {
                let main = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                openSettings()
                try? await Task.sleep(for: .seconds(1))
                for mode in ["light", "dark"] {
                    NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                    for tab in SettingsTab.allCases {
                        model.settingsTab = tab
                        try? await Task.sleep(for: .seconds(0.8))
                        let settings = NSApp.windows.first { $0.isVisible && $0 !== main && !$0.isSheet }
                        capture(to: "\(dir)/settings-\(tab.rawValue)-\(mode).png", window: settings)
                    }
                    // The downloader's ? button, in Settings > Engine.
                    model.settingsTab = .engine
                    model.showingDownloaderHelp = true
                    try? await Task.sleep(for: .seconds(0.8))
                    capture(to: "\(dir)/settings-downloaderhelp-\(mode).png",
                            window: NSApp.windows.first { $0.isVisible && $0.className.contains("Popover") })
                    model.showingDownloaderHelp = false
                    try? await Task.sleep(for: .seconds(0.5))
                }
            }
            // Tools > Tuner, fed as if strings were played.
            if only?.contains("tuner") == true {
                openWindow(id: "tuner")
                try? await Task.sleep(for: .seconds(1))
                let window = NSApp.windows.first { $0.isVisible && $0.identifier?.rawValue.contains("tuner") == true }
                for (name, frequency) in [("low", 108.7), ("tuned", 146.8)] {
                    model.tuner.stop()
                    for mode in ["light", "dark"] {
                        NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                        for _ in 0..<18 {
                            model.tuner.take([TunerReading(level: 0.1, frequency: frequency)])
                            try? await Task.sleep(for: .seconds(0.085))
                        }
                        capture(to: "\(dir)/tuner-\(name)-\(mode).png", window: window)
                    }
                }
                window?.close()
                try? await Task.sleep(for: .seconds(0.5))
            }
            // Help > Separatron Help and Keyboard Shortcuts.
            if only?.contains("help") == true {
                let main = NSApp.windows.first { $0.canBecomeMain && !$0.isSheet }
                for id in ["help", "shortcuts", "whatsnew", "about"] {
                    openWindow(id: id)
                    try? await Task.sleep(for: .seconds(1))
                    let window = NSApp.windows.first { $0.isVisible && $0 !== main && !$0.isSheet && $0.identifier?.rawValue.contains(id) == true }
                        ?? NSApp.keyWindow
                    for mode in ["light", "dark"] {
                        NSApp.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
                        try? await Task.sleep(for: .seconds(0.8))
                        capture(to: "\(dir)/\(id)-\(mode).png", window: window)
                    }
                    window?.close()
                    try? await Task.sleep(for: .seconds(0.5))
                }
            }
            print("SNAPSHOT done \(dir)")
            // An open sheet refuses terminate, and the run would wait forever.
            for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
            NSApp.terminate(nil)
        }
    }

    /// Captures the real window with screencapture, so glass, sidebars, and
    /// materials look exactly as on screen. That needs Screen Recording
    /// permission for the app that started this one (your terminal, or Claude).
    /// Without it, falls back to drawing the view hierarchy, which leaves
    /// sidebars and glass blank.
    /// A key press, as the keyboard sends it.
    private static func press(_ keyCode: UInt16, _ characters: String, in window: NSWindow) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil, characters: characters,
                                            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode) {
                NSApp.sendEvent(event)
            }
        }
    }

    /// The text fields of a view, in order.
    private static func splitViews(in view: NSView?) -> [NSSplitView] {
        guard let view else { return [] }
        return ((view as? NSSplitView).map { [$0] } ?? []) + view.subviews.flatMap { splitViews(in: $0) }
    }

    private static func tables(in view: NSView?) -> [NSTableView] {
        guard let view else { return [] }
        return ((view as? NSTableView).map { [$0] } ?? []) + view.subviews.flatMap { tables(in: $0) }
    }

    private static func textFields(in view: NSView?) -> [NSTextField] {
        guard let view else { return [] }
        let own = (view as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? []
        return own + view.subviews.flatMap { textFields(in: $0) }
    }

    /// The main window with its sheet over it, as people see them: a window's own capture leaves
    /// its sheet out, so both are captured and the sheet is drawn where it sits on the window.
    private static func captureWithSheet(to path: String) {
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }),
              let sheet = NSApp.windows.first(where: \.isSheet) else {
            print("SNAPSHOT no window")
            return
        }
        let windowPath = path.replacingOccurrences(of: ".png", with: "-window.png")
        let sheetPath = path.replacingOccurrences(of: ".png", with: "-sheet.png")
        capture(to: windowPath, window: window)
        capture(to: sheetPath, window: sheet)
        defer {
            for file in [windowPath, sheetPath, windowPath.replacingOccurrences(of: ".png", with: "-layout.json"),
                         sheetPath.replacingOccurrences(of: ".png", with: "-layout.json")] {
                try? FileManager.default.removeItem(atPath: file)
            }
        }
        guard let back = NSImage(contentsOfFile: windowPath)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let front = NSImage(contentsOfFile: sheetPath)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: nil, width: back.width, height: back.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            print("SNAPSHOT failed \(path)")
            return
        }
        let scale = CGFloat(back.width) / window.frame.width
        context.draw(back, in: CGRect(x: 0, y: 0, width: back.width, height: back.height))
        // Both frames count from the bottom left, like the context.
        let origin = CGPoint(x: (sheet.frame.minX - window.frame.minX) * scale, y: (sheet.frame.minY - window.frame.minY) * scale)
        let frame = CGRect(origin: origin, size: CGSize(width: front.width, height: front.height))
        // The sheet's rounded corners and its shadow, which its own capture leaves out.
        let corners = CGPath(roundedRect: frame, cornerWidth: 16 * scale, cornerHeight: 16 * scale, transform: nil)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -8 * scale), blur: 40 * scale,
                          color: NSColor.black.withAlphaComponent(0.3).cgColor)
        context.addPath(corners)
        context.setFillColor(NSColor.black.cgColor)
        context.fillPath()
        context.restoreGState()
        context.addPath(corners)
        context.clip()
        context.draw(front, in: frame)
        guard let image = context.makeImage(),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
        try? data.write(to: URL(fileURLWithPath: path))
        print("SNAPSHOT \(path)")
    }

    /// An alert's own capture is blank: its part of the screen instead, over the main window.
    private static func captureOnScreen(to path: String, window: NSWindow?) {
        guard let window, let screen = NSScreen.screens.first else {
            print("SNAPSHOT no window")
            return
        }
        let frame = window.frame
        let shot = Process()
        shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        shot.arguments = ["-x", "-R", "\(frame.minX),\(screen.frame.maxY - frame.maxY),\(frame.width),\(frame.height)", path]
        try? shot.run()
        shot.waitUntilExit()
        print("SNAPSHOT \(path)")
    }

    private static func capture(to path: String, window: NSWindow? = nil) {
        // Another app can hide this one while snapshots run (computer use hides
        // apps it does not control). Hidden windows cannot be captured.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        guard let window = window ?? NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else {
            print("SNAPSHOT no window")
            return
        }
        // Active, like a window someone is using: real accent colors and focus rings.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        let size = window.contentView?.bounds.size ?? .zero
        GridProbes.shared.write(to: path.replacingOccurrences(of: ".png", with: "-layout.json"), window: size)
        try? FileManager.default.removeItem(atPath: path)
        // The first capture of a run sometimes misses the window. Try three times.
        for _ in 1...3 {
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-o", "-l", String(window.windowNumber), path]
            try? shot.run()
            shot.waitUntilExit()
            if FileManager.default.fileExists(atPath: path) {
                print("SNAPSHOT \(path)")
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("SNAPSHOT \(path) (fallback: no Screen Recording permission, sidebars and glass are blank)")
        }
    }
}
