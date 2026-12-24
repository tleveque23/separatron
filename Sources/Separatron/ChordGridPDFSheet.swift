import AppKit
import SwiftUI
import UniformTypeIdentifiers
import SeparatronKit

/// How the chord grid is put on paper.
struct ChordGridPDFOptions: Hashable {
    /// 1 or 2.
    var columns = 1
    /// The chord names' size, in points; the grid grows with it.
    var fontSize = 12.0
    /// The room over and under the grid, in points.
    var topMargin = 54.0
    var bottomMargin = 54.0
}

/// A song's chord grid as a PDF: its sections, bars and chords as in the Chord Grid view, in one or two
/// columns, black on white, with the title, the artist, the capo and the tempo over the first page.
enum ChordGridPDFDocument {
    /// The page's side margins and the room between two columns, in points.
    static let margin: CGFloat = 54
    static let columnGap: CGFloat = 24
    /// A chord's name is made smaller to fit, down to this, then goes on over the empty cells after it.
    private static let smallestText: CGFloat = 0.7
    /// A section's title is made smaller to fit its label, down to this, then cut.
    private static let smallestLabel: CGFloat = 0.75

    static func make(title: String, artist: String, grid: ChordGridData, capo: Int, tempo: Double?, options: ChordGridPDFOptions,
                     paper: CGSize = NSPrintInfo.shared.paperSize) -> LyricsPDF.Document {
        let size = CGFloat(options.fontSize)
        let columns = max(options.columns, 1)
        let width = (paper.width - margin * 2 - columnGap * CGFloat(columns - 1)) / CGFloat(columns)
        let metrics = ChordGridPDF.metrics(fontSize: Double(size))
        let perRow = ChordGridRules.barsPerRow(width: Double(width), meter: grid.meter, metrics: metrics)
        let blocks = ChordGridRules.blocks(bars: grid.bars, sections: grid.sections, perRow: perRow)

        func text(_ string: String, _ font: NSFont) -> NSAttributedString {
            NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: NSColor.black])
        }
        let titleText = text(title, .systemFont(ofSize: max(size * 1.6, 16), weight: .bold))
        let artistText = text(artist, .systemFont(ofSize: max(size * 1.1, 11)))
        var details: [String] = []
        if capo != 0 { details.append(String(localized: "Capo \(capo)")) }
        if let tempo { details.append("\(TempoRules.label(tempo)) BPM") }
        let detailsText = text(details.joined(separator: " · "), .systemFont(ofSize: max(size * 1.1, 11), weight: .bold))
        let header = titleText.size().height + (artist.isEmpty ? 0 : artistText.size().height)
            + (details.isEmpty ? 0 : detailsText.size().height) + size * 1.5
        let footerFont = NSFont.systemFont(ofSize: max(size * 0.8, 9))
        let footer = ceil(NSLayoutManager().defaultLineHeight(for: footerFont)) + size
        let top = CGFloat(options.topMargin), bottom = CGFloat(options.bottomMargin)
        let column = paper.height - top - bottom - footer
        let pages = ChordGridPDF.pages(blocks: blocks, metrics: metrics, firstColumnHeight: Double(column - header),
                                       columnHeight: Double(column), columns: columns)

        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: paper)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, [kCGPDFContextTitle: title] as CFDictionary) else {
            return LyricsPDF.Document(data: Data(), pages: 0)
        }
        let chordFont = NSFont.systemFont(ofSize: size, weight: .semibold)
        let labelFont = NSFont.systemFont(ofSize: size * 0.8, weight: .semibold)
        for (number, page) in pages.enumerated() {
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            // Drawn from the top left, like the grid.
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
            for (index, pieces) in page.enumerated() {
                let x = margin + CGFloat(index) * (width + columnGap)
                var y = first
                for (place, piece) in pieces.enumerated() {
                    if place > 0 { y += CGFloat(metrics.blockGap) }
                    let geometry = ChordGridGeometry(bars: grid.bars, blocks: [piece.block], meter: grid.meter, perRow: perRow,
                                                     width: Double(width), metrics: metrics)
                    draw(geometry, grid: grid, at: CGPoint(x: x, y: y), context: context, chordFont: chordFont, labelFont: labelFont)
                    y += CGFloat(geometry.height)
                }
            }
            if pages.count > 1 {
                let label = text("\(number + 1) / \(pages.count)", footerFont)
                label.draw(at: CGPoint(x: (paper.width - label.size().width) / 2, y: paper.height - bottom - label.size().height))
            }
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()
        return LyricsPDF.Document(data: data as Data, pages: pages.count)
    }

    /// One piece of a section: its label, its cells, its bar lines and its chords, from `origin`.
    private static func draw(_ geometry: ChordGridGeometry, grid: ChordGridData, at origin: CGPoint, context: CGContext,
                             chordFont: NSFont, labelFont: NSFont) {
        func rect(_ r: GridRect) -> CGRect { CGRect(x: origin.x + r.x, y: origin.y + r.y, width: r.width, height: r.height) }
        let corner = chordFont.pointSize * 0.2
        for label in geometry.labels {
            let box = rect(label.rect)
            NSColor(white: 0.85, alpha: 1).setFill()
            NSBezierPath(roundedRect: box, xRadius: corner, yRadius: corner).fill()
            // Read from the top, as in the grid; a long title in a short section is smaller, down to
            // `smallestLabel`, then cut with an ellipsis, as in the grid.
            let room = box.height - corner * 2
            func attributed(_ string: String) -> NSAttributedString {
                NSAttributedString(string: string, attributes: [.font: labelFont, .foregroundColor: NSColor.black])
            }
            var title = attributed(grid.titles[label.section])
            var scale = max(min(room / max(title.size().width, 1), 1), smallestLabel)
            var letters = Array(grid.titles[label.section])
            while title.size().width * scale > room, letters.count > 1 {
                letters.removeLast()
                title = attributed(String(letters).trimmingCharacters(in: .whitespaces) + "…")
            }
            scale = min(scale, room / max(title.size().width, 1))
            let measured = title.size()
            context.saveGState()
            context.translateBy(x: box.midX, y: box.midY)
            context.rotate(by: .pi / 2)
            context.scaleBy(x: scale, y: scale)
            title.draw(at: CGPoint(x: -measured.width / 2, y: -measured.height / 2))
            context.restoreGState()
        }
        for line in geometry.barLines {
            let box = rect(line)
            NSColor.black.setFill()
            CGRect(x: box.midX - 0.6, y: box.minY, width: 1.2, height: box.height).fill() // grid: ok a hairline between bars
        }
        let unlimited = CGSize(width: CGFloat.infinity, height: CGFloat.infinity)
        for bar in grid.bars {
            for (place, cell) in bar.cells.enumerated() {
                guard let frame = geometry.cells[cell.beat] else { continue }
                let box = rect(frame)
                let path = NSBezierPath(roundedRect: box.insetBy(dx: 0.25, dy: 0.25), xRadius: corner, yRadius: corner)
                NSColor(white: 0.95, alpha: 1).setFill()
                path.fill()
                NSColor(white: 0.7, alpha: 1).setStroke()
                path.lineWidth = 0.5
                path.stroke()
                guard let label = cell.label else { continue }
                let name = NSAttributedString(string: label, attributes: [.font: chordFont, .foregroundColor: NSColor.black])
                let measured = name.boundingRect(with: unlimited).size
                let left = box.minX + chordFont.pointSize * 0.3
                let last = bar.cells[place...].dropFirst().prefix { $0.label == nil }.last ?? cell
                let room = (geometry.cells[last.beat].map(rect) ?? box).maxX - corner - left
                let fits = box.maxX - corner - left
                var scale = max(min(fits / max(measured.width, 1), 1), smallestText)
                if measured.width * scale > room { scale = room / max(measured.width, 1) }
                context.saveGState()
                context.translateBy(x: left, y: box.midY)
                context.scaleBy(x: scale, y: scale)
                name.draw(at: CGPoint(x: 0, y: -measured.height / 2))
                context.restoreGState()
            }
        }
    }
}

/// File > Export > Chord Grid as PDF: the options beside a preview of the pages, redrawn at each change,
/// then Export.
struct ChordGridPDFSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("chordGridPDFColumns") private var columns = 1
    @AppStorage("chordGridPDFFontSize") private var fontSize = 12.0
    @AppStorage("chordGridPDFTopMargin") private var topMargin = 54.0
    @AppStorage("chordGridPDFBottomMargin") private var bottomMargin = 54.0
    @State private var preview = PreviewZoom()
    @State private var document: LyricsPDF.Document?
    @State private var error: String?
    let song: Song

    private var options: ChordGridPDFOptions {
        ChordGridPDFOptions(columns: columns, fontSize: fontSize, topMargin: topMargin, bottomMargin: bottomMargin)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Form {
                    Section {
                        Picker("Columns", selection: $columns) {
                            Text("One").tag(1)
                            Text("Two").tag(2)
                        }
                        .pickerStyle(.segmented)
                        LabeledContent("Font Size") {
                            Stepper("\(Int(fontSize)) pt", value: $fontSize, in: ChordGridPDF.fontSizes, step: 1)
                                .monospacedDigit()
                        }
                        Slider(value: $fontSize, in: ChordGridPDF.fontSizes, step: 1) {
                            Text("Font Size")
                        } minimumValueLabel: {
                            Image(systemName: "textformat.size.smaller")
                        } maximumValueLabel: {
                            Image(systemName: "textformat.size.larger")
                        }
                        .labelsHidden()
                        LabeledContent("Top Margin") {
                            Stepper(MarginUnit.text(topMargin), value: MarginUnit.binding($topMargin), in: MarginUnit.range, step: MarginUnit.step)
                                .monospacedDigit()
                        }
                        LabeledContent("Bottom Margin") {
                            Stepper(MarginUnit.text(bottomMargin), value: MarginUnit.binding($bottomMargin), in: MarginUnit.range, step: MarginUnit.step)
                                .monospacedDigit()
                        }
                    } header: {
                        Text("“\(song.title)”")
                    } footer: {
                        Text(pagesText)
                            .foregroundStyle(.secondary)
                    }
                }
                .formStyle(.grouped)
                .frame(width: 288)
                Divider()
                PDFPreview(data: document?.data, zoom: preview)
                    .accessibilityLabel("Preview of the PDF")
            }
            Divider()
            HStack(spacing: Space.sm) {
                ControlGroup {
                    Button("Zoom Out", systemImage: "minus.magnifyingglass") { preview.zoomOut() }
                        .keyboardShortcut("-")
                        .help("Zoom out of the preview (⌘-)")
                    Button("Zoom In", systemImage: "plus.magnifyingglass") { preview.zoomIn() }
                        .keyboardShortcut("+")
                        .help("Zoom in on the preview (⌘+)")
                }
                .fixedSize()
                Button(preview.showsWholePage ? "Page Width" : "Whole Page") { preview.toggleWholePage() }
                    .keyboardShortcut("0")
                    .help(preview.showsWholePage ? "Show the pages as wide as the preview (⌘0)" : "Show a whole page in the preview (⌘0)")
                if let error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Export…") { export() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(document == nil)
            }
            .padding(Space.lg)
        }
        .frame(width: 920, height: 720)
        .noInitialFocus()
        .task(id: options) {
            if document != nil {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
            }
            render()
        }
    }

    private var pagesText: String {
        guard let document else { return "" }
        return document.pages == 1 ? String(localized: "Fits on one page.") : String(localized: "\(document.pages) pages.")
    }

    private func render() {
        document = ChordGridPDFDocument.make(title: song.title, artist: song.artist, grid: model.chordGrid(of: song), capo: song.capo,
                                             tempo: model.tempo(of: song), options: options)
    }

    private func export() {
        guard let document else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = ExportNaming.safe(song.title) + " - " + String(localized: "Chord Grid") + ".pdf"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try document.data.write(to: url, options: .atomic)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
