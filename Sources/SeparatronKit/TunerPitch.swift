import Accelerate
import Foundation

/// The tuner's signal processing, from FretBinder's `AudioPitchEngine.swift`: the samples of the
/// microphone cut in frames, a band-pass filter, and the McLeod Pitch Method. The Rust app has the
/// same (`separatron-core/src/tuner_pitch.rs`).
public enum TunerPitch {
    /// Samples in a frame at 48 kHz: about 85 ms, whatever the rate.
    public static let frameSize = 4096
    /// The least height of the highest key maximum for a reading to be trusted (clarity).
    static let clarity: Double = 0.8
    /// A key maximum is chosen when it reaches this share of the highest one.
    static let peakShare: Double = 0.9

    /// Samples in a frame at a rate, for the same 85 ms.
    public static func frameSize(at rate: Double) -> Int {
        max(1024, Int((Double(frameSize) * rate / 48000).rounded()))
    }

    /// Root mean square.
    public static func level(_ samples: [Float]) -> Double {
        guard !samples.isEmpty else { return 0 }
        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(samples.count))
        return Double(rms)
    }

    /// The frequency in Hz, or nil when the sound is not clearly periodic. McLeod Pitch Method
    /// (McLeod & Wyvill, "A Smarter Way to Find Pitch", 2005).
    public static func frequency(of samples: [Float], rate: Double) -> Double? {
        let count = samples.count
        let minLag = max(2, Int(rate / 1100))
        let maxLag = min(count / 2, Int(rate / 60))
        guard maxLag > minLag + 2 else { return nil }

        // The normalized square difference function, 2 r(tau) / m(tau).
        var nsdf = [Double](repeating: 0, count: maxLag + 2)
        var energy: Float = 0
        vDSP_svesq(samples, 1, &energy, vDSP_Length(count))
        var m = 2 * Double(energy)
        samples.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            for tau in 0...(maxLag + 1) {
                if tau > 0 {
                    let a = Double(buffer[tau - 1]), b = Double(buffer[count - tau])
                    m -= a * a + b * b
                }
                var r: Float = 0
                vDSP_dotpr(base, 1, base + tau, 1, &r, vDSP_Length(count - tau))
                nsdf[tau] = m > 1e-12 ? 2 * Double(r) / m : 0
            }
        }

        // Key maxima: the highest peak between a rise through zero and the next fall through it.
        var maxima: [Int] = []
        var lag = 1
        while lag <= maxLag && nsdf[lag] > 0 { lag += 1 }   // the lobe around 0
        var highestHere = 0
        while lag <= maxLag {
            if nsdf[lag] > 0 {
                if lag >= minLag && nsdf[lag] > nsdf[lag - 1] && nsdf[lag] >= nsdf[lag + 1]
                    && (highestHere == 0 || nsdf[lag] > nsdf[highestHere]) {
                    highestHere = lag
                }
            } else if highestHere > 0 {
                maxima.append(highestHere)
                highestHere = 0
            }
            lag += 1
        }
        if highestHere > 0 { maxima.append(highestHere) }

        // Each one between the samples, on a parabola.
        let peaks = maxima.map { t -> (lag: Double, value: Double) in
            let a = nsdf[t - 1], b = nsdf[t], c = nsdf[t + 1]
            let bend = a - 2 * b + c
            let shift = bend != 0 ? 0.5 * (a - c) / bend : 0
            return (Double(t) + shift, b - 0.25 * (a - c) * shift)
        }
        // The first one close to the highest: the shortest period, not its multiples, without octave errors.
        guard let highest = peaks.map(\.value).max(), highest >= clarity,
              let chosen = peaks.first(where: { $0.value >= peakShare * highest }) else { return nil }
        let frequency = rate / chosen.lag
        return (50...1100).contains(frequency) ? frequency : nil
    }
}

/// Keeps the fundamentals of the strings: a second-order Butterworth high-pass at 65 Hz, then a
/// low-pass at 950 Hz. The state goes on from one frame to the next: the sound is one stream.
public struct TunerFilter: Sendable {
    private struct Biquad: Sendable {
        var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

        /// High-pass, or low-pass.
        init(high: Bool, cutoff: Double, rate: Double) {
            let omega = 2 * Double.pi * cutoff / rate
            let cosine = cos(omega)
            let alpha = sin(omega) / (2 * 0.70710678)
            let a0 = 1 + alpha
            b0 = (high ? 1 + cosine : 1 - cosine) / 2 / a0
            b1 = (high ? -(1 + cosine) : 1 - cosine) / a0
            b2 = b0
            a1 = -2 * cosine / a0
            a2 = (1 - alpha) / a0
        }

        mutating func next(_ x: Double) -> Double {
            let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2 = x1
            x1 = x
            y2 = y1
            y1 = y
            return y
        }
    }

    private var high: Biquad
    private var low: Biquad

    public init(rate: Double) {
        high = Biquad(high: true, cutoff: 65, rate: rate)
        low = Biquad(high: false, cutoff: 950, rate: rate)
    }

    public mutating func process(_ samples: inout [Float]) {
        process(&samples, count: samples.count)
    }

    public mutating func process(_ samples: inout [Float], count: Int) {
        let limit = min(count, samples.count)
        for index in 0..<limit {
            samples[index] = Float(low.next(high.next(Double(samples[index]))))
        }
    }
}

/// What the tuner heard in one frame.
public struct TunerReading: Equatable, Sendable {
    /// The level, 0...1 (RMS, filtered).
    public var level: Double
    /// In Hz; nil when no note was clear.
    public var frequency: Double?

    public init(level: Double, frequency: Double?) {
        self.level = level
        self.frequency = frequency
    }
}

/// Turns the microphone's samples into readings, on the audio's own thread.
public struct TunerListener: Sendable {
    /// A new channel is taken only when it is this much louder: two close ones don't alternate.
    static let channelRatio = 2.0

    private let channels: Int
    /// Every such sample is kept (96 and 192 kHz interfaces): the filter leaves nothing near 20 kHz.
    private let step: Int
    private let rate: Double
    private let size: Int
    private var frames: [[Float]]
    private var filters: [TunerFilter]
    private var scratch: [Float] = []
    private var skipped = 0
    private var channel = 0

    public init(rate: Double, channels: Int) {
        let safeRate = (rate.isFinite && rate > 1900) ? rate : 48000
        self.channels = max(1, channels)
        step = max(1, Int(safeRate / 44100))
        self.rate = safeRate / Double(step)
        size = TunerPitch.frameSize(at: self.rate)
        // At most 8: the inputs of an audio interface.
        frames = Array(repeating: [], count: min(self.channels, 8))
        filters = Array(repeating: TunerFilter(rate: safeRate), count: frames.count)
    }

    /// Takes interleaved samples, of any length, and gives a reading for each full frame.
    public mutating func add(_ samples: [Float]) -> [TunerReading] {
        var readings: [TunerReading] = []
        var start = 0
        while start + channels <= samples.count {
            // Filtered at the device's rate, before samples are left out.
            let count = min((samples.count - start) / channels, (size - frames[0].count) * step - skipped)
            if scratch.count < count { scratch = [Float](repeating: 0, count: count) }
            for channel in frames.indices {
                for index in 0..<count { scratch[index] = samples[start + index * channels + channel] }
                filters[channel].process(&scratch, count: count)
                var index = step - 1 - skipped
                while index < count {
                    frames[channel].append(scratch[index])
                    index += step
                }
            }
            skipped = (skipped + count) % step
            start += count * channels
            if frames[0].count >= size {
                readings.append(read())
                for channel in frames.indices { frames[channel].removeAll(keepingCapacity: true) }
            }
        }
        return readings
    }

    /// Takes non-interleaved channel pointers directly (no intermediate interleaved buffer allocation).
    public mutating func add(
        nonInterleaved data: UnsafePointer<UnsafeMutablePointer<Float>>,
        channelCount: Int,
        frames totalFrames: Int,
        stride: Int = 1
    ) -> [TunerReading] {
        guard totalFrames > 0, channelCount > 0 else { return [] }
        let activeChannels = min(frames.count, channelCount)
        var readings: [TunerReading] = []
        var start = 0
        while start < totalFrames {
            let count = min(totalFrames - start, (size - frames[0].count) * step - skipped)
            if scratch.count < count { scratch = [Float](repeating: 0, count: count) }
            for channel in 0..<activeChannels {
                let ptr = data[channel]
                if stride == 1 {
                    for index in 0..<count { scratch[index] = ptr[start + index] }
                } else {
                    for index in 0..<count { scratch[index] = ptr[(start + index) * stride] }
                }
                filters[channel].process(&scratch, count: count)
                var index = step - 1 - skipped
                while index < count {
                    frames[channel].append(scratch[index])
                    index += step
                }
            }
            skipped = (skipped + count) % step
            start += count
            if frames[0].count >= size {
                readings.append(read())
                for channel in frames.indices { frames[channel].removeAll(keepingCapacity: true) }
            }
        }
        return readings
    }

    private mutating func read() -> TunerReading {
        let levels = frames.map(TunerPitch.level)
        if let loudest = levels.indices.max(by: { levels[$0] < levels[$1] }),
           levels[loudest] > levels[channel] * Self.channelRatio {
            channel = loudest
        }
        let level = levels[channel]
        let frequency = level < TunerEngine.silence ? nil : TunerPitch.frequency(of: frames[channel], rate: rate)
        return TunerReading(level: level, frequency: frequency)
    }
}

/// The short bell when a string is in tune: G6 with a soft octave and an inharmonic partial.
public enum TunerChime {
    public static let rate = 44100
    public static let duration = 0.65

    /// Mono samples, -1...1.
    public static func samples() -> [Float] {
        let frequency = 1567.98
        return (0..<Int(Double(rate) * duration)).map { index in
            let t = Double(index) / Double(rate)
            // 3 ms of attack, a fast decay, 40 ms of release.
            let envelope = min(1, t / 0.003) * exp(-7.5 * t) * min(1, (duration - t) / 0.04)
            let tone = sin(2 * .pi * frequency * t) * 0.62
                + sin(2 * .pi * frequency * 2 * t) * 0.18
                + sin(2 * .pi * frequency * 2.76 * t) * 0.14 * exp(-10 * t)
            return Float(tone * envelope * 22000 / 32768)
        }
    }
}
