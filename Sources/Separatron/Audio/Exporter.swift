import AVFoundation
import SeparatronKit

/// Writes tracks and mixes to files, off the main thread.
nonisolated enum Exporter {
    /// A track as it sounds in the mixer.
    struct MixTrack: Sendable {
        let url: URL
        let gain: Float
        let pan: Float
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

    /// Renders the tracks through a mixer with their gain and pan, faster than real time.
    @concurrent
    static func renderMix(_ tracks: [MixTrack], to destination: URL, format: ExportFormat,
                          progress: @escaping @Sendable (Double) -> Void) async throws {
        let audible = tracks.filter { $0.gain > 0 }
        guard !audible.isEmpty else { throw Failure.nothingAudible }
        let files = try audible.map { try AVAudioFile(forReading: $0.url) }
        let sampleRate = files.map(\.processingFormat.sampleRate).max() ?? 44_100
        guard let stereo = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else { throw Failure.render(String(localized: "Invalid format.")) }

        let engine = AVAudioEngine()
        try engine.enableManualRenderingMode(.offline, format: stereo, maximumFrameCount: 4_096)
        var nodes: [AVAudioPlayerNode] = []
        for (track, file) in zip(audible, files) {
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: file.processingFormat)
            node.volume = track.gain
            node.pan = track.pan
            schedule(file, on: node)
            nodes.append(node)
        }
        try engine.start()
        defer { engine.stop() }
        nodes.forEach { $0.play() }

        let total = files.map { AVAudioFramePosition(Double($0.length) * sampleRate / $0.processingFormat.sampleRate) }.max() ?? 0
        try atomicWrite(to: destination) { temp in
            let output = try AVAudioFile(forWriting: temp, settings: settings(format, sampleRate: sampleRate, channels: 2),
                                         commonFormat: .pcmFormatFloat32, interleaved: false)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: engine.manualRenderingMaximumFrameCount) else {
                throw Failure.render(String(localized: "Not enough memory."))
            }
            var lastReport = 0.0
            var stalled = 0
            while engine.manualRenderingSampleTime < total {
                try Task.checkCancellation()
                let left = total - engine.manualRenderingSampleTime
                let frames = AVAudioFrameCount(min(Int64(buffer.frameCapacity), left))
                switch try engine.renderOffline(frames, to: buffer) {
                case .success:
                    stalled = 0
                    try output.write(from: buffer)
                case .insufficientDataFromInputNode, .cannotDoInCurrentContext:
                    stalled += 1
                    if stalled > 16 { throw Failure.render(String(localized: "Audio engine error.")) }
                    continue
                case .error:
                    throw Failure.render(String(localized: "Audio engine error."))
                @unknown default:
                    throw Failure.render(String(localized: "Unknown result."))
                }
                let done = Double(engine.manualRenderingSampleTime) / Double(max(total, 1))
                if done - lastReport > 0.01 {
                    lastReport = done
                    progress(done)
                }
            }
        }
        progress(1)
    }

    /// Queues the whole file. Rendering pulls it, so no completion is needed.
    private static func schedule(_ file: AVAudioFile, on node: AVAudioPlayerNode) {
        node.scheduleFile(file, at: nil, completionHandler: nil)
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
