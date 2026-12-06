import Foundation
import SwiftData
import SeparatronKit

/// Separates songs one at a time (the GPU is shared), in the order asked,
/// then finds chords and lyrics, one job at a time too.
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
    /// What is found in a separated song after the separation.
    enum Analysis: Sendable, Equatable {
        /// `realign`: corrected lyrics lined up with the vocals again.
        case chords, lyrics, realign
    }

    private struct AnalysisJob: Equatable {
        let kind: Analysis
        let id: PersistentIdentifier
    }

    /// The analysis running and the ones waiting, after every separation.
    private var analysisCurrent: AnalysisJob?
    private var analysisWaiting: [AnalysisJob] = []
    private var analysisTask: Task<Void, Never>?
    /// Why finding the chords or the lyrics failed, per song, until it is tried again.
    private(set) var chordErrors: [PersistentIdentifier: String] = [:]
    private(set) var lyricsErrors: [PersistentIdentifier: String] = [:]
    /// Go up each time a chords or lyrics file is written, so the views read it again.
    private(set) var chordsVersion = 0
    private(set) var lyricsVersion = 0
    /// Corrected lyrics waiting to be aligned, per song.
    private var pendingEdits: [PersistentIdentifier: LyricsDraft] = [:]
    /// Why saving corrected lyrics failed, with the draft to edit again.
    private(set) var editErrors: [PersistentIdentifier: String] = [:]
    private(set) var failedEdits: [PersistentIdentifier: LyricsDraft] = [:]
    /// What the lyrics job is doing now, for its progress.
    private(set) var lyricsStage = ""
    /// True when chords are found after each separation (the Show Chords option).
    @ObservationIgnored var findsChordsAfterSeparating: () -> Bool = { false }
    /// True when lyrics may be looked up on LRCLIB (Settings > General).
    @ObservationIgnored var searchesLyricsOnline: () -> Bool = { true }

    init(container: ModelContainer, engine: EngineRuntime) {
        self.container = container
        self.engine = engine
    }

    private var context: ModelContext { container.mainContext }

    func isBusy(with song: Song) -> Bool {
        current == song.id || waiting.contains(song.id)
    }

    /// True while the chords of the song are waiting or being found.
    func isFindingChords(_ song: Song) -> Bool { isAnalyzing(song, .chords) }

    /// True while the lyrics of the song are waiting or being found.
    func isFindingLyrics(_ song: Song) -> Bool { isAnalyzing(song, .lyrics) }

    /// True while corrected lyrics of the song wait or are aligned.
    func isRealigning(_ song: Song) -> Bool { isAnalyzing(song, .realign) }

    /// True when the lyrics or chords can be edited: both are not being found or saved.
    func canEdit(_ song: Song) -> Bool {
        song.state == .separated && !isBusy(with: song) && !isFindingLyrics(song) && !isFindingChords(song) && !isRealigning(song)
            && FileManager.default.fileExists(atPath: song.folder.lyrics.path)
    }

    /// True when the lyrics or chords were edited: Revert to Original puts them back.
    func hasOriginal(_ song: Song) -> Bool {
        FileManager.default.fileExists(atPath: song.folder.lyricsOriginal.path)
    }

    /// Saves an edit. Chords alone are written now; a corrected text is first
    /// lined up with the vocals again, after the jobs waiting.
    func saveEdit(_ draft: LyricsDraft, of song: Song) {
        var draft = draft
        draft.removeEmptyLines()
        editErrors[song.id] = nil
        failedEdits[song.id] = nil
        if draft.isTextChanged {
            pendingEdits[song.id] = draft
            analysisWaiting.append(AnalysisJob(kind: .realign, id: song.id))
            startNext()
        } else {
            let lines = LyricsFile.load(from: song.folder.lyrics)?.lines ?? []
            write(draft, lyrics: nil, timed: lines, of: song)
        }
    }

    func forgetFailedEdit(_ song: Song) {
        failedEdits[song.id] = nil
        editErrors[song.id] = nil
    }

    /// Puts back the lyrics and chords as they were found, before any edit.
    func revertToOriginal(_ song: Song) {
        let folder = song.folder
        let files = FileManager.default
        guard files.fileExists(atPath: folder.lyricsOriginal.path) else { return }
        try? files.removeItem(at: folder.lyrics)
        try? files.moveItem(at: folder.lyricsOriginal, to: folder.lyrics)
        try? files.removeItem(at: folder.chords)
        // No copy: the song had no chords before the first edit.
        if files.fileExists(atPath: folder.chordsOriginal.path) { try? files.moveItem(at: folder.chordsOriginal, to: folder.chords) }
        editErrors[song.id] = nil
        failedEdits[song.id] = nil
        lyricsVersion += 1
        chordsVersion += 1
    }

    /// Writes an edit: a copy of the files as found first (once), then the
    /// corrected lyrics and the chords at their new times.
    private func write(_ draft: LyricsDraft, lyrics: LyricsFile?, timed: [LyricLine], of song: Song) {
        let folder = song.folder
        let files = FileManager.default
        if !files.fileExists(atPath: folder.lyricsOriginal.path) {
            try? files.copyItem(at: folder.lyrics, to: folder.lyricsOriginal)
            if files.fileExists(atPath: folder.chords.path) { try? files.copyItem(at: folder.chords, to: folder.chordsOriginal) }
        }
        if let lyrics { try? lyrics.save(to: folder.lyrics) }
        try? ChordRules.save(LyricsEdit.chords(draft, timed: timed), to: folder.chords)
        lyricsVersion += 1
        chordsVersion += 1
    }

    /// After finding the chords or lyrics again, what was found is the new original.
    private func keepAsOriginal(_ file: URL, copy: URL, of song: Song) {
        guard hasOriginal(song) else { return }
        try? FileManager.default.removeItem(at: copy)
        try? FileManager.default.copyItem(at: file, to: copy)
    }

    /// True when this analysis of the song is the one running now.
    func isRunning(_ kind: Analysis, for song: Song) -> Bool {
        analysisCurrent == AnalysisJob(kind: kind, id: song.id)
    }

    private func isAnalyzing(_ song: Song, _ kind: Analysis) -> Bool {
        let job = AnalysisJob(kind: kind, id: song.id)
        return analysisCurrent == job || analysisWaiting.contains(job)
    }

    /// Finds the chords of a separated song again, after the separations waiting.
    func findChords(_ song: Song) {
        guard song.state == .separated, !isBusy(with: song), !isFindingChords(song) else { return }
        chordErrors[song.id] = nil
        analysisWaiting.append(AnalysisJob(kind: .chords, id: song.id))
        startNext()
    }

    /// Finds the lyrics of a separated song (again), after the separations waiting.
    func findLyrics(_ song: Song) {
        guard song.state == .separated, !isBusy(with: song), !isFindingLyrics(song) else { return }
        lyricsErrors[song.id] = nil
        analysisWaiting.append(AnalysisJob(kind: .lyrics, id: song.id))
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
        if analysisCurrent?.id == song.id { analysisTask?.cancel() }
        analysisWaiting.removeAll { $0.id == song.id }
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
        guard current == nil, analysisCurrent == nil else { return }
        guard !waiting.isEmpty else {
            startNextAnalysis()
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
            // New tracks, new chords and lyrics.
            for file in [song.folder.chords, song.folder.lyrics, song.folder.chordsOriginal, song.folder.lyricsOriginal] {
                try? FileManager.default.removeItem(at: file)
            }
            chordErrors[song.id] = nil
            lyricsErrors[song.id] = nil
            chordsVersion += 1
            lyricsVersion += 1
            if findsChordsAfterSeparating() { analysisWaiting.append(AnalysisJob(kind: .chords, id: song.id)) }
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

    private func startNextAnalysis() {
        guard !analysisWaiting.isEmpty else { return }
        let job = analysisWaiting.removeFirst()
        guard let song = context.registeredModel(for: job.id) as Song?, isAlive(song), song.state == .separated else {
            startNext()
            return
        }
        analysisCurrent = job
        analysisTask = Task {
            switch job.kind {
            case .chords: await findChordsNow(song)
            case .lyrics: await findLyricsNow(song)
            case .realign: await realignNow(song)
            }
            analysisCurrent = nil
            analysisTask = nil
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
            keepAsOriginal(folder.chords, copy: folder.chordsOriginal, of: song)
        } catch is CancellationError {
        } catch {
            chordErrors[id] = error.localizedDescription
        }
        chordsVersion += 1
    }

    /// Looks the lyrics up on LRCLIB and times each word on the vocals; without
    /// them, hears the words in the vocals (stable-ts and Whisper, on the CPU).
    private func findLyricsNow(_ song: Song) async {
        let id = song.id
        do {
            let folder = song.folder
            let voice = try vocals(of: song)
            var text: String?
            if searchesLyricsOnline() {
                lyricsStage = String(localized: "Looking for the lyrics online…")
                text = await LyricsSearch.find(title: song.title, artist: song.artist, duration: song.duration)
            }
            if engine.status != .ready {
                lyricsStage = String(localized: "Preparing the engine…")
                try await engine.ensureReady()
            }
            lyricsStage = text == nil ? String(localized: "Listening to the vocals…") : String(localized: "Lining the lyrics up with the vocals…")
            var message: String?
            let job = LyricsJob(vocals: folder.stem(voice), text: text, modelDir: EngineRuntime.models, output: folder.lyrics)
            let result = try await engine.runLyrics(job) { event in
                switch event {
                case .failed(let text): message = text
                case .downloading: lyricsStage = String(localized: "Downloading the lyrics model (1.5 GB, once)…")
                case .step(_, _, let model, _):
                    lyricsStage = model == "align" ? String(localized: "Lining the lyrics up with the vocals…") : String(localized: "Listening to the vocals…")
                default: break
                }
            }
            try Task.checkCancellation()
            guard result.status == 0, message == nil, FileManager.default.fileExists(atPath: folder.lyrics.path) else {
                throw Failure.worker(message ?? WorkerFailure.readable(result.errorTail))
            }
            keepAsOriginal(folder.lyrics, copy: folder.lyricsOriginal, of: song)
        } catch is CancellationError {
        } catch {
            lyricsErrors[id] = error.localizedDescription
        }
        lyricsStage = ""
        lyricsVersion += 1
    }

    /// The vocals the lyrics are found in: the lead vocals when there are some.
    private func vocals(of song: Song) throws -> StemKind {
        let kinds = song.orderedStems.compactMap(\.kind)
        guard let voice = [StemKind.leadVocals, .vocals].first(where: kinds.contains) else {
            throw Failure.worker(String(localized: "This song has no vocals track."))
        }
        return voice
    }

    /// Lines corrected lyrics up with the vocals (stable-ts), then writes them
    /// and the chords. On failure nothing changes and the draft is kept.
    private func realignNow(_ song: Song) async {
        let id = song.id
        guard let draft = pendingEdits.removeValue(forKey: id) else { return }
        let folder = song.folder
        do {
            let voice = try vocals(of: song)
            if engine.status != .ready {
                lyricsStage = String(localized: "Preparing the engine…")
                try await engine.ensureReady()
            }
            lyricsStage = String(localized: "Lining the corrected lyrics up with the vocals…")
            try? FileManager.default.removeItem(at: folder.lyricsEdit)
            var message: String?
            let job = LyricsJob(vocals: folder.stem(voice), text: draft.text, modelDir: EngineRuntime.models, output: folder.lyricsEdit, alignOnly: true)
            let result = try await engine.runLyrics(job) { event in
                switch event {
                case .failed(let text): message = text
                case .downloading: lyricsStage = String(localized: "Downloading the lyrics model (1.5 GB, once)…")
                default: break
                }
            }
            try Task.checkCancellation()
            guard result.status == 0, message == nil, let lyrics = LyricsFile.load(from: folder.lyricsEdit), !lyrics.lines.isEmpty else {
                throw Failure.worker(message ?? WorkerFailure.readable(result.errorTail))
            }
            write(draft, lyrics: lyrics, timed: lyrics.lines, of: song)
        } catch is CancellationError {
            failedEdits[id] = draft
        } catch {
            let message = error.localizedDescription
            editErrors[id] = message.contains("corrected lyrics") ? String(localized: "The corrected lyrics can’t be lined up with the vocals.") : message
            failedEdits[id] = draft
        }
        try? FileManager.default.removeItem(at: folder.lyricsEdit)
        lyricsStage = ""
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
