import Foundation
import Testing
@testable import SeparatronKit

@Test func buildsOneBucketPer256Samples() {
    var builder = Peaks.Builder(sampleRate: 44_100)
    let left = (0..<600).map { Float($0 % 256) / 256 }
    let right = (0..<600).map { -Float($0 % 256) / 512 }
    builder.append(channels: [Array(left[0..<100]), Array(right[0..<100])])
    builder.append(channels: [Array(left[100...]), Array(right[100...])])
    let peaks = builder.finish()
    #expect(peaks.count == 3)
    #expect(peaks.maxs[0] == 255.0 / 256)
    #expect(peaks.mins[0] == -255.0 / 512)
    #expect(peaks.maxs[2] == 87.0 / 256)
}

@Test func columnsTakeTheExtremes() {
    let peaks = Peaks(sampleRate: 256, mins: [-0.1, -0.5, -0.2, 0], maxs: [0.1, 0.2, 0.9, 0])
    // 1 bucket per second here, 4 seconds in 2 columns.
    let columns = peaks.columns(from: 0, to: 4, count: 2)
    #expect(columns[0].min == -0.5 && columns[0].max == 0.2)
    #expect(columns[1].min == -0.2 && columns[1].max == 0.9)
    // Past the end there is nothing.
    #expect(peaks.columns(from: 10, to: 12, count: 1)[0] == (0, 0))
}

@Test func encodesAndDecodes() {
    let peaks = Peaks(sampleRate: 48_000, mins: [-1, -0.25], maxs: [0.5, 1])
    #expect(Peaks(encoded: peaks.encoded()) == peaks)
    #expect(Peaks(encoded: Data("nope".utf8)) == nil)
    #expect(Peaks(encoded: peaks.encoded().dropLast()) == nil)
}

@Test func timelineZoomKeepsTheAnchor() {
    var window = TimelineWindow()
    window.zoom(by: 4, anchor: 50, duration: 100)
    #expect(window.zoom == 4)
    #expect(window.length(duration: 100) == 25)
    #expect(abs(window.fraction(of: 50, duration: 100) - 0.5) < 1e-9)
}

@Test func timelineStaysInsideTheSong() {
    var window = TimelineWindow()
    window.zoom(by: 2, anchor: 100, duration: 100)
    #expect(window.start == 50)
    window.pan(by: 30, duration: 100)
    #expect(window.start == 50)
    window.pan(by: -80, duration: 100)
    #expect(window.start == 0)
    window.zoom(by: 0.01, anchor: 10, duration: 100)
    #expect(window.zoom == 1 && window.start == 0)
}

@Test func timelineFollowsThePlayhead() {
    var window = TimelineWindow(zoom: 4, start: 0)
    window.follow(10, duration: 100)
    #expect(window.start == 0)
    window.follow(30, duration: 100)
    #expect(abs(window.start - 28.75) < 1e-9)
}
