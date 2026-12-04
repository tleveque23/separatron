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
}

/// One line the worker prints on stdout.
public enum WorkerEvent: Equatable, Sendable {
    /// A step starts. `index` counts from 0.
    case step(index: Int, count: Int, model: String)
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
    }

    /// Parses one stdout line. Returns nil for anything that is not an event.
    public init?(line: String) {
        guard line.hasPrefix("{"), let data = line.data(using: .utf8),
              let raw = try? JSONDecoder().decode(Line.self, from: data) else { return nil }
        switch raw.event {
        case "step":
            guard let index = raw.index, let count = raw.count else { return nil }
            self = .step(index: index, count: count, model: raw.model ?? "")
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
            self = .failed(message: raw.message ?? "Erreur inconnue")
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
    public var label = "Préparation…"

    public init() {}

    /// 0...1 over all steps.
    public var fraction: Double {
        guard stepCount > 0 else { return 0 }
        return min(1, (Double(stepIndex) + stepFraction) / Double(stepCount))
    }

    public mutating func apply(_ event: WorkerEvent, preset: SeparationPreset) {
        switch event {
        case .step(let index, let count, _):
            stepIndex = index
            stepCount = count
            stepFraction = 0
            let steps = preset.steps
            label = index < steps.count ? "Étape \(index + 1) sur \(count) : \(steps[index].label)" : "Étape \(index + 1) sur \(count)"
        case .progress(let value):
            stepFraction = value
        case .downloading:
            label = "Téléchargement du modèle…"
        case .done:
            stepIndex = stepCount
            stepFraction = 0
            label = "Terminé"
        case .stem, .failed:
            break
        }
    }
}
