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
    let page: SidebarItem

    private var visible: [Song] { songs.filter { page.includes($0) } }

    var body: some View {
        @Bindable var model = model
        List(visible, selection: $model.selection) { song in
            SongRow(song: song)
                .tag(song.id)
        }
        .overlay {
            if visible.isEmpty {
                ContentUnavailableView(
                    page == .all ? "Aucun morceau" : "Aucun morceau ici",
                    systemImage: page.symbol,
                    description: Text(page == .all ? "Les morceaux importés apparaîtront ici." : "Changez de filtre pour voir les autres morceaux.")
                )
            }
        }
        .navigationTitle(page.title)
    }
}

struct SongRow: View {
    let song: Song

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(song.title)
                .lineLimit(1)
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
