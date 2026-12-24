import Foundation

/// The song in another key: how far it is moved, in semitones, and what its key is called. The sound is
/// moved as it plays, the drums excepted (`StemKind.keepsPitch`); chords.json keeps the chords as recorded,
/// and they are shown moved: chord shown = chord recorded + key - capo.
public enum KeyRules {
    /// Half an octave each way: every key.
    public static let range = -6...6

    public static func clamped(_ semitones: Int) -> Int {
        min(max(semitones, range.lowerBound), range.upperBound)
    }

    /// "+2", "-3", "0".
    public static func label(_ semitones: Int) -> String {
        semitones > 0 ? "+\(semitones)" : "\(semitones)"
    }

    /// How well each chord fits a key, by its semitones over the tonic; any other chord counts against it.
    private static let majorFit: [Bool: [Int: Double]] = [
        false: [0: 3, 5: 2, 7: 2, 10: 0.5],
        true: [2: 1.5, 9: 1.5, 4: 1],
    ]
    private static let minorFit: [Bool: [Int: Double]] = [
        false: [7: 2, 3: 1.5, 8: 1.5, 10: 1.5],
        true: [0: 3, 5: 2, 7: 1.5],
    ]

    /// The song's key, guessed from how long each chord plays and how well it fits; the last chord counts
    /// a little more. Nil without a chord.
    public static func key(of spans: [ChordSpan]) -> (root: Int, minor: Bool)? {
        var chords: [(root: Int, minor: Bool, time: Double)] = []
        for span in spans where span.name != nil {
            let (main, _) = ChordRules.split(span.chord.trimmingCharacters(in: .whitespaces), at: "/")
            let (rootText, quality) = ChordRules.split(main, at: ":")
            guard let root = ChordRules.pitch(of: rootText) else { continue }
            chords.append((root, quality?.hasPrefix("min") == true, span.end - span.start))
        }
        guard let last = chords.last else { return nil }
        let total = chords.reduce(0) { $0 + $1.time }
        var best: (root: Int, minor: Bool, score: Double)?
        for minor in [false, true] {
            for root in 0..<12 {
                let fits = minor ? minorFit : majorFit
                var score = chords.reduce(0.0) { sum, chord in
                    sum + chord.time * (fits[chord.minor]?[(chord.root - root + 12) % 12] ?? -1)
                }
                if last.root == root, last.minor == minor { score += total * 0.3 }
                if score > best?.score ?? -.infinity { best = (root, minor, score) }
            }
        }
        return best.map { ($0.root, $0.minor) }
    }

    /// The name of a key moved by `semitones`, as a chord: "A", "F♯m".
    public static func name(_ key: (root: Int, minor: Bool), movedBy semitones: Int = 0) -> String {
        let tonic = ((key.root + semitones) % 12 + 12) % 12
        let flats = (key.minor ? ChordRules.flatMinors : ChordRules.flatMajors).contains(tonic)
        let chord = ChordRules.transpose(key.minor ? "C:min" : "C:maj", by: tonic, flats: flats)
        return ChordRules.display(chord) ?? chord
    }
}
