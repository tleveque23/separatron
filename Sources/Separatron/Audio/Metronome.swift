import AVFoundation
import os
import SeparatronKit

/// The metronome's sound, made on the audio thread after the speed change, so the
/// clicks stay sharp at any speed. The player tells it where the song is: the time
/// the tracks started (host time), from where in the song, at what speed, and the loop.
/// It only reads that, under a lock it never waits for. A second one makes the count before the song
/// (CountIn): its beats are the counts, from before the tracks start.
nonisolated final class MetronomeVoice: @unchecked Sendable {
    /// The clicks are made at this rate, mono; the mixer converts them.
    static let sampleRate = 48_000.0

    /// What the audio thread needs, changed as a whole on the main thread.
    struct State: Sendable {
        var isOn = false
        var isRunning = false
        var beats: [Beat] = []
        var sound: (normal: [Float], accent: [Float]) = MetronomeVoice.sounds(.click)
        /// Host time (seconds) at which the song was at `anchorTime`, speed `rate`.
        var anchorHost = 0.0
        var anchorTime = 0.0
        var rate = 1.0
        var loop: LoopRegion?
        /// How late the tracks sound after the speed change (its latency), in seconds.
        var latency = 0.0
        /// How long before `anchorTime` the clicks start, in seconds of the song: the count's length.
        var lead = 0.0
        /// Bumped at each start: the audio thread then starts afresh.
        var run = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    // Used on the audio thread only.
    private static let maxClickFrames = 8192
    private var playingBuffer = [Float](repeating: 0, count: MetronomeVoice.maxClickFrames)
    private var playingCount = 0
    private var playingAt = 0
    private var lastRun = -1
    /// The song time (before the loop wraps it) the last buffer ended at.
    private var lastEnd = 0.0
    /// Keeps the previous beats/sounds alive on the main thread until the next update so the
    /// audio thread never drops the last reference and calls `free()` on the RT thread.
    private let retired = OSAllocatedUnfairLock(initialState: ([Beat](), ([Float](), [Float]())))

    static func sounds(_ sound: MetronomeSound) -> (normal: [Float], accent: [Float]) {
        (sound.samples(rate: sampleRate, accent: false), sound.samples(rate: sampleRate, accent: true))
    }

    func update(_ change: @Sendable (inout State) -> Void) {
        let old: ([Beat], ([Float], [Float])) = state.withLock { state in
            let prev = (state.beats, state.sound)
            change(&state)
            return prev
        }
        retired.withLock { $0 = old }
    }

    private static let hostSeconds: Double = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return Double(info.numer) / Double(info.denom) / 1_000_000_000
    }()

    static func seconds(ofHost host: UInt64) -> Double { Double(host) * hostSeconds }

    /// The source node: fills each buffer with the clicks that fall in it.
    func makeNode() -> AVAudioSourceNode {
        let format = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 1)!
        return AVAudioSourceNode(format: format) { [unowned self] _, timestamp, frameCount, audioBufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard let data = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let frames = Int(frameCount)
            data.update(repeating: 0, count: frames)
            let host = timestamp.pointee.mFlags.contains(.hostTimeValid) ? Self.seconds(ofHost: timestamp.pointee.mHostTime) : nil
            self.render(into: data, frames: frames, host: host)
            return noErr
        }
    }

    private func render(into data: UnsafeMutablePointer<Float>, frames: Int, host: Double?) {
        guard let state = state.withLockIfAvailable({ $0 }) else {
            finishClick(into: data, from: 0, frames: frames)
            return
        }
        guard state.isOn, state.isRunning, !state.beats.isEmpty else {
            playingCount = 0
            playingAt = 0
            lastRun = -1
            return
        }
        let step = state.rate / Self.sampleRate
        var start: Double
        if let host {
            start = state.anchorTime + (host - state.anchorHost - state.latency) * state.rate
        } else {
            start = lastEnd
        }
        // Small differences between buffers are the clock's: carry on from the last one, so no
        // click is played twice or missed.
        if state.run == lastRun, abs(start - lastEnd) < 0.05 { start = lastEnd }
        if state.run != lastRun {
            lastRun = state.run
            playingCount = 0
            playingAt = 0
        }
        let end = start + Double(frames) * step
        lastEnd = end
        finishClick(into: data, from: 0, frames: frames)
        // Nothing before the tracks start, or before the count.
        let from = max(start, state.anchorTime - state.lead)
        guard end > from else { return }
        let (firstSpan, secondSpan) = spans(from: from, to: end, loop: state.loop)
        emitBeats(in: firstSpan, start: start, step: step, state: state, into: data, frames: frames)
        if let secondSpan {
            emitBeats(in: secondSpan, start: start, step: step, state: state, into: data, frames: frames)
        }
    }

    private func emitBeats(in span: (Double, Double, Double), start: Double, step: Double,
                           state: State, into data: UnsafeMutablePointer<Float>, frames: Int) {
        let (spanStart, spanEnd, offset) = span
        for beat in TempoRules.beats(from: spanStart, to: spanEnd, in: state.beats) {
            let frame = Int(((offset + beat.time - spanStart) - start) / step)
            guard frame >= 0, frame < frames else { continue }
            let clip = beat.isDownbeat ? state.sound.accent : state.sound.normal
            let count = min(clip.count, Self.maxClickFrames)
            for i in 0..<count { playingBuffer[i] = clip[i] }
            playingCount = count
            playingAt = 0
            finishClick(into: data, from: frame, frames: frames)
        }
    }

    /// The parts of the song played between two times without the loop: one, or two
    /// when the loop goes back to its start. Stack-allocated tuple (zero heap allocations on RT thread).
    private func spans(from start: Double, to end: Double, loop: LoopRegion?) -> ((Double, Double, Double), (Double, Double, Double)?) {
        guard let loop, start >= loop.start else { return ((start, end, start), nil) }
        let wrapped = loop.wrap(start)
        let length = min(end - start, loop.length)
        if wrapped + length <= loop.end { return ((wrapped, wrapped + length, start), nil) }
        let first = loop.end - wrapped
        return ((wrapped, loop.end, start), (loop.start, loop.start + length - first, start + first))
    }

    /// Mixes the rest of the click being played into the buffer, from a frame on.
    private func finishClick(into data: UnsafeMutablePointer<Float>, from frame: Int, frames: Int) {
        guard playingAt < playingCount else { return }
        var index = frame
        while index < frames, playingAt < playingCount {
            data[index] += playingBuffer[playingAt]
            index += 1
            playingAt += 1
        }
        if playingAt >= playingCount {
            playingCount = 0
            playingAt = 0
        }
    }
}
