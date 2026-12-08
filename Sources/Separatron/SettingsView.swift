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
        .fitsContent(max: 680)
        .frame(width: 520)
    }
}

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, engine, appearance

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .engine: String(localized: "Engine")
        case .appearance: String(localized: "Appearance")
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
            LabeledContent("Status", value: engine.status.displayName)
            if case .failed(let message) = engine.status {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            HStack {
                Button(engine.status == .ready ? "Reinstall" : "Install") {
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
            Text("Separation Engine")
        } footer: {
            Text("Python, PyTorch, and audio-separator (about 1 GB), installed with uv.")
                .foregroundStyle(.secondary)
        }
        Section {
            ForEach(SeparationPreset.allCases) { preset in
                let missing = preset.downloadSize(present: present)
                LabeledContent(preset.displayName) {
                    if missing == 0 {
                        Label("Ready", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Text("\(missing.formatted(.byteCount(style: .file))) to download")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            LabeledContent("Space used", value: modelsSize.map { $0.formatted(.byteCount(style: .file)) } ?? "…")
            HStack {
                Button("Show in Finder") {
                    try? FileManager.default.createDirectory(at: EngineRuntime.models, withIntermediateDirectories: true)
                    NSWorkspace.shared.activateFileViewerSelecting([EngineRuntime.models])
                }
                Button("Delete Models…", role: .destructive) { confirmDelete = true }
                    .disabled((modelsSize ?? 0) == 0 || model.separation.current != nil)
            }
        } header: {
            Text("Models")
        } footer: {
            Text("Each model downloads the first time a preset needs it.")
                .foregroundStyle(.secondary)
        }
        .confirmationDialog("Delete all downloaded models?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                try? FileManager.default.removeItem(at: EngineRuntime.models)
                Task { await refresh() }
            }
        } message: {
            Text("They download again at the next separation.")
        }
        .task {
            if engine.status == .unknown { await engine.check() }
            await refresh()
        }
        YouTubeSettings()
    }

    private func refresh() async {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: EngineRuntime.models.path)) ?? []
        present = Set(files)
        modelsSize = await Exporter.size(of: EngineRuntime.models)
    }
}

/// What the downloader is and why it is updated, in the popover of its ? button.
struct DownloaderHelp: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("The Downloader")
                .font(.headline)
            Text("The downloader is yt-dlp, a free and open-source program that gets the audio of a song from YouTube. Separatron installs it in its engine the first time you import from YouTube.")
            Text("YouTube often changes how its site works. Each time, downloads can fail until yt-dlp learns the change, usually within a few days. That is why it needs updating.")
            Text("Separatron updates it on its own once a day before a download, and again when a download fails. Click Update if a download fails with a message that YouTube changed something.")
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 320, alignment: .leading)
        .padding(Space.lg)
    }
}

/// Settings > Moteur > YouTube: the account used and the downloader (yt-dlp).
struct YouTubeSettings: View {
    @Environment(AppModel.self) private var model
    @AppStorage("youtube.browser") private var browser = CookieBrowser.none
    @State private var updating = false
    @State private var error: String?

    var body: some View {
        let engine = model.engine
        Section {
            Picker("YouTube account (optional)", selection: $browser) {
                ForEach(CookieBrowser.allCases) { Text($0.displayName).tag($0) }
            }
            LabeledContent("Downloader") {
                HStack(spacing: Space.sm) {
                    if updating {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text(engine.downloaderVersion.map { "yt-dlp \($0)" } ?? String(localized: "Installed at the first download"))
                        .foregroundStyle(.secondary)
                    Button("Update") {
                        updating = true
                        error = nil
                        Task {
                            do { try await engine.updateDownloader() } catch { self.error = error.localizedDescription }
                            updating = false
                        }
                    }
                    .disabled(updating || !EngineRuntime.looksInstalled)
                    .help("Update Downloader")
                    HelpLink { model.showingDownloaderHelp = true }
                        .controlSize(.small)
                        .help("What the downloader is")
                        .popover(isPresented: Bindable(model).showingDownloaderHelp, arrowEdge: .trailing) { DownloaderHelp() }
                }
            }
            if let error {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        } header: {
            Text("YouTube")
        } footer: {
            Text(browser == .safari
                 ? "Only for YouTube Premium quality and songs that need an account: choose the browser where you’re signed in to YouTube. To read Safari’s session, give Separatron Full Disk Access in System Settings > Privacy & Security. Without it, songs download without the account."
                 : "Only for YouTube Premium quality and songs that need an account: choose the browser where you’re signed in to YouTube. Without an account, songs download in the best quality YouTube offers everyone.")
                .foregroundStyle(.secondary)
        }
        .task { await engine.checkDownloader() }
    }
}

/// Settings > General > Stockage: where the library is and how big it is.
struct StorageSettings: View {
    @State private var size: Int64?

    var body: some View {
        Section {
            LabeledContent("Library") {
                Text(Store.libraryRoot.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            LabeledContent("Space used", value: size.map { $0.formatted(.byteCount(style: .file)) } ?? "…")
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([Store.libraryRoot.appending(path: "songs")])
            }
        } header: {
            Text("Storage")
        } footer: {
            Text("Each song keeps its original file and its tracks as FLAC.")
                .foregroundStyle(.secondary)
        }
        .task {
            size = await Exporter.size(of: Store.libraryRoot.appending(path: "songs"))
        }
    }
}

struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @AppStorage("confirmDelete") private var confirmDelete = true
    @AppStorage("defaultPreset") private var defaultPreset = SeparationPreset.standard
    @AppStorage("exportFormat") private var exportFormat = ExportFormat.wav
    @AppStorage("lyrics.online") private var searchesLyricsOnline = true
    @State private var language = AppLanguage.saved

    var body: some View {
        Section {
            Picker("Language", selection: $language) {
                ForEach(AppLanguage.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            .onChange(of: language) { _, choice in choice.save() }
            if language != AppLanguage.atLaunch {
                LabeledContent {
                    Button("Restart Now") { AppLanguage.relaunch() }
                } label: {
                    Text("Restart Separatron to use the new language.")
                        .foregroundStyle(.secondary)
                }
            }
        } footer: {
            Text("By default, Separatron uses the language of your Mac.")
                .foregroundStyle(.secondary)
        }
        Section("Library") {
            Toggle("Ask before deleting a song", isOn: $confirmDelete)
        }
        Section {
            Picker("Default preset", selection: $defaultPreset) {
                ForEach(SeparationPreset.allCases) { preset in
                    Text(preset.displayName).tag(preset)
                }
            }
        } header: {
            Text("Separation")
        } footer: {
            Text(defaultPreset.summary)
                .foregroundStyle(.secondary)
        }
        Section {
            Toggle("Show the chords under the tracks", isOn: Binding(get: { model.showsChords }, set: { model.showsChords = $0 }))
        } header: {
            Text("Chords")
        } footer: {
            Text("Found on your Mac in the tracks without vocals and drums, after each separation. Also in View > Show Chords (⇧⌘K).")
                .foregroundStyle(.secondary)
        }
        Section {
            Toggle("Look for the lyrics online (LRCLIB)", isOn: $searchesLyricsOnline)
        } header: {
            Text("Lyrics")
        } footer: {
            Text(searchesLyricsOnline
                 ? "Only the title and the artist are sent to lrclib.net. Songs it doesn’t know are heard in the vocals on your Mac."
                 : "The lyrics are heard in the vocals on your Mac, with a few mistakes now and then.")
                .foregroundStyle(.secondary)
        }
        Section("Export") {
            Picker("Default format", selection: $exportFormat) {
                ForEach(ExportFormat.allCases) { Text($0.displayName).tag($0) }
            }
        }
        StorageSettings()
    }
}
