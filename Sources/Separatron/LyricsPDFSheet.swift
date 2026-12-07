import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import SeparatronKit

/// File > Export Lyrics as PDF: the options beside a preview of the pages,
/// redrawn at each change, then Export.
struct LyricsPDFSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lyricsPDFColumns") private var columns = 2
    @AppStorage("lyricsPDFFontSize") private var fontSize = 12.0
    @AppStorage("lyricsPDFBoldChords") private var boldChords = true
    @State private var lines: [LyricLine] = []
    @State private var chords: [ChordSpan] = []
    @State private var document: LyricsPDF.Document?
    @State private var error: String?
    let song: Song

    private var options: LyricsPDFOptions {
        LyricsPDFOptions(columns: columns, fontSize: fontSize, boldChords: boldChords)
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
                PDFPreview(data: document?.data)
                    .accessibilityLabel("Preview of the PDF")
            }
            Divider()
            HStack(spacing: Space.sm) {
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
            chords = ChordRules.load(from: song.folder.chords).map { ChordRules.clean($0) } ?? []
            render()
        }
        .onChange(of: options) { render() }
    }

    private var pagesText: String {
        guard let document else { return "" }
        return document.pages == 1 ? String(localized: "Fits on one page.") : String(localized: "\(document.pages) pages.")
    }

    private func render() {
        document = LyricsPDF.make(title: song.title, artist: song.artist, lines: lines, chords: chords, options: options)
    }

    private func export() {
        guard let document else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = ExportNaming.safe(song.title) + ".pdf"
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

/// The pages of a PDF, one under the other, scaled to the width. It stays on
/// the page it shows when the PDF is redrawn.
private struct PDFPreview: NSViewRepresentable {
    let data: Data?

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        guard context.coordinator.data != data else { return }
        context.coordinator.data = data
        let page = view.currentPage.flatMap { view.document?.index(for: $0) } ?? 0
        view.document = data.flatMap(PDFDocument.init(data:))
        if let shown = view.document?.page(at: min(page, max((view.document?.pageCount ?? 1) - 1, 0))), page > 0 { view.go(to: shown) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var data: Data?
    }
}
