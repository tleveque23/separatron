import Foundation
import SwiftData
import SeparatronKit

/// Separates songs one at a time (the GPU is shared), in the order asked,
/// then finds chords, one song at a time too.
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
    /// The song whose chords are being found, and the songs waiting for it.
    private(set) var chordsCurrent: PersistentIdentifier?
    private(set) var chordsWaiting: [PersistentIdentifier] = []
    /// Why finding the chords failed, per song, until it is tried again.
    private(set) var chordErrors: [PersistentIdentifier: String] = [:]
    /// Goes up each time a chords file is written, so the chord lane reads it again.
    private(set) var chordsVersion = 0
    /// True when chords are found after each separation (the Show Chords option).
    @ObservationIgnored var findsChordsAfterSeparating: () -> Bool = { false }

    init(container: ModelContainer, engine: EngineRuntime) {
        self.container = container
        self.engine = engine
    }

    private var context: ModelContext { container.mainContext }

    func isBusy(with song: Song) -> Bool {
        current == song.id || waiting.contains(song.id)
    }

    /// True while the chords of the song are waiting or being found.
    func isFindingChords(_ song: Song) -> Bool {
        chordsCurrent == song.id || chordsWaiting.contains(song.id)
    }

    /// Finds the chords of a separated song again, after the separations waiting.
    func findChords(_ song: Song) {
        guard song.state == .separated, !isBusy(with: song), !isFindingChords(song) else { return }
        chordErrors[song.id] = nil
        chordsWaiting.append(song.id)
        startNext()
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
        if chordsCurrent == song.id {
            chordsTask?.cancel()
        } else if let index = chordsWaiting.firstIndex(of: song.id) {
            chordsWaiting.remove(at: index)
        }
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

    private var chordsTask: Task<Void, Never>?

    private func startNext() {
        guard current == nil, chordsCurrent == nil else { return }
        guard !waiting.isEmpty else {
            startNextChords()
            return
        }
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
            // New tracks, new chords.
            try? FileManager.default.removeItem(at: song.folder.chords)
            chordErrors[song.id] = nil
            chordsVersion += 1
            if findsChordsAfterSeparating() { chordsWaiting.append(song.id) }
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

    private func startNextChords() {
        guard !chordsWaiting.isEmpty else { return }
        let id = chordsWaiting.removeFirst()
        guard let song = context.registeredModel(for: id) as Song?, isAlive(song), song.state == .separated else {
            startNext()
            return
        }
        chordsCurrent = id
        chordsTask = Task {
            await findChordsNow(song)
            chordsCurrent = nil
            chordsTask = nil
            startNext()
        }
    }

    /// Mixes every track but vocals and drums and finds its chords (lv-chordia, on the CPU).
    private func findChordsNow(_ song: Song) async {
        let id = song.id
        do {
            if engine.status != .ready { try await engine.ensureReady() }
            let folder = song.folder
            let kinds = ChordRules.harmonicKinds(song.orderedStems.compactMap(\.kind))
            let inputs = kinds.isEmpty ? [folder.original(extension: song.sourceExtension)] : kinds.map(folder.stem)
            var message: String?
            let result = try await engine.runChords(ChordJob(inputs: inputs, output: folder.chords)) { event in
                if case .failed(let text) = event { message = text }
            }
            try Task.checkCancellation()
            guard result.status == 0, message == nil, FileManager.default.fileExists(atPath: folder.chords.path) else {
                throw Failure.worker(message ?? WorkerFailure.readable(result.errorTail))
            }
        } catch is CancellationError {
        } catch {
            chordErrors[id] = error.localizedDescription
        }
        chordsVersion += 1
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
