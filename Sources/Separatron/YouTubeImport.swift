import AppKit
import SwiftUI
import SeparatronKit

/// File > Import from YouTube: a song link, downloaded in the best audio
/// YouTube sends (yt-dlp), then imported and separated like a file.
struct YouTubeImport: Identifiable, Equatable {
    enum Phase: Equatable {
        case editing
        /// Installing or updating the engine or the downloader.
        case preparing(String)
        case downloading(Double)
        case converting
        case importing
        case failed(String)

        var isWorking: Bool {
            switch self {
            case .editing, .failed: false
            default: true
            }
        }
    }

    let id = UUID()
    var link: String
    var preset: SeparationPreset
    var phase = Phase.editing
    /// The song's title and artist, once YouTube gave them.
    var title = ""
    var artist = ""
    /// Downloaded without the account: the browser's session couldn't be read.
    var withoutAccount = false
}

extension AppModel {
    /// The browser whose YouTube session is used (Settings > Engine).
    var youTubeBrowser: CookieBrowser {
        CookieBrowser(rawValue: UserDefaults.standard.string(forKey: "youtube.browser") ?? "") ?? .none
    }

    /// Opens the sheet with an empty link: the person pastes or types it.
    func startYouTubeImport() {
        youTubeImport = YouTubeImport(link: "", preset: defaultPreset)
    }

    /// The sheet's Download button: downloads, imports, and separates the song.
    func downloadFromYouTube() {
        guard let request = youTubeImport, !request.phase.isWorking else { return }
        guard let url = MediaLink.youTube(request.link) else {
            youTubeImport?.phase = .failed(MediaLink.isPlaylistOnly(request.link)
                ? String(localized: "This link is a playlist or an album. Paste the link of one song (Share > Copy Link on a song).")
                : DownloadFailure.invalid.explanation)
            return
        }
        youTubeImport?.phase = .preparing(String(localized: "Preparing…"))
        youTubeImport?.withoutAccount = false
        youTubeTask = Task { await download(url, preset: request.preset) }
    }

    /// Stops the download and closes the sheet.
    func cancelYouTubeImport() {
        youTubeTask?.cancel()
        youTubeTask = nil
        youTubeImport = nil
    }

    private func download(_ url: URL, preset: SeparationPreset) async {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Separatron-download-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            if engine.status != .ready {
                youTubeImport?.phase = .preparing(String(localized: "Preparing the engine…"))
                try await engine.ensureReady()
            }
            youTubeImport?.phase = .preparing(String(localized: "Preparing the downloader…"))
            try await engine.ensureDownloader()
            var outcome = try await downloadOnce(url, to: folder)
            // YouTube changes often: a newer yt-dlp may know how to read it.
            if case .failure(let failure, _) = outcome, failure.mayBeFixedByUpdate {
                youTubeImport?.phase = .preparing(String(localized: "Updating the downloader…"))
                if (try? await engine.updateDownloader()) != nil {
                    outcome = try await downloadOnce(url, to: folder)
                }
            }
            switch outcome {
            case .failure(let failure, let message):
                youTubeImport?.phase = .failed(Self.describe(failure, message))
            case .success(let file):
                youTubeImport?.phase = .importing
                let title = youTubeImport?.title ?? ""
                let artist = youTubeImport?.artist ?? ""
                let named = Self.rename(file, title: title)
                let draft = ImportDraft(url: named, title: title.isEmpty ? LibraryRules.title(fromFileName: named.lastPathComponent) : title, artist: artist)
                guard let song = await importFiles([draft], preset: preset).first else {
                    youTubeImport?.phase = .failed(String(localized: "The downloaded file couldn’t be imported."))
                    return
                }
                try Task.checkCancellation()
                separation.separate(song, preset: preset)
                if youTubeImport?.withoutAccount == true { youTubeNotice = DownloadFailure.withoutAccount }
                youTubeImport = nil
            }
        } catch is CancellationError {
            return
        } catch {
            youTubeImport?.phase = .failed(error.localizedDescription)
        }
        youTubeTask = nil
    }

    private enum Outcome {
        case success(URL)
        case failure(DownloadFailure, String)
    }

    private func downloadOnce(_ url: URL, to folder: URL) async throws -> Outcome {
        youTubeImport?.phase = .downloading(0)
        var done: String?
        var failed: (DownloadFailure, String)?
        let result = try await engine.runDownload(DownloadJob(url: url, outputDir: folder, browser: youTubeBrowser)) { event in
            switch event {
            case .info(let title, let artist, _):
                youTubeImport?.title = title
                youTubeImport?.artist = artist
            case .progress(let fraction): youTubeImport?.phase = .downloading(fraction)
            case .converting: youTubeImport?.phase = .converting
            case .notice: youTubeImport?.withoutAccount = true
            case .done(let path): done = path
            case .failed(let failure, let message): failed = (failure, message)
            }
        }
        try Task.checkCancellation()
        if let failed { return .failure(failed.0, failed.1) }
        guard result.status == 0, let done, FileManager.default.fileExists(atPath: done) else {
            return .failure(.other, WorkerFailure.readable(result.errorTail))
        }
        let doneURL = URL(fileURLWithPath: done).resolvingSymlinksInPath().standardizedFileURL
        let folderURL = folder.resolvingSymlinksInPath().standardizedFileURL
        guard doneURL.path.hasPrefix(folderURL.path + "/") else {
            return .failure(.other, String(localized: "The download wrote outside its temporary folder."))
        }
        return .success(doneURL)
    }

    /// The explanation, then yt-dlp's own words for the details.
    private static func describe(_ failure: DownloadFailure, _ message: String) -> String {
        let detail = message.trimmingCharacters(in: .whitespacesAndNewlines)
        return detail.isEmpty ? failure.explanation : failure.explanation + "\n\n" + String(detail.prefix(400))
    }

    /// Names the file after the song, so the library shows where it came from.
    private static func rename(_ file: URL, title: String) -> URL {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return file }
        let safe = ExportNaming.safe(title)
        guard !safe.isEmpty else { return file }
        let directory = file.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        var target = directory.appending(path: safe)
        if !file.pathExtension.isEmpty {
            target = target.appendingPathExtension(file.pathExtension)
        }
        target = target.standardizedFileURL
        guard target.path.hasPrefix(directory.path + "/"), target != file else { return file }
        return (try? FileManager.default.moveItem(at: file, to: target)) != nil ? target : file
    }
}

/// The sheet: one field for the link, the preset, and the download's progress.
struct YouTubeImportSheet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let request = model.youTubeImport {
            content(request)
        }
    }

    private func content(_ request: YouTubeImport) -> some View {
        let link = Binding(get: { model.youTubeImport?.link ?? "" }, set: { text in
            model.youTubeImport?.link = text
            if case .failed = model.youTubeImport?.phase { model.youTubeImport?.phase = .editing }
        })
        let preset = Binding(get: { model.youTubeImport?.preset ?? .standard }, set: { model.youTubeImport?.preset = $0 })
        let working = request.phase.isWorking
        return VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Link", text: link, prompt: Text(verbatim: "https://music.youtube.com/watch?v=…"))
                        .disabled(working)
                        .onSubmit { model.downloadFromYouTube() }
                } header: {
                    Label("Import from YouTube", systemImage: "link")
                } footer: {
                    Text("Paste the link of a song on YouTube Music or YouTube. Separatron downloads the best audio YouTube offers. For your personal use only, as YouTube’s terms require.")
                        .foregroundStyle(.secondary)
                }
                Section {
                    Picker("Separation", selection: preset) {
                        ForEach(SeparationPreset.allCases) { preset in
                            Text(preset.displayName).tag(preset)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(working)
                } footer: {
                    PresetFootnote(preset: request.preset, alignment: .leading)
                }
                if request.phase != .editing {
                    Section {
                        status(request)
                    }
                }
            }
            .formStyle(.grouped)
            .fitsContent(max: 560)

            HStack(spacing: Space.md) {
                Spacer()
                Button("Cancel", role: .cancel) { model.cancelYouTubeImport() }
                    .keyboardShortcut(.cancelAction)
                Button(isFailed(request) ? "Try Again" : "Download and Separate") { model.downloadFromYouTube() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(working || request.link.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(Space.xl)
        }
        .frame(width: 480)
        .noInitialFocus()
    }

    private func isFailed(_ request: YouTubeImport) -> Bool {
        if case .failed = request.phase { true } else { false }
    }

    @ViewBuilder
    private func status(_ request: YouTubeImport) -> some View {
        let song = [request.title, request.artist].filter { !$0.isEmpty }.joined(separator: " · ")
        switch request.phase {
        case .editing:
            EmptyView()
        case .preparing(let label):
            ProgressView { Text(label) }
                .progressViewStyle(.linear)
        case .downloading(let fraction):
            ProgressView(value: fraction) {
                Text(song.isEmpty ? String(localized: "Downloading…") : String(localized: "Downloading “\(song)”…"))
                    .lineLimit(1)
            } currentValueLabel: {
                Text(fraction.formatted(.percent.precision(.fractionLength(0))))
            }
        case .converting:
            ProgressView { Text("Converting to FLAC (no quality lost)…") }
                .progressViewStyle(.linear)
        case .importing:
            ProgressView { Text("Adding to the library…") }
                .progressViewStyle(.linear)
        case .failed(let message):
            Label {
                Text(message)
                    .textSelection(.enabled)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
            }
        }
    }
}
