import Testing
@testable import SeparatronKit

@Test("Gain from mute and volume", arguments: [
    // volume, muted, expected
    (1.0, false, 1.0),
    (0.5, false, 0.25),
    (1.0, true, 0.0),
    (0.5, true, 0.0),
    (1.7, false, 1.0),
    (-1.0, false, 0.0),
])
func gain(_ volume: Double, _ muted: Bool, _ expected: Double) {
    #expect(MixRules.gain(volume: volume, isMuted: muted) == expected)
}

@Test func clampsPositions() {
    #expect(MixRules.clamp(-3, duration: 10) == 0)
    #expect(MixRules.clamp(12, duration: 10) == 10)
    #expect(MixRules.clamp(4, duration: 0) == 0)
    #expect(MixRules.clamp(.nan, duration: 10) == 0)
}

@Test("Timecodes", arguments: [
    (0.0, "0:00"),
    (65.9, "1:05"),
    (355.0, "5:55"),
    (3_909.0, "1:05:09"),
])
func timecodes(_ seconds: Double, _ expected: String) {
    #expect(MixRules.timecode(seconds) == expected)
}

@Test("Pan in words")
func panInWords() {
    #expect(MixRules.panDescription(0) == "Center")
    #expect(MixRules.panDescription(0.01) == "Center")
    #expect(MixRules.panDescription(-0.4) == "Left 40%")
    #expect(MixRules.panDescription(1.5) == "Right 100%")
}

@Test func drumPartsAreTheKitPieces() {
    #expect(StemKind.allCases.filter(\.isDrumPart) == [.kick, .snare, .toms, .hihat, .ride, .crash])
    #expect(!StemKind.drums.isDrumPart)
}

@Test("Master gain goes to four times", arguments: [
    (0.0, 0.0), (0.5, 0.25), (1.0, 1.0), (1.5, 2.25), (2.0, 4.0), (3.0, 4.0), (-1.0, 0.0),
])
func masterGain(_ volume: Double, _ expected: Double) {
    #expect(MixRules.masterGain(volume: volume) == expected)
}

@Test func masterGainOfNaNIsFull() {
    #expect(MixRules.masterGain(volume: .nan) == 1)
}
