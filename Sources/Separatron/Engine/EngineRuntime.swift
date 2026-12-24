import Foundation
import SeparatronKit

/// The Python runtime that runs the separation models:
///   ~/Library/Application Support/Separatron/runtime/venv   Python 3.12 + audio-separator (PyTorch, MPS)
///   ~/Library/Application Support/Separatron/runtime/python Python itself, downloaded by uv
///   ~/Library/Application Support/Separatron/models         model files, downloaded on first use
/// uv comes inside the app (Contents/Helpers) and FFmpeg with the Python packages,
/// so nothing needs to be installed first.
/// Test runs share it: it holds no user data.
@Observable
final class EngineRuntime {
    enum Status: Equatable {
        case unknown, checking, missing, installing, ready
        case failed(String)

        var displayName: String {
            switch self {
            case .unknown, .checking: String(localized: "Checking…")
            case .missing: String(localized: "Not Installed")
            case .installing: String(localized: "Installing…")
            case .ready: String(localized: "Ready")
            case .failed: String(localized: "Error")
            }
        }
    }

    enum Failure: LocalizedError {
        case toolMissing(String, install: String)
        case installFailed(String)
        case workerMissing

        var errorDescription: String? {
            switch self {
            case .toolMissing(let tool, let command): String(localized: "\(tool) can’t be found. Install it in Terminal with: \(command)")
            case .installFailed(let detail): String(localized: "The engine installation failed.\n\(detail)")
            case .workerMissing: String(localized: "The separation script is missing from the app. Build it again with build.sh.")
            }
        }
    }

    private(set) var status: Status = .unknown
    @ObservationIgnored private var installTask: Task<Void, Error>?
    @ObservationIgnored private var downloaderTask: Task<Void, Error>?

    /// APP_RUNTIME=<folder in /tmp> tests a first install without touching the shared runtime.
    static var root: URL {
        if let path = ProcessInfo.processInfo.environment["APP_RUNTIME"], path.hasPrefix("/tmp/") || path.hasPrefix("/private/tmp/") {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return Store.supportRoot.appending(path: "runtime", directoryHint: .isDirectory)
    }
    static var models: URL { Store.supportRoot.appending(path: "models", directoryHint: .isDirectory) }
    private var venv: URL { Self.root.appending(path: "venv", directoryHint: .isDirectory) }
    /// True when the Python environment exists. A quick look, not a full check.
    static var looksInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: root.appending(path: "venv/bin/python").path)
    }
    private var python: URL { venv.appending(path: "bin/python") }

    /// Packages the workers need. audioread is missing from audio-separator's own list.
    /// lv-chordia finds the chords (MIT, Jiang et al., ISMIR 2019), pinned to a tested commit.
    /// stable-ts times the lyrics with Whisper (both MIT).
    /// Beat This! finds the beats (MIT, CPJKU, ISMIR 2024).
    /// lv-chordia comes as a GitHub archive, so installing it needs no git.
    /// imageio-ffmpeg brings an FFmpeg binary, linked as venv/bin/ffmpeg.
    /// diffq (for Demucs) is only source code with C on PyPI: its wheel, built
    /// once (Worker/wheels), means no compiler on the Mac.
    private static let packages = [
        "audio-separator[cpu]", "audioread",
        "diffq @ https://raw.githubusercontent.com/tleveque23/separatron/8aecd8bf911a9fa9840c9f80615549af6bc15ac3/Worker/wheels/diffq-0.2.4-cp312-cp312-macosx_11_0_arm64.whl",
        "lv-chordia @ https://github.com/openmirlab/lv-chordia/archive/91f77c5f829cf5839b7a28af84728153eebd7a53.zip",
        "stable-ts==2.19.1", "imageio-ffmpeg", "beat-this==1.1.0",
    ]

    /// The venv first (python, ffmpeg), then the app's stand-ins for Xcode
    /// tools (install_name_tool), then the system. GUI apps start without the
    /// Homebrew folders in PATH: they are there for a uv built without the
    /// app (swift run, Xcode).
    private var searchPath: [String] {
        [venv.appending(path: "bin").path, Bundle.main.bundleURL.appending(path: "Contents/Resources/bin").path,
         "/opt/homebrew/bin", "/usr/local/bin", NSHomeDirectory() + "/.local/bin", "/usr/bin", "/bin"]
    }

    private var environment: [String: String] {
        ["PATH": searchPath.joined(separator: ":"), "PYTHONUNBUFFERED": "1", "PYTHONIOENCODING": "utf-8",
         // uv keeps Python and its downloads with the runtime, not in the home folder.
         "UV_PYTHON_INSTALL_DIR": Self.root.appending(path: "python").path,
         "UV_CACHE_DIR": Self.root.appending(path: "cache").path]
    }

    /// The uv inside the app, else one on the Mac.
    private var uv: URL? {
        let bundled = Bundle.main.bundleURL.appending(path: "Contents/Helpers/uv")
        if FileManager.default.isExecutableFile(atPath: bundled.path) { return bundled }
        return searchPath.dropFirst(2).map { URL(fileURLWithPath: $0).appending(path: "uv") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    private var ffmpeg: URL { venv.appending(path: "bin/ffmpeg") }

    /// Checks the runtime once per launch, installs it when missing.
    func ensureReady() async throws {
        if status == .ready { return }
        if await check() { return }
        try await install()
    }

    /// True when Python, audio-separator, and FFmpeg are all there.
    @discardableResult
    func check() async -> Bool {
        status = .checking
        guard FileManager.default.isExecutableFile(atPath: python.path),
              FileManager.default.isExecutableFile(atPath: ffmpeg.path) else {
            status = .missing
            return false
        }
        // Check package presence with importlib.util.find_spec (~50 ms) instead of importing PyTorch at launch.
        let python = python, environment = environment
        let script = "import importlib.util, sys; mods = ['audio_separator', 'audioread', 'lv_chordia', 'stable_whisper', 'beat_this']; sys.exit(0 if all(importlib.util.find_spec(m) is not None for m in mods) else 1)"
        let result = try? await Task {
            try await ProcessRunner.run(python, ["-c", script], environment: environment)
        }.value
        status = result?.status == 0 ? .ready : .missing
        return status == .ready
    }

    /// Creates the Python environment with uv and installs the packages (about 1 GB).
    /// An existing environment first only gets what it lacks (lv-chordia, Beat This!, added later).
    /// Concurrent callers share the same in-flight task so two installs never collide on `venv`.
    func install() async throws {
        if let active = installTask {
            return try await active.value
        }
        let task = Task { [self] in
            try await performInstall()
        }
        installTask = task
        defer { installTask = nil }
        try await Self.value(of: task)
    }

    /// The task's result. Cancelling the caller that started it (Cancel Separation, or closing the YouTube
    /// sheet) stops the task and its tools: a task of its own isn't cancelled with its caller.
    private static func value(of task: Task<Void, Error>) async throws {
        try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func performInstall() async throws {
        status = .installing
        do {
            guard let uv else { throw Failure.toolMissing("uv", install: "brew install uv") }
            let add = ["pip", "install", "--python", python.path] + Self.packages
            if FileManager.default.isExecutableFile(atPath: python.path),
               (try? await ProcessRunner.run(uv, add, environment: environment))?.status == 0,
               linkFFmpeg(), await check() {
                return
            }
            status = .installing
            try? FileManager.default.removeItem(at: venv)
            try FileManager.default.createDirectory(at: Self.root, withIntermediateDirectories: true)
            // A Python of uv's own, the same on every Mac, downloaded when missing.
            for arguments in [["venv", "--managed-python", "--python", "3.12", venv.path], add] {
                let result = try await ProcessRunner.run(uv, arguments, environment: environment)
                guard result.status == 0 else { throw Failure.installFailed(String(result.errorTail.suffix(600))) }
            }
            guard linkFFmpeg() else { throw Failure.installFailed(String(localized: "FFmpeg can’t be found in the engine.")) }
            guard await check() else { throw Failure.installFailed(String(localized: "audio-separator doesn’t load.")) }
        } catch is CancellationError {
            status = .missing
            throw CancellationError()
        } catch {
            status = .failed(error.localizedDescription)
            throw error
        }
    }

    /// Links venv/bin/ffmpeg to the binary of imageio-ffmpeg, where every
    /// library of the engine looks for it (on PATH). False when it is missing.
    private func linkFFmpeg() -> Bool {
        let files = FileManager.default
        let lib = venv.appending(path: "lib")
        let binary = ((try? files.contentsOfDirectory(atPath: lib.path)) ?? [])
            .filter { $0.hasPrefix("python") }
            .map { lib.appending(path: "\($0)/site-packages/imageio_ffmpeg/binaries") }
            .flatMap { folder in ((try? files.contentsOfDirectory(atPath: folder.path)) ?? []).map { folder.appending(path: $0) } }
            .first { $0.lastPathComponent.hasPrefix("ffmpeg-") && files.isExecutableFile(atPath: $0.path) }
        guard let binary else { return false }
        try? files.removeItem(at: ffmpeg)
        return (try? files.createSymbolicLink(at: ffmpeg, withDestinationURL: binary)) != nil
    }

    // MARK: Downloader

    /// yt-dlp downloads songs from YouTube, with its YouTube scripts (the
    /// default extra) and Deno to run YouTube's player code. Installed in the
    /// same environment the first time a song is downloaded, then kept up to date.
    private static let downloaderPackages = ["yt-dlp[default]", "deno"]
    private static let downloaderUpdatedKey = "downloader.updated"

    /// The yt-dlp version installed, or nil when it isn't.
    private(set) var downloaderVersion: String?

    /// When yt-dlp was last updated.
    static var downloaderUpdated: Date? {
        UserDefaults.standard.object(forKey: downloaderUpdatedKey) as? Date
    }

    /// Reads the yt-dlp version. False when yt-dlp or Deno is missing.
    @discardableResult
    func checkDownloader() async -> Bool {
        guard FileManager.default.isExecutableFile(atPath: python.path) else {
            downloaderVersion = nil
            return false
        }
        let python = python, environment = environment
        let (lines, sink) = AsyncStream.makeStream(of: String.self)
        let script = "import importlib.util, importlib.metadata, sys; sys.exit(1) if not (importlib.util.find_spec('yt_dlp') and importlib.util.find_spec('deno')) else print(importlib.metadata.version('yt-dlp'))"
        let result = try? await Task {
            try await ProcessRunner.run(python, ["-c", script], environment: environment, lines: sink)
        }.value
        var version: String?
        for await line in lines where !line.isEmpty { version = line }
        downloaderVersion = result?.status == 0 ? version : nil
        return downloaderVersion != nil
    }

    /// Installs yt-dlp when it is missing, else updates it once a day.
    /// An update that fails keeps the version there.
    func ensureDownloader() async throws {
        if downloaderVersion == nil { await checkDownloader() }
        if downloaderVersion == nil {
            try await updateDownloader()
        } else if DownloaderUpdates.isDue(lastUpdate: Self.downloaderUpdated) {
            try? await updateDownloader()
        }
    }

    /// Installs or updates yt-dlp to its latest release (YouTube changes often).
    /// Serialized so concurrent downloads/settings clicks never race on `uv pip install`.
    func updateDownloader() async throws {
        if let active = downloaderTask {
            return try await active.value
        }
        let task = Task { [self] in
            guard let uv else { throw Failure.toolMissing("uv", install: "brew install uv") }
            let arguments = ["pip", "install", "--upgrade", "--python", python.path] + Self.downloaderPackages
            let result = try await ProcessRunner.run(uv, arguments, environment: environment)
            guard result.status == 0 else { throw Failure.installFailed(String(result.errorTail.suffix(600))) }
            UserDefaults.standard.set(Date.now, forKey: Self.downloaderUpdatedKey)
            await checkDownloader()
        }
        downloaderTask = task
        defer { downloaderTask = nil }
        try await Self.value(of: task)
    }

    /// Downloads one song (separatron_download.py). Cancelling the task stops it.
    func runDownload(_ job: DownloadJob, onEvent: (DownloadEvent) -> Void) async throws -> ProcessRunner.Result {
        try await run(script: "separatron_download", input: JSONEncoder().encode(job)) { line in
            if let event = DownloadEvent(line: line) { onEvent(event) }
        }
    }

    /// Runs one separation job. Calls `onEvent` on the main actor for each event,
    /// in order. Cancelling the task stops the worker.
    func runWorker(_ job: WorkerJob, onEvent: (WorkerEvent) -> Void) async throws -> ProcessRunner.Result {
        try await run(script: "separatron_worker", input: JSONEncoder().encode(job), onEvent: onEvent)
    }

    /// Finds the chords of a song (separatron_chords.py). Same events as a separation.
    func runChords(_ job: ChordJob, onEvent: (WorkerEvent) -> Void) async throws -> ProcessRunner.Result {
        try await run(script: "separatron_chords", input: JSONEncoder().encode(job), onEvent: onEvent)
    }

    /// Finds the beats of a song (separatron_beats.py). Same events as a separation.
    func runTempo(_ job: TempoJob, onEvent: (WorkerEvent) -> Void) async throws -> ProcessRunner.Result {
        try await run(script: "separatron_beats", input: JSONEncoder().encode(job), onEvent: onEvent)
    }

    /// Finds the lyrics of a song (separatron_lyrics.py). Same events as a separation.
    func runLyrics(_ job: LyricsJob, onEvent: (WorkerEvent) -> Void) async throws -> ProcessRunner.Result {
        try await run(script: "separatron_lyrics", input: JSONEncoder().encode(job), onEvent: onEvent)
    }

    private func run(script name: String, input: Data, onEvent: (WorkerEvent) -> Void) async throws -> ProcessRunner.Result {
        try await run(script: name, input: input) { line in
            if let event = WorkerEvent(line: line) { onEvent(event) }
        }
    }

    private func run(script name: String, input: Data, onLine: (String) -> Void) async throws -> ProcessRunner.Result {
        guard let script = Bundle.main.url(forResource: name, withExtension: "py") else { throw Failure.workerMissing }
        let (lines, sink) = AsyncStream.makeStream(of: String.self)
        let python = python
        let environment = environment
        let runner = Task { try await ProcessRunner.run(python, ["-u", script.path], input: input, environment: environment, lines: sink) }
        return try await withTaskCancellationHandler {
            for await line in lines {
                onLine(line)
            }
            return try await runner.value
        } onCancel: {
            runner.cancel()
        }
    }
}
