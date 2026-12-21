import Foundation
import Testing
@testable import SeparatronKit

private func block(_ section: Int?, _ rows: Int, from first: Int = 0) -> ChordGridBlock {
    ChordGridBlock(section: section, rows: (0..<rows).map { [first + $0] })
}

@Test func chordGridPDFSizes() {
    let metrics = ChordGridPDF.metrics(fontSize: 10)
    #expect(metrics == ChordGridMetrics(labelWidth: 18, labelGap: 4, cellGap: 2, barGap: 6, rowHeight: 22, rowGap: 2, blockGap: 10, minCell: 18))
    #expect(ChordGridPDF.height(rows: 3, metrics: metrics) == 70)
    #expect(ChordGridPDF.height(rows: 0, metrics: metrics) == 0)
    // At 12 pt on Letter paper (612 pt, margins of 54, 24 between columns): 4 bars of 4 beats in one column,
    // 2 in each of two.
    let twelve = ChordGridPDF.metrics(fontSize: 12)
    #expect(ChordGridRules.barsPerRow(width: 504, meter: 4, metrics: twelve) == 4)
    #expect(ChordGridRules.barsPerRow(width: 240, meter: 4, metrics: twelve) == 2)
    #expect(ChordGridRules.barsPerRow(width: 240, meter: 4, metrics: ChordGridPDF.metrics(fontSize: 24)) == 1)
}

@Test func chordGridPDFPages() {
    let metrics = ChordGridPDF.metrics(fontSize: 10)
    // Rows of 22 with 2 between: 2 rows are 46 high, 3 are 70, 4 are 94. Columns of 60 on the first page, then 100.
    let pages = ChordGridPDF.pages(blocks: [block(nil, 2), block(0, 3, from: 2), block(1, 6, from: 5)], metrics: metrics,
                                   firstColumnHeight: 60, columnHeight: 100, columns: 2)
    #expect(pages.count == 2 && pages.map(\.count) == [2, 2])
    // The first section alone; the second too tall for what is left, and for a first page's column: cut.
    #expect(pages[0][0] == [ChordGridPDFPiece(block: block(nil, 2), continued: false)])
    #expect(pages[0][1] == [ChordGridPDFPiece(block: block(0, 2, from: 2), continued: false)])
    #expect(pages[1][0] == [ChordGridPDFPiece(block: block(0, 1, from: 4), continued: true),
                            ChordGridPDFPiece(block: block(1, 2, from: 5), continued: false)])
    #expect(pages[1][1] == [ChordGridPDFPiece(block: block(1, 4, from: 7), continued: true)])

    // A section that fits in a column goes whole to the next one.
    let moved = ChordGridPDF.pages(blocks: [block(0, 3), block(1, 3, from: 3)], metrics: metrics, firstColumnHeight: 100,
                                   columnHeight: 100, columns: 2)
    #expect(moved.count == 1 && moved[0].map { $0.map(\.block.rows.count) } == [[3], [3]])
    // In one column, with room: one after the other, 10 apart.
    let together = ChordGridPDF.pages(blocks: [block(0, 1), block(1, 2, from: 1)], metrics: metrics, firstColumnHeight: 100,
                                      columnHeight: 100, columns: 1)
    #expect(together.count == 1 && together[0] == [[ChordGridPDFPiece(block: block(0, 1), continued: false),
                                                    ChordGridPDFPiece(block: block(1, 2, from: 1), continued: false)]])
    // Nothing: one empty page.
    #expect(ChordGridPDF.pages(blocks: [], metrics: metrics, firstColumnHeight: 60, columnHeight: 100, columns: 2) == [[[]]])
}
