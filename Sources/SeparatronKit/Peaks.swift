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
        guard columns > 0, end > start, count > 0 else { return Array(repeating: (0, 0), count: max(columns, 0)) }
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
            var frame = 0
            while frame < frames {
                let take = Swift.min(Peaks.samplesPerBucket - filled, frames - frame)
                for channel in channels {
                    for index in frame..<(frame + take) {
                        let sample = channel[index]
                        if sample < low { low = sample }
                        if sample > high { high = sample }
                    }
                }
                filled += take
                frame += take
                if filled == Peaks.samplesPerBucket { close() }
            }
        }

        public mutating func append(channels: [[Float]]) {
            let frames = channels.map(\.count).min() ?? 0
            var pointers: [UnsafePointer<Float>] = []
            func nest(_ index: Int) {
                guard index < channels.count else {
                    append(channels: pointers, frames: frames)
                    return
                }
                channels[index].withUnsafeBufferPointer { buffer in
                    pointers.append(buffer.baseAddress!)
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
        let bytes = [UInt8](data)
        guard bytes.count >= 16, Data(bytes[0..<4]) == Self.magic else { return nil }
        func read<T: FixedWidthInteger>(_ type: T.Type, at offset: Int) -> T {
            var value: T = 0
            for index in 0..<MemoryLayout<T>.size { value |= T(bytes[offset + index]) << (8 * index) }
            return value
        }
        let rate = Double(bitPattern: read(UInt64.self, at: 4))
        let count = Int(read(UInt32.self, at: 12))
        guard rate > 0, bytes.count == 16 + count * 8 else { return nil }
        var mins = [Float](repeating: 0, count: count)
        var maxs = [Float](repeating: 0, count: count)
        for index in 0..<count {
            mins[index] = Float(bitPattern: read(UInt32.self, at: 16 + index * 8))
            maxs[index] = Float(bitPattern: read(UInt32.self, at: 20 + index * 8))
        }
        self.init(sampleRate: rate, mins: mins, maxs: maxs)
    }
}
