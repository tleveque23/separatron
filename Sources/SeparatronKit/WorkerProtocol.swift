import Foundation

/// What the app sends to `separatron_worker.py` (as JSON on stdin).
public struct WorkerJob: Codable, Sendable, Equatable {
    public struct Step: Codable, Sendable, Equatable {
        /// Track kind to read, or nil for the original mix.
        public var input: String?
        public var model: String
        /// Model stem name (lowercased) to track kind. Stems not listed are dropped.
        public var stems: [String: String]
    }

    public var input: String
    public var workDir: String
    public var stemsDir: String
    public var modelDir: String
    public var steps: [Step]
    /// Track kinds copied to `stemsDir` at the end.
    public var keep: [String]
    /// Where the levels of a split guitar track go (`GuitarSplit`), nil for a separation.
    public var levels: String?

    public init(input: URL, folder: SongFolder, modelDir: URL, preset: SeparationPreset) {
        self.input = input.path
        workDir = folder.url.appending(path: "work", directoryHint: .isDirectory).path
        stemsDir = folder.stems.path
        self.modelDir = modelDir.path
        steps = preset.steps.map { step in
            Step(input: step.input?.rawValue, model: step.model,
                 stems: step.modelStems.reduce(into: [:]) { $0[$1.key] = $1.value.rawValue })
        }
        keep = preset.finalStems.map(\.rawValue)
    }

    /// Splits the song's guitar track into acoustic, electric, and remainder (`GuitarSplit`).
    public init(splittingGuitarsIn folder: SongFolder, modelDir: URL) {
        input = folder.stem(.guitar).path
        workDir = folder.url.appending(path: "work", directoryHint: .isDirectory).path
        stemsDir = folder.stems.path
        self.modelDir = modelDir.path
        steps = [Step(input: nil, model: GuitarSplit.model, stems: GuitarSplit.modelStems.mapValues(\.rawValue))]
        keep = GuitarSplit.parts.map(\.rawValue)
        levels = folder.guitarSplit.path
    }
}

/// One line the worker prints on stdout.
public enum WorkerEvent: Equatable, Sendable {
    /// A step starts. `index` counts from 0. `onCPU` when it starts again
    /// on the processor after a GPU crash.
    case step(index: Int, count: Int, model: String, onCPU: Bool = false)
    /// Progress inside the current step, 0...1.
    case progress(Double)
    /// A model file is being downloaded.
    case downloading(model: String)
    /// A final track is ready.
    case stem(kind: StemKind, path: String)
    case done(seconds: Double)
    case failed(message: String)

    private struct Line: Decodable {
        var event: String
        var index: Int?
        var count: Int?
        var model: String?
        var fraction: Double?
        var kind: String?
        var path: String?
        var seconds: Double?
        var message: String?
        var device: String?
    }

    /// Parses one stdout line. Returns nil for anything that is not an event.
    public init?(line: String) {
        guard line.hasPrefix("{"), let data = line.data(using: .utf8),
              let raw = try? JSONDecoder().decode(Line.self, from: data) else { return nil }
        switch raw.event {
        case "step":
            guard let index = raw.index, let count = raw.count else { return nil }
            self = .step(index: index, count: count, model: raw.model ?? "", onCPU: raw.device == "cpu")
        case "progress":
            guard let fraction = raw.fraction else { return nil }
            self = .progress(min(max(fraction, 0), 1))
        case "downloading":
            self = .downloading(model: raw.model ?? "")
        case "stem":
            guard let kind = raw.kind.flatMap(StemKind.init(rawValue:)), let path = raw.path else { return nil }
            self = .stem(kind: kind, path: path)
        case "done":
            self = .done(seconds: raw.seconds ?? 0)
        case "error":
            self = .failed(message: raw.message ?? String(localized: "Unknown error"))
        default:
            return nil
        }
    }
}

/// Where a running separation is, for the progress bar.
public struct SeparationProgress: Equatable, Sendable {
    public var stepIndex = 0
    public var stepCount = 1
    public var stepFraction = 0.0
    public var label = String(localized: "Preparing…")

    public init() {}

    /// 0...1 over all steps.
    public var fraction: Double {
        guard stepCount > 0 else { return 0 }
        return min(1, (Double(stepIndex) + stepFraction) / Double(stepCount))
    }

    public mutating func apply(_ event: WorkerEvent, preset: SeparationPreset) {
        switch event {
        case .step(let index, let count, _, let onCPU):
            stepIndex = index
            stepCount = count
            stepFraction = 0
            let steps = preset.steps
            label = index < steps.count ? String(localized: "Step \(index + 1) of \(count): \(steps[index].label)") : String(localized: "Step \(index + 1) of \(count)")
            if onCPU { label += String(localized: ", on the CPU because the GPU failed (slower)") }
        case .progress(let value):
            stepFraction = value
        case .downloading:
            label = String(localized: "Downloading the model…")
        case .done:
            stepIndex = stepCount
            stepFraction = 0
            label = String(localized: "Done")
        case .stem, .failed:
            break
        }
    }
}

/// Turns the end of the worker's stderr into a message people can read:
/// no progress bars, no Python warnings, the last lines that name an error.
public enum WorkerFailure {
    public static func readable(_ tail: String) -> String {
        let bar = /\s*\d+%\|[^|]*\|\s*\d+\/\d+\s*\[[^\]]*\]/
        let noise = ["UserWarning", "warnings.warn", "resource_tracker", "leaked semaphore"]
        let lines = tail
            .replacing("\r", with: "\n")
            .split(separator: "\n")
            .map { String($0).replacing(bar, with: "").trimmingCharacters(in: .whitespaces) }
            .filter { line in !line.isEmpty && !noise.contains { line.contains($0) } }
        let keys = ["Error", "error", "assertion", "Exception", "Killed", "failed"]
        let useful = lines.filter { line in keys.contains { line.contains($0) } }
        let chosen = (useful.isEmpty ? lines : useful).suffix(3)
        return chosen.isEmpty ? String(localized: "The separation engine stopped without a message.") : chosen.joined(separator: "\n")
    }
}
