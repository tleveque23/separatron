import Foundation

/// A part of a section of the chord grid in one column of paper: some of its rows, under its label;
/// `continued` when the section began in the column before.
public struct ChordGridPDFPiece: Sendable, Equatable {
    public var block: ChordGridBlock
    public var continued: Bool

    public init(block: ChordGridBlock, continued: Bool) {
        self.block = block
        self.continued = continued
    }
}

/// The chord grid on paper (File > Export > Chord Grid as PDF): the grid's sizes from the text size, the
/// bars a row holds in a column, and the sections in columns and pages. A section stays in one column when
/// it fits in one; a longer one is cut between rows, its label again over the rest.
public enum ChordGridPDF {
    /// The text sizes people can choose, in points.
    public static let fontSizes = 8.0...24.0

    /// The grid's sizes for chord names of `fontSize` points: everything grows with the text.
    public static func metrics(fontSize size: Double) -> ChordGridMetrics {
        ChordGridMetrics(labelWidth: size * 1.8, labelGap: size * 0.4, cellGap: size * 0.2, barGap: size * 0.6,
                         rowHeight: size * 2.2, rowGap: size * 0.2, blockGap: size, minCell: size * 1.8)
    }

    /// How tall `rows` rows of the grid are.
    public static func height(rows: Int, metrics: ChordGridMetrics) -> Double {
        rows > 0 ? Double(rows) * metrics.rowHeight + Double(rows - 1) * metrics.rowGap : 0
    }

    /// Puts the sections (`blocks`, from `ChordGridRules.blocks`) in columns, then pages of `columns` columns:
    /// top to bottom, then left to right. A section goes whole to the next column when it doesn't fit in what
    /// is left of this one but fits in a column; a section taller than a column is cut between rows. The
    /// first page's columns are shorter (the title is over them). Returns, for each page, its columns' pieces.
    public static func pages(blocks: [ChordGridBlock], metrics: ChordGridMetrics, firstColumnHeight: Double,
                             columnHeight: Double, columns: Int) -> [[[ChordGridPDFPiece]]] {
        let columns = max(columns, 1)
        var filled: [[ChordGridPDFPiece]] = [[]]
        var used = 0.0
        func room(_ column: Int) -> Double { column < columns ? firstColumnHeight : columnHeight }
        func newColumn() {
            filled.append([])
            used = 0
        }
        for block in blocks {
            var rows = block.rows
            var continued = false
            while !rows.isEmpty {
                let empty = filled[filled.count - 1].isEmpty
                let gap = empty ? 0 : metrics.blockGap
                let here = room(filled.count - 1)
                let whole = height(rows: rows.count, metrics: metrics)
                if used + gap + whole <= here {
                    filled[filled.count - 1].append(ChordGridPDFPiece(block: ChordGridBlock(section: block.section, rows: rows), continued: continued))
                    used += gap + whole
                    break
                }
                // Whole in the next column, rather than cut.
                if !empty, whole <= room(filled.count) {
                    newColumn()
                    continue
                }
                var fit = 0
                while fit < rows.count, used + gap + height(rows: fit + 1, metrics: metrics) <= here { fit += 1 }
                if fit == 0 {
                    if !empty {
                        newColumn()
                        continue
                    }
                    // A row taller than a column: alone in it.
                    fit = 1
                }
                filled[filled.count - 1].append(ChordGridPDFPiece(block: ChordGridBlock(section: block.section, rows: Array(rows.prefix(fit))),
                                                                  continued: continued))
                rows.removeFirst(fit)
                continued = true
                newColumn()
            }
        }
        if filled.count > 1, filled[filled.count - 1].isEmpty { filled.removeLast() }
        return stride(from: 0, to: filled.count, by: columns).map { Array(filled[$0..<min($0 + columns, filled.count)]) }
    }
}
