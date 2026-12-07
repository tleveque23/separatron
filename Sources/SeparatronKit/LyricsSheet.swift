import Foundation

/// A chord over a line of a printed sheet: its name, over a letter of the
/// line's text (counted in characters, the words joined by one space).
public struct SheetChord: Sendable, Equatable {
    public var name: String
    public var letter: Int

    public init(name: String, letter: Int) {
        self.name = name
        self.letter = letter
    }
}

/// A piece of a printed sheet, in the order of the lyrics view.
public enum SheetBlock: Sendable, Equatable {
    /// A sung line, its chords over its letters, and the chords after it.
    case line(text: String, chords: [SheetChord], trailing: [String])
    /// Chords on their own: before the first line.
    case chords([String])
    /// A new paragraph.
    case blank
}

/// The lyrics and chords on paper: the same lines, chords, and paragraphs as
/// the lyrics view, cut into pages and columns.
public enum LyricsSheet {
    public static func blocks(lines: [LyricLine], chords: [ChordSpan]) -> [SheetBlock] {
        LyricsLayout.rows(lines: lines, chords: chords).map { row in
            switch row {
            case .blank:
                return .blank
            case .chords(let spans):
                return .chords(spans.compactMap(\.name))
            case .line(_, let cells, let trailing):
                var offset = 0
                var placed: [SheetChord] = []
                for cell in cells {
                    if let chord = cell.chord { placed.append(SheetChord(name: chord, letter: offset + min(cell.letter, max(cell.text.count - 1, 0)))) }
                    offset += cell.text.count + 1
                }
                return .line(text: cells.map(\.text).joined(separator: " "), chords: placed, trailing: trailing.compactMap(\.name))
            }
        }
    }

    /// Puts blocks of these heights in columns, then pages of `columns`
    /// columns: top to bottom, then left to right. A paragraph stays in one
    /// column when it fits in one; a longer one is cut between lines. No
    /// column starts with a blank. The first page's columns are shorter (the
    /// title is over them). Returns, for each page, its columns' blocks.
    public static func paginate(heights: [Double], isBlank: [Bool], firstColumnHeight: Double, columnHeight: Double,
                                columns: Int) -> [[[Int]]] {
        let columns = max(columns, 1)
        // Paragraphs: the blocks between blanks, with the blanks before them.
        var paragraphs: [(blanks: [Int], lines: [Int])] = []
        var blanks: [Int] = []
        var current: [Int] = []
        for index in heights.indices {
            if isBlank[safe: index] == true {
                if !current.isEmpty { paragraphs.append((blanks, current)) }
                if !current.isEmpty { blanks = [] }
                current = []
                blanks.append(index)
            } else {
                current.append(index)
            }
        }
        if !current.isEmpty { paragraphs.append((blanks, current)) }

        var filled: [[Int]] = [[]]
        var used = 0.0
        func room(_ column: Int) -> Double { column < columns ? firstColumnHeight : columnHeight }
        func newColumn() {
            filled.append([])
            used = 0
        }
        func height(_ indices: [Int]) -> Double { indices.reduce(0) { $0 + heights[$1] } }
        for paragraph in paragraphs {
            let gap = filled[filled.count - 1].isEmpty ? [] : paragraph.blanks
            let size = height(paragraph.lines)
            if used + height(gap) + size <= room(filled.count - 1) {
                filled[filled.count - 1] += gap + paragraph.lines
                used += height(gap) + size
                continue
            }
            if size <= room(filled.count), !filled[filled.count - 1].isEmpty {
                newColumn()
                filled[filled.count - 1] += paragraph.lines
                used = size
                continue
            }
            // Longer than a column: cut between lines.
            if used + height(gap) <= room(filled.count - 1) {
                filled[filled.count - 1] += gap
                used += height(gap)
            }
            for line in paragraph.lines {
                if used + heights[line] > room(filled.count - 1), !filled[filled.count - 1].isEmpty { newColumn() }
                filled[filled.count - 1].append(line)
                used += heights[line]
            }
        }
        // The blanks at the end of a column are not drawn.
        filled = filled.map { column in
            var column = column
            while let last = column.last, isBlank[safe: last] == true { column.removeLast() }
            return column
        }
        return stride(from: 0, to: filled.count, by: columns).map { Array(filled[$0 ..< min($0 + columns, filled.count)]) }
    }
}
