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
        case tempo, chords, lyrics
        /// The guitar track split into acoustic and electric, when the person asks.
        case guitars
    }

    /// What splitting a song's guitars ended with, when it isn't a split.
    enum GuitarNews: Equatable {
        /// One sort of guitar only: the guitar track stays.
        case single(StemKind?)
        case failed(String)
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
    private(set) var tempoErrors: [PersistentIdentifier: String] = [:]
    /// Goes up each time a song's beats are written, so the views read them again.
    private(set) var tempoVersion = 0
    /// Go up each time a chords or lyrics file is written, so the views read it again.
    private(set) var chordsVersion = 0
    private(set) var lyricsVersion = 0
    /// Told once, when the song is on screen (`takeGuitarNews`).
    private(set) var guitarNews: [PersistentIdentifier: GuitarNews] = [:]
    /// What the split of the guitars is doing now, empty while the model runs.
    private(set) var guitarStage = ""
    /// What the lyrics job is doing now, for its progress.
    private(set) var lyricsStage = ""
    /// How far the chords or lyrics job that runs is in its step, 0...1; nil until it says.
    private(set) var analysisProgress: Double?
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

    /// True while the tempo of the song is waiting or being found.
    func isFindingTempo(_ song: Song) -> Bool { isAnalyzing(song, .tempo) }

    /// True while the lyrics of the song are waiting or being found.
    func isFindingLyrics(_ song: Song) -> Bool { isAnalyzing(song, .lyrics) }

    /// True while the song's guitar track is waiting or being split.
    func isSplittingGuitars(_ song: Song) -> Bool { isAnalyzing(song, .guitars) }

    /// True when the lyrics or chords can be edited: both are not being found or saved.
    func canEdit(_ song: Song) -> Bool {
        song.state == .separated && !isBusy(with: song) && !isFindingLyrics(song) && !isFindingChords(song)
            && FileManager.default.fileExists(atPath: song.folder.lyrics.path)
    }

    /// True when the words or the chords were edited: Revert to Original puts them back.
    func hasOriginal(_ song: Song, _ part: LyricsPart? = nil) -> Bool {
        let files = FileManager.default
        let words = files.fileExists(atPath: song.folder.lyricsOriginal.path)
        // Positions chosen for the guitar diagrams count as an edit of the chords.
        let chords = files.fileExists(atPath: song.folder.chordsOriginal.path) || files.fileExists(atPath: song.folder.guitar.path)
        switch part {
        case .words: return words
        case .chords: return chords
        case nil: return words || chords
        }
    }

    /// Saves an edit now, without hearing the vocals again: the words keep
    /// their times (`LyricsEdit.timed`), the chords stay where they are shown
    /// (`LyricsEdit.chords`). A copy of each file as found is kept first, once.
    func saveEdit(_ draft: LyricsDraft, of song: Song) {
        var draft = draft
        draft.tidyBlankLines()
        let folder = song.folder
        let files = FileManager.default
        if draft.isTextChanged, let found = LyricsFile.load(from: folder.lyrics) {
            if !files.fileExists(atPath: folder.lyricsOriginal.path) { try? files.copyItem(at: folder.lyrics, to: folder.lyricsOriginal) }
            try? LyricsFile(source: .edited, language: found.language, lines: draft.timed).save(to: folder.lyrics)
            lyricsVersion += 1
        }
        let chords = LyricsEdit.chords(draft)
        if chords != draft.original {
            saveEditedChords(chords, in: folder)
            chordsVersion += 1
        }
    }

    /// Saves the chords edited, after a copy of the file as found, once.
    private func saveEditedChords(_ chords: [ChordSpan], in folder: SongFolder) {
        let files = FileManager.default
        if !files.fileExists(atPath: folder.chordsOriginal.path) {
            // No chords before: an empty copy, so Revert takes the chords out.
            if files.fileExists(atPath: folder.chords.path) {
                try? files.copyItem(at: folder.chords, to: folder.chordsOriginal)
            } else {
                try? ChordRules.save([], to: folder.chordsOriginal)
            }
        }
        try? ChordRules.save(chords, to: folder.chords)
    }

    /// Saves a chord changed from its diagram: the song's chords, when they changed, and the
    /// position chosen for it (`SongFolder.guitar`).
    func saveChordChange(_ spans: [ChordSpan]?, position: ChordPosition?, of song: Song) {
        let folder = song.folder
        var changed = false
        if let spans, ChordRules.load(from: folder.chords) != spans {
            saveEditedChords(spans, in: folder)
            changed = true
        }
        if let position {
            var guitar = SongGuitarChords.load(from: folder.guitar)
            guitar.choose(position.chord, position.shape)
            try? guitar.save(to: folder.guitar)
            changed = true
        }
        if changed { chordsVersion += 1 }
    }

    /// Puts back the words, the chords, or both, as they were found before any edit.
    func revert(_ parts: [LyricsPart], of song: Song) {
        let folder = song.folder
        let files = FileManager.default
        if parts.contains(.words), files.fileExists(atPath: folder.lyricsOriginal.path) {
            if files.fileExists(atPath: folder.lyrics.path) {
                _ = try? files.replaceItemAt(folder.lyrics, withItemAt: folder.lyricsOriginal)
            } else {
                try? files.moveItem(at: folder.lyricsOriginal, to: folder.lyrics)
            }
            lyricsVersion += 1
        }
        if parts.contains(.chords), files.fileExists(atPath: folder.guitar.path) {
            try? files.removeItem(at: folder.guitar)
            chordsVersion += 1
        }
        if parts.contains(.chords), files.fileExists(atPath: folder.chordsOriginal.path) {
            if ChordRules.load(from: folder.chordsOriginal)?.isEmpty == false {
                if files.fileExists(atPath: folder.chords.path) {
                    _ = try? files.replaceItemAt(folder.chords, withItemAt: folder.chordsOriginal)
                } else {
                    try? files.moveItem(at: folder.chordsOriginal, to: folder.chords)
                }
            } else {
                try? files.removeItem(at: folder.chords)
                try? files.removeItem(at: folder.chordsOriginal)
            }
            chordsVersion += 1
        }
    }

    /// After finding the chords or lyrics again, what was found is the original.
    private func forgetOriginal(_ copy: URL) {
        try? FileManager.default.removeItem(at: copy)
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

    /// Finds the tempo and the beats of a separated song (again), after the separations waiting.
    func findTempo(_ song: Song) {
        guard song.state == .separated, !isBusy(with: song), !isFindingTempo(song) else { return }
        tempoErrors[song.id] = nil
        analysisWaiting.append(AnalysisJob(kind: .tempo, id: song.id))
        startNext()
    }

    /// Finds the lyrics of a separated song (again), after the separations waiting.
    func findLyrics(_ song: Song) {
        guard song.state == .separated, !isBusy(with: song), !isFindingLyrics(song) else { return }
        lyricsErrors[song.id] = nil
        analysisWaiting.append(AnalysisJob(kind: .lyrics, id: song.id))
        startNext()
    }

    /// Splits the guitar track into acoustic and electric, after the separations waiting.
    func splitGuitars(_ song: Song) {
        guard song.state == .separated, !isBusy(with: song), !isSplittingGuitars(song),
              song.stems.contains(where: { $0.kind == .guitar }) else { return }
        guitarNews[song.id] = nil
        analysisWaiting.append(AnalysisJob(kind: .guitars, id: song.id))
        startNext()
    }

    /// Stops splitting the song's guitars, and nothing else of the song.
    func cancelGuitars(_ song: Song) {
        let job = AnalysisJob(kind: .guitars, id: song.id)
        if analysisCurrent == job { analysisTask?.cancel() }
        analysisWaiting.removeAll { $0 == job }
    }

    func takeGuitarNews(of song: Song) -> GuitarNews? { guitarNews.removeValue(forKey: song.id) }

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
            for file in [song.folder.chords, song.folder.lyrics, song.folder.chordsOriginal, song.folder.lyricsOriginal,
                         song.folder.guitarSplit] {
                try? FileManager.default.removeItem(at: file)
            }
            chordErrors[song.id] = nil
            lyricsErrors[song.id] = nil
            guitarNews[song.id] = nil
            chordsVersion += 1
            lyricsVersion += 1
            // The tempo first: it takes seconds, and the metronome needs it.
            tempoErrors[song.id] = nil
            if !FileManager.default.fileExists(atPath: song.folder.beats.path) {
                analysisWaiting.append(AnalysisJob(kind: .tempo, id: song.id))
            }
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
        analysisProgress = nil
        analysisTask = Task {
            switch job.kind {
            case .tempo: await findTempoNow(song)
            case .chords: await findChordsNow(song)
            case .lyrics: await findLyricsNow(song)
            case .guitars: await splitGuitarsNow(song)
            }
            analysisCurrent = nil
            analysisProgress = nil
            analysisTask = nil
            startNext()
        }
    }

    /// Finds every beat of the song in its own file (Beat This!, on the CPU).
    private func findTempoNow(_ song: Song) async {
        let id = song.id
        do {
            if engine.status != .ready { try await engine.ensureReady() }
            let folder = song.folder
            var message: String?
            let job = TempoJob(input: folder.original(extension: song.sourceExtension), modelDir: EngineRuntime.models, output: folder.beats)
            let result = try await engine.runTempo(job) { event in
                switch event {
                case .failed(let text): message = text
                case .progress(let fraction): analysisProgress = fraction
                default: break
                }
            }
            try Task.checkCancellation()
            guard result.status == 0, message == nil, FileManager.default.fileExists(atPath: folder.beats.path) else {
                throw Failure.worker(message ?? WorkerFailure.readable(result.errorTail))
            }
        } catch is CancellationError {
            return
        } catch {
            tempoErrors[id] = error.localizedDescription
        }
        tempoVersion += 1
    }

    /// Splits the guitar track into acoustic, electric, and remainder, beside it in the song's tracks.
    private func splitGuitarsNow(_ song: Song) async {
        let id = song.id
        guitarStage = ""
        do {
            if engine.status != .ready {
                guitarStage = String(localized: "Preparing the separation engine…")
                try await engine.ensureReady()
                guitarStage = ""
            }
            let folder = song.folder
            // The levels are written last: an older file would make a failed split look done.
            try? FileManager.default.removeItem(at: folder.guitarSplit)
            var message: String?
            let job = WorkerJob(splittingGuitarsIn: folder, modelDir: EngineRuntime.models)
            let result = try await engine.runWorker(job) { event in
                switch event {
                case .failed(let text): message = text
                case .downloading: guitarStage = String(localized: "Downloading the model…")
                case .step(_, _, _, let onCPU):
                    guitarStage = onCPU ? String(localized: "On the processor (slower)…") : ""
                    analysisProgress = nil
                case .progress(let fraction): analysisProgress = fraction
                default: break
                }
            }
            try Task.checkCancellation()
            guard isAlive(song) else { return }
            guard result.status == 0, message == nil, let split = GuitarSplit.saved(in: folder) else {
                throw Failure.worker(message ?? WorkerFailure.readable(result.errorTail))
            }
            switch split.result {
            case .split(let parts):
                song.splitGuitar(into: parts)
                try? context.save()
            case .single(let kind):
                guitarNews[id] = .single(kind)
            }
        } catch is CancellationError {
        } catch {
            guitarNews[id] = .failed(error.localizedDescription)
        }
        guitarStage = ""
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
                switch event {
                case .failed(let text): message = text
                case .progress(let fraction): analysisProgress = fraction
                default: break
                }
            }
            try Task.checkCancellation()
            guard result.status == 0, message == nil, FileManager.default.fileExists(atPath: folder.chords.path) else {
                throw Failure.worker(message ?? WorkerFailure.readable(result.errorTail))
            }
            forgetOriginal(folder.chordsOriginal)
        } catch is CancellationError {
            return
        } catch {
            chordErrors[id] = error.localizedDescription
        }
        chordsVersion += 1
    }

    /// Looks the lyrics up on LRCLIB and times each word on the vocals; without
    /// them, hears the words in the vocals (stable-ts and Whisper, on the Mac's GPU).
    private func findLyricsNow(_ song: Song) async {
        let id = song.id
        do {
            let folder = song.folder
            let voice = try vocals(of: song)
            var found: LRCLib.Found?
            if searchesLyricsOnline() {
                lyricsStage = String(localized: "Looking for the lyrics online…")
                found = await LyricsSearch.find(title: song.title, artist: song.artist, duration: song.duration)
            }
            let text = found?.text
            if engine.status != .ready {
                lyricsStage = String(localized: "Preparing the engine…")
                try await engine.ensureReady()
            }
            lyricsStage = text == nil ? String(localized: "Listening to the vocals…") : String(localized: "Lining the lyrics up with the vocals…")
            var message: String?
            let job = LyricsJob(vocals: folder.stem(voice), text: text.map(LRCLib.sungText), lineTimes: found?.lineTimes, modelDir: EngineRuntime.models, output: folder.lyrics)
            let result = try await engine.runLyrics(job) { event in
                switch event {
                case .failed(let text): message = text
                case .downloading: lyricsStage = String(localized: "Downloading the lyrics model (1.5 GB, once)…")
                case .progress(let fraction): analysisProgress = fraction
                case .step(_, _, let model, _):
                    analysisProgress = 0
                    lyricsStage = model == "align" ? String(localized: "Lining the lyrics up with the vocals…") : String(localized: "Listening to the vocals…")
                default: break
                }
            }
            try Task.checkCancellation()
            guard result.status == 0, message == nil, FileManager.default.fileExists(atPath: folder.lyrics.path) else {
                throw Failure.worker(message ?? WorkerFailure.readable(result.errorTail))
            }
            // The stanzas of the text found online become paragraphs.
            if let text, var found = LyricsFile.load(from: folder.lyrics), found.source == .lrclib {
                found.lines = LyricsLayout.paragraphs(from: text, in: found.lines)
                try? found.save(to: folder.lyrics)
            }
            forgetOriginal(folder.lyricsOriginal)
        } catch is CancellationError {
            lyricsStage = ""
            return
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
