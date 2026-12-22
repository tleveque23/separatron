import Foundation
import Testing
@testable import SeparatronKit

private let rate = 48000.0
/// The time between two readings.
private let frame = 4096.0 / 48000

/// A tone, or one like a string: a weak fundamental and strong harmonics.
private func tone(_ frequency: Double, start: Int = 0, count: Int = 4096, stringLike: Bool = false,
                  level: Double = 0.2, rate: Double = rate) -> [Float] {
    (0..<count).map { index in
        let w = 2 * Double.pi * frequency * Double(start + index) / rate
        let value = stringLike ? 0.35 * sin(w) + sin(2 * w + 0.4) + 0.6 * sin(3 * w + 1.1) + 0.3 * sin(4 * w + 2) : sin(w)
        return Float(level * value)
    }
}

private func sharp(_ frequency: Double, by cents: Double) -> Double { frequency * pow(2, cents / 1200) }

/// A tuner fed by the microphone's samples.
private struct Player {
    var engine = TunerEngine()
    var listener = TunerListener(rate: rate, channels: 1)
    var now = 100.0
    var sample = 0
    var locks = 0

    init(_ change: (inout TunerEngine) -> Void = { _ in }) { change(&engine) }

    mutating func play(_ frequency: Double, _ frames: Int, stringLike: Bool = false, level: Double = 0.2) {
        for _ in 0..<frames { take(tone(frequency, start: sample, stringLike: stringLike, level: level)) }
    }

    mutating func silence(_ frames: Int) {
        for _ in 0..<frames { take([Float](repeating: 0, count: 4096)) }
    }

    private mutating func take(_ samples: [Float]) {
        for reading in listener.add(samples) where engine.take(reading, at: now) { locks += 1 }
        sample += samples.count
        now += frame
    }
}

@Suite("Tuner: the pitch")
struct TunerPitchTests {
    @Test("every string of every tuning is found within 0.1 cent, at every usual rate")
    func strings() {
        for tuning in InstrumentTuning.all {
            for string in tuning.strings {
                for stringLike in [false, true] {
                    for rate in [44100.0, 48000, 96000, 192000] {
                        var listener = TunerListener(rate: rate, channels: 1)
                        let samples = tone(string.frequency, count: Int(rate * 0.3), stringLike: stringLike, rate: rate)
                        let found = listener.add(samples).last?.frequency
                        let off = found.map { abs(TunerEngine.cents($0, from: string.frequency)) } ?? 1200
                        #expect(off < 0.1, "\(tuning.id) \(string.id) \(stringLike) \(rate): \(off)")
                    }
                }
            }
        }
    }

    @Test("a string out of tune is measured")
    func detuned() {
        var listener = TunerListener(rate: rate, channels: 1)
        let found = listener.add(tone(sharp(110, by: 12), count: 8192, stringLike: true)).last?.frequency
        #expect(abs(TunerEngine.cents(found ?? 1, from: 110) - 12) < 0.2)
    }

    @Test("silence and noise have no pitch")
    func noise() {
        #expect(TunerPitch.frequency(of: [Float](repeating: 0, count: 4096), rate: rate) == nil)
        var seed: UInt64 = 7
        let noise = (0..<8192).map { _ -> Float in
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Float(seed >> 40) / Float(1 << 24) * 0.4 - 0.2
        }
        var listener = TunerListener(rate: rate, channels: 1)
        #expect(listener.add(noise).allSatisfy { $0.level > 0.002 && $0.frequency == nil })
    }

    @Test("the filter takes the rumble away and keeps the strings")
    func filter() {
        var rumble = tone(20, level: 0.5)
        var filter = TunerFilter(rate: rate)
        filter.process(&rumble)
        #expect(TunerPitch.level(Array(rumble[1024...])) < 0.06)
        var string = tone(110, level: 0.5)
        filter = TunerFilter(rate: rate)
        filter.process(&string)
        #expect(TunerPitch.level(Array(string[1024...])) > 0.3)
    }

    @Test("samples of any length give the same readings; the channel with the guitar is heard")
    func pieces() {
        let samples = tone(110, count: 4096 * 3)
        var whole = TunerListener(rate: rate, channels: 1)
        var pieces = TunerListener(rate: rate, channels: 1)
        var readings: [TunerReading] = []
        for start in stride(from: 0, to: samples.count, by: 700) {
            readings += pieces.add(Array(samples[start..<min(start + 700, samples.count)]))
        }
        #expect(readings == whole.add(samples))
        #expect(readings.count == 3)

        var stereo = TunerListener(rate: rate, channels: 2)
        let second = stereo.add(samples.flatMap { [Float(0), $0] }).last
        #expect(abs((second?.frequency ?? 0) - 110) < 0.01)
    }

    @Test("the bell lasts 0.65 s and doesn't clip")
    func chime() {
        let samples = TunerChime.samples()
        #expect(samples.count == 28665)
        let peak = samples.map(abs).max() ?? 0
        #expect(peak > 0.24 && peak < 0.68)
    }
}

@Suite("Tuner: the tunings and the headstocks")
struct TunerTuningTests {
    @Test("12 tunings of the guitar, 4 of the ukulele, their pitches in equal temperament")
    func tunings() {
        #expect(InstrumentTuning.guitar.count == 12)
        #expect(InstrumentTuning.ukulele.count == 4)
        #expect(Set(InstrumentTuning.all.map(\.id)).count == 16)
        let notes = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
        for tuning in InstrumentTuning.all {
            let count = tuning.instrument == .guitar ? 6 : 4
            #expect(tuning.strings.map(\.number) == Array((1...count).reversed()))
            #expect(tuning.notes.isEmpty || tuning.notes == tuning.strings.map(\.note).joined())
            for string in tuning.strings {
                let semitone = notes[String(string.note.prefix(1))]! + (string.note.hasSuffix("♯") ? 1 : string.note.hasSuffix("♭") ? -1 : 0)
                let pitch = 440 * pow(2, Double((string.octave + 1) * 12 + semitone - 69) / 12)
                #expect(abs(pitch - string.frequency) < 0.001, "\(tuning.id) \(string.id)")
            }
        }
        #expect(InstrumentTuning.named("ukulele_low_g").name == "Low G")
        #expect(InstrumentTuning.named(nil) == .standard && InstrumentTuning.named("?") == .standard)
    }

    @Test("the nearest string")
    func closest() {
        let tuning = InstrumentTuning.standard
        #expect(tuning.closestString(to: 84)?.id == "6_E2")
        #expect(tuning.closestString(to: 320)?.id == "1_E4")
        #expect(tuning.closestString(to: 125)?.id == "5_A2")
        #expect(tuning.closestString(to: 10) == nil)
    }

    @Test("each headstock has its outline, and its strings don't cross at the nut")
    func headstocks() {
        for headstock in TunerHeadstock.allCases {
            let outline = headstock.outline
            #expect(outline.count > 40 && outline.last == .close)
            #expect(outline.filter { $0 == .close }.count >= headstock.strings)
            var bounds = (left: 1e9, right: -1e9, top: 1e9, bottom: -1e9)
            for step in outline {
                if case .line(let place) = step {
                    bounds = (min(bounds.left, place.x), max(bounds.right, place.x), min(bounds.top, place.y), max(bounds.bottom, place.y))
                }
            }
            #expect(bounds.left >= 0 && bounds.right <= headstock.size.width && bounds.top >= 0 && bounds.bottom <= headstock.size.height)
            for string in 2...headstock.strings { #expect(headstock.nut(string).x < headstock.nut(string - 1).x) }
            // The buttons fit in the room given.
            for width in [360.0, 440, 600] {
                let height = headstock.height(width: width, height: 400, buttonWidth: 56)
                for string in 1...headstock.strings {
                    let x = width / 2 + headstock.shift + (headstock.button(string).x - 0.5) * height * headstock.aspectRatio
                    #expect(x - 28 >= 0 && x + 28 <= width, "\(headstock) \(width) \(string)")
                }
            }
        }
    }
}

@Suite("Tuner: following a string")
struct TunerEngineTests {
    @Test("a new note needs two readings that agree")
    func onset() {
        var player = Player()
        player.play(112, 1)
        #expect(!player.engine.isHearing && player.engine.advice == .play)
        player.play(112, 1)
        #expect(player.engine.isHearing && player.engine.string?.id == "5_A2")
        #expect(abs(player.engine.cents - TunerEngine.cents(112, from: 110)) < 1)
        #expect(abs(player.engine.frequency - 112) < 0.2 && player.engine.advice == .high)
    }

    @Test("in tune: counted one second, locked once with the bell, held while the note dies away")
    func locks() {
        var player = Player()
        player.play(110, 3, stringLike: true)
        #expect(player.engine.countdownStart != nil && !player.engine.isTuned)
        #expect(player.engine.cents == 0 && player.engine.advice == .hold)
        #expect(player.engine.countdown(at: player.now).map { $0 > 0 && $0 < 0.5 } == true)
        player.play(110, 12, stringLike: true)
        #expect(player.engine.isTuned && player.locks == 1 && player.engine.countdownStart == nil)
        #expect(player.engine.frequency == 110 && player.engine.advice == .tuned)
        player.silence(10)
        #expect(player.engine.isTuned && player.engine.isHearing)
        player.now += 3
        player.silence(1)
        #expect(!player.engine.isTuned && !player.engine.isHearing && player.locks == 1)
    }

    @Test("out of tune: never counted, the needle shows how far")
    func flat() {
        var player = Player()
        player.play(sharp(110, by: -20), 20)
        #expect(player.engine.countdownStart == nil && !player.engine.isTuned)
        #expect(abs(player.engine.cents + 20) < 1 && player.engine.advice == .low)
    }

    @Test("the tolerance decides: 5 cents off locks at 6, not at 3.5")
    func tolerance() {
        var strict = Player()
        strict.play(sharp(110, by: 5), 20)
        #expect(!strict.engine.isTuned)
        var easy = Player { $0.tolerance = 6 }
        easy.play(sharp(110, by: 5), 20)
        #expect(easy.engine.isTuned)
        var engine = TunerEngine()
        engine.tolerance = 40
        #expect(engine.tolerance == 6)
        engine.tolerance = 0
        #expect(engine.tolerance == 1.5)
    }

    @Test("moving away while counted stops the count")
    func drift() {
        var player = Player()
        player.play(110, 4)
        #expect(player.engine.countdownStart != nil)
        player.play(sharp(110, by: 15), 6)
        #expect(player.engine.countdownStart == nil && !player.engine.isTuned)
    }

    @Test("AUTO goes to another string, even from a locked one")
    func auto() {
        var player = Player()
        player.play(110, 15)
        #expect(player.engine.isTuned)
        player.play(146.83, 3)
        #expect(player.engine.string?.id == "5_A2")
        player.play(146.83, 8)
        #expect(player.engine.string?.id == "4_D3")
    }

    @Test("AUTO: the octave and the subharmonic of a ringing G string stay on G, locked or not")
    func harmonics() {
        var player = Player()
        player.play(196, 6, stringLike: true)
        player.play(392, 10)
        #expect(player.engine.string?.id == "3_G3" && abs(player.engine.frequency - 196) < 0.5)
        player.play(98, 10)
        #expect(player.engine.string?.id == "3_G3")
        #expect(TunerEngine.folded(588, to: 196) == 196)
        #expect(TunerEngine.folded(246.94, to: 196) == nil)

        var locked = Player()
        locked.play(196, 15, stringLike: true)
        locked.play(392, 8)
        #expect(locked.engine.isTuned && locked.engine.string?.id == "3_G3")
    }

    @Test("AUTO: a new pluck changes strings at once, even to a harmonic of the one ringing")
    func pluck() {
        var player = Player()
        player.play(82.41, 6, level: 0.05)
        #expect(player.engine.string?.id == "6_E2")
        player.play(246.94, 2, level: 0.2)
        #expect(player.engine.string?.id == "2_B3")
    }

    @Test("the delay before it locks goes from 0 to 3 seconds")
    func delay() {
        var slow = Player { $0.lockDelay = 2 }
        slow.play(110, 16)
        #expect(!slow.engine.isTuned && slow.engine.countdownStart != nil)
        slow.play(110, 12)
        #expect(slow.engine.isTuned)
        var instant = Player { $0.lockDelay = 0 }
        instant.play(110, 3)
        #expect(instant.engine.isTuned)
        var engine = TunerEngine()
        engine.lockDelay = 9
        #expect(engine.lockDelay == 3)
        engine.lockDelay = -1
        #expect(engine.lockDelay == 0)
    }

    @Test("a string chosen stays, until AUTO is back; another tuning forgets it")
    func chosen() {
        var player = Player { $0.choose(InstrumentTuning.standard.strings[0]) }
        #expect(!player.engine.isAuto && player.engine.string?.id == "6_E2")
        player.play(110, 6)
        #expect(player.engine.string?.id == "6_E2" && player.engine.cents == 50)
        player.engine.isAuto = true
        #expect(player.engine.target == nil)
        player.play(110, 20)
        #expect(player.engine.isTuned)
        player.engine.tuning = InstrumentTuning.ukulele[0]
        #expect(!player.engine.isTuned && player.engine.string == nil)
    }

    @Test("silence ends the note after six frames; a very soft sound is nothing")
    func silence() {
        var player = Player()
        player.play(112, 4)
        player.silence(6)
        #expect(player.engine.isHearing)
        player.silence(1)
        #expect(!player.engine.isHearing && player.engine.frequency == 0)
        player.play(112, 6, level: 0.001)
        #expect(!player.engine.isHearing)
    }

    @Test("one stray reading doesn't move the needle")
    func stray() {
        var player = Player { $0.choose(InstrumentTuning.standard.strings[1]) }
        player.play(sharp(110, by: 10), 6)
        let before = player.engine.cents
        player.play(150, 1)
        #expect(abs(player.engine.cents - before) < 0.5)
    }

    @Test("the needle goes to its place without passing it")
    func spring() {
        var spring = TunerNeedleSpring()
        var highest = 0.0
        for step in 0...125 { highest = max(highest, spring.move(to: 0.5, response: 0.3, at: Double(step) * 0.016)) }
        #expect(abs(spring.position - 0.5) < 0.001 && highest <= 0.5 + 1e-9 && spring.isAtRest(at: 0.5))
    }
}
