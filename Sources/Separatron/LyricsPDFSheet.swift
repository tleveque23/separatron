import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import SeparatronKit

/// File > Export Lyrics as PDF or Word: the format and the options beside a
/// preview of the pages, redrawn at each change, then Export.
struct LyricsPDFSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lyricsPDFColumns") private var columns = 2
    @AppStorage("lyricsPDFFontSize") private var fontSize = 12.0
    @AppStorage("lyricsPDFBoldChords") private var boldChords = true
    @AppStorage("lyricsPDFTopMargin") private var topMargin = 54.0
    @AppStorage("lyricsPDFBottomMargin") private var bottomMargin = 54.0
    @AppStorage("lyricsExportWord") private var word = false
    @State private var preview = PreviewZoom()
    @State private var lines: [LyricLine] = []
    @State private var chords: [ChordSpan] = []
    @State private var document: LyricsPDF.Document?
    @State private var error: String?
    let song: Song

    private var options: LyricsPDFOptions {
        LyricsPDFOptions(columns: columns, fontSize: fontSize, boldChords: boldChords, topMargin: topMargin, bottomMargin: bottomMargin, word: word)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Form {
                    Section {
                        Picker("Format", selection: $word) {
                            Text("PDF").tag(false)
                            Text("Word").tag(true)
                        }
                        .pickerStyle(.segmented)
                        Picker("Columns", selection: $columns) {
                            Text("One").tag(1)
                            Text("Two").tag(2)
                        }
                        .pickerStyle(.segmented)
                        LabeledContent("Font Size") {
                            Stepper("\(Int(fontSize)) pt", value: $fontSize, in: LyricsPDFOptions.fontSizes, step: 1)
                                .monospacedDigit()
                        }
                        Slider(value: $fontSize, in: LyricsPDFOptions.fontSizes, step: 1) {
                            Text("Font Size")
                        } minimumValueLabel: {
                            Image(systemName: "textformat.size.smaller")
                        } maximumValueLabel: {
                            Image(systemName: "textformat.size.larger")
                        }
                        .labelsHidden()
                        Toggle("Bold Chords", isOn: $boldChords)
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
        .task {
            lines = LyricsFile.load(from: song.folder.lyrics)?.lines ?? []
            chords = song.chords() ?? []
            render()
        }
        .task(id: options) {
            guard document != nil else { return }
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            render()
        }
    }

    private var pagesText: String {
        guard let document else { return "" }
        if word { return String(localized: "Word lays out the pages. Every letter is as wide, so the chords stay over their letters.") }
        return document.pages == 1 ? String(localized: "Fits on one page.") : String(localized: "\(document.pages) pages.")
    }

    private func render() {
        document = LyricsPDF.make(title: song.title, artist: song.artist, lines: lines, chords: chords, capo: song.chordOffset, details: song.printedDetails, options: options)
    }

    private func export() {
        guard let document else { return }
        let docx = UTType(filenameExtension: "docx") ?? .data
        let panel = NSSavePanel()
        panel.allowedContentTypes = [word ? docx : .pdf]
        panel.nameFieldStringValue = ExportNaming.safe(song.title) + (word ? ".docx" : ".pdf")
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let data = word ? LyricsPDF.makeDocx(title: song.title, artist: song.artist, lines: lines, chords: chords, capo: song.chordOffset, details: song.printedDetails, options: options)
            : document.data
        do {
            try data.write(to: url, options: .atomic)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// The top and bottom margins in millimetres or inches, as the Mac measures.
enum MarginUnit {
    static let metric = Locale.current.measurementSystem != .us
    /// Points in one unit.
    static let points = metric ? 72 / 25.4 : 72.0
    static let step = metric ? 5.0 : 0.25
    static let range = (LyricsPDFOptions.margins.lowerBound / points)...(LyricsPDFOptions.margins.upperBound / points)

    static func text(_ points: Double) -> String {
        let value = (points / self.points / step).rounded() * step
        let length = Measurement(value: value, unit: metric ? UnitLength.millimeters : .inches)
        return length.formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...2))))
    }

    /// The margin in units, on whole steps.
    static func binding(_ margin: Binding<Double>) -> Binding<Double> {
        Binding(get: { margin.wrappedValue / points },
                set: { margin.wrappedValue = min(max(($0 / step).rounded() * step, range.lowerBound), range.upperBound) * points })
    }
}

/// How large the preview shows the pages: as wide as the preview (at first),
/// a whole page, or zoomed in or out from there.
@Observable
final class PreviewZoom {
    @ObservationIgnored weak var view: PDFView?
    private(set) var showsWholePage = false

    func zoomIn() {
        guard let view, view.canZoomIn else { return }
        view.autoScales = false
        view.zoomIn(nil)
        showsWholePage = false
    }

    func zoomOut() {
        guard let view, view.canZoomOut else { return }
        view.autoScales = false
        view.zoomOut(nil)
        showsWholePage = false
    }

    func toggleWholePage() {
        guard let view else { return }
        if showsWholePage {
            view.autoScales = true
            showsWholePage = false
        } else {
            fitPage(in: view)
            showsWholePage = true
        }
    }

    /// The scale that shows the current page whole.
    func fitPage(in view: PDFView) {
        guard let page = view.currentPage ?? view.document?.page(at: 0) else { return }
        let size = page.bounds(for: view.displayBox).size
        let room = view.bounds.insetBy(dx: Space.lg, dy: Space.lg).size
        guard size.width > 0, size.height > 0 else { return }
        view.autoScales = false
        view.scaleFactor = min(room.width / size.width, room.height / size.height)
        view.go(to: page)
    }
}

/// The pages of a PDF, one under the other. It keeps its page and its zoom
/// when the PDF is redrawn.
struct PDFPreview: NSViewRepresentable {
    let data: Data?
    let zoom: PreviewZoom

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        zoom.view = view
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        zoom.view = view
        guard context.coordinator.data != data else { return }
        context.coordinator.data = data
        let page = view.currentPage.flatMap { view.document?.index(for: $0) } ?? 0
        let autoScales = view.autoScales, scale = view.scaleFactor
        view.document = data.flatMap(PDFDocument.init(data:))
        let shown = view.document?.page(at: min(page, max((view.document?.pageCount ?? 1) - 1, 0)))
        if zoom.showsWholePage {
            zoom.fitPage(in: view)
        } else if !autoScales {
            view.autoScales = false
            view.scaleFactor = scale
        }
        if let shown, page > 0 { view.go(to: shown) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var data: Data?
    }
}
