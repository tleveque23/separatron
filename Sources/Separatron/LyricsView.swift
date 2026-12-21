import SwiftUI
import SeparatronKit

/// Tracks, Lyrics, or Chord Grid, in the song's toolbar (View > Tracks ⌘1, Lyrics ⌘2, Chord Grid ⌘3).
struct DetailModePicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Picker("Show", selection: $model.detailMode) {
            Label("Tracks", systemImage: "slider.horizontal.3").tag(AppModel.DetailMode.tracks)
            Label("Lyrics", systemImage: "text.quote").tag(AppModel.DetailMode.lyrics)
            Label("Chord Grid", systemImage: "square.grid.3x3").tag(AppModel.DetailMode.grid)
        }
        .pickerStyle(.segmented)
        .labelStyle(.iconOnly)
        .help("Show the tracks (⌘1), the lyrics with their chords (⌘2), or the chords in a grid (⌘3)")
    }
}

/// The lyrics of a song, with each chord above the word sung when it starts.
/// The line being sung is bright and stays a third of the way down; a click on
/// a line moves the playhead to it.
struct LyricsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let song: Song
    /// Nil until read; read again when a new file is written.
    @State private var lyrics: LyricsFile?
    @State private var rows: [LyricRow] = []

    var body: some View {
        let queue = model.separation
        Group {
            if model.isEditingLyrics {
                LyricsEditor()
            } else if queue.isFindingLyrics(song) {
                // Found again: the old lyrics go away while the new ones are found.
                let running = queue.isRunning(.lyrics, for: song)
                AnalysisProgress(label: running && !queue.lyricsStage.isEmpty ? queue.lyricsStage : String(localized: "Waiting to find the lyrics…"),
                                 fraction: running ? queue.analysisProgress : nil)
                    .frame(maxWidth: 400)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let lyrics, !rows.isEmpty {
                content(lyrics)
            } else if let error = queue.lyricsErrors[song.id] {
                ContentUnavailableView {
                    Label("Lyrics Not Found", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { queue.findLyrics(song) }
                }
            } else {
                ContentUnavailableView {
                    Label("No Lyrics", systemImage: "text.quote")
                } description: {
                    Text(lyrics == nil ? "Find the lyrics in the vocals of this song." : "No singing was heard in this song.")
                } actions: {
                    Button(lyrics == nil ? "Find Lyrics" : "Try Again") { queue.findLyrics(song) }
                }
            }
        }
        .task(id: "\(song.id.hashValue) \(queue.lyricsVersion) \(queue.chordsVersion) \(song.capo) \(queue.isFindingChords(song))") {
            let file = LyricsFile.load(from: song.folder.lyrics)
            // While the chords are found again, the lyrics show none.
            let chords = queue.isFindingChords(song) ? [] : song.shownChords() ?? []
            lyrics = file
            rows = LyricsLayout.rows(lines: file?.lines ?? [], chords: chords)
            model.findLyricsIfNeeded(song)
        }
        .onDisappear {
            model.lyricsTopLine = nil
            model.editorTopLine = nil
        }
    }

    private func content(_ lyrics: LyricsFile) -> some View {
        let position = model.player.position
        let current = LyricsLayout.lineIndex(at: position, in: lyrics.lines)
        let currentRow = rows.firstIndex { row in
            if case .line(let index, _, _) = row { index == current } else { false }
        }
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    ForEach(rows.indices, id: \.self) { index in
                        row(rows[index], lines: lyrics.lines, current: current, position: position)
                            .id(index)
                    }
                }
                .scrollTargetLayout()
                .frame(maxWidth: 900, alignment: .leading)
                .padding(.horizontal, Space.section)
                .padding(.vertical, Space.section)
                .frame(maxWidth: .infinity)
            }
            // The editor opens at the first line on screen, and the lyrics come back where it was.
            .onScrollTargetVisibilityChange(idType: Int.self) { visible in
                if let line = firstLine(in: visible, of: lyrics) { model.lyricsTopLine = (song.id, line) }
            }
            .onAppear { restoreTop(lyrics, proxy: proxy) }
            .onChange(of: currentRow) { _, row in
                guard let row else { return }
                if reduceMotion {
                    proxy.scrollTo(row, anchor: UnitPoint(x: 0.5, y: 0.3))
                } else {
                    withAnimation(.easeInOut) { proxy.scrollTo(row, anchor: UnitPoint(x: 0.5, y: 0.3)) }
                }
            }
        }
    }

    /// Sung lines are counted from the first one, as in the editor, which leaves out the blank lines before it.
    private func leadingBlanks(_ lyrics: LyricsFile) -> Int {
        lyrics.lines.prefix { $0.words.isEmpty }.count
    }

    /// The first sung line among the rows on screen.
    private func firstLine(in visible: [Int], of lyrics: LyricsFile) -> Int? {
        guard let top = visible.min() else { return nil }
        for index in rows.indices.dropFirst(top) {
            if case .line(let line, _, _) = rows[index] { return max(line - leadingBlanks(lyrics), 0) }
        }
        return nil
    }

    /// Back from the editor: the first line it showed goes to the top.
    private func restoreTop(_ lyrics: LyricsFile, proxy: ScrollViewProxy) {
        guard let top = model.editorTopLine else { return }
        model.editorTopLine = nil
        guard top.song == song.id else { return }
        let line = top.line + leadingBlanks(lyrics)
        let row = rows.firstIndex { if case .line(let index, _, _) = $0 { index >= line } else { false } }
        // The intro's chords stay in view above the first line.
        guard let row, top.line > 0 else { return }
        proxy.scrollTo(row, anchor: .top)
    }

    @ViewBuilder
    private func row(_ row: LyricRow, lines: [LyricLine], current: Int?, position: Double) -> some View {
        switch row {
        case .blank:
            // A new paragraph: a space, as between two verses.
            Color.clear
                .frame(height: Space.lg)
                .accessibilityHidden(true)
        case .chords(let spans):
            WordFlow(spacing: Space.lg, lineSpacing: Space.sm) {
                ForEach(spans.indices, id: \.self) { index in
                    Text(spans[index].name ?? "")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Palette.accentText)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { if let first = spans.first { model.player.seek(to: first.start) } }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Chords \(spans.compactMap(\.name).joined(separator: ", "))")
        case .line(let index, let cells, let trailing):
            let line = lines[index]
            let sung = index == current ? LyricsLayout.wordsSung(at: position, in: line) : 0
            let hasChords = !trailing.isEmpty || cells.contains { $0.chord != nil }
            WordFlow(spacing: Space.sm, lineSpacing: Space.sm) {
                ForEach(cells.indices, id: \.self) { cell in
                    VStack(alignment: .leading, spacing: 0) {
                        if hasChords {
                            Text(cells[cell].chord ?? " ")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(Palette.accentText)
                                // Over the letter it starts on.
                                .padding(.leading, lead(cells[cell]))
                        }
                        Text(cells[cell].text)
                            .font(.largeTitle.weight(.medium))
                            .foregroundStyle(style(line: index, current: current, word: cell, sung: sung))
                    }
                }
                // Chords played after the line, before the next one, after its last word.
                ForEach(trailing.indices, id: \.self) { chord in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(trailing[chord].name ?? "")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Palette.accentText)
                        Text(verbatim: " ")
                            .font(.largeTitle.weight(.medium))
                            .accessibilityHidden(true)
                    }
                    // As far apart as in a row of chords (WordFlow adds Space.sm).
                    .padding(.leading, chord == 0 ? Space.md : Space.lg - Space.sm)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { model.player.seek(to: max(line.start - 0.3, 0)) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(trailing.isEmpty ? line.text : "\(line.text), \(String(localized: "then")) \(trailing.compactMap(\.name).joined(separator: ", "))")
            .accessibilityHint("Click to play from this line")
            .accessibilityAddTraits(index == current ? .isSelected : [])
        }
    }

    /// How far into its word a cell's chord starts: the width of the letters before it.
    private func lead(_ cell: LyricCell) -> CGFloat {
        guard cell.letter > 0 else { return 0 }
        let before = String(cell.text.prefix(cell.letter))
        return NSAttributedString(string: before, attributes: [.font: LyricLineText.font]).size().width
    }

    /// Sung words of the line being sung are bright, the rest of it a step back,
    /// other lines further back.
    private func style(line: Int, current: Int?, word: Int, sung: Int) -> AnyShapeStyle {
        guard line == current else { return AnyShapeStyle(.tertiary) }
        return word < sung ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary)
    }
}

/// Words left to right, onto the next line when the row is full.
struct WordFlow: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                // Bottom-aligned: words share a baseline whether or not they carry a chord.
                subviews[index].place(at: CGPoint(x: x, y: y + row.height - size.height), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].items.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].items.isEmpty {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append(index)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.items.isEmpty }
    }
}
