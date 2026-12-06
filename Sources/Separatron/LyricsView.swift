import SwiftUI
import SeparatronKit

/// Tracks or Lyrics, in the song's toolbar (View > Tracks ⌘1, Lyrics ⌘2).
struct DetailModePicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Picker("Show", selection: $model.detailMode) {
            Label("Tracks", systemImage: "slider.horizontal.3").tag(AppModel.DetailMode.tracks)
            Label("Lyrics", systemImage: "text.quote").tag(AppModel.DetailMode.lyrics)
        }
        .pickerStyle(.segmented)
        .labelStyle(.iconOnly)
        .help("Show the tracks (⌘1) or the lyrics with their chords (⌘2)")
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
            } else if let lyrics, !rows.isEmpty {
                content(lyrics)
                    .safeAreaInset(edge: .top, spacing: 0) { editStatus }
            } else if queue.isFindingLyrics(song) {
                VStack(spacing: Space.md) {
                    ProgressView()
                    Text(queue.isRunning(.lyrics, for: song) && !queue.lyricsStage.isEmpty ? queue.lyricsStage : String(localized: "Waiting to find the lyrics…"))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .task(id: "\(song.id.hashValue) \(queue.lyricsVersion) \(queue.chordsVersion)") {
            let file = LyricsFile.load(from: song.folder.lyrics)
            let chords = ChordRules.load(from: song.folder.chords).map { ChordRules.clean($0) } ?? []
            lyrics = file
            rows = LyricsLayout.rows(lines: file?.lines ?? [], chords: chords)
            model.findLyricsIfNeeded(song)
        }
    }

    /// Saving corrected lyrics: their alignment on the vocals, or why it failed.
    @ViewBuilder private var editStatus: some View {
        let queue = model.separation
        if queue.isRealigning(song) {
            VStack(spacing: 0) {
                HStack(spacing: Space.sm) {
                    ProgressView()
                        .controlSize(.small)
                    Text(queue.isRunning(.realign, for: song) && !queue.lyricsStage.isEmpty ? queue.lyricsStage : String(localized: "Waiting to save the corrected lyrics…"))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Space.lg)
                .padding(.vertical, Space.sm)
                Divider()
            }
            .background(.bar)
        } else if let error = queue.editErrors[song.id] {
            VStack(spacing: 0) {
                HStack(spacing: Space.sm) {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .lineLimit(2)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button("Edit Again") { model.editAgain(song) }
                    Button("Dismiss") { queue.forgetFailedEdit(song) }
                }
                .controlSize(.small)
                .padding(.horizontal, Space.lg)
                .padding(.vertical, Space.sm)
                Divider()
            }
            .background(.bar)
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
                .frame(maxWidth: 900, alignment: .leading)
                .padding(.horizontal, Space.section)
                .padding(.vertical, Space.section)
                .frame(maxWidth: .infinity)
            }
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

    @ViewBuilder
    private func row(_ row: LyricRow, lines: [LyricLine], current: Int?, position: Double) -> some View {
        switch row {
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
