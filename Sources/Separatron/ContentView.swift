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
        .searchable(text: $model.searchText, placement: .toolbar, prompt: "Titre ou artiste")
        .sheet(item: $model.exporting) { song in
            ExportSheet(song: song)
                .environment(model)
        }
        .confirmationDialog(
            "Supprimer « \(model.pendingDeletion?.title ?? "") » ?",
            isPresented: Binding(get: { model.pendingDeletion != nil }, set: { if !$0 { model.pendingDeletion = nil } }),
            presenting: model.pendingDeletion
        ) { song in
            Button("Supprimer", role: .destructive) { model.delete(song) }
            Button("Annuler", role: .cancel) {}
        } message: { _ in
            Text("Le fichier et ses pistes vont dans la corbeille. Édition > Annuler le remet en place.")
        }
        .alert(
            model.importFailures.count == 1 ? "Un fichier n'a pas pu être importé" : "\(model.importFailures.count) fichiers n'ont pas pu être importés",
            isPresented: Binding(get: { !model.importFailures.isEmpty }, set: { if !$0 { model.importFailures = [] } })
        ) {
            Button("OK") {}
        } message: {
            Text("Seuls les fichiers audio lisibles (MP3, WAV, AIFF, M4A, FLAC, CAF) sont acceptés.\n\n" + model.importFailures.prefix(8).joined(separator: "\n"))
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
            Section("Bibliothèque") {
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
                    Button("Renommer") { model.renaming = song.id }
                    Button("Afficher dans le Finder") { model.revealInFinder(song) }
                    Button("Exporter…") { model.exporting = song }
                        .disabled(!model.canExport(song))
                    Divider()
                    if model.separation.isBusy(with: song) {
                        Button("Annuler la séparation") { model.separation.cancel(song) }
                    } else {
                        Menu("Séparer") {
                            ForEach(SeparationPreset.allCases) { preset in
                                Button(preset.displayName) { model.separation.separate(song, preset: preset) }
                            }
                        }
                    }
                    Divider()
                    Button("Supprimer…", role: .destructive) { model.requestDelete(song) }
                }
        }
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
                        .help("Importation en cours")
                } else {
                    Button("Importer", systemImage: "plus") { model.chooseFilesToImport() }
                        .help("Importer des morceaux (⌘O)")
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
                Label("Aucun morceau", systemImage: "music.note.list")
            } description: {
                Text("Glissez des fichiers audio ici, ou importez-les.")
            } actions: {
                Button("Importer…") { model.chooseFilesToImport() }
                    .buttonStyle(.borderedProminent)
            }
        } else {
            ContentUnavailableView(
                "Aucun morceau ici",
                systemImage: page.symbol,
                description: Text("Changez de filtre pour voir les autres morceaux.")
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
                TextField("Titre", text: $draft)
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
                    Button("Exporter", systemImage: "square.and.arrow.up") { model.exporting = song }
                        .disabled(!model.canExport(song))
                        .help("Exporter les pistes ou le mixage (⌘E)")
                }
            }
            // Reload the player when the song, its state, or its tracks change.
            .onChange(of: PlayerKey(song: song), initial: true) { old, new in
                model.player.load(song)
                if old.id != new.id || old.stems != new.stems { model.timeline.showAll() }
                if old.id != new.id { model.selectedStem = nil }
            }
        } else {
            ContentUnavailableView("Aucun morceau choisi", systemImage: "music.note",
                                   description: Text("Choisissez un morceau dans la liste pour voir et mixer ses pistes."))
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
            Button("Annuler la séparation", systemImage: "stop.circle") { model.separation.cancel(song) }
                .help("Annuler la séparation (⌘.)")
        } else {
            Menu("Séparer", systemImage: "square.3.layers.3d") {
                ForEach(SeparationPreset.allCases) { preset in
                    Button(preset.displayName) { model.separation.separate(song, preset: preset) }
                }
            } primaryAction: {
                model.separation.separate(song, preset: song.preset ?? model.defaultPreset)
            }
            .help("Séparer en pistes (⌘↩)")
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
            Label(failed ? "La séparation a échoué" : "Prêt à séparer",
                  systemImage: failed ? "exclamationmark.triangle" : "square.3.layers.3d")
        } description: {
            if failed, let error = song.lastError {
                Text(error)
                    .lineLimit(6)
                    .textSelection(.enabled)
                    .help(error)
            } else {
                Text("Choisissez combien de pistes extraire.")
            }
        } actions: {
            VStack(spacing: Space.md) {
                Picker("Préréglage", selection: Binding(get: { chosen }, set: { preset = $0 })) {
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
                Button(failed ? "Réessayer" : "Séparer") {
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
        let engine = EngineRuntime.looksInstalled && model.engine.status != .missing ? nil : "le moteur (environ 1 Go)"
        let models = missing > 0 ? "les modèles (\(missing.formatted(.byteCount(style: .file))))" : nil
        let parts = [engine, models].compactMap(\.self)
        guard !parts.isEmpty else { return nil }
        return "La première fois, Separatron télécharge \(parts.joined(separator: " et ")). Cela peut prendre quelques minutes."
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
            Text(isCurrent ? "Séparation en cours" : "En attente")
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
                Text("La séparation commencera après celle en cours.")
                    .foregroundStyle(.secondary)
            }
            if let preset = song.preset {
                Text("Préréglage \(preset.displayName) : \(preset.summary)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Button("Annuler") { model.separation.cancel(song) }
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
        let anySolo = song.stems.contains(where: \.isSoloed)
        List {
            HStack(spacing: Space.md) {
                Color.clear.frame(width: StemRow.headerWidth, height: 1)
                TimeRuler()
            }
            .listRowSeparator(.hidden)
            ForEach(song.orderedStems) { stem in
                StemRow(stem: stem, song: song, silencedBySolo: anySolo && !stem.isSoloed,
                        isSelected: stem.kind != nil && stem.kind == model.selectedStem)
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
    /// Label, volume, pan, M and S. The ruler leaves this much room so times line up.
    static let headerWidth: CGFloat = 352

    @Environment(AppModel.self) private var model
    @Bindable var stem: Stem
    let song: Song
    /// True when another track is soloed and this one is not.
    let silencedBySolo: Bool
    /// The track the M and S keys act on.
    let isSelected: Bool

    var body: some View {
        let audible = !stem.isMuted && !silencedBySolo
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
        .accessibilityLabel("Piste \(stem.title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func header(audible: Bool) -> some View {
        HStack(spacing: Space.md) {
            Label(stem.title, systemImage: stem.kind?.symbol ?? "waveform")
                .lineLimit(1)
                .frame(width: 120, alignment: .leading)
                .opacity(audible ? 1 : 0.45)
                .contentShape(Rectangle())
                .onTapGesture { model.selectedStem = stem.kind }
                .help("Cliquez pour choisir la piste des touches M et S")
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Choisit la piste des touches M et S")
            Slider(value: $stem.volume, in: 0...1)
                .frame(width: 80)
                .accessibilityLabel("Volume \(stem.title)")
                .accessibilityValue(Text(stem.volume, format: .percent.precision(.fractionLength(0))))
                .help("Volume")
            Slider(value: $stem.pan, in: -1...1)
                .frame(width: 48)
                .accessibilityLabel("Panoramique \(stem.title)")
                .accessibilityValue(MixRules.panDescription(stem.pan))
                .help("Panoramique : double-cliquez pour centrer")
                .onTapGesture(count: 2) { stem.pan = 0 }
            MixToggle(letter: "M", label: "Sourdine \(stem.title)", help: "Sourdine (M sur la piste choisie)", tint: .orange, isOn: $stem.isMuted)
            MixToggle(letter: "S", label: "Solo \(stem.title)", help: "Solo (S sur la piste choisie)", tint: .yellow, isOn: $stem.isSoloed)
        }
        .frame(width: Self.headerWidth, alignment: .leading)
    }
}

/// The M and S buttons: filled with their color when on, so the state reads at a glance.
struct MixToggle: View {
    let letter: String
    let label: String
    let help: String
    let tint: Color
    @Binding var isOn: Bool

    var body: some View {
        Group {
            if isOn {
                Button(letter) { isOn = false }
                    .buttonStyle(.borderedProminent)
                    .tint(tint)
            } else {
                Button(letter) { isOn = true }
                    .buttonStyle(.bordered)
            }
        }
        .fontWeight(.semibold)
        .frame(width: 32)
        .help(help)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct SongInspector: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let song = model.selectedSong {
            @Bindable var song = song
            Form {
                Section("Morceau") {
                    TextField("Titre", text: $song.title)
                        .onSubmit { song.title = LibraryRules.cleanTitle(song.title) }
                    TextField("Artiste", text: $song.artist)
                    TextField("Notes", text: $song.notes, axis: .vertical)
                        .lineLimit(3...)
                }
                Section("Informations") {
                    LabeledContent("Fichier", value: song.sourceFileName)
                    LabeledContent("Durée", value: Duration.seconds(song.duration).formatted(.time(pattern: .minuteSecond)))
                    LabeledContent("État", value: song.state.displayName)
                    if let preset = song.preset {
                        LabeledContent("Préréglage", value: preset.displayName)
                    }
                    if let seconds = song.processingSeconds {
                        LabeledContent("Traitement", value: Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))
                    }
                    LabeledContent("Ajouté le", value: song.createdAt.formatted(date: .abbreviated, time: .shortened))
                }
            }
            .formStyle(.grouped)
        } else {
            ContentUnavailableView("Aucune sélection", systemImage: "info.circle")
        }
    }
}
