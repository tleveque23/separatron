import Accelerate
import Foundation

/// The loudest and quietest sample in each short slice of a track, which is
/// all a waveform needs. Built once per track and cached on disk.
public struct Peaks: Equatable, Sendable {
    public static let samplesPerBucket = 256

    public let sampleRate: Double
    public private(set) var mins: [Float] = []
    public private(set) var maxs: [Float] = []

    public init(sampleRate: Double, mins: [Float] = [], maxs: [Float] = []) {
        self.sampleRate = sampleRate
        self.mins = mins
        self.maxs = maxs
    }

    public var count: Int { mins.count }
    public var bucketsPerSecond: Double { sampleRate / Double(Self.samplesPerBucket) }
    public var duration: Double { Double(count) / bucketsPerSecond }

    /// Min and max for `columns` equal slices of `start...end` seconds.
    /// A column with no audio under it gets (0, 0).
    public func columns(from start: Double, to end: Double, count columns: Int) -> [(min: Float, max: Float)] {
        guard columns > 0, sampleRate.isFinite, sampleRate > 0, start.isFinite, end.isFinite, end > start, count > 0 else {
            return Array(repeating: (0, 0), count: max(columns, 0))
        }
        let perColumn = (end - start) * bucketsPerSecond / Double(columns)
        let origin = start * bucketsPerSecond
        return (0..<columns).map { column in
            let first = Int((origin + Double(column) * perColumn).rounded(.down))
            let last = max(first + 1, Int((origin + Double(column + 1) * perColumn).rounded(.down)))
            let lower = max(first, 0)
            let upper = min(last, count)
            guard lower < upper else { return (0, 0) }
            var low = mins[lower]
            var high = maxs[lower]
            for index in (lower + 1)..<upper {
                low = Swift.min(low, mins[index])
                high = Swift.max(high, maxs[index])
            }
            return (low, high)
        }
    }

    // MARK: Building

    /// Feeds audio in chunks, any length; channels are merged.
    public struct Builder {
        public let sampleRate: Double
        private var mins: [Float] = []
        private var maxs: [Float] = []
        private var low = Float.infinity
        private var high = -Float.infinity
        private var filled = 0

        public init(sampleRate: Double) {
            self.sampleRate = sampleRate
        }

        /// `channels` holds one pointer per channel, each with `frames` samples.
        public mutating func append(channels: [UnsafePointer<Float>], frames: Int) {
            guard frames > 0, !channels.isEmpty else { return }
            var frame = 0
            while frame < frames {
                let take = Swift.min(Peaks.samplesPerBucket - filled, frames - frame)
                let length = vDSP_Length(take)
                for channel in channels {
                    let ptr = channel + frame
                    var chunkLow: Float = .infinity
                    var chunkHigh: Float = -.infinity
                    vDSP_minv(ptr, 1, &chunkLow, length)
                    vDSP_maxv(ptr, 1, &chunkHigh, length)
                    if chunkLow < low { low = chunkLow }
                    if chunkHigh > high { high = chunkHigh }
                }
                filled += take
                frame += take
                if filled == Peaks.samplesPerBucket { close() }
            }
        }

        public mutating func append(channels: [[Float]]) {
            let frames = channels.map(\.count).min() ?? 0
            guard frames > 0 else { return }
            var pointers: [UnsafePointer<Float>] = []
            func nest(_ index: Int) {
                guard index < channels.count else {
                    append(channels: pointers, frames: frames)
                    return
                }
                channels[index].withUnsafeBufferPointer { buffer in
                    guard let base = buffer.baseAddress else { return }
                    pointers.append(base)
                    nest(index + 1)
                    pointers.removeLast()
                }
            }
            nest(0)
        }

        private mutating func close() {
            mins.append(low)
            maxs.append(high)
            low = .infinity
            high = -.infinity
            filled = 0
        }

        /// The peaks, with the last partial slice included.
        public mutating func finish() -> Peaks {
            if filled > 0 { close() }
            return Peaks(sampleRate: sampleRate, mins: mins, maxs: maxs)
        }
    }

    // MARK: File format
    // "SPK1", sample rate (Float64), bucket count (UInt32), then min/max Float32 pairs. Little-endian.

    private static let magic = Data("SPK1".utf8)

    public func encoded() -> Data {
        var data = Self.magic
        withUnsafeBytes(of: sampleRate.bitPattern.littleEndian) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt32(count).littleEndian) { data.append(contentsOf: $0) }
        data.reserveCapacity(data.count + count * 8)
        for index in 0..<count {
            withUnsafeBytes(of: mins[index].bitPattern.littleEndian) { data.append(contentsOf: $0) }
            withUnsafeBytes(of: maxs[index].bitPattern.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
    }

    public init?(encoded data: Data) {
        guard data.count >= 16 else { return nil }
        let decoded: (Double, [Float], [Float])? = data.withUnsafeBytes { raw in
            guard raw.count >= 16,
                  raw[0] == 0x53, raw[1] == 0x50, raw[2] == 0x4B, raw[3] == 0x31 else { return nil }
            let rate = Double(bitPattern: UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: 4, as: UInt64.self)))
            let count = Int(UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: 12, as: UInt32.self)))
            let (byteCount, overflow) = count.multipliedReportingOverflow(by: 8)
            guard !overflow, rate.isFinite, rate > 0, raw.count == 16 + byteCount else { return nil }
            var mins = [Float](repeating: 0, count: count)
            var maxs = [Float](repeating: 0, count: count)
            for index in 0..<count {
                let offset = 16 + index * 8
                mins[index] = Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
                maxs[index] = Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: offset + 4, as: UInt32.self)))
            }
            return (rate, mins, maxs)
        }
        guard let (rate, mins, maxs) = decoded else { return nil }
        self.init(sampleRate: rate, mins: mins, maxs: maxs)
    }
}
