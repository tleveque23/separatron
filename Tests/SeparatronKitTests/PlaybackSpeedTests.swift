import Testing
@testable import SeparatronKit

@Test func speedStepsAndStopsAtTheEnds() {
    #expect(PlaybackSpeed.faster(than: 1) == 1.05)
    #expect(PlaybackSpeed.slower(than: 1) == 0.95)
    #expect(PlaybackSpeed.faster(than: 1.5) == 1.5)
    #expect(PlaybackSpeed.slower(than: 0.5) == 0.5)
}

@Test func speedNeverDrifts() {
    var rate = PlaybackSpeed.normal
    for _ in 0..<7 { rate = PlaybackSpeed.slower(than: rate) }
    for _ in 0..<7 { rate = PlaybackSpeed.faster(than: rate) }
    #expect(rate == PlaybackSpeed.normal)
    #expect(PlaybackSpeed.snapped(0.83) == 0.85)
}
