import Foundation
import SeparatronKit

/// The Python runtime that runs the separation models:
///   ~/Library/Application Support/Separatron/runtime/venv   Python 3.12 + audio-separator (PyTorch, MPS)
///   ~/Library/Application Support/Separatron/models         model files, downloaded on first use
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

    static var root: URL { Store.supportRoot.appending(path: "runtime", directoryHint: .isDirectory) }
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
    private static let packages = [
        "audio-separator[cpu]", "audioread",
        "lv-chordia @ git+https://github.com/openmirlab/lv-chordia.git@91f77c5f829cf5839b7a28af84728153eebd7a53",
        "stable-ts==2.19.1",
    ]

    /// GUI apps start without the Homebrew folders in PATH.
    private static let searchPath = ["/opt/homebrew/bin", "/usr/local/bin", NSHomeDirectory() + "/.local/bin", NSHomeDirectory() + "/.cargo/bin", "/usr/bin", "/bin"]

    private var environment: [String: String] {
        ["PATH": Self.searchPath.joined(separator: ":"), "PYTHONUNBUFFERED": "1", "PYTHONIOENCODING": "utf-8"]
    }

    private static func tool(_ name: String) -> URL? {
        searchPath.map { URL(fileURLWithPath: $0).appending(path: name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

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
        guard Self.tool("ffmpeg") != nil else {
            status = .failed(Failure.toolMissing("FFmpeg", install: "brew install ffmpeg").localizedDescription)
            return false
        }
        guard FileManager.default.isExecutableFile(atPath: python.path) else {
            status = .missing
            return false
        }
        // Its own task: closing or switching the Settings tab must not cancel
        // the check and leave the engine shown as missing.
        let python = python, environment = environment
        let result = try? await Task {
            try await ProcessRunner.run(python, ["-c", "import audio_separator.separator, audioread, lv_chordia, stable_whisper"], environment: environment)
        }.value
        status = result?.status == 0 ? .ready : .missing
        return status == .ready
    }

    /// Creates the Python environment with uv and installs the packages (about 1 GB).
    /// An existing environment first only gets what it lacks (lv-chordia, added later).
    func install() async throws {
        status = .installing
        do {
            guard let uv = Self.tool("uv") else { throw Failure.toolMissing("uv", install: "brew install uv") }
            let add = ["pip", "install", "--python", python.path] + Self.packages
            if FileManager.default.isExecutableFile(atPath: python.path),
               (try? await ProcessRunner.run(uv, add, environment: environment))?.status == 0, await check() {
                return
            }
            status = .installing
            try? FileManager.default.removeItem(at: venv)
            try FileManager.default.createDirectory(at: Self.root, withIntermediateDirectories: true)
            for arguments in [["venv", "--python", "3.12", venv.path], add] {
                let result = try await ProcessRunner.run(uv, arguments, environment: environment)
                guard result.status == 0 else { throw Failure.installFailed(String(result.errorTail.suffix(600))) }
            }
            guard await check() else { throw Failure.installFailed(String(localized: "audio-separator doesn’t load.")) }
        } catch is CancellationError {
            status = .missing
            throw CancellationError()
        } catch {
            status = .failed(error.localizedDescription)
            throw error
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

    /// Finds the lyrics of a song (separatron_lyrics.py). Same events as a separation.
    func runLyrics(_ job: LyricsJob, onEvent: (WorkerEvent) -> Void) async throws -> ProcessRunner.Result {
        try await run(script: "separatron_lyrics", input: JSONEncoder().encode(job), onEvent: onEvent)
    }

    private func run(script name: String, input: Data, onEvent: (WorkerEvent) -> Void) async throws -> ProcessRunner.Result {
        guard let script = Bundle.main.url(forResource: name, withExtension: "py") else { throw Failure.workerMissing }
        let (lines, sink) = AsyncStream.makeStream(of: String.self)
        let python = python
        let environment = environment
        let runner = Task { try await ProcessRunner.run(python, ["-u", script.path], input: input, environment: environment, lines: sink) }
        return try await withTaskCancellationHandler {
            for await line in lines {
                if let event = WorkerEvent(line: line) { onEvent(event) }
            }
            return try await runner.value
        } onCancel: {
            runner.cancel()
        }
    }
}
