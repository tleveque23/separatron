import SwiftData
import SwiftUI
import SeparatronKit

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            sidebar
        } content: {
            SongList(page: model.sidebar ?? .all)
                .navigationSplitViewColumnWidth(min: 240, ideal: 280)
        } detail: {
            SongDetail()
        }
        .inspector(isPresented: $model.showInspector) {
            SongInspector()
                .inspectorColumnWidth(min: 240, ideal: 280, max: 360)
        }
        .searchable(text: $model.searchText, placement: .toolbar, prompt: "Titre ou artiste")
        .confirmationDialog(
            "Supprimer « \(model.pendingDeletion?.title ?? "") » ?",
            isPresented: Binding(get: { model.pendingDeletion != nil }, set: { if !$0 { model.pendingDeletion = nil } }),
            presenting: model.pendingDeletion
        ) { song in
            Button("Supprimer", role: .destructive) { model.delete(song) }
            Button("Annuler", role: .cancel) {}
        } message: { _ in
            Text("Le fichier et ses pistes vont dans la corbeille.")
        }
        .alert(
            model.importFailures.count == 1 ? "Un fichier n'a pas pu être importé" : "\(model.importFailures.count) fichiers n'ont pas pu être importés",
            isPresented: Binding(get: { !model.importFailures.isEmpty }, set: { if !$0 { model.importFailures = [] } })
        ) {
            Button("OK") {}
        } message: {
            Text("Seuls les fichiers audio lisibles (MP3, WAV, AIFF, M4A, FLAC, CAF) sont acceptés.\n\n" + model.importFailures.prefix(8).joined(separator: "\n"))
        }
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
                if song.state == .separated {
                    StemList(song: song)
                } else {
                    ContentUnavailableView {
                        Label(song.state.displayName, systemImage: "waveform")
                    } description: {
                        Text("La séparation en pistes arrive dans une prochaine version.")
                    }
                }
            }
            .navigationTitle(song.title)
            .navigationSubtitle(song.artist)
        } else {
            ContentUnavailableView("Aucune sélection", systemImage: "music.note")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The track lanes. Waveforms and playback come in later phases.
struct StemList: View {
    let song: Song

    var body: some View {
        List(song.orderedStems) { stem in
            StemRow(stem: stem)
        }
        .listStyle(.inset)
    }
}

struct StemRow: View {
    @Bindable var stem: Stem

    var body: some View {
        HStack(spacing: Space.md) {
            Label(stem.title, systemImage: stem.kind?.symbol ?? "waveform")
                .frame(width: 136, alignment: .leading)
            Slider(value: $stem.volume, in: 0...1)
                .frame(width: 96)
                .accessibilityLabel("Volume \(stem.title)")
            Toggle("M", isOn: $stem.isMuted)
                .toggleStyle(.button)
                .help("Sourdine")
                .accessibilityLabel("Sourdine \(stem.title)")
            Toggle("S", isOn: $stem.isSoloed)
                .toggleStyle(.button)
                .help("Solo")
                .accessibilityLabel("Solo \(stem.title)")
            RoundedRectangle(cornerRadius: Space.xs)
                .fill(.quaternary)
                .frame(minWidth: 80, maxWidth: .infinity, minHeight: 40, maxHeight: 40)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Space.xs)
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
