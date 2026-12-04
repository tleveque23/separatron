import Foundation
import SwiftData
import SeparatronKit

/// Separates songs one at a time (the GPU is shared), in the order asked.
@Observable
final class SeparationQueue {
    enum Failure: LocalizedError {
        case worker(String)

        var errorDescription: String? {
            switch self {
            case .worker(let detail): detail.isEmpty ? String(localized: "The separation stopped without a message.") : detail
            }
        }
    }

    let engine: EngineRuntime
    private let container: ModelContainer
    private(set) var current: PersistentIdentifier?
    private(set) var waiting: [PersistentIdentifier] = []
    private(set) var progress = SeparationProgress()
    private var task: Task<Void, Never>?

    init(container: ModelContainer, engine: EngineRuntime) {
        self.container = container
        self.engine = engine
    }

    private var context: ModelContext { container.mainContext }

    func isBusy(with song: Song) -> Bool {
        current == song.id || waiting.contains(song.id)
    }

    /// Queues a song. The old tracks stay until the new ones are ready.
    func separate(_ song: Song, preset: SeparationPreset) {
        guard !isBusy(with: song) else { return }
        song.preset = preset
        song.state = .queued
        song.lastError = nil
        try? context.save()
        waiting.append(song.id)
        startNext()
    }

    /// Stops a running separation or takes a song out of the queue.
    func cancel(_ song: Song) {
        if current == song.id {
            task?.cancel()
        } else if let index = waiting.firstIndex(of: song.id) {
            waiting.remove(at: index)
            song.state = song.stems.isEmpty ? .notSeparated : .separated
            try? context.save()
        }
    }

    /// Songs left queued or running by a quit or a crash go back to their last state.
    func resetInterrupted() {
        let songs = (try? context.fetch(FetchDescriptor<Song>())) ?? []
        for song in songs where song.state == .queued || song.state == .separating {
            song.state = song.stems.isEmpty ? .notSeparated : .separated
        }
        try? context.save()
    }

    private func startNext() {
        guard current == nil, !waiting.isEmpty else { return }
        let id = waiting.removeFirst()
        guard let song = context.registeredModel(for: id) as Song?, !song.isDeleted, let preset = song.preset else {
            startNext()
            return
        }
        current = id
        progress = SeparationProgress()
        task = Task {
            await run(song, preset: preset)
            current = nil
            task = nil
            startNext()
        }
    }

    private func run(_ song: Song, preset: SeparationPreset) async {
        song.state = .separating
        try? context.save()
        do {
            if engine.status != .ready {
                progress.label = String(localized: "Preparing the separation engine…")
                try await engine.ensureReady()
            }
            let folder = song.folder
            let job = WorkerJob(input: folder.original(extension: song.sourceExtension), folder: folder, modelDir: EngineRuntime.models, preset: preset)
            var made: [StemKind] = []
            var seconds = 0.0
            var message: String?
            let result = try await engine.runWorker(job) { event in
                progress.apply(event, preset: preset)
                switch event {
                case .stem(let kind, _): made.append(kind)
                case .done(let value): seconds = value
                case .failed(let text): message = text
                default: break
                }
            }
            try Task.checkCancellation()
            guard isAlive(song) else { return }
            guard result.status == 0, message == nil, Set(made) == Set(preset.finalStems) else {
                throw Failure.worker(message ?? WorkerFailure.readable(result.errorTail))
            }
            replaceStems(of: song, with: made)
            song.processingSeconds = seconds
            song.state = .separated
        } catch is CancellationError {
            guard isAlive(song) else { return }
            song.state = song.stems.isEmpty ? .notSeparated : .separated
        } catch {
            guard isAlive(song) else { return }
            song.state = .failed
            song.lastError = error.localizedDescription
        }
        try? context.save()
    }

    /// False once the song was deleted while it was being separated.
    private func isAlive(_ song: Song) -> Bool {
        !song.isDeleted && song.modelContext != nil
    }

    /// New Stem records for the new tracks, and no files left from an older preset.
    private func replaceStems(of song: Song, with kinds: [StemKind]) {
        for stem in song.stems { context.delete(stem) }
        for kind in kinds.sorted(by: { $0.sortIndex < $1.sortIndex }) {
            let stem = Stem(kind: kind)
            context.insert(stem)
            stem.song = song
        }
        let keep = Set(kinds.map(\.fileName))
        let folder = song.folder.stems
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for file in files where !keep.contains(file) {
            try? FileManager.default.removeItem(at: folder.appending(path: file))
        }
    }
}
