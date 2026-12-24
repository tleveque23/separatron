// Measures the key change's audio graph with no sound: two AVAudioUnitTimePitch side by side, rendered offline.
// Usage: swiftc -O tools/key-probe.swift -o /tmp/key-probe && /tmp/key-probe
// The drums (left) keep their pitch, the rest (right) is transposed. For each speed and key: how far apart the
// two sides are, the players' clocks, and how exact the notes are.
// The measured delay is only for comparing keys at one speed: offline, the reset puts the units' clock back on the
// output's, so at other speeds than 100 % the scheduled start is early or already past, for both sides alike.
import AVFoundation

let rate = 44_100.0
let stereo = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!

func buffer(_ seconds: Double, channel: Int, _ sample: (Double) -> Double) -> AVAudioPCMBuffer {
    let frames = AVAudioFrameCount(seconds * rate)
    let buffer = AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: frames)!
    buffer.frameLength = frames
    for i in 0..<Int(frames) {
        buffer.floatChannelData![channel][i] = Float(sample(Double(i) / rate))
        buffer.floatChannelData![1 - channel][i] = 0
    }
    return buffer
}

struct Result { var left: [Float]; var right: [Float]; var clocks: Double; var latency: (Double, Double) }

func render(_ drums: AVAudioPCMBuffer, _ rest: AVAudioPCMBuffer, speed: Double, cents: Float, drumsCents: Float, late: Double = 0) throws -> Result {
    let engine = AVAudioEngine()
    try engine.enableManualRenderingMode(.offline, format: stereo, maximumFrameCount: 512)
    let output = AVAudioMixerNode()
    engine.attach(output)
    engine.connect(output, to: engine.outputNode, format: stereo)
    var nodes: [AVAudioPlayerNode] = [], units: [AVAudioUnitTimePitch] = []
    for cents in [drumsCents, cents] {
        let node = AVAudioPlayerNode(), mixer = AVAudioMixerNode(), unit = AVAudioUnitTimePitch()
        for each in [node, mixer, unit] as [AVAudioNode] { engine.attach(each) }
        engine.connect(node, to: mixer, format: stereo)
        engine.connect(mixer, to: unit, format: stereo)
        engine.connect(unit, to: output, format: stereo)
        unit.rate = Float(speed)
        unit.pitch = cents
        nodes.append(node)
        units.append(unit)
    }
    try engine.start()
    let out = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 512)!
    // The engine runs for a while before Play, as in the app. Offline, a node has a clock only once it has
    // played: without one, every start is in the past and the nodes ignore it.
    nodes.forEach { $0.play() }
    for _ in 0..<87 { _ = try engine.renderOffline(512, to: out) }
    nodes.forEach { $0.stop() }
    nodes[0].scheduleBuffer(drums, completionHandler: nil)
    nodes[1].scheduleBuffer(rest, completionHandler: nil)
    units.forEach { $0.reset() }
    let times = nodes.map(\.lastRenderTime)
    guard times.allSatisfy({ $0?.isSampleTimeValid == true }) else { fatalError("a player has no clock: nothing to measure") }
    let clocks = times.map { $0!.sampleTime }
    let start = AVAudioTime(sampleTime: clocks[0] + AVAudioFramePosition(0.05 * speed * rate), atRate: rate)
    nodes[0].play(at: start)
    nodes[1].play(at: AVAudioTime(sampleTime: start.sampleTime + AVAudioFramePosition(late * rate), atRate: rate))
    var left: [Float] = [], right: [Float] = []
    let total = Int((Double(drums.frameLength) / rate / speed + 0.5) * rate)
    while left.count < total {
        guard try engine.renderOffline(512, to: out) == .success else { continue }
        left += UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength))
        right += UnsafeBufferPointer(start: out.floatChannelData![1], count: Int(out.frameLength))
    }
    // Read while the engine runs, as the app does: a stopped unit says 0.
    let latency = (units[0].latency, units[1].latency)
    engine.stop()
    return Result(left: left, right: right, clocks: Double(clocks[1] - clocks[0]) / rate, latency: latency)
}

/// The middle of the burst near a time, by energy.
func center(_ x: [Float], near time: Double, reach: Double) -> Double {
    let from = max(0, Int((time - reach) * rate)), to = min(x.count, Int((time + reach) * rate))
    var sum = 0.0, weight = 0.0
    for i in from..<to { let e = Double(x[i] * x[i]); sum += e * Double(i); weight += e }
    return weight > 0 ? sum / weight / rate : .nan
}

func magnitude(_ x: [Float], _ frequency: Double) -> Double {
    let from = 44_100, count = 88_200
    var c = 0.0, s = 0.0
    for i in 0..<count {
        let window = 0.5 - 0.5 * cos(2 * .pi * Double(i) / Double(count))
        let phase = 2 * .pi * frequency * Double(i) / rate
        c += window * Double(x[from + i]) * cos(phase)
        s += window * Double(x[from + i]) * sin(phase)
    }
    return hypot(c, s)
}

let burst = { (t: Double) -> Double in
    let near = (t / 0.5).rounded() * 0.5
    guard near > 0 else { return 0 }
    return 0.5 * exp(-pow((t - near) / 0.01, 2) / 2) * sin(2 * .pi * 440 * t)
}
let drums = buffer(6, channel: 0, burst), rest = buffer(6, channel: 1, burst)
for drumsCents in [Float(0), 0.01] {
    print("DRUMS AT \(drumsCents) CENTS")
    for speed in [0.5, 0.75, 1.0, 1.5] {
        for cents in [Float(-600), -200, 0, 200, 600] {
            let result = try render(drums, rest, speed: speed, cents: cents, drumsCents: drumsCents)
            var apart: [Double] = [], delay: [Double] = []
            for beat in 2...10 {
                // The left side finds where the hits come out; the right one is compared with it.
                let written = 0.05 + Double(beat) * 0.5 / speed, expected = written + result.latency.0
                let left = center(result.left, near: expected, reach: 0.15), right = center(result.right, near: expected, reach: 0.15)
                apart.append((right - left) * 1000)
                delay.append((left - written) * 1000)
            }
            print(String(format: "speed %.2f key %+5.0f cents: apart %.1f to %.1f ms, clocks %.2f ms, latency %.1f / %.1f ms, measured delay %.1f to %.1f ms",
                         speed, cents, apart.min()!, apart.max()!, result.clocks * 1000, result.latency.0 * 1000, result.latency.1 * 1000,
                         delay.min()!, delay.max()!))
        }
    }
}
// The probe itself: the rest started 20 ms late must be measured 20 ms apart.
do {
    let result = try render(drums, rest, speed: 1, cents: 200, drumsCents: 0, late: 0.02)
    let at = 0.05 + 2 + result.latency.0
    print(String(format: "CHECK started 20 ms apart: measured %.1f ms", (center(result.right, near: at, reach: 0.15) - center(result.left, near: at, reach: 0.15)) * 1000))
}
let notes = [110, 164.8138, 220, 277.1826, 329.6276]
let chord = buffer(5, channel: 1) { t in notes.reduce(0) { $0 + 0.15 * sin(2 * .pi * $1 * t) } }
let silence = buffer(5, channel: 0) { _ in 0 }
for semitones in [-6, -3, -1, 1, 3, 6] {
    let result = try render(silence, chord, speed: 1, cents: Float(semitones * 100), drumsCents: 0)
    let errors = notes.map { note -> String in
        let target = note * pow(2, Double(semitones) / 12)
        let best = stride(from: -40.0, through: 40, by: 1).max { magnitude(result.right, target * pow(2, $0 / 1200)) < magnitude(result.right, target * pow(2, $1 / 1200)) }!
        return String(format: "%+.0f", best)
    }
    print("NOTES \(semitones): off by \(errors.joined(separator: " ")) cents")
}
