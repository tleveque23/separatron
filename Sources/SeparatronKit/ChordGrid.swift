import Foundation

// MARK: The grid

/// One beat of the chord grid.
public struct ChordGridCell: Sendable, Equatable {
    /// The beat's index in the beats of the grid (`TempoRules.grid`).
    public var beat: Int
    public var time: Double
    /// The chord written in the cell, where one starts: its name, or `ChordGridRules.noChord`.
    /// Nil where the chord before goes on.
    public var label: String?
    /// The chord playing on this beat, written or not. Nil before the first chord.
    public var chord: String?

    public init(beat: Int, time: Double, label: String?, chord: String?) {
        self.beat = beat
        self.time = time
        self.label = label
        self.chord = chord
    }
}

/// One bar of the grid: a cell per beat.
public struct ChordGridBar: Sendable, Equatable {
    /// Empty places before the first cell, in a bar the song starts in the middle of (a pickup).
    public var lead: Int
    public var cells: [ChordGridCell]

    public init(lead: Int, cells: [ChordGridCell]) {
        self.lead = lead
        self.cells = cells
    }

    public var start: Double { cells.first?.time ?? 0 }
}

/// A part of the grid under one section's label: its rows of bars. The bars before the first
/// section have no section.
public struct ChordGridBlock: Sendable, Equatable {
    /// The section's index in the song's sections.
    public var section: Int?
    /// The bars of each row, by their index.
    public var rows: [[Int]]

    public init(section: Int?, rows: [[Int]]) {
        self.section = section
        self.rows = rows
    }
}

/// The chords of a song in a grid, as on Chordify: a cell per beat, bars in rows of four, each
/// section from a new row under its label. A chord is written where it starts, on the beat nearest
/// to it. The beats are the metronome's (`TempoRules.grid`), so a tempo set moves the grid too.
public enum ChordGridRules {
    /// What a cell shows where no chord plays.
    public static let noChord = "N.C."
    /// Bars in a row, when there is room.
    public static let barsPerRow = 4

    /// The number of beats in a bar: the most common length between two first beats of a bar, 4 without.
    public static func meter(of beats: [Beat]) -> Int {
        let downbeats = beats.indices.filter { beats[$0].isDownbeat }
        var counts: [Int: Int] = [:]
        for (first, next) in zip(downbeats, downbeats.dropFirst()) { counts[next - first, default: 0] += 1 }
        // The shorter length wins a tie.
        guard let best = counts.max(by: { ($0.value, -$0.key) < ($1.value, -$1.key) })?.key, (2...12).contains(best) else { return 4 }
        return best
    }

    /// The bars of the grid, with each chord on the beat nearest to where it starts. `chords` should be
    /// cleaned, and with a capo the shapes played.
    public static func bars(beats: [Beat], chords: [ChordSpan], meter: Int) -> [ChordGridBar] {
        guard !beats.isEmpty, meter > 0 else { return [] }
        // The chord written on each beat: the longest of those that start nearest to it.
        var written: [Int: (label: String, length: Double)] = [:]
        for span in chords {
            guard let label = label(of: span) else { continue }
            let beat = nearestBeat(to: span.start, in: beats)
            let length = span.end - span.start
            if let found = written[beat], found.length >= length { continue }
            written[beat] = (label, length)
        }
        // Every bar has `meter` beats, as a meter keeps them: the bars start where most first beats found are, and
        // a first beat found elsewhere (the model heard one late, or missed one) changes nothing.
        let start = phase(of: beats, meter: meter)
        var bars: [ChordGridBar] = []
        var cells: [ChordGridCell] = []
        var playing: String?
        func close() {
            guard !cells.isEmpty else { return }
            // Only the first bar can start late: the song starts in the middle of it.
            let lead = bars.isEmpty ? max(meter - cells.count, 0) : 0
            bars.append(ChordGridBar(lead: lead, cells: cells))
            cells = []
        }
        for (index, beat) in beats.enumerated() {
            if index % meter == start { close() }
            var label: String?
            if let found = written[index]?.label, found != playing {
                label = found
                playing = found
            }
            cells.append(ChordGridCell(beat: index, time: beat.time, label: label, chord: playing))
        }
        close()
        return bars
    }

    /// Where the bars start, as a place in `meter`: the one most first beats found are on; on a tie, the first one
    /// found; 0 without any.
    public static func phase(of beats: [Beat], meter: Int) -> Int {
        guard meter > 0 else { return 0 }
        var counts = [Int](repeating: 0, count: meter)
        var first: Int?
        for (index, beat) in beats.enumerated() where beat.isDownbeat {
            counts[index % meter] += 1
            if first == nil { first = index % meter }
        }
        guard let first else { return 0 }
        let most = counts.max() ?? 0
        return counts[first] == most ? first : (counts.firstIndex(of: most) ?? 0)
    }

    /// What a cell shows for a chord: its name, `noChord` for "N", nil for what can't be read.
    public static func label(of span: ChordSpan) -> String? {
        if let name = span.name { return name }
        return span.chord.trimmingCharacters(in: .whitespaces) == "N" ? noChord : nil
    }

    /// The beat nearest to `time`.
    public static func nearestBeat(to time: Double, in beats: [Beat]) -> Int {
        let after = TempoRules.firstIndex(atOrAfter: time, in: beats)
        guard after > 0 else { return 0 }
        guard after < beats.count else { return beats.count - 1 }
        return time - beats[after - 1].time <= beats[after].time - time ? after - 1 : after
    }

    /// The beat playing at `time`: the last one at or before it. Nil before the first.
    public static func beat(at time: Double, in beats: [Beat]) -> Int? {
        let index = TempoRules.firstIndex(atOrAfter: time + 0.0005, in: beats) - 1
        return index >= 0 ? index : nil
    }

    /// The bar and the cell of a beat.
    public static func place(ofBeat beat: Int, in bars: [ChordGridBar]) -> (bar: Int, cell: Int)? {
        var low = 0, high = bars.count - 1
        while low <= high {
            let middle = (low + high) / 2
            guard let first = bars[middle].cells.first?.beat else { return nil }
            if beat < first {
                high = middle - 1
            } else if beat >= first + bars[middle].cells.count {
                low = middle + 1
            } else {
                return (middle, beat - first)
            }
        }
        return nil
    }

    /// The bar playing at `time`, or the first.
    public static func bar(at time: Double, in bars: [ChordGridBar]) -> Int? {
        guard !bars.isEmpty else { return nil }
        return max((bars.lastIndex { $0.start <= time + 0.0005 }) ?? 0, 0)
    }

    /// The bar whose start is nearest to `time`: where a section starting then begins.
    public static func nearestBar(to time: Double, in bars: [ChordGridBar]) -> Int? {
        bars.indices.min { abs(bars[$0].start - time) < abs(bars[$1].start - time) }
    }

    /// The bars where each section starts, by section index. Two sections on one bar: the later one.
    public static func sectionBars(_ sections: [SongSection], in bars: [ChordGridBar]) -> [Int: Int] {
        var starts: [Int: Int] = [:]
        for (index, section) in sections.enumerated() {
            if let bar = nearestBar(to: section.start, in: bars) { starts[bar] = index }
        }
        return starts
    }

    /// The grid's blocks: rows of `perRow` bars, a new block, from a new row, at each section.
    public static func blocks(bars: [ChordGridBar], sections: [SongSection], perRow: Int = barsPerRow) -> [ChordGridBlock] {
        let perRow = max(perRow, 1)
        let starts = sectionBars(sections, in: bars)
        var blocks: [ChordGridBlock] = []
        var block = ChordGridBlock(section: nil, rows: [])
        for bar in bars.indices {
            if let section = starts[bar] {
                if !block.rows.isEmpty { blocks.append(block) }
                block = ChordGridBlock(section: section, rows: [[bar]])
            } else if let last = block.rows.last, last.count < perRow {
                block.rows[block.rows.count - 1].append(bar)
            } else {
                block.rows.append([bar])
            }
        }
        if !block.rows.isEmpty { blocks.append(block) }
        return blocks
    }

    /// Bars in a row for a width: four while a cell is at least `minCell` wide, else two, else one.
    public static func barsPerRow(width: Double, meter: Int, metrics: ChordGridMetrics) -> Int {
        for count in [barsPerRow, 2] where ChordGridGeometry.cellWidth(width: width, perRow: count, meter: meter, metrics: metrics) >= metrics.minCell {
            return count
        }
        return 1
    }

    /// The loop over the beats from `first` to `last`, both played.
    public static func loop(from first: Int, to last: Int, in beats: [Beat], duration: Double) -> LoopRegion? {
        guard beats.indices.contains(first), beats.indices.contains(last) else { return nil }
        let low = min(first, last), high = max(first, last)
        let end = high + 1 < beats.count ? beats[high + 1].time : duration
        return LoopRegion(from: beats[low].time, to: end, duration: duration)
    }
}

// MARK: Where everything goes

/// The grid's sizes, in points.
public struct ChordGridMetrics: Sendable, Equatable {
    /// The section labels' column, and the space after it.
    public var labelWidth: Double
    public var labelGap: Double
    /// Between two cells of a bar, and between two bars (where the bar line is).
    public var cellGap: Double
    public var barGap: Double
    public var rowHeight: Double
    public var rowGap: Double
    /// Between two sections.
    public var blockGap: Double
    /// Narrower cells: fewer bars in a row.
    public var minCell: Double

    public init(labelWidth: Double, labelGap: Double, cellGap: Double, barGap: Double, rowHeight: Double,
                rowGap: Double, blockGap: Double, minCell: Double) {
        self.labelWidth = labelWidth
        self.labelGap = labelGap
        self.cellGap = cellGap
        self.barGap = barGap
        self.rowHeight = rowHeight
        self.rowGap = rowGap
        self.blockGap = blockGap
        self.minCell = minCell
    }
}

public struct GridRect: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midY: Double { y + height / 2 }

    public func contains(x px: Double, y py: Double) -> Bool {
        px >= x && px < maxX && py >= y && py < maxY
    }
}

/// Where every cell, bar line, and section label of the grid goes for a width. The Mac app draws it in a
/// Canvas, the Rust app in its own; both find the cell under the mouse here.
public struct ChordGridGeometry: Sendable, Equatable {
    public struct Label: Sendable, Equatable {
        public var block: Int
        public var section: Int
        public var rect: GridRect
    }

    public struct Row: Sendable, Equatable {
        public var block: Int
        public var bars: [Int]
        public var rect: GridRect
    }

    public let perRow: Int
    public let cellWidth: Double
    public let width: Double
    public let height: Double
    /// Each beat's cell, by beat index.
    public private(set) var cells: [Int: GridRect] = [:]
    /// The line before each bar that doesn't start a row.
    public private(set) var barLines: [GridRect] = []
    public private(set) var labels: [Label] = []
    public private(set) var rows: [Row] = []
    /// The empty places of a pickup bar.
    public private(set) var leads: [GridRect] = []
    /// Beat indices grouped by row index, so hit-testing scans only one row (~16 cells) instead of all cells.
    private var rowBeats: [[Int]] = []

    /// The width of a cell with `perRow` bars of `meter` beats in `width`.
    public static func cellWidth(width: Double, perRow: Int, meter: Int, metrics: ChordGridMetrics) -> Double {
        let places = Double(perRow * meter)
        let gaps = Double(perRow - 1) * metrics.barGap + Double(perRow * (meter - 1)) * metrics.cellGap
        return (width - metrics.labelWidth - metrics.labelGap - gaps) / max(places, 1)
    }

    public init(bars: [ChordGridBar], blocks: [ChordGridBlock], meter: Int, perRow: Int, width: Double, metrics: ChordGridMetrics) {
        self.perRow = perRow
        self.width = width
        let cell = max(Self.cellWidth(width: width, perRow: perRow, meter: meter, metrics: metrics), 1)
        cellWidth = cell
        let barWidth = Double(meter) * cell + Double(meter - 1) * metrics.cellGap
        let left = metrics.labelWidth + metrics.labelGap
        var y = 0.0
        for (blockIndex, block) in blocks.enumerated() {
            if blockIndex > 0 { y += metrics.blockGap }
            let top = y
            for (rowIndex, row) in block.rows.enumerated() {
                if rowIndex > 0 { y += metrics.rowGap }
                rows.append(Row(block: blockIndex, bars: row,
                                rect: GridRect(x: left, y: y, width: width - left, height: metrics.rowHeight)))
                var beatsInRow: [Int] = []
                for (place, barIndex) in row.enumerated() {
                    let barX = left + Double(place) * (barWidth + metrics.barGap)
                    if place > 0 {
                        barLines.append(GridRect(x: barX - metrics.barGap, y: y, width: metrics.barGap, height: metrics.rowHeight))
                    }
                    let bar = bars[barIndex]
                    for slot in 0..<(bar.lead + bar.cells.count) {
                        let rect = GridRect(x: barX + Double(slot) * (cell + metrics.cellGap), y: y, width: cell, height: metrics.rowHeight)
                        if slot < bar.lead {
                            leads.append(rect)
                        } else {
                            let beat = bar.cells[slot - bar.lead].beat
                            cells[beat] = rect
                            beatsInRow.append(beat)
                        }
                    }
                }
                rowBeats.append(beatsInRow)
                y += metrics.rowHeight
            }
            if let section = block.section {
                labels.append(Label(block: blockIndex, section: section,
                                    rect: GridRect(x: 0, y: top, width: metrics.labelWidth, height: y - top)))
            }
        }
        height = y
    }

    /// The beat whose cell is at a point, nil between cells.
    public func beat(atX x: Double, y: Double) -> Int? {
        guard let rowIndex = rowIndex(atY: y), rowIndex < rowBeats.count else { return nil }
        for beat in rowBeats[rowIndex] {
            if let rect = cells[beat], rect.contains(x: x, y: y) { return beat }
        }
        return nil
    }

    /// The beat nearest to a point in a row, for a drag that crosses a gap or leaves the grid.
    public func nearestBeat(toX x: Double, y: Double) -> Int? {
        if let beat = beat(atX: x, y: y) { return beat }
        guard let rowIndex = nearestRowIndex(toY: y), rowIndex < rowBeats.count else { return nil }
        // Of two as near, the earlier beat.
        return rowBeats[rowIndex].min { a, b in
            guard let ra = cells[a], let rb = cells[b] else { return a < b }
            return (abs(ra.x + ra.width / 2 - x), a) < (abs(rb.x + rb.width / 2 - x), b)
        }
    }

    private func rowIndex(atY y: Double) -> Int? {
        var low = 0
        var high = rows.count
        while low < high {
            let mid = (low + high) / 2
            let rect = rows[mid].rect
            if y < rect.y {
                high = mid
            } else if y >= rect.maxY {
                low = mid + 1
            } else {
                return mid
            }
        }
        return nil
    }

    private func nearestRowIndex(toY y: Double) -> Int? {
        guard !rows.isEmpty else { return nil }
        var low = 0
        var high = rows.count
        while low < high {
            let mid = (low + high) / 2
            if rows[mid].rect.y <= y { low = mid + 1 } else { high = mid }
        }
        let candidate = min(max(low - 1, 0), rows.count - 1)
        if candidate + 1 < rows.count,
           distance(rows[candidate + 1].rect, y) < distance(rows[candidate].rect, y) {
            return candidate + 1
        }
        return candidate
    }

    /// The bar at a point, for the menu of a right click.
    public func bar(atX x: Double, y: Double, in bars: [ChordGridBar]) -> Int? {
        guard let beat = nearestBeat(toX: x, y: y) else { return nil }
        return ChordGridRules.place(ofBeat: beat, in: bars)?.bar
    }

    private func distance(_ rect: GridRect, _ y: Double) -> Double {
        y < rect.y ? rect.y - y : y >= rect.maxY ? y - rect.maxY : 0
    }
}
