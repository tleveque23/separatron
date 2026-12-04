import AppKit
import SwiftUI
import SeparatronKit

/// Export a song's tracks (one file each, in a new folder) or its current mix.
struct ExportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("exportFormat") private var format = ExportFormat.wav
    @State private var kind = ExportKind.tracks
    @State private var excluded: Set<String> = []
    @State private var progress: Double?
    @State private var error: String?
    @State private var task: Task<Void, Never>?
    let song: Song

    private var chosen: [Stem] {
        song.orderedStems.filter { !excluded.contains($0.kindRaw) }
    }

    private var audibleCount: Int {
        let anySolo = song.stems.contains(where: \.isSoloed)
        return song.stems.filter { MixRules.gain(volume: $0.volume, isMuted: $0.isMuted, isSoloed: $0.isSoloed, anySolo: anySolo) > 0 }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("Export", selection: $kind) {
                        ForEach(ExportKind.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Format", selection: $format) {
                        ForEach(ExportFormat.allCases) { Text($0.displayName).tag($0) }
                    }
                } header: {
                    Text("Export “\(song.title)”")
                }
                switch kind {
                case .tracks:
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
                        Text("One file per track, in a new folder.")
                            .foregroundStyle(.secondary)
                    }
                case .mix:
                    Section {
                        LabeledContent("Audible tracks", value: String(localized: "\(audibleCount) of \(song.stems.count)"))
                    } footer: {
                        Text("One file, as you hear it: volume, pan, mute, and solo included.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(progress != nil)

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
                    .disabled(progress != nil || (kind == .tracks ? chosen.isEmpty : audibleCount == 0))
            }
            .padding(Space.xl)
        }
        .frame(width: 460)
        .fitsContent()
        .noInitialFocus()
    }

    private func start() {
        error = nil
        switch kind {
        case .tracks:
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.prompt = String(localized: "Export Here")
            panel.message = String(localized: "Choose where to create the folder “\(ExportNaming.folder(song: song.title))”.")
            guard panel.runModal() == .OK, let parent = panel.url else { return }
            run { await model.exportTracks(of: song, kinds: chosen.compactMap(\.kind), into: parent, format: format, progress: $0) }
        case .mix:
            let panel = NSSavePanel()
            panel.nameFieldStringValue = ExportNaming.mixFile(song: song.title, format: format)
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return }
            run { await model.exportMix(of: song, to: url, format: format, progress: $0) }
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
