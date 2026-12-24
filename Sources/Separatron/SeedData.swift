import AVFoundation
import SwiftData
import SeparatronKit

/// Sample data for snapshots: APP_SEED=1 with APP_STORE in /tmp fills an empty
/// store with songs in every state (short and long titles, separated and not).
/// The songs have no audio files: they only show how the library looks.
/// On a copy of a real library (not empty), only the APP_SEED_* options apply:
/// `APP_SEED_SELECT="Fast Car"` and the others, for the README's screenshots.
@MainActor
enum SeedData {
    /// A made-up track that looks like its instrument in a waveform:
    /// 8 kHz mono noise shaped by an envelope per kind.
    static func writeSampleTrack(_ kind: StemKind, seconds: Double, to url: URL) {
        let rate = 8_000.0
        let frames = AVAudioFrameCount(seconds * rate)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
        buffer.frameLength = frames
        let samples = buffer.floatChannelData![0]
        var seed: UInt32 = 0x9E37_79B9 &+ UInt32(kind.sortIndex)
        func noise() -> Float {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return Float(seed >> 8) / Float(1 << 24) * 2 - 1
        }
        func pulse(_ t: Double, every period: Double, offset: Double = 0, decay: Double) -> Double {
            let phase = (t - offset).truncatingRemainder(dividingBy: period)
            return phase < 0 ? 0 : exp(-phase * decay)
        }
        for frame in 0..<Int(frames) {
            let t = Double(frame) / rate
            let section = Int(t / 24) % 4
            let envelope: Double = switch kind {
            case .kick: 0.9 * pulse(t, every: 0.5, decay: 18)
            case .snare: 0.7 * pulse(t, every: 1, offset: 0.5, decay: 14)
            case .toms: section == 3 ? 0.6 * pulse(t, every: 0.25, decay: 10) : 0
            case .hihat: 0.25 * pulse(t, every: 0.25, decay: 30)
            case .ride: section == 2 ? 0.3 * pulse(t, every: 0.5, decay: 4) : 0.02
            case .crash: 0.6 * pulse(t, every: 24, decay: 1.2)
            case .drums: 0.8 * max(pulse(t, every: 0.5, decay: 18), pulse(t, every: 0.25, decay: 30) * 0.3)
            case .vocals, .leadVocals: section == 1 ? 0.05 : 0.7 * max(0, sin(.pi * t / 4)) * (0.6 + 0.4 * sin(t * 3))
            case .backingVocals: section >= 2 ? 0.4 * max(0, sin(.pi * t / 8)) : 0
            case .bass: 0.5 + 0.15 * sin(t * 2)
            case .guitar: section == 0 ? 0.2 : 0.55 * (0.7 + 0.3 * sin(t * 0.7))
            case .acousticGuitar: 0.4 * pulse(t, every: 0.5, decay: 5)
            case .electricGuitar: section == 0 ? 0 : 0.5 * (0.7 + 0.3 * sin(t * 0.7))
            case .otherGuitar: 0.08 + 0.05 * sin(t * 0.3)
            case .piano: section == 1 ? 0.6 * pulse(t, every: 1.5, decay: 2) : 0.1 * pulse(t, every: 3, decay: 2)
            case .other, .instrumental: 0.15 + 0.1 * sin(t * 0.2)
            }
            samples[frame] = Float(envelope) * noise()
        }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatFLAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1]
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let file = try? AVAudioFile(forWriting: url, settings: settings) {
            try? file.write(from: buffer)
        }
    }

    /// A chord progression over the whole song, two seconds a chord, with a slash chord and a 7th.
    static func writeSampleChords(seconds: Double, to url: URL) {
        let progression = ["C:maj", "G:maj/3", "A:min", "F:maj", "C:maj", "G:7", "C:maj", "N"]
        let step = 2.0
        let spans = stride(from: 0.0, to: seconds, by: step).enumerated().map { index, start in
            ChordSpan(start: start, end: min(start + step, seconds), chord: progression[index % progression.count])
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? ChordRules.save(spans, to: url)
    }

    /// Made-up lyrics (not a real song's): verses of four lines, a word every
    /// 0.6 s, a line every 8 s, an instrumental break between verses.
    static func writeSampleLyrics(seconds: Double, to url: URL) {
        let verse = [
            "Morning light across the quiet harbor",
            "Boats are waiting for the tide to turn",
            "Every rope and every sail remembers",
            "All the roads we took and had to learn",
        ]
        var lines: [LyricLine] = []
        var start = 4.0
        while start + 32 < seconds {
            for text in verse {
                let words = text.split(separator: " ").enumerated().map { index, word in
                    LyricWord(text: String(word), start: start + Double(index) * 0.6, end: start + Double(index) * 0.6 + 0.5)
                }
                lines.append(LyricLine(start: start, end: words.last?.end ?? start, words: words))
                start += 8
            }
            start += 16
        }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? LyricsFile(source: .lrclib, language: "en", lines: lines).save(to: url)
    }

    static func insertIfRequested(into model: AppModel) {
        guard ProcessInfo.processInfo.environment["APP_SEED"] == "1" else { return }
        guard Store.isOverridden else {
            print("APP_SEED ignored: APP_STORE must be a file in /tmp")
            return
        }
        let context = model.container.mainContext
        // A copy of a real library (screenshots): its own songs, with the options below.
        guard ((try? context.fetchCount(FetchDescriptor<Song>())) ?? 0) == 0 else {
            applyOptions(to: model, context: context, seeded: false)
            return
        }
        let samples: [(title: String, artist: String, seconds: Double, preset: SeparationPreset?, state: SeparationState, daysAgo: Double)] = [
            ("Bohemian Rhapsody", "Queen", 355, .maximum, .separated, 0),
            ("Hotel California", "Eagles", 391, .standard, .separated, 1),
            ("A very long rehearsal take recorded at the studio on Tuesday night", "", 1_284, nil, .notSeparated, 2),
            ("Superstition", "Stevie Wonder", 266, .fast, .separating, 3),
            ("Take Five", "The Dave Brubeck Quartet", 324, .standard, .failed, 12),
            ("Clair de lune", "Claude Debussy", 300, nil, .notSeparated, 30),
        ]
        for (index, sample) in samples.enumerated() {
            let song = Song(title: sample.title)
            song.artist = sample.artist
            song.duration = sample.seconds
            song.sourceFileName = "\(sample.title).mp3"
            song.sourceExtension = "mp3"
            song.preset = sample.preset
            song.state = sample.state
            song.createdAt = Date.now.addingTimeInterval(-sample.daysAgo * 86_400 - Double(index) * 60)
            if sample.state == .failed { song.lastError = String(localized: "The model couldn’t be downloaded.") }
            context.insert(song)
            // Every song gets an original, so the player has something to load.
            song.sourceExtension = "flac"
            writeSampleTrack(.other, seconds: sample.seconds, to: song.folder.original(extension: "flac"))
            if sample.state == .separated, let preset = sample.preset {
                song.processingSeconds = preset == .maximum ? 312 : 104
                for kind in preset.finalStems {
                    let stem = Stem(kind: kind)
                    context.insert(stem)
                    stem.song = song
                    // A few mixer settings, to show tracks that are off.
                    if preset == .maximum && kind == .crash { stem.isMuted = true }
                    if preset == .maximum && kind == .guitar { stem.volume = 0.6; stem.pan = -0.5 }
                    if preset == .standard && (kind == .drums || kind == .other) { stem.isMuted = true }
                    writeSampleTrack(kind, seconds: sample.seconds, to: song.folder.stem(kind))
                }
                // APP_SEED_GUITARS=on splits the first song's guitar track, as the model leaves it.
                if index == 0, ProcessInfo.processInfo.environment["APP_SEED_GUITARS"] == "on" {
                    for part in GuitarSplit.parts { writeSampleTrack(part, seconds: sample.seconds, to: song.folder.stem(part)) }
                    let split = GuitarSplit(loudest: ["guitar": -18, "acousticGuitar": -24, "electricGuitar": -21, "otherGuitar": -26])
                    try? JSONEncoder().encode(split).write(to: song.folder.guitarSplit)
                    song.splitGuitar(into: split.shownParts)
                }
                writeSampleChords(seconds: sample.seconds, to: song.folder.chords)
                writeSampleLyrics(seconds: sample.seconds, to: song.folder.lyrics)
                // The kick plays every half second: 120 BPM, a bar every 2 s. The second song has
                // no beats yet, to show Find Tempo.
                if index == 0 {
                    let beats = stride(from: 0.0, to: sample.seconds, by: 0.5).map { $0 }
                    try? TempoRules.save(BeatsFile(beats: beats, downbeats: beats.filter { $0.truncatingRemainder(dividingBy: 2) == 0 }), to: song.folder.beats)
                }
            }
        }
        try? context.save()
        // A playlist with two songs, for the sidebar and its page.
        let fetched = (try? context.fetch(FetchDescriptor<Song>())) ?? []
        let practice = Playlist(name: String(localized: "Practice"))
        context.insert(practice)
        practice.songs = fetched.filter { ["Bohemian Rhapsody", "Take Five"].contains($0.title) }
        try? context.save()
        applyOptions(to: model, context: context, seeded: true)
    }

    /// The APP_SEED_* options: what the window shows.
    private static func applyOptions(to model: AppModel, context: ModelContext, seeded: Bool) {
        // APP_SEED_LYRICS=on shows the lyrics instead of the tracks.
        if ProcessInfo.processInfo.environment["APP_SEED_LYRICS"] == "on" { model.detailMode = .lyrics }
        // APP_SEED_GRID=on shows the chord grid.
        if ProcessInfo.processInfo.environment["APP_SEED_GRID"] == "on" { model.detailMode = .grid }
        // APP_SEED_CHORDS=on shows the chord lane.
        if ProcessInfo.processInfo.environment["APP_SEED_CHORDS"] == "on" { model.showsChords = true }
        // APP_SEED_DIAGRAMS=on shows the chord diagrams under the tracks.
        if ProcessInfo.processInfo.environment["APP_SEED_DIAGRAMS"] == "on" { model.showsChordDiagrams = true }
        // APP_SEED_DRUMS=open or folded shows the drum parts or folds them, whatever the Mac remembers.
        switch ProcessInfo.processInfo.environment["APP_SEED_DRUMS"] {
        case "open": model.drumsExpanded = true
        case "folded": model.drumsExpanded = false
        default: break
        }
        // APP_SEED_SELECT=<title> picks the song shown in the detail, to snapshot its state.
        // APP_SEED_SELECT=none chooses no song.
        let wanted = ProcessInfo.processInfo.environment["APP_SEED_SELECT"]
        if wanted == "none" { return }
        let songs = (try? context.fetch(FetchDescriptor<Song>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
        if let song = songs.first(where: { $0.title == wanted }) ?? songs.first {
            model.selection = song.id
            // A chosen track in the sample songs, to show its highlight.
            if seeded { model.selectedStem = song.orderedStems.dropFirst(2).first?.kind }
            // APP_SEED_CAPO=<fret> puts a capo on that song.
            if let fret = ProcessInfo.processInfo.environment["APP_SEED_CAPO"].flatMap(Int.init) { model.setCapo(fret, of: song) }
            // APP_SEED_KEY=<semitones> transposes that song.
            if let key = ProcessInfo.processInfo.environment["APP_SEED_KEY"].flatMap(Int.init) { model.setKey(key, of: song) }
            // APP_SEED_METRONOME=on turns the metronome on (APP_STORE runs don't keep it).
            if ProcessInfo.processInfo.environment["APP_SEED_METRONOME"] == "on" { model.player.metronomeOn = true }
            // APP_SEED_GRID_PDF=<file stem> writes the song's chord grid as a PDF in one and in two columns
            // (<stem>-1.pdf, <stem>-2.pdf), once its beats are read.
            if let stem = ProcessInfo.processInfo.environment["APP_SEED_GRID_PDF"] {
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    for columns in [1, 2] {
                        let document = ChordGridPDFDocument.make(title: song.title, artist: song.artist, grid: model.chordGrid(of: song),
                                                                 details: song.printedDetails, tempo: model.tempo(of: song),
                                                                 options: ChordGridPDFOptions(columns: columns))
                        try? document.data.write(to: URL(fileURLWithPath: "\(stem)-\(columns).pdf"))
                        print("SEED grid PDF \(columns) column(s): \(document.pages) page(s)")
                    }
                }
            }
            // APP_SEED_POSITION=<seconds> moves the playhead once the song is loaded.
            // APP_SEED_LOOP=<start>-<end> loops that part of it.
            let position = ProcessInfo.processInfo.environment["APP_SEED_POSITION"].flatMap(Double.init)
            let loop = ProcessInfo.processInfo.environment["APP_SEED_LOOP"]?.split(separator: "-").compactMap { Double($0) }
            if position != nil || loop?.count == 2 {
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    if let loop, loop.count == 2 {
                        model.player.loopRegion = LoopRegion(from: loop[0], to: loop[1], duration: model.player.duration)
                        model.player.isLooping = true
                    }
                    if let position { model.player.seek(to: position) }
                }
            }
        }
    }
}
