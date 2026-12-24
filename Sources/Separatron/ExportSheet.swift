import AppKit
import SwiftUI
import SeparatronKit

/// Export a song's tracks (one file each, in a new folder), its current mix, or its tracks as an
/// Audacity project or a SoundCraft session.
struct ExportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("exportFormat") private var format = ExportFormat.wav
    @AppStorage("audacityVersion") private var version = AudacityVersion.aup3
    @AppStorage("exportLabels") private var labels = true
    /// `APP_SEED_EXPORT=audacity` (or another kind) in snapshots chooses the kind at first.
    @State private var kind = Store.isOverridden
        ? ExportKind(rawValue: ProcessInfo.processInfo.environment["APP_SEED_EXPORT"] ?? "") ?? .tracks : .tracks
    @State private var excluded: Set<String> = []
    /// Export in the key the song plays in, when it was changed.
    @State private var appliesKey = true
    @State private var progress: Double?
    @State private var error: String?
    @State private var task: Task<Void, Never>?
    let song: Song

    private var chosen: [Stem] {
        song.orderedStems.filter { !excluded.contains($0.kindRaw) }
    }

    private var audibleCount: Int {
        song.stems.filter { MixRules.gain(volume: $0.volume, isMuted: $0.isMuted) > 0 }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("Export", selection: $kind) {
                        ForEach(ExportKind.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    switch kind {
                    case .tracks, .mix:
                        Picker("Format", selection: $format) {
                            ForEach(ExportFormat.allCases) { Text($0.displayName).tag($0) }
                        }
                    case .audacity:
                        Picker("Version", selection: $version) {
                            ForEach(AudacityVersion.allCases) { Text($0.displayName).tag($0) }
                        }
                    case .soundCraft:
                        EmptyView()
                    }
                } header: {
                    Text("Export “\(song.title)”")
                }
                switch kind {
                case .tracks, .audacity, .soundCraft:
                    Section {
                        ForEach(song.orderedStems) { stem in
                            Toggle(isOn: Binding(
                                get: { !excluded.contains(stem.kindRaw) },
                                set: { on in if on { excluded.remove(stem.kindRaw) } else { excluded.insert(stem.kindRaw) } }
                            )) {
                                Label(stem.title, systemImage: stem.kind?.symbol ?? "waveform")
                            }
                        }
                    } header: {
                        HStack {
                            Text("Tracks")
                            Spacer()
                            Button(excluded.isEmpty ? "None" : "All") {
                                excluded = excluded.isEmpty ? Set(song.stems.map(\.kindRaw)) : []
                            }
                            .buttonStyle(.link)
                        }
                    } footer: {
                        Text(tracksFooter)
                            .foregroundStyle(.secondary)
                    }
                    if kind != .tracks {
                        Section {
                            Toggle(kind == .audacity ? "Chords and lyrics as label tracks" : "Chords and lyrics as markers", isOn: $labels)
                        }
                    }
                case .mix:
                    Section {
                        LabeledContent("Audible tracks", value: String(localized: "\(audibleCount) of \(song.stems.count)"))
                    } footer: {
                        Text("One file, as you hear it: volume, pan, and the tracks that are on.")
                            .foregroundStyle(.secondary)
                    }
                }
                if song.keyShift != 0 {
                    Section {
                        Toggle("Apply the key change (\(KeyRules.label(song.keyShift)))", isOn: $appliesKey)
                    } footer: {
                        Text("The drums keep their pitch.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(progress != nil)
            // On the form alone: its content's height, with the buttons under it.
            .fitsContent()

            HStack(spacing: Space.md) {
                if let progress {
                    ProgressView(value: progress)
                        .frame(maxWidth: 200)
                } else if let error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Button("Cancel", role: .cancel) {
                    task?.cancel()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button("Export…") { start() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(progress != nil || (kind.choosesTracks ? chosen.isEmpty : audibleCount == 0))
            }
            .padding(Space.xl)
        }
        .frame(width: 460)
        .noInitialFocus()
    }

    private var tracksFooter: LocalizedStringKey {
        switch kind {
        case .audacity: "One project file, a track for each, with the mixer’s volume and pan, and which tracks are on."
        case .soundCraft: "A session in a new folder, the tracks in 32-bit WAV, with the mixer’s volume and pan, and which tracks are on."
        default: "One file per track, in a new folder."
        }
    }

    private func start() {
        error = nil
        let key = appliesKey ? song.keyShift : 0
        switch kind {
        case .tracks:
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.prompt = String(localized: "Export Here")
            panel.message = String(localized: "Choose where to create the folder “\(ExportNaming.folder(song: song.title))”.")
            guard panel.runModal() == .OK, let parent = panel.url else { return }
            run { await model.exportTracks(of: song, kinds: chosen.compactMap(\.kind), into: parent, format: format, key: key, progress: $0) }
        case .mix:
            let panel = NSSavePanel()
            panel.nameFieldStringValue = ExportNaming.mixFile(song: song.title, format: format)
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return }
            run { await model.exportMix(of: song, to: url, format: format, key: key, progress: $0) }
        case .audacity:
            let panel = NSSavePanel()
            panel.nameFieldStringValue = ExportNaming.projectFile(song: song.title, extension: version.fileExtension)
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return }
            let (stems, version, labels) = (chosen, version, labels)
            run { await model.exportProject(of: song, stems: stems, kind: .audacity, version: version, labels: labels, to: url, key: key, progress: $0) }
        case .soundCraft:
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.prompt = String(localized: "Export Here")
            panel.message = String(localized: "Choose where to create the folder “\(ExportNaming.safe(song.title))”.")
            guard panel.runModal() == .OK, let parent = panel.url else { return }
            let (stems, labels) = (chosen, labels)
            run { await model.exportProject(of: song, stems: stems, kind: .soundCraft, version: .aup3, labels: labels, to: parent, key: key, progress: $0) }
        }
    }

    private func run(_ work: @escaping (@escaping @MainActor (Double) -> Void) async -> Result<URL, Error>) {
        progress = 0
        task = Task {
            let result = await work { progress = $0 }
            switch result {
            case .success(let url):
                NSWorkspace.shared.activateFileViewerSelecting([url])
                dismiss()
            case .failure(let failure):
                if !(failure is CancellationError) { error = failure.localizedDescription }
                progress = nil
            }
        }
    }
}
