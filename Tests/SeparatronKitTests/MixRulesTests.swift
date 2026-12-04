import Testing
@testable import SeparatronKit

@Test("Gain from mute, solo and volume", arguments: [
    // volume, muted, soloed, anySolo, expected
    (1.0, false, false, false, 1.0),
    (0.5, false, false, false, 0.25),
    (1.0, true, false, false, 0.0),
    (1.0, true, true, true, 0.0),
    (1.0, false, false, true, 0.0),
    (1.0, false, true, true, 1.0),
    (1.7, false, false, false, 1.0),
    (-1.0, false, false, false, 0.0),
])
func gain(_ volume: Double, _ muted: Bool, _ soloed: Bool, _ anySolo: Bool, _ expected: Double) {
    #expect(MixRules.gain(volume: volume, isMuted: muted, isSoloed: soloed, anySolo: anySolo) == expected)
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
    #expect(MixRules.panDescription(0) == "Centre")
    #expect(MixRules.panDescription(0.01) == "Centre")
    #expect(MixRules.panDescription(-0.4) == "Gauche 40 %")
    #expect(MixRules.panDescription(1.5) == "Droite 100 %")
}
