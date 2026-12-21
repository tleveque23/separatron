import Foundation
import Testing
@testable import SeparatronKit

/// Beats every `period` from `first`, `meter` in a bar.
private func beats(first: Double = 0, period: Double = 0.5, meter: Int = 4, count: Int = 64) -> [Beat] {
    (0..<count).map { Beat(time: first + Double($0) * period, isDownbeat: $0 % meter == 0) }
}

private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-6 }

@Test func countInCountsABarDownToTheSong() {
    let count = CountIn(beats: beats(), position: 0, rate: 1, bars: 1)
    #expect(count.clicks.map(\.number) == [4, 3, 2, 1])
    #expect(count.clicks.map(\.time) == [0, 0.5, 1, 1.5])
    #expect(count.clicks.map(\.isLast) == [false, false, false, true])
    #expect(near(count.length, 2))
}

@Test func countInFollowsTheMeterAndTheBars() {
    #expect(CountIn(beats: beats(meter: 3), position: 0, rate: 1, bars: 1).clicks.map(\.number) == [3, 2, 1])
    let two = CountIn(beats: beats(), position: 0, rate: 1, bars: 2)
    #expect(two.clicks.map(\.number) == [4, 3, 2, 1, 4, 3, 2, 1])
    #expect(two.clicks.filter(\.isLast).count == 1)
    // Two beats a bar: too short to come in on.
    #expect(CountIn(beats: beats(meter: 2), position: 0, rate: 1, bars: 1).clicks.count == 4)
}

@Test func countInFollowsTheSpeed() {
    let count = CountIn(beats: beats(), position: 0, rate: 0.5, bars: 1)
    #expect(near(count.clicks[1].time, 1))
    #expect(near(count.length, 4))
}

/// The next beat of the song is one beat after the last click, wherever playback starts.
@Test func countInLinesUpWithTheNextBeat() {
    let song = beats(first: 1.2)
    let last = song.last!.time
    for position in [0, 0.1, 0.19, 0.3, 0.7, 1.19, 1.2, 1.21, 1.3, 5.45, 5.69, 5.7, 5.72, last - 0.1, last, last + 0.2, last + 3.3] {
        for rate in [0.5, 1, 1.5] {
            let count = CountIn(beats: song, position: position, rate: rate, bars: 1)
            let lastClick = position - (count.length - count.clicks.last!.time) * rate
            let beatsAway = (lastClick - 1.2) / 0.5
            #expect(abs(beatsAway - beatsAway.rounded()) < 1e-6, "from \(position)")
            // The song starts within a beat after the last click, never before it.
            let wait = (count.length - count.clicks.last!.time) * rate
            #expect(wait >= 0.03 - 1e-6 && wait <= 0.53 + 1e-6, "\(wait) from \(position)")
        }
    }
}

@Test func countInWithoutBeatsCountsSeconds() {
    let count = CountIn(beats: [], position: 12, rate: 0.75, bars: 1)
    #expect(count.clicks.map(\.time) == [0, 1, 2, 3])
    #expect(count.length == 4)
}

@Test func countInShowsTheNumberBeingCounted() {
    let count = CountIn(beats: beats(), position: 0, rate: 1, bars: 1)
    #expect(count.number(at: -0.05) == 4)
    #expect(count.number(at: 0.49) == 4)
    #expect(count.number(at: 0.5) == 3)
    #expect(count.number(at: 1.99) == 1)
    #expect(count.number(at: 2) == nil)
}

@Test func countInSoundIsShortAndItsLastOneLouder() {
    let normal = CountIn.samples(rate: 48000, last: false)
    let last = CountIn.samples(rate: 48000, last: true)
    #expect(normal.count == 3360)
    #expect((normal + last).allSatisfy { abs($0) <= 1 })
    #expect(last.map(abs).max()! > normal.map(abs).max()!)
    #expect(abs(normal.last!) < 0.01)
}
