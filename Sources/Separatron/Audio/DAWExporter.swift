import AVFoundation
import SQLite3
import SeparatronKit

/// Writes a song's tracks as a project for another audio app: an Audacity project (one SQLite file)
/// or a SoundCraft session (a folder with its audio). The documents come from the Kit's
/// `DAWProject`. The Rust app's `daw_export.rs` does the same.
nonisolated enum DAWExporter {
    enum Failure: LocalizedError {
        case noTracks
        case read(String)
        case write(String)

        var errorDescription: String? {
            switch self {
            case .noTracks: String(localized: "Choose at least one track.")
            case .read(let detail): String(localized: "A track could not be read. \(detail)")
            case .write(let detail): String(localized: "The project could not be written. \(detail)")
            }
        }
    }

    /// Frames read at a time.
    private static let chunk: AVAudioFrameCount = 16_384

    /// A track read as two channels of floats at the project's rate: a mono track twice, another rate
    /// converted.
    private final class StereoReader {
        let file: AVAudioFile
        let rate: Double
        private let converter: AVAudioConverter?
        private let input: AVAudioPCMBuffer
        private let output: AVAudioPCMBuffer
        private var ended = false

        init(url: URL, rate: Double) throws {
            do {
                file = try AVAudioFile(forReading: url)
            } catch {
                throw Failure.read(url.lastPathComponent)
            }
            self.rate = rate
            let source = file.processingFormat
            guard let input = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: DAWExporter.chunk) else { throw Failure.read(url.lastPathComponent) }
            self.input = input
            if source.sampleRate == rate {
                converter = nil
                output = input
            } else {
                guard let target = AVAudioFormat(standardFormatWithSampleRate: rate, channels: source.channelCount),
                      let converter = AVAudioConverter(from: source, to: target),
                      let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: DAWExporter.chunk) else {
                    throw Failure.read(url.lastPathComponent)
                }
                self.converter = converter
                self.output = output
            }
        }

        /// The track's length at the project's rate, in frames.
        var expectedFrames: Double { max(Double(file.length) * rate / file.processingFormat.sampleRate, 1) }

        /// Reads the next chunk into `output` and returns the frame count and raw channel pointers (zero copy).
        func readPointers() throws -> (left: UnsafePointer<Float>, right: UnsafePointer<Float>, frames: Int)? {
            if let converter {
                guard !ended else { return nil }
                var error: NSError?
                var readError: Error?
                let status = converter.convert(to: output, error: &error) { [self] _, outStatus in
                    do {
                        guard file.framePosition < file.length else {
                            outStatus.pointee = .endOfStream
                            return nil
                        }
                        try file.read(into: input, frameCount: DAWExporter.chunk)
                        outStatus.pointee = input.frameLength > 0 ? .haveData : .endOfStream
                        return input
                    } catch {
                        readError = error
                        outStatus.pointee = .endOfStream
                        return nil
                    }
                }
                if let readError { throw Failure.read(readError.localizedDescription) }
                if let error { throw Failure.read(error.localizedDescription) }
                if status == .endOfStream { ended = true }
                if status == .error { throw Failure.read(file.url.lastPathComponent) }
            } else {
                guard file.framePosition < file.length else { return nil }
                try file.read(into: input, frameCount: DAWExporter.chunk)
            }
            let frames = Int(output.frameLength)
            guard frames > 0, let data = output.floatChannelData else { return nil }
            let left = UnsafePointer(data[0])
            let right = output.format.channelCount > 1 ? UnsafePointer(data[1]) : left
            return (left, right, frames)
        }
    }

    /// The tracks' readers, all at the first one's rate, and that rate.
    private static func open(_ urls: [URL]) throws -> ([StereoReader], Int) {
        guard let first = urls.first else { throw Failure.noTracks }
        let rate: Double
        do {
            rate = try AVAudioFile(forReading: first).processingFormat.sampleRate
        } catch {
            throw Failure.read(first.lastPathComponent)
        }
        return (try urls.map { try StereoReader(url: $0, rate: rate) }, Int(rate.rounded()))
    }

    // MARK: Audacity

    /// An Audacity project of the tracks in `urls` (the same order as `project.tracks`), with the
    /// chords and the lyrics as label tracks. `progress` gets 0...1.
    @concurrent
    static func audacity(_ project: DAWProject, tracks urls: [URL], to destination: URL, version: AudacityVersion,
                         progress: @escaping @Sendable (Double) -> Void) async throws {
        let (readers, rate) = try open(urls)
        var project = project
        project.sampleRate = rate
        let temp = destination.deletingLastPathComponent()
            .appending(path: ".\(destination.lastPathComponent).tmp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temp) }
        try writeAudacity(project, readers: readers, to: temp, version: version, progress: progress)
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: temp)
        } else {
            try FileManager.default.moveItem(at: temp, to: destination)
        }
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private static func writeAudacity(_ project: DAWProject, readers: [StereoReader], to destination: URL,
                                      version: AudacityVersion, progress: @Sendable (Double) -> Void) throws {
        var db: OpaquePointer?
        let opened = sqlite3_open_v2(destination.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        guard opened == SQLITE_OK, let db else {
            if let db { sqlite3_close_v2(db) }
            throw Failure.write(destination.lastPathComponent)
        }
        defer { sqlite3_close_v2(db) }
        func exec(_ sql: String) throws {
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw Failure.write(String(cString: sqlite3_errmsg(db))) }
        }
        try exec("PRAGMA journal_mode = OFF; PRAGMA synchronous = OFF; PRAGMA page_size = 65536; PRAGMA application_id = \(AudacityFormat.applicationID); PRAGMA user_version = \(version.userVersion);")
        try exec(AudacityFormat.schema)
        try exec("BEGIN")

        var insert: OpaquePointer?
        let sql = "INSERT INTO sampleblocks (sampleformat, summin, summax, sumrms, summary256, summary64k, samples) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)"
        guard sqlite3_prepare_v2(db, sql, -1, &insert, nil) == SQLITE_OK, let insert else {
            throw Failure.write(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(insert) }
        func bind(_ index: Int32, _ data: Data) {
            _ = data.withUnsafeBytes { sqlite3_bind_blob(insert, index, $0.baseAddress, Int32($0.count), transient) }
        }
        func store(_ samples: [Float]) throws -> (id: Int64, length: Int) {
            let block = AudacityBlock(samples)
            sqlite3_reset(insert)
            sqlite3_bind_int64(insert, 1, AudacityFormat.floatSamples)
            sqlite3_bind_double(insert, 2, Double(block.min))
            sqlite3_bind_double(insert, 3, Double(block.max))
            sqlite3_bind_double(insert, 4, Double(block.rms))
            bind(5, block.summary256)
            bind(6, block.summary64k)
            bind(7, block.samples)
            guard sqlite3_step(insert) == SQLITE_DONE else { throw Failure.write(String(cString: sqlite3_errmsg(db))) }
            return (sqlite3_last_insert_rowid(db), samples.count)
        }

        var channels: [[AudacityChannel]] = []
        let size = AudacityFormat.maxBlockSamples
        for (index, reader) in readers.enumerated() {
            var left = AudacityChannel(), right = AudacityChannel()
            var leftSamples: [Float] = [], rightSamples: [Float] = []
            leftSamples.reserveCapacity(size)
            rightSamples.reserveCapacity(size)
            var frames = 0
            while true {
                try Task.checkCancellation()
                guard let chunk = try reader.readPointers() else { break }
                var at = 0
                while at < chunk.frames {
                    let take = min(size - leftSamples.count, chunk.frames - at)
                    leftSamples.append(contentsOf: UnsafeBufferPointer(start: chunk.left + at, count: take))
                    rightSamples.append(contentsOf: UnsafeBufferPointer(start: chunk.right + at, count: take))
                    at += take
                    if leftSamples.count == size {
                        left.blocks.append(try store(leftSamples))
                        right.blocks.append(try store(rightSamples))
                        leftSamples.removeAll(keepingCapacity: true)
                        rightSamples.removeAll(keepingCapacity: true)
                    }
                }
                frames += chunk.frames
                progress(min((Double(index) + min(Double(frames) / reader.expectedFrames, 1)) / Double(readers.count), 0.99))
            }
            if !leftSamples.isEmpty {
                left.blocks.append(try store(leftSamples))
                right.blocks.append(try store(rightSamples))
            }
            channels.append([left, right])
        }

        let (dict, doc) = AudacityDocument.build(project, channels: channels, version: version)
        var row: OpaquePointer?
        guard sqlite3_prepare_v2(db, "INSERT INTO project (id, dict, doc) VALUES (1, ?1, ?2)", -1, &row, nil) == SQLITE_OK, let row else {
            throw Failure.write(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(row) }
        _ = dict.withUnsafeBytes { sqlite3_bind_blob(row, 1, $0.baseAddress, Int32($0.count), transient) }
        _ = doc.withUnsafeBytes { sqlite3_bind_blob(row, 2, $0.baseAddress, Int32($0.count), transient) }
        guard sqlite3_step(row) == SQLITE_DONE else { throw Failure.write(String(cString: sqlite3_errmsg(db))) }
        try exec("COMMIT")
        progress(1)
    }

    // MARK: SoundCraft

    /// A SoundCraft session in a new folder `<folder>/<title>`: `<title>.scraft` and the tracks as
    /// 32-bit float WAV files in `Audio Files/`. Returns the session's folder.
    @concurrent
    static func soundCraft(_ project: DAWProject, tracks urls: [URL], in folder: URL,
                           progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let (readers, rate) = try open(urls)
        var project = project
        project.sampleRate = rate
        let target = Exporter.unique(ExportNaming.safe(project.title), in: folder)
        do {
            try writeSoundCraft(project, readers: readers, to: target, progress: progress)
            return target
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
    }

    private static func writeSoundCraft(_ project: DAWProject, readers: [StereoReader], to target: URL,
                                        progress: @Sendable (Double) -> Void) throws {
        let audio = target.appending(path: SoundCraftSession.audioFolder)
        try FileManager.default.createDirectory(at: audio, withIntermediateDirectories: true)
        let rate = Double(project.sampleRate)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ]
        guard let stereo = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2),
              let buffer = AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: chunk * 4) else {
            throw Failure.write(String(localized: "Not enough memory."))
        }
        var sources: [SoundCraftSource] = []
        var taken: [String] = []
        for (index, (reader, track)) in zip(readers, project.tracks).enumerated() {
            // Two tracks of the same name get "Bass.wav" and "Bass 2.wav".
            var file = ExportNaming.sessionTrackFile(track: track.name)
            var number = 2
            while taken.contains(where: { $0.caseInsensitiveCompare(file) == .orderedSame }) {
                file = ExportNaming.sessionTrackFile(track: "\(track.name) \(number)")
                number += 1
            }
            taken.append(file)
            let output = try AVAudioFile(forWriting: audio.appending(path: file), settings: settings,
                                         commonFormat: .pcmFormatFloat32, interleaved: false)
            var frames = 0
            while true {
                try Task.checkCancellation()
                guard let chunk = try reader.readPointers() else { break }
                var at = 0
                while at < chunk.frames {
                    let take = min(Int(buffer.frameCapacity), chunk.frames - at)
                    guard let data = buffer.floatChannelData else { break }
                    data[0].update(from: chunk.left + at, count: take)
                    data[1].update(from: chunk.right + at, count: take)
                    buffer.frameLength = AVAudioFrameCount(take)
                    try output.write(from: buffer)
                    at += take
                }
                frames += chunk.frames
                progress(min((Double(index) + min(Double(frames) / reader.expectedFrames, 1)) / Double(readers.count), 0.99))
            }
            sources.append(SoundCraftSource(file: file, channels: 2, frames: frames))
        }
        let session = SoundCraftSession.json(project, sources: sources)
        try session.write(to: target.appending(path: ExportNaming.projectFile(song: project.title, extension: SoundCraftSession.fileExtension)))
        progress(1)
    }
}
