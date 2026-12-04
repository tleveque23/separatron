import SwiftUI
import SeparatronKit

/// Opens on import: the title and artist of each file, filled from its tags
/// or its name, and the separation preset. Import adds the songs and
/// separates them, one at a time.
struct ImportSheet: View {
    @Environment(AppModel.self) private var model
    /// The sheet's own copy of the files: Import empties the model's list
    /// while these fields are still on screen.
    @State private var drafts: [ImportDraft]

    init(drafts: [ImportDraft]) {
        _drafts = State(initialValue: drafts)
    }

    var body: some View {
        @Bindable var model = model
        let ready = drafts.allSatisfy { !LibraryRules.cleanText($0.title).isEmpty }
        VStack(spacing: 0) {
            Form {
                ForEach($drafts) { $draft in
                    Section {
                        TextField("Title", text: $draft.title)
                        ArtistField(text: $draft.artist)
                    } header: {
                        Label(draft.url.lastPathComponent, systemImage: "music.note")
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Section {
                    Picker("Separation", selection: $model.importPreset) {
                        ForEach(SeparationPreset.allCases) { preset in
                            Text(preset.displayName).tag(preset)
                        }
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    PresetFootnote(preset: model.importPreset, alignment: .leading)
                }
            }
            .formStyle(.grouped)
            // Grows with the files, then scrolls past about five of them.
            .fitsContent(max: 560)

            HStack(spacing: Space.md) {
                Spacer()
                Button("Cancel", role: .cancel) { model.cancelImport() }
                    .keyboardShortcut(.cancelAction)
                Button(drafts.count == 1 ? "Import and Separate" : "Import \(drafts.count) Songs and Separate") {
                    model.confirmImport(drafts)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!ready)
            }
            .padding(Space.xl)
        }
        .frame(width: 480)
        .noInitialFocus()
    }
}

/// What a preset gives, and what its first run downloads, so a long wait is expected.
struct PresetFootnote: View {
    @Environment(AppModel.self) private var model
    /// Model files already downloaded.
    @State private var present: Set<String>?
    let preset: SeparationPreset
    var alignment: TextAlignment = .center

    var body: some View {
        VStack(alignment: alignment == .leading ? .leading : .center, spacing: Space.xs) {
            Text(preset.summary)
                .foregroundStyle(.secondary)
            if let note = firstUseNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(alignment)
        .task {
            let files = (try? FileManager.default.contentsOfDirectory(atPath: EngineRuntime.models.path)) ?? []
            present = Set(files)
        }
    }

    private var firstUseNote: String? {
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
