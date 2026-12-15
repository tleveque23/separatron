import Testing
@testable import SeparatronKit

private func close(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }

@Test func decibelsOfAmplitudes() {
    #expect(close(LevelMeterRules.decibels(1), 0))
    #expect(close(LevelMeterRules.decibels(0.5), -6.020599913279624))
    #expect(close(LevelMeterRules.decibels(4), 12.041199826559248))
    #expect(LevelMeterRules.decibels(0) == -.infinity)
    #expect(close(LevelMeterRules.amplitude(-6.020599913279624), 0.5))
}

@Test func scaleAndZones() {
    #expect(LevelMeterRules.fraction(-.infinity) == 0)
    #expect(LevelMeterRules.fraction(-60) == 0)
    #expect(LevelMeterRules.fraction(-48) == 0)
    #expect(close(LevelMeterRules.fraction(0), 48.0 / 54.0))
    #expect(LevelMeterRules.fraction(6) == 1)
    #expect(LevelMeterRules.fraction(12) == 1)
    #expect(LevelMeterRules.zone(-20) == .normal)
    #expect(LevelMeterRules.zone(-6) == .high)
    #expect(LevelMeterRules.zone(0) == .high)
    #expect(LevelMeterRules.zone(0.1) == .over)
    #expect(LevelMeterRules.ticks.map(LevelMeterRules.tickLabel) == ["+6", "0", "-6", "-12", "-24", "-48"])
}

@Test func theBarRisesAtOnceAndFallsSmoothly() {
    var channel = MeterChannel()
    #expect(channel.isQuiet(at: 0))
    channel.update(peak: 1, now: 0)
    #expect(close(channel.level, 0))
    // A tenth of a second of silence: 2.4 dB lower.
    channel.update(peak: 0, now: 0.1)
    #expect(close(channel.level, -2.4))
    // Softer than the falling bar: it keeps falling.
    channel.update(peak: 0.25, now: 0.2)
    #expect(close(channel.level, -4.8))
    // Louder again: at once.
    channel.update(peak: 2, now: 0.3)
    #expect(close(channel.level, LevelMeterRules.decibels(2)))
    // Long silence: nothing shown.
    channel.update(peak: 0, now: 10)
    #expect(channel.level == -.infinity)
    #expect(channel.isQuiet(at: 10))
}

@Test func theMarkHoldsTheHighestLevel() {
    var channel = MeterChannel()
    channel.update(peak: 1, now: 0)
    channel.update(peak: 0.1, now: 1)
    #expect(close(channel.hold, 0), "held for 1.5 s")
    channel.update(peak: 0.1, now: 1.6)
    #expect(channel.hold < 0 && channel.hold >= channel.level, "falls after, never under the bar")
    channel.update(peak: 0, now: 20)
    #expect(channel.hold == -.infinity)
}

@Test func theRedLightStaysOnTwoSeconds() {
    var channel = MeterChannel()
    channel.update(peak: 0.99, now: 0)
    #expect(!channel.isOver(at: 0))
    channel.update(peak: 1.5, now: 1)
    #expect(channel.isOver(at: 1))
    channel.update(peak: 0.1, now: 2.9)
    #expect(channel.isOver(at: 2.9))
    channel.update(peak: 0.1, now: 3.1)
    #expect(!channel.isOver(at: 3.1))
    channel.update(peak: 2, now: 4)
    channel.clearOver()
    #expect(!channel.isOver(at: 4))
}
