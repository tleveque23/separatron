import AVFoundation
import SeparatronKit

/// Waveform peaks per audio file: from memory, else from the disk cache
/// (song folder/peaks/<kind>.bin), else computed off the main thread.
/// A cache older than its audio file is rebuilt, so a new separation shows.
@Observable
final class PeakStore {
    private struct Entry {
        let peaks: Peaks
        let audioDate: Date
    }

    private static let maxEntries = 64

    @ObservationIgnored private var memory: [URL: Entry] = [:]
    @ObservationIgnored private var order: [URL] = []
    @ObservationIgnored private var running: [URL: Task<Entry?, Never>] = [:]

    func peaks(for audio: URL, cache: URL) async -> Peaks? {
        if let task = running[audio] {
            return await task.value?.peaks
        }
        let existing = memory[audio]
        let task = Task { await Self.loadOrBuild(audio: audio, cache: cache, cached: existing) }
        running[audio] = task
        let entry = await task.value
        running[audio] = nil
        if let entry {
            store(entry, for: audio)
            return entry.peaks
        }
        return nil
    }

    private func store(_ entry: Entry, for audio: URL) {
        memory[audio] = entry
        order.removeAll { $0 == audio }
        order.append(audio)
        while order.count > Self.maxEntries {
            let evicted = order.removeFirst()
            memory.removeValue(forKey: evicted)
        }
    }

    private nonisolated static func modified(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    @concurrent
    private nonisolated static func loadOrBuild(audio: URL, cache: URL, cached: Entry?) async -> Entry? {
        guard let audioDate = modified(audio) else { return nil }
        if let cached, cached.audioDate == audioDate { return cached }
        guard !Task.isCancelled else { return nil }
        if let cacheDate = modified(cache), cacheDate >= audioDate,
           let data = try? Data(contentsOf: cache), let peaks = Peaks(encoded: data) {
            return Entry(peaks: peaks, audioDate: audioDate)
        }
        guard !Task.isCancelled, let peaks = try? build(from: audio) else { return nil }
        guard !Task.isCancelled else { return nil }
        try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? peaks.encoded().write(to: cache, options: .atomic)
        return Entry(peaks: peaks, audioDate: audioDate)
    }

    /// Reads the whole file in chunks of about 1.5 s.
    nonisolated static func build(from url: URL) throws -> Peaks {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        var builder = Peaks.Builder(sampleRate: format.sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 65_536) else { return builder.finish() }
        while file.framePosition < file.length {
            try Task.checkCancellation()
            try file.read(into: buffer)
            guard buffer.frameLength > 0, let data = buffer.floatChannelData else { break }
            let channels = (0..<Int(format.channelCount)).map { UnsafePointer(data[$0]) }
            builder.append(channels: channels, frames: Int(buffer.frameLength))
        }
        return builder.finish()
    }
}
