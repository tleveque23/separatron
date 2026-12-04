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
    case general, appearance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "Général"
        case .appearance: "Apparence"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        }
    }
}

/// Settings > General > Moteur: the Python runtime and the model files.
struct EngineSettings: View {
    @Environment(AppModel.self) private var model
    @State private var busy = false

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
                Button("Afficher les modèles dans le Finder") {
                    try? FileManager.default.createDirectory(at: EngineRuntime.models, withIntermediateDirectories: true)
                    NSWorkspace.shared.activateFileViewerSelecting([EngineRuntime.models])
                }
                if busy || engine.status == .installing {
                    ProgressView()
                        .controlSize(.small)
                }
            }
        } header: {
            Text("Moteur de séparation")
        } footer: {
            Text("Python, PyTorch et audio-separator (environ 1 Go), installés avec uv. Les modèles sont téléchargés au premier usage.")
                .foregroundStyle(.secondary)
        }
        .task {
            if engine.status == .unknown { await engine.check() }
        }
    }
}

struct GeneralSettings: View {
    @AppStorage("confirmDelete") private var confirmDelete = true
    @AppStorage("defaultPreset") private var defaultPreset = SeparationPreset.standard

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
        EngineSettings()
    }
}
