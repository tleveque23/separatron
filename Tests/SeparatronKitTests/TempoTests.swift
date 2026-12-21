import Foundation
import Testing
@testable import SeparatronKit

@Test func tempoComesFromTheBeats() {
    // 120 BPM, the model's 20 ms steps: gaps of 0.50 and 0.52 around 0.508 (118 BPM).
    let even = (0..<40).map { Double($0) * 0.5 }
    #expect(TempoRules.bpm(of: even) == 120)
    var time = 0.3, steady: [Double] = []
    for index in 0..<200 {
        steady.append(time)
        time += index % 5 < 3 ? 0.50 : 0.52  // mean 0.508
    }
    #expect(TempoRules.bpm(of: steady) == 118.1)
    // A missed beat (a gap twice as long) does not count.
    let missed = even.enumerated().filter { $0.offset != 10 }.map(\.element)
    #expect(TempoRules.bpm(of: missed) == 120)
    #expect(TempoRules.bpm(of: [0, 0.5, 1]) == nil)
}

@Test func tempoLabelsAndTyping() {
    #expect(TempoRules.label(120) == "120")
    #expect(TempoRules.label(92.5) == "92.5")
    #expect(TempoRules.label(92.04) == "92")
    #expect(TempoRules.parse("92,5") == 92.5)
    #expect(TempoRules.parse(" 140 BPM ") == 140)
    #expect(TempoRules.parse("12") == nil)
    #expect(TempoRules.parse("fast") == nil)
    #expect(TempoRules.clamp(500) == 300)
}

@Test func tapTempo() {
    #expect(TempoRules.tapped([10]) == nil)
    #expect(TempoRules.tapped([10, 10.5, 11, 11.5]) == 120)
    // A long pause starts over: only the last taps count.
    #expect(TempoRules.tapped([1, 1.5, 5, 5.6, 6.2]) == 100)
}

@Test func barLengthFromTheFirstBeats() {
    let beats = (0..<24).map { Double($0) * 0.5 }
    let waltz = BeatsFile(beats: beats, downbeats: stride(from: 0, to: 12, by: 1.5).map { $0 })
    #expect(TempoRules.beatsPerBar(waltz) == 3)
    #expect(TempoRules.beatsPerBar(BeatsFile(beats: beats, downbeats: [])) == 4)
}

@Test func foundBeatsKeepOnePulse() {
    // 120 BPM: a missed beat (2.5), a half-time stretch (4 to 6), a beat heard twice (3.12).
    let beats = [0.5, 1, 1.5, 2, 3, 3.12, 3.5, 4, 5, 6, 6.5, 7]
    #expect(TempoRules.steady(beats, period: 0.5) == stride(from: 0.5, through: 7, by: 0.5).map { $0 })
    // A pulse that slows down a little stays where the band is.
    #expect(TempoRules.steady([0, 0.5, 1.0, 2.2, 2.8], period: 0.5) == [0, 0.5, 1.0, 1.6, 2.2, 2.8])

    // In the grid, every bar is accented, also where the model missed its first beat (4.5).
    let file = BeatsFile(beats: beats, downbeats: [0.5, 2.5, 6.5])
    let grid = TempoRules.grid(file, bpm: nil, duration: 7)
    #expect(grid.map(\.time) == stride(from: 0.5, through: 7, by: 0.5).map { $0 })
    #expect(grid.filter(\.isDownbeat).map(\.time) == [0.5, 2.5, 4.5, 6.5])
}

@Test func gridFollowsTheBeatsFoundOrTheTempoSet() {
    let file = BeatsFile(beats: [0.4, 0.9, 1.41, 1.9, 2.4, 2.9], downbeats: [0.9, 2.9])
    let found = TempoRules.grid(file, bpm: nil, duration: 3)
    #expect(found.map(\.time) == file.beats)
    #expect(found.map(\.isDownbeat) == [false, true, false, false, false, true])

    // Set to 60 BPM: one beat a second from the first downbeat, back to the start too.
    let set = TempoRules.grid(file, bpm: 60, duration: 4)
    #expect(set.map(\.time) == [0.9, 1.9, 2.9, 3.9])
    #expect(set.map(\.isDownbeat) == [true, false, false, false])
    let early = TempoRules.grid(BeatsFile(beats: [], downbeats: [1.25]), bpm: 120, duration: 2)
    #expect(early.map(\.time) == [0.25, 0.75, 1.25, 1.75])
    #expect(early.map(\.isDownbeat) == [false, false, true, false])
    // Without beats found: from the start.
    #expect(TempoRules.grid(nil, bpm: 120, duration: 1).map(\.time) == [0, 0.5, 1])
    #expect(TempoRules.grid(nil, bpm: nil, duration: 10).isEmpty)
}

@Test func beatsInATimeSpanAndSnapping() {
    let beats = [0.5, 1.0, 1.5, 2.0].map { Beat(time: $0, isDownbeat: false) }
    #expect(TempoRules.beats(from: 1.0, to: 2.0, in: beats).map(\.time) == [1.0, 1.5])
    #expect(TempoRules.beats(from: 2.1, to: 3, in: beats).isEmpty)
    #expect(TempoRules.snap(1.2, to: beats) == 1.0)
    #expect(TempoRules.snap(1.3, to: beats) == 1.5)
    #expect(TempoRules.snap(9, to: beats) == 2.0)
    #expect(TempoRules.snap(1.2, to: []) == 1.2)
}

@Test func loopRegionWrapsPlayback() throws {
    let loop = try #require(LoopRegion(from: 12, to: 10, duration: 60))
    #expect(loop.start == 10 && loop.end == 12)
    #expect(loop.wrap(11) == 11)
    #expect(loop.wrap(12.5) == 10.5)
    #expect(loop.wrap(15) == 11)
    #expect(LoopRegion(from: 5, to: 5.1, duration: 60) == nil)
    #expect(LoopRegion(from: 50, to: 90, duration: 60)?.end == 60)
}

@Test func metronomeSoundsAreShortAndAccented() {
    for sound in MetronomeSound.allCases {
        let normal = sound.samples(rate: 48000, accent: false)
        let accent = sound.samples(rate: 48000, accent: true)
        #expect(normal.count > 100 && normal.count < 48000 / 10)
        #expect(normal.allSatisfy { abs($0) <= 1 })
        #expect(accent.map(abs).max()! > normal.map(abs).max()!)
        #expect(abs(normal.last!) < 0.05)
    }
}

@Test func tempoJobKeys() throws {
    let job = TempoJob(input: URL(fileURLWithPath: "/a/song.mp3"), modelDir: URL(fileURLWithPath: "/m"), output: URL(fileURLWithPath: "/a/beats.json"))
    let json = try #require(String(data: JSONEncoder().encode(job), encoding: .utf8))
    #expect(json.contains("\"modelDir\""))
    #expect(json.contains("\"output\""))
}

/// Like "Au pays des sapins géants": a bar every 1.75 s (4 beats at about 137 BPM). The model hears every beat for
/// 50 s, then one in two, and misses one first beat in two after that.
private func halfHeard() -> BeatsFile {
    let beat = 1.75 / 4
    var beats: [Double] = [], downbeats: [Double] = []
    for index in 0..<400 {
        let time = 0.64 + Double(index) * beat
        if time > 200 { break }
        if time < 50 || index % 2 == 0 { beats.append((time * 1000).rounded() / 1000) }
        if index % 4 == 0, time < 50 || index % 8 == 0 { downbeats.append((time * 1000).rounded() / 1000) }
    }
    return BeatsFile(beats: beats, downbeats: downbeats)
}

@Test func foundTempoTakesTheFasterPulseWhenBarsHaveTwoBeats() {
    let file = halfHeard()
    #expect(TempoRules.bpm(of: file.beats)?.rounded() == 69)
    #expect(TempoRules.foundBPM(file)?.rounded() == 137)
    let grid = TempoRules.grid(file, bpm: nil, duration: 200)
    let downbeats = grid.indices.filter { grid[$0].isDownbeat }
    #expect(zip(downbeats.dropFirst(), downbeats).allSatisfy { $0 - $1 == 4 })
    // A song really heard at its speed keeps it: every beat found, a first beat every 4.
    let steady = BeatsFile(beats: (0..<100).map { Double($0) * 0.5 }, downbeats: (0..<25).map { Double($0) * 2 })
    #expect(TempoRules.foundBPM(steady) == 120)
}
