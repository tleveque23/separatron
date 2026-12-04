import SeparatronKit
import AppKit
import SwiftUI

/// The Settings window (Command-Comma). One tab per topic, at most about
/// six. Each tab is a grouped Form that sizes to its content, so the
/// window grows to fit and shows no scroll bar it does not need.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.settingsTab) {
            ForEach(SettingsTab.allCases) { tab in
                page(tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .noInitialFocus()
    }

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        Form {
            switch tab {
            case .general: GeneralSettings()
            case .engine: EngineSettings()
            case .appearance: AppearanceSettings()
            }
        }
        .formStyle(.grouped)
        .fitsContent()
        .frame(width: 520)
    }
}

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, engine, appearance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "Général"
        case .engine: "Moteur"
        case .appearance: "Apparence"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .engine: "cpu"
        case .appearance: "paintpalette"
        }
    }
}

/// Settings > Moteur: the Python runtime and the model files.
struct EngineSettings: View {
    @Environment(AppModel.self) private var model
    @State private var busy = false
    @State private var modelsSize: Int64?
    @State private var present: Set<String> = []
    @State private var confirmDelete = false

    var body: some View {
        let engine = model.engine
        Section {
            LabeledContent("État", value: engine.status.displayName)
            if case .failed(let message) = engine.status {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            HStack {
                Button(engine.status == .ready ? "Réinstaller" : "Installer") {
                    busy = true
                    Task {
                        try? await engine.install()
                        busy = false
                    }
                }
                .disabled(busy || engine.status == .installing || engine.status == .checking)
                if busy || engine.status == .installing {
                    ProgressView()
                        .controlSize(.small)
                }
            }
        } header: {
            Text("Moteur de séparation")
        } footer: {
            Text("Python, PyTorch et audio-separator (environ 1 Go), installés avec uv.")
                .foregroundStyle(.secondary)
        }
        Section {
            ForEach(SeparationPreset.allCases) { preset in
                let missing = preset.downloadSize(present: present)
                LabeledContent(preset.displayName) {
                    if missing == 0 {
                        Label("Prêt", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Text("\(missing.formatted(.byteCount(style: .file))) à télécharger")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            LabeledContent("Espace utilisé", value: modelsSize.map { $0.formatted(.byteCount(style: .file)) } ?? "…")
            HStack {
                Button("Afficher dans le Finder") {
                    try? FileManager.default.createDirectory(at: EngineRuntime.models, withIntermediateDirectories: true)
                    NSWorkspace.shared.activateFileViewerSelecting([EngineRuntime.models])
                }
                Button("Supprimer les modèles…", role: .destructive) { confirmDelete = true }
                    .disabled((modelsSize ?? 0) == 0 || model.separation.current != nil)
            }
        } header: {
            Text("Modèles")
        } footer: {
            Text("Chaque modèle se télécharge la première fois qu'un préréglage en a besoin.")
                .foregroundStyle(.secondary)
        }
        .confirmationDialog("Supprimer tous les modèles téléchargés ?", isPresented: $confirmDelete) {
            Button("Supprimer", role: .destructive) {
                try? FileManager.default.removeItem(at: EngineRuntime.models)
                Task { await refresh() }
            }
        } message: {
            Text("Ils seront téléchargés de nouveau à la prochaine séparation.")
        }
        .task {
            if engine.status == .unknown { await engine.check() }
            await refresh()
        }
    }

    private func refresh() async {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: EngineRuntime.models.path)) ?? []
        present = Set(files)
        modelsSize = await Exporter.size(of: EngineRuntime.models)
    }
}

/// Settings > General > Stockage: where the library is and how big it is.
struct StorageSettings: View {
    @State private var size: Int64?

    var body: some View {
        Section {
            LabeledContent("Bibliothèque") {
                Text(Store.libraryRoot.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            LabeledContent("Espace utilisé", value: size.map { $0.formatted(.byteCount(style: .file)) } ?? "…")
            Button("Afficher dans le Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([Store.libraryRoot.appending(path: "songs")])
            }
        } header: {
            Text("Stockage")
        } footer: {
            Text("Chaque morceau garde son fichier d'origine et ses pistes en FLAC.")
                .foregroundStyle(.secondary)
        }
        .task {
            size = await Exporter.size(of: Store.libraryRoot.appending(path: "songs"))
        }
    }
}

struct GeneralSettings: View {
    @AppStorage("confirmDelete") private var confirmDelete = true
    @AppStorage("defaultPreset") private var defaultPreset = SeparationPreset.standard
    @AppStorage("exportFormat") private var exportFormat = ExportFormat.wav

    var body: some View {
        Section("Bibliothèque") {
            Toggle("Demander avant de supprimer un morceau", isOn: $confirmDelete)
        }
        Section {
            Picker("Préréglage par défaut", selection: $defaultPreset) {
                ForEach(SeparationPreset.allCases) { preset in
                    Text(preset.displayName).tag(preset)
                }
            }
        } header: {
            Text("Séparation")
        } footer: {
            Text(defaultPreset.summary)
                .foregroundStyle(.secondary)
        }
        Section("Export") {
            Picker("Format par défaut", selection: $exportFormat) {
                ForEach(ExportFormat.allCases) { Text($0.displayName).tag($0) }
            }
        }
        StorageSettings()
    }
}
