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

    @ObservationIgnored private var memory: [URL: Entry] = [:]
    @ObservationIgnored private var running: [URL: Task<Peaks?, Never>] = [:]

    func peaks(for audio: URL, cache: URL) async -> Peaks? {
        let date = Self.modified(audio)
        guard let date else { return nil }
        if let entry = memory[audio], entry.audioDate == date { return entry.peaks }
        if let task = running[audio] { return await task.value }
        let task = Task { await Self.loadOrBuild(audio: audio, cache: cache, audioDate: date) }
        running[audio] = task
        let peaks = await task.value
        running[audio] = nil
        if let peaks { memory[audio] = Entry(peaks: peaks, audioDate: date) }
        return peaks
    }

    private nonisolated static func modified(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    @concurrent
    private nonisolated static func loadOrBuild(audio: URL, cache: URL, audioDate: Date) async -> Peaks? {
        if let cacheDate = modified(cache), cacheDate >= audioDate,
           let data = try? Data(contentsOf: cache), let peaks = Peaks(encoded: data) {
            return peaks
        }
        guard let peaks = try? build(from: audio) else { return nil }
        try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? peaks.encoded().write(to: cache, options: .atomic)
        return peaks
    }

    /// Reads the whole file in chunks of about 1.5 s.
    nonisolated static func build(from url: URL) throws -> Peaks {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        var builder = Peaks.Builder(sampleRate: format.sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 65_536) else { return builder.finish() }
        while file.framePosition < file.length {
            try file.read(into: buffer)
            guard buffer.frameLength > 0, let data = buffer.floatChannelData else { break }
            let channels = (0..<Int(format.channelCount)).map { UnsafePointer(data[$0]) }
            builder.append(channels: channels, frames: Int(buffer.frameLength))
        }
        return builder.finish()
    }
}
