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
            case .unknown, .checking: "Vérification…"
            case .missing: "Non installé"
            case .installing: "Installation…"
            case .ready: "Prêt"
            case .failed: "Erreur"
            }
        }
    }

    enum Failure: LocalizedError {
        case toolMissing(String, install: String)
        case installFailed(String)
        case workerMissing

        var errorDescription: String? {
            switch self {
            case .toolMissing(let tool, let command): "\(tool) est introuvable. Installez-le dans le Terminal avec : \(command)"
            case .installFailed(let detail): "L'installation du moteur a échoué.\n\(detail)"
            case .workerMissing: "Le script de séparation manque dans l'app. Reconstruisez-la avec build.sh."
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

    /// Packages the worker needs. audioread is missing from audio-separator's own list.
    private static let packages = ["audio-separator[cpu]", "audioread"]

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
            try await ProcessRunner.run(python, ["-c", "import audio_separator.separator, audioread"], environment: environment)
        }.value
        status = result?.status == 0 ? .ready : .missing
        return status == .ready
    }

    /// Creates the Python environment with uv and installs the packages (about 1 GB).
    func install() async throws {
        status = .installing
        do {
            guard let uv = Self.tool("uv") else { throw Failure.toolMissing("uv", install: "brew install uv") }
            try? FileManager.default.removeItem(at: venv)
            try FileManager.default.createDirectory(at: Self.root, withIntermediateDirectories: true)
            for arguments in [
                ["venv", "--python", "3.12", venv.path],
                ["pip", "install", "--python", python.path] + Self.packages,
            ] {
                let result = try await ProcessRunner.run(uv, arguments, environment: environment)
                guard result.status == 0 else { throw Failure.installFailed(String(result.errorTail.suffix(600))) }
            }
            guard await check() else { throw Failure.installFailed("audio-separator ne se charge pas.") }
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
        guard let script = Bundle.main.url(forResource: "separatron_worker", withExtension: "py") else { throw Failure.workerMissing }
        let input = try JSONEncoder().encode(job)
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
