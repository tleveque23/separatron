import AppKit
import SwiftData
import SwiftUI
import SeparatronKit

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @Environment(\.undoManager) private var undoManager
    @Query(sort: \Playlist.name) private var playlists: [Playlist]

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            sidebar
        } content: {
            SongList(page: model.sidebar ?? .all)
                .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        } detail: {
            SongDetail()
        }
        .inspector(isPresented: $model.showInspector) {
            SongInspector()
                .inspectorColumnWidth(min: 240, ideal: 280, max: 360)
        }
        .modifier(SpaceToPlay())
        .sheet(isPresented: Binding(get: { !model.importDrafts.isEmpty }, set: { if !$0 { model.cancelImport() } })) {
            ImportSheet(drafts: model.importDrafts)
                .environment(model)
        }
        .modifier(YouTubeImportPresentation())
        .sheet(item: $model.editingSong) { song in
            EditSongSheet(song: song)
        }
        .sheet(item: $model.addingSongsTo) { playlist in
            AddSongsSheet(playlist: playlist)
                .environment(model)
        }
        .sheet(item: $model.exportingChordGridPDF) { song in
            ChordGridPDFSheet(song: song)
                .environment(model)
        }
        .sheet(item: $model.exportingLyricsPDF) { song in
            LyricsPDFSheet(song: song)
                .environment(model)
        }
        .sheet(item: $model.exporting) { song in
            ExportSheet(song: song)
                .environment(model)
        }
        .sheet(item: $model.changingChord) { change in
            ChordPickerSheet(change: change)
                .environment(model)
        }
        .sheet(item: $model.renamingSection) { rename in
            RenameSectionSheet(rename: rename)
                .environment(model)
        }
        .confirmationDialog(
            "Find the chords of “\(model.pendingFindChords?.title ?? "")” again?",
            isPresented: Binding(get: { model.pendingFindChords != nil }, set: { if !$0 { model.pendingFindChords = nil } }),
            presenting: model.pendingFindChords
        ) { song in
            Button("Find Again", role: .destructive) { model.separation.findChords(song) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The chords you changed in this song will be lost. The guitar positions you chose stay.")
        }
        .confirmationDialog(
            "Delete “\(model.pendingDeletion?.title ?? "")”?",
            isPresented: Binding(get: { model.pendingDeletion != nil }, set: { if !$0 { model.pendingDeletion = nil } }),
            presenting: model.pendingDeletion
        ) { song in
            Button("Delete", role: .destructive) { model.delete(song) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The file and its tracks go to the Trash. Edit > Undo puts them back.")
        }
        .alert(
            model.importFailures.count == 1 ? "A file couldn’t be imported" : "\(model.importFailures.count) files couldn’t be imported",
            isPresented: Binding(get: { !model.importFailures.isEmpty }, set: { if !$0 { model.importFailures = [] } })
        ) {
            Button("OK") {}
        } message: {
            Text("Only readable audio files (MP3, WAV, AIFF, M4A, FLAC, CAF) can be imported.\n\n\(model.importFailures.prefix(8).joined(separator: "\n"))")
        }
        .confirmationDialog(
            "What do you want to revert in “\(model.pendingRevert?.title ?? "")”?",
            isPresented: Binding(get: { model.pendingRevert != nil }, set: { if !$0 { model.pendingRevert = nil } }),
            presenting: model.pendingRevert
        ) { song in
            let words = model.separation.hasOriginal(song, .words), chords = model.separation.hasOriginal(song, .chords)
            if words && chords {
                Button("Words and Chords", role: .destructive) { model.revertLyrics(song, [.words, .chords]) }
            }
            if words {
                Button("Words Only", role: .destructive) { model.revertLyrics(song, [.words]) }
            }
            if chords {
                Button("Chord Positions Only", role: .destructive) { model.revertLyrics(song, [.chords]) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { song in
            Text(revertMessage(song))
        }
        .alert(
            "Save the changes to the lyrics of “\(model.lyricsDraftTitle)”?",
            isPresented: $model.askingToSaveLyricsEdit
        ) {
            Button("Save") { model.saveLyricsEdit() }
                .disabled(model.lyricsDraft?.isValid != true)
            Button("Don’t Save", role: .destructive) { model.cancelLyricsEdit() }
            Button("Cancel", role: .cancel) { model.returnToLyricsEdit() }
        } message: {
            Text("Your changes are lost if you don’t save them.")
        }
        .modifier(UpdateAlert())
        .modifier(TrackAlerts())
        .onChange(of: undoManager, initial: true) { _, manager in model.undoManager = manager }
        .task { await model.checkForUpdate() }
        .task { if model.takeWhatsNewAtLaunch() { openWindow(id: "whatsnew") } }
        // ⌥⇧⌘N opens What's New too, without a menu item showing it (to try the window).
        .background {
            Button("What’s New") { openWindow(id: "whatsnew") }
                .keyboardShortcut("n", modifiers: [.command, .option, .shift])
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .task {
            SeedData.insertIfRequested(into: model)
            SelfTest.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model, openSettings: openSettings, openWindow: openWindow)
        }
    }

    /// What Revert to Original puts back: the words, the chords, or both.
    private func revertMessage(_ song: Song) -> String {
        switch (model.separation.hasOriginal(song, .words), model.separation.hasOriginal(song, .chords)) {
        case (true, true): String(localized: "Put back the words as they were found, the chords where they were found, or both. The changes you revert are lost.")
        case (true, false): String(localized: "Only the words were changed. They come back as they were found, and your changes are lost.")
        default: String(localized: "Only the chords were changed. They come back where they were found, and your changes are lost.")
        }
    }

    private var sidebar: some View {
        @Bindable var model = model
        return List(selection: $model.sidebar) {
            Section("Library") {
                ForEach(SidebarItem.filters, id: \.self) { page in
                    Label(page.title, systemImage: page.symbol)
                        .tag(page)
                }
            }
            if !playlists.isEmpty {
                Section("Playlists") {
                    ForEach(playlists) { playlist in
                        PlaylistRow(playlist: playlist)
                            .tag(SidebarItem.playlist(playlist.persistentModelID))
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("New Playlist", systemImage: "plus") { model.newPlaylist() }
                .buttonStyle(.borderless)
                .help("New playlist (⌘N)")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.md)
        }
        .confirmationDialog(
            "Delete the playlist “\(model.pendingPlaylistDeletion?.name ?? "")”?",
            isPresented: Binding(get: { model.pendingPlaylistDeletion != nil }, set: { if !$0 { model.pendingPlaylistDeletion = nil } }),
            presenting: model.pendingPlaylistDeletion
        ) { playlist in
            Button("Delete", role: .destructive) { model.delete(playlist) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The songs stay in the library.")
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 200)
    }
}

/// The YouTube import sheet and the notice after a download without the account.
private struct YouTubeImportPresentation: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding(get: { model.youTubeImport != nil }, set: { if !$0 { model.cancelYouTubeImport() } })) {
                YouTubeImportSheet()
                    .environment(model)
            }
            .alert("Downloaded Without Your Account", isPresented: Binding(get: { model.youTubeNotice != nil }, set: { if !$0 { model.youTubeNotice = nil } })) {
                Button("OK") { model.youTubeNotice = nil }
            } message: {
                Text(model.youTubeNotice ?? "")
            }
    }
}

/// Says at launch when a newer version is out on GitHub.
private struct UpdateAlert: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var model = model
        content
            .sheet(item: $model.availableRelease) { release in
                UpdateSheet(release: release) {
                    model.availableRelease = nil
                }
            }
    }
}

/// Shown at launch when a newer GitHub release is available, with its release notes (and, for a
/// patch release like 1.5.1, the earlier notes of the same x.y series).
private struct UpdateSheet: View {
    let release: AppRelease
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Separatron \(release.versionString) is available")
                    .font(.title2.weight(.semibold))
                Text("You have version \(AppModel.installedVersion). Download the new one from its page on GitHub.")
                    .foregroundStyle(.secondary)
            }
            .padding(Space.xl)

            if !release.notes.isEmpty {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.lg) {
                        ForEach(release.notes) { note in
                            VStack(alignment: .leading, spacing: Space.sm) {
                                if release.notes.count > 1 {
                                    Text("Version \(note.version)")
                                        .font(.headline)
                                }
                                ReleaseNotesBody(markdown: note.body)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Space.xl)
                }
                .frame(maxHeight: 340)
            }

            Divider()
            HStack(spacing: Space.md) {
                Spacer()
                Button("Later", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Download") {
                    NSWorkspace.shared.open(release.page)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(Space.xl)
        }
        .frame(width: 520)
        .noInitialFocus()
    }
}

/// Renders the markdown lines (headings, bullet points, inline bold/links) of a GitHub release body.
private struct ReleaseNotesBody: View {
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                if line.hasPrefix("## ") {
                    Text(String(line.dropFirst(3)))
                        .font(.subheadline.weight(.semibold))
                        .padding(.top, Space.xs)
                } else if line.hasPrefix("### ") {
                    Text(String(line.dropFirst(4)))
                        .font(.subheadline.weight(.semibold))
                        .padding(.top, Space.xs)
                } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                    HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                        Text(verbatim: "•")
                            .foregroundStyle(.secondary)
                        inlineText(String(line.dropFirst(2)))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    inlineText(line)
                }
            }
        }
        .font(.callout)
        .textSelection(.enabled)
    }

    private var lines: [String] {
        markdown
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private func inlineText(_ text: String) -> Text {
        if let attributed = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return Text(attributed)
        }
        return Text(verbatim: text)
    }
}

/// A playlist in the sidebar. Songs dragged onto it join it.
struct PlaylistRow: View {
    @Environment(AppModel.self) private var model
    @FocusState private var nameFocused: Bool
    @State private var draft = ""
    /// True while songs are dragged over the row.
    @State private var isDropTarget = false
    let playlist: Playlist

    private var isRenaming: Bool { model.renamingPlaylist == playlist.persistentModelID }

    var body: some View {
        Label {
            if isRenaming {
                TextField("Name", text: $draft)
                    .textFieldStyle(.plain)
                    .focused($nameFocused)
                    .onSubmit { model.rename(playlist, to: draft) }
                    .onExitCommand { model.renamingPlaylist = nil }
                    .onChange(of: nameFocused) { _, focused in
                        if !focused && isRenaming { model.rename(playlist, to: draft) }
                    }
                    .onAppear {
                        draft = playlist.name
                        nameFocused = true
                    }
            } else {
                Text(playlist.name)
                    .lineLimit(1)
            }
        } icon: {
            Image(systemName: SidebarItem.playlist(playlist.persistentModelID).symbol)
        }
        // The whole row takes the drop, so the highlight holds over the name too.
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .foregroundStyle(isDropTarget ? AnyShapeStyle(Palette.onAccent) : AnyShapeStyle(.primary))
        .background {
            if isDropTarget {
                RoundedRectangle(cornerRadius: Space.sm, style: .continuous)
                    .fill(Palette.accent)
                    .padding(.horizontal, -Space.sm)
                    .padding(.vertical, -Space.xs)
            }
        }
        .badge(playlist.songs.count)
        .contextMenu {
            Button("Rename Playlist") { model.renamingPlaylist = playlist.persistentModelID }
            Button("Delete Playlist…", role: .destructive) { model.pendingPlaylistDeletion = playlist }
        }
        .dropDestination(for: String.self) { ids, _ in
            let songs = model.songs(withIDs: ids)
            model.add(songs, to: playlist)
            return !songs.isEmpty
        } isTargeted: { isDropTarget = $0 }
    }
}

/// The playlists a song can join, and a new playlist that starts with it.
struct AddToPlaylistMenu: View {
    @Environment(AppModel.self) private var model
    let songs: [Song]

    var body: some View {
        Menu("Add to Playlist") {
            ForEach(model.playlists) { playlist in
                Button(playlist.name) { model.add(songs, to: playlist) }
            }
            if !model.playlists.isEmpty { Divider() }
            Button("New Playlist with Song") { model.newPlaylist(with: songs) }
        }
        .disabled(songs.isEmpty)
    }
}

/// The sort choices, in the toolbar's sort menu and in View > Sort By.
struct SongSortMenu: View {
    @Bindable var model: AppModel

    var body: some View {
        Picker("Sort By", selection: Binding(get: { model.songSort }, set: { model.sortSongs(by: $0) })) {
            Text("Date Added").tag(SongSortField.dateAdded)
            Text("Title").tag(SongSortField.title)
            Text("Artist").tag(SongSortField.artist)
            Text("Duration").tag(SongSortField.duration)
        }
        .pickerStyle(.inline)
        Picker("Order", selection: $model.songSortAscending) {
            Text("Ascending").tag(true)
            Text("Descending").tag(false)
        }
        .pickerStyle(.inline)
    }
}

struct SongList: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Song.createdAt, order: .reverse) private var songs: [Song]
    @State private var isDropTarget = false
    let page: SidebarItem

    private var visible: [Song] {
        model.ordered(songs.filter { page.includes($0) && LibraryRules.matches(model.searchText, title: $0.title, artist: $0.artist) },
                      on: page)
    }

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            SongSearchField(text: $model.searchText, focusRequest: model.searchFocusRequest)
                .padding(.horizontal, Space.md)
                .padding(.vertical, Space.sm)
            list
        }
        .navigationTitle(model.selectedPlaylist?.name ?? page.title)
        .toolbar {
            if page.isSortable {
                ToolbarItem {
                    Menu("Sort By", systemImage: "arrow.up.arrow.down") {
                        SongSortMenu(model: model)
                    }
                    .help("Sort the songs")
                }
            }
            ToolbarItem {
                if model.importsInProgress > 0 {
                    ProgressView()
                        .controlSize(.small)
                        .help("Importing")
                } else if let playlist = model.selectedPlaylist {
                    // In a playlist, + adds songs already in the library.
                    Button("Add Songs", systemImage: "plus") { model.addingSongsTo = playlist }
                        .help("Add songs from the library (⇧⌘A)")
                } else {
                    Menu("Import", systemImage: "plus") {
                        Button("Open File…") { model.chooseFilesToImport() }
                        Button("Import from YouTube or YouTube Music…") { model.startYouTubeImport() }
                    }
                    .help("Import songs from files or from YouTube")
                }
            }
        }
    }

    private var list: some View {
        @Bindable var model = model
        return List(visible, selection: $model.selection) { song in
            SongRow(song: song)
                .tag(song.id)
                // The list's own drag: a row drags without being selected first.
                .itemProvider { NSItemProvider(object: song.uuid.uuidString as NSString) }
                .contextMenu {
                    Button("Edit Song…") { model.editingSong = song }
                    Button("Show in Finder") { model.revealInFinder(song) }
                    Button("Export…") { model.exporting = song }
                        .disabled(!model.canExport(song))
                    Button("Export Lyrics as PDF or Word…") { model.exportingLyricsPDF = song }
                        .disabled(!model.canExportLyricsPDF(song))
                    Divider()
                    AddToPlaylistMenu(songs: [song])
                    if let playlist = model.selectedPlaylist {
                        Button("Remove from Playlist") { model.remove(song, from: playlist) }
                    }
                    Divider()
                    if model.separation.isBusy(with: song) {
                        Button("Cancel Separation") { model.separation.cancel(song) }
                    } else {
                        Menu("Separate") {
                            ForEach(SeparationPreset.allCases) { preset in
                                Button(preset.displayName) { model.separation.separate(song, preset: preset) }
                            }
                        }
                    }
                    Divider()
                    Button("Delete…", role: .destructive) { model.requestDelete(song) }
                }
        }
        // A song added at the top sometimes gets a one-line row, with its second line cut off.
        // Building the list again when the top song changes sizes every row afresh.
        .id(visible.first?.id)
        .onKeyPress(.return) {
            guard let song = model.selectedSong else { return .ignored }
            model.editingSong = song
            return .handled
        }
        .onDeleteCommand {
            // In a playlist, Delete takes the song out of the playlist only.
            guard let song = model.selectedSong else { return }
            if let playlist = model.selectedPlaylist {
                model.remove(song, from: playlist)
            } else {
                model.requestDelete(song)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            Task { await model.requestImport(urls) }
            return true
        } isTargeted: { isDropTarget = $0 }
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: Space.sm)
                    .strokeBorder(.tint, lineWidth: 2)
                    .padding(Space.xs)
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            if visible.isEmpty && !isDropTarget {
                emptyState
            }
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        if !model.searchText.isEmpty {
            ContentUnavailableView.search(text: model.searchText)
        } else if page == .all {
            ContentUnavailableView {
                Label("No Songs", systemImage: "music.note.list")
            } description: {
                Text("Drag audio files here, import them, or paste a YouTube link.")
            } actions: {
                Button("Import…") { model.chooseFilesToImport() }
                    .buttonStyle(.borderedProminent)
                Button("Import from YouTube…") { model.startYouTubeImport() }
            }
        } else if case .playlist = page {
            ContentUnavailableView(
                "No Songs in This Playlist",
                systemImage: page.symbol,
                description: Text("Drag songs onto the playlist in the sidebar, or choose Add to Playlist in a song’s menu.")
            )
        } else {
            ContentUnavailableView(
                "No Songs Here",
                systemImage: page.symbol,
                description: Text("Choose another filter to see the other songs.")
            )
        }
    }
}

/// The system search field above the song list: title or artist.
/// Escape or its clear button empties it.
struct SongSearchField: NSViewRepresentable {
    @Binding var text: String
    /// Grows when Edit > Find asks for the focus.
    let focusRequest: Int

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = String(localized: "Title or artist")
        field.sendsSearchStringImmediately = true
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.changed(_:))
        field.setAccessibilityLabel(String(localized: "Search songs"))
        context.coordinator.focusRequest = focusRequest
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.text = $text
        if field.stringValue != text { field.stringValue = text }
        if context.coordinator.focusRequest != focusRequest {
            context.coordinator.focusRequest = focusRequest
            field.window?.makeFirstResponder(field)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var text: Binding<String>
        var focusRequest = 0

        init(text: Binding<String>) { self.text = text }

        @objc func changed(_ sender: NSSearchField) {
            if text.wrappedValue != sender.stringValue { text.wrappedValue = sender.stringValue }
        }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSSearchField { changed(field) }
        }
    }
}

struct SongRow: View {
    let song: Song

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                Text(song.title)
                    .lineLimit(1)
                    .layoutPriority(1)
                if !song.artist.isEmpty {
                    Text("·")
                        .foregroundStyle(.secondary)
                    Text(song.artist)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            HStack(spacing: Space.xs) {
                Text(Duration.seconds(song.duration).formatted(.time(pattern: .minuteSecond)))
                    .monospacedDigit()
                Spacer()
                StateBadge(state: song.state)
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, Space.xs)
    }
}

struct StateBadge: View {
    let state: SeparationState

    var body: some View {
        switch state {
        case .separating, .queued:
            ProgressView()
                .controlSize(.mini)
                .help(state.displayName)
                .accessibilityLabel(state.displayName)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .help(state.displayName)
                .accessibilityLabel(state.displayName)
        case .notSeparated, .separated:
            EmptyView()
        }
    }
}

struct SongDetail: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let song = model.selectedSong {
            Group {
                switch song.state {
                case .separated:
                    if model.detailMode == .lyrics {
                        LyricsView(song: song)
                            .safeAreaInset(edge: .bottom, spacing: 0) { LyricsBar(song: song) }
                    } else if model.detailMode == .grid {
                        VStack(spacing: 0) {
                            ChordGridView(song: song)
                            ChordDiagramPanel(song: song)
                        }
                        .safeAreaInset(edge: .bottom, spacing: 0) { LyricsBar(song: song) }
                    } else {
                        HStack(spacing: 0) {
                            VStack(spacing: 0) {
                                StemList(song: song)
                                // Only with the chords shown.
                                if model.showsChords { ChordDiagramPanel(song: song) }
                            }
                            Divider()
                            // Beside the tracks, not scrolled with them.
                            LevelMeterView()
                        }
                        .safeAreaInset(edge: .bottom, spacing: 0) {
                            if model.showsChords { ChordLane(song: song) }
                        }
                    }
                case .queued, .separating:
                    SeparationProgressView(song: song)
                case .notSeparated, .failed:
                    SeparateView(song: song)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay { CountInOverlay() }
            .safeAreaInset(edge: .top, spacing: 0) {
                // The player stays at the top, over the tracks and over the lyrics (which have no zoom).
                if song.state != .queued && song.state != .separating {
                    VStack(spacing: 0) {
                        TransportBar(fallbackDuration: song.duration, zooms: !(song.state == .separated && model.detailMode != .tracks),
                                     song: song.state == .separated ? song : nil)
                        Divider()
                    }
                }
            }
            .navigationTitle(song.title)
            .navigationSubtitle(song.artist)
            .toolbar {
                if model.isEditingLyrics {
                    LyricsEditToolbar(song: song)
                } else {
                    ToolbarItem {
                        DetailModePicker()
                    }
                    if model.detailMode == .lyrics && song.state == .separated {
                        ToolbarItem {
                            Button("Edit", systemImage: "pencil") { model.startEditingLyrics() }
                                .disabled(!model.canEditLyrics(song))
                                .help("Edit the lyrics and chords (⌥⌘E)")
                        }
                        ToolbarItem {
                            Button("PDF", systemImage: "doc.richtext") { model.exportingLyricsPDF = song }
                                .disabled(!model.canExportLyricsPDF(song))
                                .help("Export the lyrics and chords as a PDF or a Word document (⇧⌘E)")
                        }
                    }
                    if model.detailMode == .grid && song.state == .separated {
                        ToolbarItem {
                            Button("PDF", systemImage: "doc.richtext") { model.exportingChordGridPDF = song }
                                .disabled(!model.canExportChordGridPDF(song))
                                .help("Export the chord grid as a PDF (⌥⌘P)")
                        }
                    }
                    ToolbarItem {
                        SeparateMenu(song: song)
                    }
                    ToolbarItem {
                        Button("Export", systemImage: "square.and.arrow.up") { model.exporting = song }
                            .disabled(!model.canExport(song))
                            .help("Export the tracks or the mix (⌘E)")
                    }
                    ToolbarItem {
                        @Bindable var model = model
                        Toggle("Chords", systemImage: "music.quarternote.3", isOn: $model.showsChords)
                            .help(model.showsChords ? "Hide the chords (⇧⌘K)" : "Show the chords under the tracks (⇧⌘K)")
                    }
                    ToolbarItem {
                        KeyMenu(song: song)
                    }
                    ToolbarItem {
                        CapoMenu(song: song)
                    }
                    ToolbarItem {
                        TunerButton()
                    }
                }
            }
            // Reload the player when the song, its state, or its tracks change.
            .onChange(of: PlayerKey(song: song), initial: true) { old, new in
                // The same song with other tracks (its guitars split or joined): it plays on from where it is.
                let player = model.player
                let playsOn = old.id == new.id && old.state == .separated && new.state == .separated && old.stems != new.stems
                let (position, wasPlaying, loop, looping) = (player.position, player.isPlaying, player.loopRegion, player.isLooping)
                player.load(song)
                model.refreshBeats()
                if playsOn {
                    player.isLooping = looping
                    player.loopRegion = loop
                    player.seek(to: position)
                    if wasPlaying { player.play() }
                } else if old.id != new.id || old.stems != new.stems {
                    model.timeline.showAll()
                }
                if old.id != new.id || model.selectedStemRecord == nil { model.selectedStem = nil }
            }
            // The beats found, or a tempo set from the menu.
            .onChange(of: model.separation.tempoVersion) { model.refreshBeats() }
            .onChange(of: song.bpm) { model.refreshBeats() }
        } else {
            ContentUnavailableView("No Song Chosen", systemImage: "music.note",
                                   description: Text("Choose a song in the list to see and mix its tracks."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // The same buttons, dimmed: without them the list's + moves to the window's far right.
                .toolbar {
                    ToolbarItem {
                        DetailModePicker()
                            .disabled(true)
                    }
                    ToolbarItem {
                        Button("Separate", systemImage: "square.3.layers.3d") {}
                            .disabled(true)
                    }
                    ToolbarItem {
                        Button("Export", systemImage: "square.and.arrow.up") {}
                            .disabled(true)
                    }
                    ToolbarItem {
                        Button("Chords", systemImage: "music.quarternote.3") {}
                            .disabled(true)
                    }
                    ToolbarItem {
                        Button("Key") {}
                            .disabled(true)
                    }
                    ToolbarItem {
                        Button("No Capo") {}
                            .disabled(true)
                    }
                    ToolbarItem {
                        TunerButton()
                    }
                }
                .onAppear { model.player.load(nil) }
        }
    }
}

/// What the loaded audio depends on.
private struct PlayerKey: Equatable {
    let id: PersistentIdentifier
    let state: SeparationState
    let stems: [String]

    init(song: Song) {
        id = song.id
        state = song.state
        stems = song.stems.map(\.kindRaw).sorted()
    }
}

/// Toolbar menu: how far the song is transposed ("Key", "Key +2"). The chords follow.
struct KeyMenu: View {
    @Environment(AppModel.self) private var model
    let song: Song

    var body: some View {
        Menu {
            KeyPicker(song: song)
        } label: {
            Text(song.keyShift == 0 ? String(localized: "Key") : String(localized: "Key \(KeyRules.label(song.keyShift))"))
        }
        .disabled(!model.canSetKey(song))
        .help("Play the song in another key, its chords too; the drums stay as they are (⌥⇧⌘↑ ⌥⇧⌘↓)")
    }
}

/// The semitones, highest first, each with the key it makes when the chords tell; in the toolbar menu and Song > Key.
struct KeyPicker: View {
    @Environment(AppModel.self) private var model
    let song: Song?

    var body: some View {
        let recorded = song.flatMap(model.recordedKey)
        Picker("Key", selection: Binding(get: { song?.keyShift ?? 0 }, set: { model.setKey($0, of: song) })) {
            ForEach(KeyRules.range.reversed(), id: \.self) { semitones in
                Text(title(semitones, recorded: recorded)).tag(semitones)
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }

    /// "+2 (A)", "Original Key (G)".
    private func title(_ semitones: Int, recorded: (root: Int, minor: Bool)?) -> String {
        let label = semitones == 0 ? String(localized: "Original Key") : KeyRules.label(semitones)
        return recorded.map { "\(label) (\(KeyRules.name($0, movedBy: semitones)))" } ?? label
    }
}

/// Toolbar menu: the fret of the capo, in words ("No Capo", "Capo 3"). With
/// one, the chords are the shapes played with it.
struct CapoMenu: View {
    @Environment(AppModel.self) private var model
    let song: Song

    var body: some View {
        Menu {
            CapoPicker(song: song)
        } label: {
            Text(Self.title(song.capo))
        }
        .disabled(!model.canSetCapo(song))
        .help("Put a capo on a fret, or below 0 for a guitar tuned lower: the chords show the shapes to play (⌥⌘↑ ⌥⌘↓)")
    }

    /// "No Capo", "Capo 3", "Capo -2".
    static func title(_ fret: Int) -> String {
        fret == 0 ? String(localized: "No Capo") : String(localized: "Capo \(fret)")
    }
}

/// The frets, with a check on the capo's; in the toolbar menu and Song > Capo.
struct CapoPicker: View {
    @Environment(AppModel.self) private var model
    let song: Song?

    var body: some View {
        Picker("Capo", selection: Binding(get: { song?.capo ?? 0 }, set: { model.setCapo($0, of: song) })) {
            ForEach(ChordRules.capoFrets, id: \.self) { fret in
                Text(CapoMenu.title(fret)).tag(fret)
            }
        }
        .pickerStyle(.inline)
        .labelsHidden()
    }
}

/// Toolbar menu: separate again with another preset, or stop.
struct SeparateMenu: View {
    @Environment(AppModel.self) private var model
    let song: Song

    var body: some View {
        if model.separation.isBusy(with: song) {
            Button("Cancel Separation", systemImage: "stop.circle") { model.separation.cancel(song) }
                .help("Cancel the separation (⌘.)")
        } else {
            Menu("Separate", systemImage: "square.3.layers.3d") {
                ForEach(SeparationPreset.allCases) { preset in
                    Button(preset.displayName) { model.separation.separate(song, preset: preset) }
                }
            } primaryAction: {
                model.separation.separate(song, preset: song.preset ?? model.defaultPreset)
            }
            .help("Separate into tracks (⌘↩)")
        }
    }
}

/// A song with no tracks yet, or whose separation failed.
struct SeparateView: View {
    @Environment(AppModel.self) private var model
    @State private var preset: SeparationPreset?
    let song: Song

    var body: some View {
        let chosen = preset ?? song.preset ?? model.defaultPreset
        let failed = song.state == .failed
        ContentUnavailableView {
            Label(failed ? "Separation Failed" : "Separation Stopped",
                  systemImage: failed ? "exclamationmark.triangle" : "square.3.layers.3d")
        } description: {
            if failed, let error = song.lastError {
                Text(error)
                    .lineLimit(6)
                    .textSelection(.enabled)
                    .help(error)
            } else {
                Text("This song has no tracks yet. Choose how many to extract.")
            }
        } actions: {
            VStack(spacing: Space.md) {
                Picker("Preset", selection: Binding(get: { chosen }, set: { preset = $0 })) {
                    ForEach(SeparationPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Button(failed ? "Try Again" : "Separate") {
                    model.separation.separate(song, preset: chosen)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                PresetFootnote(preset: chosen)
                    .font(.callout)
                    .frame(maxWidth: 360)
            }
        }
    }
}

/// A song waiting in the queue or being separated.
struct SeparationProgressView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let song: Song

    var body: some View {
        let isCurrent = model.separation.current == song.id
        let progress = model.separation.progress
        VStack(spacing: Space.lg) {
            Image(systemName: "square.3.layers.3d")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
                .symbolEffect(.pulse, isActive: isCurrent && !reduceMotion)
                .accessibilityHidden(true)
            Text(isCurrent ? "Separating" : "Waiting")
                .font(.title2.bold())
            if isCurrent {
                ProgressView(value: progress.fraction) {
                    Text(progress.label)
                } currentValueLabel: {
                    Text(progress.fraction, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                }
                .frame(maxWidth: 360)
            } else {
                Text("The separation starts after the current one.")
                    .foregroundStyle(.secondary)
            }
            if let preset = song.preset {
                Text("\(preset.displayName) preset: \(preset.summary)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Button("Cancel") { model.separation.cancel(song) }
        }
        .padding(Space.section)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The track lanes under a time ruler. Pinch or use the zoom buttons to zoom,
/// swipe sideways to move, click a lane to move the playhead.
struct StemList: View {
    @Environment(AppModel.self) private var model
    @State private var lastMagnification: CGFloat = 1
    let song: Song

    var body: some View {
        List {
            HStack(spacing: Space.md) {
                HStack(spacing: Space.sm) {
                    Button("All Off", systemImage: "speaker.slash") { model.muteAll() }
                        .disabled(!model.hasUnmutedTrack)
                        .help("Turn every track off (⌥⇧⌘M)")
                    Button("All On", systemImage: "speaker.wave.2") { model.unmuteAll() }
                        .disabled(!model.hasMutedTrack)
                        .help("Turn every track on (⇧⌘M)")
                }
                .controlSize(.small)
                .frame(width: StemRow.headerWidth, alignment: .leading)
                TimeRuler()
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.rulerFrame = $0 }
            }
            .listRowSeparator(.hidden)
            ForEach(song.mixerLines) { line in
                if case .group(let group) = line {
                    TrackGroupRow(group: group, song: song)
                }
                if case .track(let stem) = line, model.isShown(stem) {
                    StemRow(stem: stem, song: song, isIndented: stem.group != nil,
                            isSelected: stem.kind != nil && stem.kind == model.selectedStem)
                }
            }
            MetronomeRow(song: song)
                .listRowSeparator(.hidden)
        }
        .listStyle(.inset)
        // The loop and the playhead over the ruler and every lane, in one line down to the bottom.
        .overlay { TimelineOverlay() }
        .modifier(HorizontalPan { delta in
            let duration = model.player.duration
            let seconds = -Double(delta / max(model.laneWidth, 1)) * model.timeline.length(duration: duration)
            model.timeline.pan(by: seconds, duration: duration)
        })
        .simultaneousGesture(
            MagnifyGesture()
                .onChanged { value in
                    model.zoom(by: Double(value.magnification / lastMagnification))
                    lastMagnification = value.magnification
                }
                .onEnded { _ in lastMagnification = 1 }
        )
        // Only this small view reads the playhead, 30 times a second while playing: the rows
        // are not built again each time, so their switches answer at once.
        .background { TimelineFollower() }
    }
}

/// Keeps the playhead in view while the song plays.
private struct TimelineFollower: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Color.clear
            .onChange(of: model.player.position) { _, position in
                guard model.player.isPlaying else { return }
                // Written only when the window moves: any write, even of the same value, tells
                // every view and menu that reads the timeline (the whole scene) to update.
                var window = model.timeline
                window.follow(position, duration: model.player.duration)
                if window != model.timeline { model.timeline = window }
            }
            .accessibilityHidden(true)
    }
}

struct StemRow: View {
    /// On/off switch, solo, label, volume, and pan. The ruler leaves this much room so times line up.
    static let headerWidth: CGFloat = 408
    static let labelWidth: CGFloat = 136

    @Environment(AppModel.self) private var model
    @Bindable var stem: Stem
    let song: Song
    /// A part of a group (the drums, the split guitars), under its row.
    var isIndented = false
    /// The track the M key turns on or off.
    let isSelected: Bool

    var body: some View {
        let audible = !stem.isMuted
        HStack(spacing: Space.md) {
            header(audible: audible)
            if stem.kind == .guitar, model.separation.isSplittingGuitars(song) {
                GuitarSplitProgress(song: song)
                    .frame(minWidth: 80, maxWidth: .infinity, minHeight: 48, maxHeight: 48)
            } else if let kind = stem.kind {
                WaveformLane(audio: song.folder.stem(kind), cache: song.folder.peaks(kind), color: kind.color, title: stem.title)
                    .frame(minWidth: 80, maxWidth: .infinity, minHeight: 48, maxHeight: 48)
                    .opacity(audible ? 1 : 0.35)
            }
        }
        .padding(.vertical, Space.xs)
        .contentShape(Rectangle())
        .contextMenu { TrackMenu(stem: stem, song: song) }
        .listRowBackground(
            RoundedRectangle(cornerRadius: Space.sm, style: .continuous)
                .fill(isSelected ? AnyShapeStyle(Palette.accent.opacity(0.14)) : AnyShapeStyle(.clear))
                .padding(.horizontal, Space.xs)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Track \(stem.title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func header(audible: Bool) -> some View {
        HStack(spacing: Space.md) {
            Toggle("\(stem.title) On", isOn: Binding(get: { !stem.isMuted }, set: { stem.isMuted = !$0 }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .help("Turn the track on or off (M on the chosen track)")
            SoloButton(stems: [stem], title: stem.title)
                .help("Solo: only this track on, click again for all (S on the chosen track)")
            HStack(spacing: 0) {
                Label(stem.mixerTitle, systemImage: stem.kind?.symbol ?? "waveform")
                    .lineLimit(1)
                    .padding(.leading, isIndented ? TrackGroupRow.indent : 0)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(audible ? 1 : 0.45)
                    .contentShape(Rectangle())
                    .onTapGesture { model.selectedStem = stem.kind }
                    // Beside the click, not before it: the track is chosen without waiting for a second click.
                    .simultaneousGesture(TapGesture(count: 2).onEnded { model.startRenaming(stem) })
                    .help("Click to choose the track for the M key, double-click to rename it, right-click for more")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("Chooses the track for the M key")
                    .accessibilityAction(named: "Rename Track…") { model.startRenaming(stem) }
                if stem.kind == .guitar, model.canSplitGuitars {
                    SplitGuitarsButton(song: song)
                }
            }
            .frame(width: Self.labelWidth, alignment: .leading)
            Slider(value: $stem.volume, in: 0...1)
                .frame(width: 96)
                .accessibilityLabel("Volume \(stem.title)")
                .accessibilityValue(Text(stem.volume, format: .percent.precision(.fractionLength(0))))
                .help("Volume")
            PanSlider(value: $stem.pan)
                .frame(width: 48)
                .accessibilityLabel("Pan \(stem.title)")
                .accessibilityValue(MixRules.panDescription(stem.pan))
                .help("Pan: double-click to center")
        }
        .frame(width: Self.headerWidth, alignment: .leading)
    }
}

/// S: only these tracks on, every other one off. Lit while they are the only
/// ones on; a second click turns every track back on.
struct SoloButton: View {
    @Environment(AppModel.self) private var model
    let stems: [Stem]
    let title: String

    var body: some View {
        Toggle(isOn: Binding(get: { model.isSolo(stems) }, set: { _ in model.solo(stems) })) {
            Text(verbatim: "S")
                .font(.callout.weight(.semibold))
                .frame(width: Space.lg)
        }
        .toggleStyle(.button)
        .controlSize(.small)
        .accessibilityLabel("Solo \(title)")
    }
}

/// The texts of a group's row.
extension TrackGroup {
    /// The person's name for the group, else its own.
    func title(in song: Song) -> String { song.trackName(whole) ?? ownName }

    var ownName: String {
        switch self {
        case .drums: String(localized: "Drums")
        case .guitars: String(localized: "Guitars")
        }
    }

    var symbol: String {
        switch self {
        case .drums: StemKind.drums.symbol
        case .guitars: StemKind.guitar.symbol
        }
    }

    var switchLabel: LocalizedStringKey {
        switch self {
        case .drums: "Drum Tracks On"
        case .guitars: "Guitar Tracks On"
        }
    }

    var switchHelp: LocalizedStringKey {
        switch self {
        case .drums: "Turn every drum track on or off (⌥⇧⌘D)"
        case .guitars: "Turn every guitar track on or off"
        }
    }

    var soloHelp: LocalizedStringKey {
        switch self {
        case .drums: "Solo: only the drum tracks on, click again for all"
        case .guitars: "Solo: only the guitar tracks on, click again for all"
        }
    }

    func foldHelp(expanded: Bool) -> LocalizedStringKey {
        switch self {
        case .drums: expanded ? "Hide the drum tracks (⇧⌘D)" : "Show the drum tracks (⇧⌘D)"
        case .guitars: expanded ? "Hide the guitar tracks (⇧⌘J)" : "Show the guitar tracks (⇧⌘J)"
        }
    }

    func foldLabel(expanded: Bool) -> LocalizedStringKey {
        switch self {
        case .drums: expanded ? "Hide Drum Tracks" : "Show Drum Tracks"
        case .guitars: expanded ? "Hide Guitar Tracks" : "Show Guitar Tracks"
        }
    }
}

/// The row above a group's tracks (the drum parts, the split guitars): a switch for all of them, and a
/// chevron that shows or hides them. Folded, its lane shows the tracks that are on, drawn over each other.
struct TrackGroupRow: View {
    /// How far the parts' labels move in, so their icons line up with the group's.
    static let indent: CGFloat = 24

    @Environment(AppModel.self) private var model
    let group: TrackGroup
    let song: Song

    var body: some View {
        let parts = song.parts(of: group)
        let anyOn = parts.contains { !$0.isMuted }
        let expanded = model.isExpanded(group)
        HStack(spacing: Space.md) {
            HStack(spacing: Space.md) {
                Toggle(group.switchLabel, isOn: Binding(get: { anyOn }, set: { on in parts.forEach { $0.isMuted = !on } }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .help(group.switchHelp)
                SoloButton(stems: parts, title: group.title(in: song))
                    .help(group.soloHelp)
                Button {
                    withAnimation { model.toggle(group) }
                } label: {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                            .frame(width: Space.lg)
                        Label(group.title(in: song), systemImage: group.symbol)
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(width: StemRow.labelWidth, alignment: .leading)
                .opacity(anyOn ? 1 : 0.45)
                .help(group.foldHelp(expanded: expanded))
                .accessibilityLabel(group.foldLabel(expanded: expanded))
                Text(parts.count == 1 ? "1 track" : "\(parts.count) tracks")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if group == .guitars {
                    Button("Join the Guitars", systemImage: "arrow.triangle.merge") { model.joinGuitars(of: song) }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .disabled(!model.canJoinGuitars)
                        .help("Join the guitars: back to one Guitar track (⌥⇧⌘G)")
                }
            }
            .frame(width: StemRow.headerWidth, alignment: .leading)
            if expanded {
                Spacer(minLength: 0)
            } else {
                ZStack {
                    ForEach(parts.filter { !$0.isMuted }) { stem in
                        if let kind = stem.kind {
                            WaveformLane(audio: song.folder.stem(kind), cache: song.folder.peaks(kind), color: kind.color, title: stem.title)
                        }
                    }
                }
                .frame(minWidth: 80, maxWidth: .infinity, minHeight: 48, maxHeight: 48)
                .accessibilityHidden(true)
            }
        }
        .padding(.vertical, Space.xs)
        .contentShape(Rectangle())
        .contextMenu { TrackGroupMenu(group: group, song: song) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(group.title(in: song))
    }
}

/// The menu of a right click on a track: rename it, take it out of its group or put it back.
struct TrackMenu: View {
    @Environment(AppModel.self) private var model
    let stem: Stem
    let song: Song

    var body: some View {
        Button("Rename Track…") { model.startRenaming(stem) }
        if let kind = stem.kind, let group = TrackGroup.of(kind) {
            let name = group.title(in: song)
            if stem.group == nil {
                Button("Put Back in “\(name)”") { model.setGrouped([kind], true, in: song) }
            } else {
                Button("Take Out of “\(name)”") { model.setGrouped([kind], false, in: song) }
            }
        }
        if stem.kind == .guitar, model.canSplitGuitars {
            Divider()
            Button("Split the Guitars…") { model.splitOrJoinGuitars() }
        }
        if stem.kind?.isGuitarPart == true, model.canJoinGuitars {
            Divider()
            Button("Join the Guitars") { model.joinGuitars(of: song) }
        }
    }
}

/// The menu of a right click on a group's row.
struct TrackGroupMenu: View {
    @Environment(AppModel.self) private var model
    let group: TrackGroup
    let song: Song

    var body: some View {
        let out = song.allParts(of: group).filter { $0.group == nil }.compactMap(\.kind)
        Button("Rename Group…") { model.startRenaming(group, of: song) }
        if !out.isEmpty {
            Button("Put All Tracks Back") { model.setGrouped(out, true, in: song) }
        }
        if group == .guitars, model.canJoinGuitars {
            Divider()
            Button("Join the Guitars") { model.joinGuitars(of: song) }
        }
    }
}

/// The small button beside the guitar track, with what it does in a popover: it splits the track
/// into acoustic and electric. A song split before is split again at once.
private struct SplitGuitarsButton: View {
    @Environment(AppModel.self) private var model
    let song: Song

    var body: some View {
        @Bindable var model = model
        Button("Split the Guitars…", systemImage: "arrow.triangle.branch") {
            if !model.splitSavedGuitars(of: song) { model.showingGuitarSplit = true }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .help("Split the acoustic and electric guitars (⌥⇧⌘G)")
        .popover(isPresented: $model.showingGuitarSplit, arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: Space.md) {
                Text("Split the guitars?")
                    .font(.headline)
                GuitarSplitExplanation()
                HStack(spacing: Space.md) {
                    Spacer()
                    Button("Cancel", role: .cancel) { model.showingGuitarSplit = false }
                        .keyboardShortcut(.cancelAction)
                    Button("Split") { model.startSplittingGuitars(of: song) }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(Space.lg)
            .frame(width: 340)
        }
    }
}

/// What splitting the guitars does, in the popover.
private struct GuitarSplitExplanation: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            Text("The Guitar track becomes an acoustic track and an electric track. What belongs to neither goes in a third one, Remainder, when it can be heard.")
            Text("It takes a few minutes. You can listen to the song meanwhile, and join the guitars again at any time.")
            if model.guitarModelIsMissing {
                Text("The first time, the model is downloaded (about 100 MB).")
                    .font(.callout)
            }
        }
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The guitar track's lane while it is split: how far it is, and Cancel.
private struct GuitarSplitProgress: View {
    @Environment(AppModel.self) private var model
    let song: Song

    var body: some View {
        let queue = model.separation
        let running = queue.isRunning(.guitars, for: song)
        HStack(spacing: Space.md) {
            AnalysisProgress(label: !running ? String(localized: "Waiting to split the guitars…")
                                : queue.guitarStage.isEmpty ? String(localized: "Splitting the guitars…") : queue.guitarStage,
                             fraction: running ? queue.analysisProgress : nil, barWidth: 160)
            Button("Cancel") { queue.cancelGuitars(song) }
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: Space.xs))
    }
}

/// The questions and the news about the guitars, and Rename Track.
private struct TrackAlerts: ViewModifier {
    @Environment(AppModel.self) private var model

    private var title: String {
        switch model.guitarQuestion {
        case .split, nil: String(localized: "Split the guitars?")
        case .failed: String(localized: "The guitars couldn’t be split")
        case .single(_, .acousticGuitar): String(localized: "Only acoustic guitar was found")
        case .single(_, .electricGuitar): String(localized: "Only electric guitar was found")
        case .single: String(localized: "No acoustic or electric guitar was recognized")
        }
    }

    /// What the queue has to say about the song on screen.
    private var news: SeparationQueue.GuitarNews? {
        model.selectedSong.flatMap { model.separation.guitarNews[$0.id] }
    }

    func body(content: Content) -> some View {
        @Bindable var model = model
        content
            .alert(title, isPresented: Binding(get: { model.guitarQuestion != nil }, set: { if !$0 { model.guitarQuestion = nil } }),
                   presenting: model.guitarQuestion) { question in
                switch question {
                case .split(let song):
                    Button("Split") { model.startSplittingGuitars(of: song) }
                    Button("Cancel", role: .cancel) {}
                case .single(let song, _):
                    Button("Keep the Guitar Track", role: .cancel) {}
                    Button("Split Anyway") { model.splitGuitarsAnyway(of: song) }
                case .failed(let song, _):
                    Button("Try Again") { model.startSplittingGuitars(of: song) }
                    Button("Cancel", role: .cancel) {}
                }
            } message: { question in
                switch question {
                case .split:
                    let parts = String(localized: "The Guitar track becomes an acoustic track and an electric track. What belongs to neither goes in a third one, Remainder, when it can be heard.")
                    let time = String(localized: "It takes a few minutes. You can listen to the song meanwhile, and join the guitars again at any time.")
                    Text(verbatim: "\(parts)\n\n\(time)")
                case .single: Text("The Guitar track stays as it is: the other tracks would be nearly silent.")
                case .failed(_, let error): Text(verbatim: error)
                }
            }
            .alert(model.renamingTrack?.isGroup == true ? "Rename Group" : "Rename Track", isPresented: Binding(get: { model.renamingTrack != nil }, set: { if !$0 { model.renamingTrack = nil } })) {
                TextField(model.renamingTrack?.ownName ?? "", text: $model.trackNameDraft)
                Button("Rename") { model.finishRenamingTrack() }
                Button("Cancel", role: .cancel) { model.renamingTrack = nil }
            } message: {
                if model.renamingTrack?.isGroup == true {
                    Text("Leave it empty for the group’s own name.")
                } else {
                    Text("The name is also used in exports. Leave it empty for the track’s own name.")
                }
            }
            .onChange(of: news, initial: true) { _, news in
                guard news != nil, let song = model.selectedSong else { return }
                switch model.separation.takeGuitarNews(of: song) {
                case .single(let kind): model.guitarQuestion = .single(song, kind)
                case .failed(let error): model.guitarQuestion = .failed(song, error)
                case nil: break
                }
            }
    }
}

struct SongInspector: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let song = model.selectedSong {
            @Bindable var song = song
            Form {
                Section("Song") {
                    TextField("Title", text: $song.title)
                        .onSubmit { song.title = LibraryRules.cleanTitle(song.title) }
                    TextField("Artist", text: $song.artist)
                    TextField("Notes", text: $song.notes, axis: .vertical)
                        .lineLimit(3...)
                }
                Section("Information") {
                    LabeledContent("File", value: song.sourceFileName)
                    LabeledContent("Duration", value: Duration.seconds(song.duration).formatted(.time(pattern: .minuteSecond)))
                    LabeledContent("Status", value: song.state.displayName)
                    if let preset = song.preset {
                        LabeledContent("Preset", value: preset.displayName)
                    }
                    if let seconds = song.processingSeconds {
                        LabeledContent("Processing", value: Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))
                    }
                    LabeledContent("Added", value: song.createdAt.formatted(date: .abbreviated, time: .shortened))
                }
            }
            .formStyle(.grouped)
        } else {
            ContentUnavailableView("No Selection", systemImage: "info.circle")
        }
    }
}
