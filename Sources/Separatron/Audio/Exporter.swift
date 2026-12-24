import AVFoundation
import SeparatronKit

/// Writes tracks and mixes to files, off the main thread.
nonisolated enum Exporter {
    /// A track as it sounds in the mixer.
    struct MixTrack: Sendable {
        let url: URL
        let gain: Float
        let pan: Float
        /// The drums: as they are in another key.
        var keepsPitch = false
    }

    enum Failure: LocalizedError {
        case nothingAudible
        case render(String)

        var errorDescription: String? {
            switch self {
            case .nothingAudible: String(localized: "No track is audible: turn a track on.")
            case .render(let detail): String(localized: "Rendering the mix failed. \(detail)")
            }
        }
    }

    static func settings(_ format: ExportFormat, sampleRate: Double, channels: AVAudioChannelCount) -> [String: Any] {
        switch format {
        case .wav:
            [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: channels,
             AVLinearPCMBitDepthKey: 24, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false]
        case .flac:
            [AVFormatIDKey: kAudioFormatFLAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: channels]
        case .aac:
            [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: channels, AVEncoderBitRateKey: 256_000]
        }
    }

    /// Writes to a temporary file next to `destination` and atomically replaces `destination` on success,
    /// so an error or cancellation never destroys an existing file.
    private static func atomicWrite(to destination: URL, body: (URL) throws -> Void) throws {
        let dir = destination.deletingLastPathComponent()
        let temp = dir.appending(path: ".\(destination.lastPathComponent).tmp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temp) }
        try body(temp)
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: temp)
        } else {
            try FileManager.default.moveItem(at: temp, to: destination)
        }
    }

    /// Copies a track into the chosen format. A FLAC track exported as FLAC is copied as is.
    @concurrent
    static func convert(_ source: URL, to destination: URL, format: ExportFormat) async throws {
        try atomicWrite(to: destination) { temp in
            if format == .flac, source.pathExtension.lowercased() == "flac" {
                try FileManager.default.copyItem(at: source, to: temp)
                return
            }
            let input = try AVAudioFile(forReading: source)
            let layout = input.processingFormat
            let output = try AVAudioFile(forWriting: temp, settings: settings(format, sampleRate: layout.sampleRate, channels: layout.channelCount),
                                         commonFormat: .pcmFormatFloat32, interleaved: false)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: layout, frameCapacity: 65_536) else {
                throw Failure.render(String(localized: "Not enough memory."))
            }
            while input.framePosition < input.length {
                try Task.checkCancellation()
                try input.read(into: buffer)
                guard buffer.frameLength > 0 else { break }
                try output.write(from: buffer)
            }
        }
    }

    /// Renders the tracks through a mixer with their gain and pan, faster than real time, transposed by
    /// `key` semitones.
    @concurrent
    static func renderMix(_ tracks: [MixTrack], to destination: URL, format: ExportFormat, key: Int = 0,
                          progress: @escaping @Sendable (Double) -> Void) async throws {
        let audible = tracks.filter { $0.gain > 0 }
        guard !audible.isEmpty else { throw Failure.nothingAudible }
        let files = try audible.map { try AVAudioFile(forReading: $0.url) }
        let sampleRate = files.map(\.processingFormat.sampleRate).max() ?? 44_100
        let total = files.map { AVAudioFramePosition(Double($0.length) * sampleRate / $0.processingFormat.sampleRate) }.max() ?? 0
        let players = zip(audible, files).map { track, file in
            OfflinePlayer(format: file.processingFormat, gain: track.gain, pan: track.pan, keepsPitch: track.keepsPitch) { node in
                node.scheduleFile(file, at: nil, completionHandler: nil)
            }
        }
        let skipped = key == 0 ? 0 : try pitchDelay(sampleRate: sampleRate, key: key)
        try atomicWrite(to: destination) { temp in
            let output = try AVAudioFile(forWriting: temp, settings: settings(format, sampleRate: sampleRate, channels: 2),
                                         commonFormat: .pcmFormatFloat32, interleaved: false)
            try render(players, sampleRate: sampleRate, key: key, skipping: skipped, frames: total, progress: progress) {
                try output.write(from: $0)
            }
        }
        progress(1)
    }

    /// Writes a track transposed by `key` semitones, as long as it is and in step with it, in 32-bit float.
    @concurrent
    static func transpose(_ source: URL, by key: Int, to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let file = try AVAudioFile(forReading: source)
        let sampleRate = file.processingFormat.sampleRate
        let player = OfflinePlayer(format: file.processingFormat) { $0.scheduleFile(file, at: nil, completionHandler: nil) }
        let skipped = try pitchDelay(sampleRate: sampleRate, key: key)
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 2,
                                       AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false]
        let output = try AVAudioFile(forWriting: destination, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try render([player], sampleRate: sampleRate, key: key, skipping: skipped, frames: file.length, progress: progress) {
            try output.write(from: $0)
        }
        progress(1)
    }

    /// A new place for a transposed track, to delete after.
    static func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "separatron-key-\(UUID().uuidString).caf")
    }

    /// Something to play in an offline render, and how it sounds.
    private struct OfflinePlayer {
        let format: AVAudioFormat
        var gain: Float = 1
        var pan: Float = 0
        var keepsPitch = false
        /// Queues its audio on its node. Rendering pulls it, so no completion is needed.
        let schedule: (AVAudioPlayerNode) -> Void
    }

    /// How late the sound comes out of the pitch change, in frames: a short tone's middle, by its energy. The
    /// audio unit's own `latency` says 0 in an offline render. The drums go through a unit too, so they are as late.
    private static func pitchDelay(sampleRate: Double, key: Int) throws -> AVAudioFramePosition {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2),
              let tone = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sampleRate)),
              let data = tone.floatChannelData else { throw Failure.render(String(localized: "Not enough memory.")) }
        tone.frameLength = tone.frameCapacity
        for frame in 0..<Int(tone.frameLength) {
            let time = Double(frame) / sampleRate - 0.5
            let sample = Float(0.5 * exp(-pow(time / 0.01, 2) / 2) * cos(2 * .pi * 440 * time))
            data[0][frame] = sample
            data[1][frame] = sample
        }
        var sum = 0.0, weight = 0.0, at = 0
        let player = OfflinePlayer(format: format) { $0.scheduleBuffer(tone, completionHandler: nil) }
        try render([player], sampleRate: sampleRate, key: key, skipping: 0, frames: AVAudioFramePosition(sampleRate * 1.5), progress: { _ in }) { buffer in
            guard let samples = buffer.floatChannelData?[0] else { return }
            for frame in 0..<Int(buffer.frameLength) {
                let energy = Double(samples[frame] * samples[frame])
                sum += energy * Double(at + frame)
                weight += energy
            }
            at += Int(buffer.frameLength)
        }
        guard weight > 0 else { throw Failure.render(String(localized: "Audio engine error.")) }
        return max(0, AVAudioFramePosition((sum / weight - 0.5 * sampleRate).rounded()))
    }

    /// Renders players into blocks of stereo, all but the drums transposed by `key` semitones, without the
    /// first `skipping` frames.
    private static func render(_ players: [OfflinePlayer], sampleRate: Double, key: Int, skipping: AVAudioFramePosition,
                               frames: AVAudioFramePosition, progress: (Double) -> Void, write: (AVAudioPCMBuffer) throws -> Void) throws {
        guard let stereo = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { throw Failure.render(String(localized: "Invalid format.")) }
        let engine = AVAudioEngine()
        try engine.enableManualRenderingMode(.offline, format: stereo, maximumFrameCount: 4_096)
        // In another key, the drums are mixed apart, as in MultitrackPlayer: both through the same kind of unit.
        func bus(cents: Float) -> AVAudioMixerNode {
            let mixer = AVAudioMixerNode(), pitch = AVAudioUnitTimePitch()
            engine.attach(mixer)
            engine.attach(pitch)
            engine.connect(mixer, to: pitch, format: stereo)
            engine.connect(pitch, to: engine.mainMixerNode, format: stereo)
            pitch.pitch = cents
            return mixer
        }
        let moved = key != 0 && players.contains { !$0.keepsPitch } ? bus(cents: Float(key * 100)) : engine.mainMixerNode
        let kept = key != 0 && players.contains(where: \.keepsPitch) ? bus(cents: 0) : engine.mainMixerNode
        var nodes: [AVAudioPlayerNode] = []
        for player in players {
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: player.keepsPitch ? kept : moved, format: player.format)
            node.volume = player.gain
            node.pan = player.pan
            player.schedule(node)
            nodes.append(node)
        }
        try engine.start()
        defer { engine.stop() }
        nodes.forEach { $0.play() }

        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: engine.manualRenderingMaximumFrameCount) else {
            throw Failure.render(String(localized: "Not enough memory."))
        }
        let end = skipping + frames
        var lastReport = 0.0
        var stalled = 0
        while engine.manualRenderingSampleTime < end {
            try Task.checkCancellation()
            let time = engine.manualRenderingSampleTime
            // The frames skipped are rendered in blocks of their own.
            let left = time < skipping ? skipping - time : end - time
            switch try engine.renderOffline(AVAudioFrameCount(min(Int64(buffer.frameCapacity), left)), to: buffer) {
            case .success:
                stalled = 0
                if time >= skipping { try write(buffer) }
            case .insufficientDataFromInputNode, .cannotDoInCurrentContext:
                stalled += 1
                if stalled > 16 { throw Failure.render(String(localized: "Audio engine error.")) }
                continue
            case .error:
                throw Failure.render(String(localized: "Audio engine error."))
            @unknown default:
                throw Failure.render(String(localized: "Unknown result."))
            }
            let done = Double(engine.manualRenderingSampleTime) / Double(max(end, 1))
            if done - lastReport > 0.01 {
                lastReport = done
                progress(done)
            }
        }
    }

    /// `folder/name`, or `folder/name 2`, `name 3`… when taken.
    static func unique(_ name: String, in folder: URL) -> URL {
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var candidate = folder.appending(path: name)
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let numbered = "\(base) \(number)"
            candidate = folder.appending(path: ext.isEmpty ? numbered : "\(numbered).\(ext)")
            number += 1
        }
        return candidate
    }

    /// Total size of the files in a folder, in bytes.
    @concurrent
    static func size(of folder: URL) async -> Int64 {
        let items = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey])
        var total: Int64 = 0
        while let url = items?.nextObject() as? URL {
            total += Int64((try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}
