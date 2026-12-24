import AppKit
import SeparatronKit

/// How the lyrics are put on paper.
struct LyricsPDFOptions: Hashable {
    /// 1 or 2.
    var columns = 2
    /// The words' size, in points; the chords have the same.
    var fontSize = 12.0
    var boldChords = true
    /// The room over and under the text, in points.
    var topMargin = 54.0
    var bottomMargin = 54.0
    /// A Word document (.docx) instead of a PDF; the preview shows its letters, all as wide.
    var word = false

    /// The Word document's options: the same, on this paper.
    func docx(paper: CGSize) -> LyricsDocxOptions {
        LyricsDocxOptions(columns: columns, fontSize: fontSize, boldChords: boldChords, topMargin: topMargin,
                          bottomMargin: bottomMargin, paperWidth: paper.width, paperHeight: paper.height)
    }

    static let fontSizes = 8.0...24.0
    /// From 5 mm to 2 inches.
    static let margins = 14.0...144.0
}

/// A song's lyrics and chords as a PDF: the lines, the chords over their
/// letters, and the paragraphs of the lyrics view, in one or two columns,
/// black on white. Paper is not the interface: its two colors are fixed.
/// With `word`, the pages show what the Word export (`LyricsDocx`) prints: its
/// rows in Courier New, the font the document asks for.
enum LyricsPDF {
    struct Document {
        let data: Data
        let pages: Int
    }

    /// The page's side margins and the room between two columns, in points.
    static let margin: CGFloat = 54
    static let columnGap: CGFloat = 24

    /// What a block draws, from its top left, and how tall it is.
    private struct Laid {
        var height: CGFloat
        var items: [(text: NSAttributedString, at: CGPoint)]
    }

    private struct Fonts {
        let text: [NSAttributedString.Key: Any]
        let chord: [NSAttributedString.Key: Any]
        let lineHeight: CGFloat
        let chordHeight: CGFloat
        /// Between two chords, and after a line's last word.
        let space: CGFloat
        /// After each line.
        let after: CGFloat

        init(_ options: LyricsPDFOptions) {
            let size = CGFloat(options.fontSize)
            let text: NSFont, chord: NSFont
            if options.word {
                text = NSFont(name: "CourierNewPSMT", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
                chord = options.boldChords ? NSFont(name: "CourierNewPS-BoldMT", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .bold) : text
            } else {
                text = NSFont.systemFont(ofSize: size)
                chord = NSFont.systemFont(ofSize: size, weight: options.boldChords ? .bold : .regular)
            }
            self.text = [.font: text, .foregroundColor: NSColor.black]
            self.chord = [.font: chord, .foregroundColor: NSColor.black]
            lineHeight = ceil(NSLayoutManager().defaultLineHeight(for: text))
            chordHeight = ceil(NSLayoutManager().defaultLineHeight(for: chord))
            space = size * 0.6
            after = size * 0.25
        }
    }

    /// The PDF of these lyrics, on the Mac's paper size. `chords` as recorded:
    /// printed `capo` semitones lower (`Song.chordOffset`), and `details` (the key, the capo) under the title.
    static func make(title: String, artist: String, lines: [LyricLine], chords: [ChordSpan], capo: Int = 0, details: String = "", options: LyricsPDFOptions,
                     paper: CGSize = NSPrintInfo.shared.paperSize) -> Document {
        let fonts = Fonts(options)
        let size = CGFloat(options.fontSize)
        let columns = max(options.columns, 1)
        let width = (paper.width - margin * 2 - columnGap * CGFloat(columns - 1)) / CGFloat(columns)
        let blocks = LyricsSheet.blocks(lines: lines, chords: ChordRules.shapes(chords, capo: capo))
        let letters = options.docx(paper: paper).lettersPerColumn
        let laid = blocks.map { options.word ? layoutWord($0, letters: letters, fonts: fonts) : layout($0, width: width, fonts: fonts) }

        // The title and the artist over the first page; the page numbers under every page.
        let titleText = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: max(size * 1.6, 16), weight: .bold),
                                                                         .foregroundColor: NSColor.black])
        let artistText = NSAttributedString(string: artist, attributes: [.font: NSFont.systemFont(ofSize: max(size * 1.1, 11)),
                                                                           .foregroundColor: NSColor.black])
        let detailsText = NSAttributedString(string: details,
                                             attributes: [.font: NSFont.systemFont(ofSize: max(size * 1.1, 11), weight: .bold),
                                                          .foregroundColor: NSColor.black])
        let header = titleText.size().height + (artist.isEmpty ? 0 : artistText.size().height)
            + (details.isEmpty ? 0 : detailsText.size().height) + size * 1.5
        let footerFont = NSFont.systemFont(ofSize: max(size * 0.8, 9))
        let footer = ceil(NSLayoutManager().defaultLineHeight(for: footerFont)) + size
        let top = CGFloat(options.topMargin), bottom = CGFloat(options.bottomMargin)
        let column = paper.height - top - bottom - footer
        let pages = LyricsSheet.paginate(heights: laid.map { Double($0.height) }, isBlank: blocks.map { $0 == .blank },
                                         firstColumnHeight: Double(column - header), columnHeight: Double(column), columns: columns)

        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: paper)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, [kCGPDFContextTitle: title] as CFDictionary) else {
            return Document(data: Data(), pages: 0)
        }
        for (number, page) in pages.enumerated() {
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            // Drawn from the top left, like the lyrics view.
            context.translateBy(x: 0, y: paper.height)
            context.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            NSColor.white.setFill()
            CGRect(origin: .zero, size: paper).fill()
            var first = top
            if number == 0 {
                titleText.draw(at: CGPoint(x: margin, y: top))
                var y = top + titleText.size().height
                if !artist.isEmpty {
                    artistText.draw(at: CGPoint(x: margin, y: y))
                    y += artistText.size().height
                }
                if !details.isEmpty { detailsText.draw(at: CGPoint(x: margin, y: y)) }
                first += header
            }
            for (index, blocksInColumn) in page.enumerated() {
                let x = margin + CGFloat(index) * (width + columnGap)
                var y = first
                for block in blocksInColumn {
                    for item in laid[block].items { item.text.draw(at: CGPoint(x: x + item.at.x, y: y + item.at.y)) }
                    y += laid[block].height
                }
            }
            if pages.count > 1 {
                let label = NSAttributedString(string: "\(number + 1) / \(pages.count)", attributes: [.font: footerFont, .foregroundColor: NSColor.black])
                label.draw(at: CGPoint(x: (paper.width - label.size().width) / 2, y: paper.height - bottom - label.size().height))
            }
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()
        return Document(data: data as Data, pages: pages.count)
    }

    /// A block as the Word export prints it: its rows one under the other, each from the column's left.
    private static func layoutWord(_ block: SheetBlock, letters: Int, fonts: Fonts) -> Laid {
        let rows = LyricsDocx.rows(block, width: letters)
        if rows == [.blank] { return Laid(height: fonts.lineHeight, items: []) }
        var items: [(text: NSAttributedString, at: CGPoint)] = []
        var y: CGFloat = 0
        for row in rows {
            switch row {
            case .blank:
                y += fonts.lineHeight
            case .chords(let text):
                items.append((NSAttributedString(string: text, attributes: fonts.chord), CGPoint(x: 0, y: y)))
                y += fonts.chordHeight
            case .words(let text):
                items.append((NSAttributedString(string: text, attributes: fonts.text), CGPoint(x: 0, y: y)))
                y += fonts.lineHeight + fonts.after
            }
        }
        return Laid(height: y, items: items)
    }

    /// The Word document of these lyrics: the same blocks as the PDF, the chords as the shapes played with the capo.
    static func makeDocx(title: String, artist: String, lines: [LyricLine], chords: [ChordSpan], capo: Int = 0, details: String = "", options: LyricsPDFOptions,
                         paper: CGSize = NSPrintInfo.shared.paperSize) -> Data {
        let blocks = LyricsSheet.blocks(lines: lines, chords: ChordRules.shapes(chords, capo: capo))
        return LyricsDocx.document(title: title, artist: artist, details: details, blocks: blocks,
                                   options: options.docx(paper: paper))
    }

    /// A block in a column: a line too wide wraps at a word, its chords over
    /// the same letters on the part they are in, never over each other.
    private static func layout(_ block: SheetBlock, width: CGFloat, fonts: Fonts) -> Laid {
        func text(_ string: String) -> NSAttributedString { NSAttributedString(string: string, attributes: fonts.text) }
        func chord(_ string: String) -> NSAttributedString { NSAttributedString(string: string, attributes: fonts.chord) }
        switch block {
        case .blank:
            return Laid(height: fonts.lineHeight * 0.8, items: [])
        case .chords(let names):
            var items: [(text: NSAttributedString, at: CGPoint)] = []
            var x: CGFloat = 0, y: CGFloat = 0
            for name in names {
                let label = chord(name)
                if x > 0, x + label.size().width > width {
                    x = 0
                    y += fonts.chordHeight
                }
                items.append((label, CGPoint(x: x, y: y)))
                x += label.size().width + fonts.space
            }
            return Laid(height: y + fonts.chordHeight + fonts.after, items: items)
        case .line(let line, let chords, let trailing):
            let words = line.split(separator: " ").map(String.init)
            var starts: [Int] = []
            var offset = 0
            for word in words {
                starts.append(offset)
                offset += word.count + 1
            }
            // The words of each printed row.
            var rows: [[Int]] = []
            for index in words.indices {
                if let last = rows.last, text((last + [index]).map { words[$0] }.joined(separator: " ")).size().width > width {
                    rows.append([index])
                } else if rows.isEmpty {
                    rows.append([index])
                } else {
                    rows[rows.count - 1].append(index)
                }
            }
            var items: [(text: NSAttributedString, at: CGPoint)] = []
            var y: CGFloat = 0
            for (number, row) in rows.enumerated() {
                let rowText = row.map { words[$0] }.joined(separator: " ")
                let first = starts[row[0]]
                let next = number + 1 < rows.count ? starts[rows[number + 1][0]] : Int.max
                var placed: [(text: NSAttributedString, x: CGFloat)] = []
                var end = -CGFloat.greatestFiniteMagnitude
                for item in chords where item.letter >= first && item.letter < next {
                    let label = chord(item.name)
                    let x = max(text(String(rowText.prefix(item.letter - first))).size().width, end + fonts.space)
                    placed.append((label, x))
                    end = x + label.size().width
                }
                // The chords after the line, after its last word; when they
                // don't fit in the column, on their own rows under it.
                var below: [String] = []
                if number == rows.count - 1, !trailing.isEmpty {
                    var x = max(text(rowText).size().width + fonts.space * 2, end + fonts.space)
                    let labels = trailing.map(chord)
                    // Together: all after the words, or all under them.
                    if x + labels.reduce(0, { $0 + $1.size().width + fonts.space }) - fonts.space > width {
                        below = trailing
                    } else {
                        for label in labels {
                            placed.append((label, x))
                            x += label.size().width + fonts.space
                        }
                    }
                }
                let band = placed.isEmpty ? 0 : fonts.chordHeight
                items += placed.map { ($0.text, CGPoint(x: $0.x, y: y)) }
                items.append((text(rowText), CGPoint(x: 0, y: y + band)))
                y += band + fonts.lineHeight
                if !below.isEmpty {
                    let rest = layout(.chords(below), width: width, fonts: fonts)
                    items += rest.items.map { ($0.text, CGPoint(x: $0.at.x, y: y + $0.at.y)) }
                    y += rest.height - fonts.after
                }
            }
            return Laid(height: y + fonts.after, items: items)
        }
    }
}
