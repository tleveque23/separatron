import SwiftData
import SwiftUI
import SeparatronKit

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    @Environment(\.undoManager) private var undoManager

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
        .searchable(text: $model.searchText, placement: .toolbar, prompt: "Title or artist")
        .sheet(item: $model.exporting) { song in
            ExportSheet(song: song)
                .environment(model)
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
        .onChange(of: undoManager, initial: true) { _, manager in model.undoManager = manager }
        .task {
            SeedData.insertIfRequested(into: model)
            SelfTest.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model, openSettings: openSettings)
        }
    }

    private var sidebar: some View {
        @Bindable var model = model
        return List(selection: $model.sidebar) {
            Section("Library") {
                ForEach(SidebarItem.allCases) { page in
                    Label(page.title, systemImage: page.symbol)
                        .tag(page)
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 180, ideal: 200)
    }
}

struct SongList: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Song.createdAt, order: .reverse) private var songs: [Song]
    @State private var isDropTarget = false
    let page: SidebarItem

    private var visible: [Song] {
        songs.filter { page.includes($0) && LibraryRules.matches(model.searchText, title: $0.title, artist: $0.artist) }
    }

    var body: some View {
        @Bindable var model = model
        List(visible, selection: $model.selection) { song in
            SongRow(song: song)
                .tag(song.id)
                .contextMenu {
                    Button("Rename") { model.renaming = song.id }
                    Button("Show in Finder") { model.revealInFinder(song) }
                    Button("Export…") { model.exporting = song }
                        .disabled(!model.canExport(song))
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
            guard model.renaming == nil, let id = model.selection else { return .ignored }
            model.renaming = id
            return .handled
        }
        .onDeleteCommand {
            if let song = model.selectedSong { model.requestDelete(song) }
        }
        .dropDestination(for: URL.self) { urls, _ in
            Task { _ = await model.importFiles(urls) }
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
        .navigationTitle(page.title)
        .toolbar {
            ToolbarItem {
                if model.importsInProgress > 0 {
                    ProgressView()
                        .controlSize(.small)
                        .help("Importing")
                } else {
                    Button("Import", systemImage: "plus") { model.chooseFilesToImport() }
                        .help("Import songs (⌘O)")
                }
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
                Text("Drag audio files here, or import them.")
            } actions: {
                Button("Import…") { model.chooseFilesToImport() }
                    .buttonStyle(.borderedProminent)
            }
        } else {
            ContentUnavailableView(
                "No Songs Here",
                systemImage: page.symbol,
                description: Text("Choose another filter to see the other songs.")
            )
        }
    }
}

struct SongRow: View {
    @Environment(AppModel.self) private var model
    @FocusState private var titleFocused: Bool
    @State private var draft = ""
    let song: Song

    private var isRenaming: Bool { model.renaming == song.id }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if isRenaming {
                TextField("Title", text: $draft)
                    .textFieldStyle(.plain)
                    .focused($titleFocused)
                    .onSubmit { model.rename(song, to: draft) }
                    .onExitCommand { model.renaming = nil }
                    .onChange(of: titleFocused) { _, focused in
                        if !focused && isRenaming { model.rename(song, to: draft) }
                    }
                    .onAppear {
                        draft = song.title
                        titleFocused = true
                    }
            } else {
                Text(song.title)
                    .lineLimit(1)
            }
            HStack(spacing: Space.xs) {
                if !song.artist.isEmpty {
                    Text(song.artist)
                        .lineLimit(1)
                    Text("·")
                }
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
        case .separated:
            Image(systemName: "square.3.layers.3d")
                .foregroundStyle(.tint)
                .help(state.displayName)
                .accessibilityLabel(state.displayName)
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
        case .notSeparated:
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
                    StemList(song: song)
                case .queued, .separating:
                    SeparationProgressView(song: song)
                case .notSeparated, .failed:
                    SeparateView(song: song)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if song.state != .queued && song.state != .separating {
                    VStack(spacing: 0) {
                        Divider()
                        TransportBar(fallbackDuration: song.duration)
                    }
                }
            }
            .navigationTitle(song.title)
            .navigationSubtitle(song.artist)
            .toolbar {
                ToolbarItem {
                    SeparateMenu(song: song)
                }
                ToolbarItem {
                    Button("Export", systemImage: "square.and.arrow.up") { model.exporting = song }
                        .disabled(!model.canExport(song))
                        .help("Export the tracks or the mix (⌘E)")
                }
            }
            // Reload the player when the song, its state, or its tracks change.
            .onChange(of: PlayerKey(song: song), initial: true) { old, new in
                model.player.load(song)
                if old.id != new.id || old.stems != new.stems { model.timeline.showAll() }
                if old.id != new.id { model.selectedStem = nil }
            }
        } else {
            ContentUnavailableView("No Song Chosen", systemImage: "music.note",
                                   description: Text("Choose a song in the list to see and mix its tracks."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onAppear { model.player.load(nil) }
        }
    }
}

/// What the loaded audio depends on.
private struct PlayerKey: Equatable {
    let id: PersistentIdentifier
    let state: SeparationState
    let stems: Int

    init(song: Song) {
        id = song.id
        state = song.state
        stems = song.stems.count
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
    /// Model files already downloaded.
    @State private var present: Set<String>?
    let song: Song

    var body: some View {
        let chosen = preset ?? song.preset ?? model.defaultPreset
        let failed = song.state == .failed
        ContentUnavailableView {
            Label(failed ? "Separation Failed" : "Ready to Separate",
                  systemImage: failed ? "exclamationmark.triangle" : "square.3.layers.3d")
        } description: {
            if failed, let error = song.lastError {
                Text(error)
                    .lineLimit(6)
                    .textSelection(.enabled)
                    .help(error)
            } else {
                Text("Choose how many tracks to extract.")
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
                Text(chosen.summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button(failed ? "Try Again" : "Separate") {
                    model.separation.separate(song, preset: chosen)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                if let note = firstUseNote(chosen) {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 360)
                }
            }
        }
        .task {
            let files = (try? FileManager.default.contentsOfDirectory(atPath: EngineRuntime.models.path)) ?? []
            present = Set(files)
        }
    }

    /// What the first run of a preset downloads, so a long wait is expected.
    private func firstUseNote(_ preset: SeparationPreset) -> String? {
        guard let present else { return nil }
        let missing = preset.downloadSize(present: present)
        let needsEngine = !EngineRuntime.looksInstalled || model.engine.status == .missing
        let size = missing.formatted(.byteCount(style: .file))
        return switch (needsEngine, missing > 0) {
        case (true, true): String(localized: "The first time, Separatron downloads the engine (about 1 GB) and the models (\(size)). It can take a few minutes.")
        case (true, false): String(localized: "The first time, Separatron downloads the engine (about 1 GB). It can take a few minutes.")
        case (false, true): String(localized: "The first time, Separatron downloads the models (\(size)). It can take a few minutes.")
        case (false, false): nil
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
            }
            .listRowSeparator(.hidden)
            let drumParts = song.orderedStems.filter { $0.kind?.isDrumPart == true }
            ForEach(song.orderedStems) { stem in
                let isDrumPart = stem.kind?.isDrumPart == true
                if isDrumPart && stem === drumParts.first {
                    DrumGroupRow(parts: drumParts, song: song)
                }
                if !isDrumPart || model.drumsExpanded {
                    StemRow(stem: stem, song: song, isIndented: isDrumPart,
                            isSelected: stem.kind != nil && stem.kind == model.selectedStem)
                }
            }
        }
        .listStyle(.inset)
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
        .onChange(of: model.player.position) { _, position in
            if model.player.isPlaying { model.timeline.follow(position, duration: model.player.duration) }
        }
    }
}

struct StemRow: View {
    /// On/off switch, label, volume, and pan. The ruler leaves this much room so times line up.
    static let headerWidth: CGFloat = 352
    static let labelWidth: CGFloat = 120

    @Environment(AppModel.self) private var model
    @Bindable var stem: Stem
    let song: Song
    /// A drum part, under the Drums group.
    var isIndented = false
    /// The track the M key turns on or off.
    let isSelected: Bool

    var body: some View {
        let audible = !stem.isMuted
        HStack(spacing: Space.md) {
            header(audible: audible)
            if let kind = stem.kind {
                WaveformLane(audio: song.folder.stem(kind), cache: song.folder.peaks(kind), color: kind.color, title: stem.title)
                    .frame(minWidth: 80, maxWidth: .infinity, minHeight: 48, maxHeight: 48)
                    .opacity(audible ? 1 : 0.35)
            }
        }
        .padding(.vertical, Space.xs)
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
            Label(stem.title, systemImage: stem.kind?.symbol ?? "waveform")
                .lineLimit(1)
                .padding(.leading, isIndented ? DrumGroupRow.indent : 0)
                .frame(width: Self.labelWidth, alignment: .leading)
                .opacity(audible ? 1 : 0.45)
                .contentShape(Rectangle())
                .onTapGesture { model.selectedStem = stem.kind }
                .help("Click to choose the track for the M key")
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Chooses the track for the M key")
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

/// The Drums row above the drum parts: a switch for all of them, and a chevron that shows or hides them.
/// Folded, its lane shows the drum parts that are on, drawn over each other.
struct DrumGroupRow: View {
    /// How far the drum parts' labels move in, so their icons line up with the group's.
    static let indent: CGFloat = 24

    @Environment(AppModel.self) private var model
    let parts: [Stem]
    let song: Song

    var body: some View {
        let anyOn = parts.contains { !$0.isMuted }
        HStack(spacing: Space.md) {
            HStack(spacing: Space.md) {
                Toggle("Drum Tracks On", isOn: Binding(get: { anyOn }, set: { on in parts.forEach { $0.isMuted = !on } }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .help("Turn every drum track on or off (⌥⇧⌘D)")
                Button {
                    withAnimation { model.drumsExpanded.toggle() }
                } label: {
                    HStack(spacing: Space.sm) {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(model.drumsExpanded ? 90 : 0))
                            .frame(width: Space.lg)
                        Label("Drums", systemImage: StemKind.drums.symbol)
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(width: StemRow.labelWidth, alignment: .leading)
                .opacity(anyOn ? 1 : 0.45)
                .help(model.drumsExpanded ? "Hide the drum tracks (⇧⌘D)" : "Show the drum tracks (⇧⌘D)")
                .accessibilityLabel(model.drumsExpanded ? "Hide Drum Tracks" : "Show Drum Tracks")
                Text("\(parts.count) tracks")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(width: StemRow.headerWidth, alignment: .leading)
            if model.drumsExpanded {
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
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Drums")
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
