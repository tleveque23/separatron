import Foundation

/// A chord as a guitar in standard tuning plays it, for its diagram.
/// Strings go from the low E to the high E. In JSON as the Rust app writes it.
public struct GuitarChord: Codable, Hashable, Sendable {
    /// The strings, low E first: E2 A2 D3 G3 B3 E4, as MIDI notes.
    public static let tuning = [40, 45, 50, 55, 59, 64]
    /// The frets a diagram shows.
    public static let fretsShown = 4

    /// The fret of the diagram's first row: 1 at the nut.
    public var firstFret: Int
    /// One per string: -1 muted, 0 open, 1 the diagram's first row (`firstFret`).
    public var frets: [Int]
    /// One per string: the finger on it (1 index … 4 little), 0 none or not known.
    public var fingers: [Int]
    /// The rows (as `frets`) one finger holds across several strings.
    public var barres: [Int]

    public init(firstFret: Int, frets: [Int], fingers: [Int], barres: [Int]) {
        self.firstFret = firstFret
        self.frets = frets
        self.fingers = fingers
        self.barres = barres
    }

    /// The notes it sounds, low to high, as MIDI notes.
    public var notes: [Int] {
        frets.indices.compactMap { string in
            let fret = frets[string]
            guard fret >= 0 else { return nil }
            return Self.tuning[string] + (fret == 0 ? 0 : fret + firstFret - 1)
        }
    }

    /// Where a barre goes: the strings it covers, from the first one held at its row to the last.
    public func barreStrings(_ barre: Int) -> ClosedRange<Int>? {
        let held = frets.indices.filter { frets[$0] == barre }
        guard let first = held.first, let last = held.last, last > first else { return nil }
        return first...last
    }

    /// The fret each string is held at from the nut: -1 muted, 0 open.
    public var absoluteFrets: [Int] {
        frets.map { $0 <= 0 ? $0 : $0 + firstFret - 1 }
    }

    /// The same position: the same strings held at the same frets from the nut, whatever the fingers.
    public func isSamePosition(as other: GuitarChord) -> Bool {
        absoluteFrets == other.absoluteFrets
    }
}

/// The guitar chord for each chord the app shows, from chords-db (MIT), made by
/// `tools/make_guitar_chords.py` (the Rust app reads the same table).
public enum GuitarChords {
    /// The chord for a Harte chord ("G:maj/3"), nil for "N" or a chord with no shape.
    /// A slash chord with no shape of its own gets the chord's shape, without its bass.
    public static func chord(for harte: String) -> GuitarChord? {
        positions(for: harte).first
    }

    /// Every position of a chord in the table, the one shown first, then the others up the neck.
    /// A slash chord with no position of its own gets the chord's, without its bass.
    public static func positions(for harte: String) -> [GuitarChord] {
        guard let parts = ChordRules.parts(of: harte) else { return [] }
        return table["\(parts.root) \(parts.quality) \(parts.bass)"] ?? table["\(parts.root) \(parts.quality) 0"] ?? []
    }

    /// Every position of every chord, by "root quality bass", the first one shown first.
    static let table: [String: [GuitarChord]] = {
        var table: [String: [GuitarChord]] = [:]
        for line in GuitarChordTable.text.split(separator: "\n") where !line.hasPrefix("#") {
            let fields = line.split(separator: " ")
            guard fields.count == 7, let firstFret = Int(fields[3]) else { continue }
            let frets = fields[4].map { $0 == "x" ? -1 : Int(String($0)) ?? 0 }
            let fingers = fields[5].map { Int(String($0)) ?? 0 }
            let barres = fields[6] == "-" ? [] : fields[6].split(separator: ",").compactMap { Int($0) }
            table["\(fields[0]) \(fields[1]) \(fields[2])", default: []]
                .append(GuitarChord(firstFret: firstFret, frets: frets, fingers: fingers, barres: barres))
        }
        return table
    }()
}

/// The chord diagrams in a row, the chord playing in the middle and the
/// others fading away on each side. The row slides to the next chord just
/// before it starts, and is on it when it does.
public enum ChordDiagramStrip {
    /// How long the row takes to slide to the next chord, in seconds.
    public static let slide = 0.25
    /// The opacity of a diagram by its distance from the middle, in chords.
    public static let opacities = [1, 0.55, 0.3, 0.15]

    /// The chords to show: those with a name, in order.
    public static func chords(_ spans: [ChordSpan]) -> [ChordSpan] {
        spans.filter { $0.name != nil }
    }

    /// Which chord is in the middle at `time`: the one playing, from its very start (where a
    /// click on it goes), or the last one before a gap; between two while the row slides to the next.
    public static func focus(at time: Double, in chords: [ChordSpan]) -> Double {
        guard let index = chords.lastIndex(where: { $0.start <= time }), chords.indices.contains(index + 1) else {
            return Double(playing(at: time, in: chords))
        }
        let next = chords[index + 1].start
        // A chord shorter than the slide is still in the middle when it starts.
        let slide = min(slide, next - chords[index].start)
        guard slide > 0 else { return Double(index) }
        let progress = min(max((time - (next - slide)) / slide, 0), 1)
        // Eases in and out.
        return Double(index) + progress * progress * (3 - 2 * progress)
    }

    /// The chord playing at `time`, the one the chord lane lights: from its very start, not
    /// while the row slides to it. The first one before any starts.
    public static func playing(at time: Double, in chords: [ChordSpan]) -> Int {
        chords.lastIndex { $0.start <= time } ?? 0
    }

    /// The opacity of a diagram `distance` chords from the middle: 0 past the last one shown.
    public static func opacity(distance: Double) -> Double {
        let distance = abs(distance)
        let index = Int(distance)
        guard index < opacities.count else { return 0 }
        let next = index + 1 < opacities.count ? opacities[index + 1] : 0
        return opacities[index] + (next - opacities[index]) * (distance - Double(index))
    }

    /// The chords drawn: their index and their offset from the middle, in chords.
    /// `room` is how many diagrams fit on each side of the middle one.
    public static func visible(focus: Double, count: Int, room: Double) -> [(index: Int, offset: Double)] {
        let reach = min(room, Double(opacities.count))
        let first = max(Int((focus - reach).rounded(.down)), 0)
        let last = min(Int((focus + reach).rounded(.up)), count - 1)
        guard first <= last else { return [] }
        return (first...last).compactMap { index in
            let offset = Double(index) - focus
            return abs(offset) <= reach && opacity(distance: offset) > 0 ? (index, offset) : nil
        }
    }
}
