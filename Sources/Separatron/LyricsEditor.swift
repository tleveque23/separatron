import SwiftUI
import SeparatronKit

/// The lyrics with their chords while they are edited (Song > Edit Lyrics and
/// Chords, ⌥⌘E). A click on a chord renames, moves, or deletes it; dragging
/// it puts it on another word; + above a word or after a line adds one. The words are always ready to type in: a click puts
/// the caret there, and nothing moves; a click elsewhere ends the typing.
/// Nothing is written until Save.
///
/// The draft lives in the model and is read there each time: Save and
/// Cancel take it away while this view is still on screen.
struct LyricsEditor: View {
    @Environment(AppModel.self) private var model
    /// Where each row is, in the editor, to find the word a chord is dragged to.
    @State private var rows: [RowKey: CGRect] = [:]
    /// The chord being dragged, and where it would go.
    @State private var drag: ChordDrag?

    nonisolated static let space = "lyricsEditor"

    enum RowKey: Hashable { case intro, line(DraftLine.ID) }

    struct ChordDrag {
        var chord: DraftChord
        /// The chord's frame under the pointer, in the editor.
        var frame: CGRect
        var place: ChordPlace?
        /// Where the chord would go: the top left of its spot.
        var marker: CGPoint?
    }

    /// The draft as it is now; empty for the moment after Save or Cancel.
    private var draft: LyricsDraft { model.lyricsDraft ?? LyricsDraft(lyrics: LyricsFile(source: .edited, lines: []), chords: []) }

    var body: some View {
        ScrollViewReader { proxy in
            scroller
                // Opens at the first line the lyrics showed; they come back at the first one on screen here.
                .onScrollTargetVisibilityChange(idType: DraftLine.ID.self) { visible in
                    let lines = draft.lines
                    if let song = model.lyricsDraftSong,
                       let first = visible.compactMap({ id in lines.firstIndex { $0.id == id } }).min() {
                        model.editorTopLine = (song, first)
                    }
                }
                .onAppear {
                    model.editorTopLine = nil
                    let lines = draft.lines
                    if let top = model.lyricsTopLine, top.song == model.lyricsDraftSong, top.line > 0, lines.indices.contains(top.line) {
                        proxy.scrollTo(lines[top.line].id, anchor: .top)
                    }
                }
        }
    }

    private var scroller: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                Text("Click a chord to change it, drag it to move it, or click + to add one. Click a line to edit its words: Return cuts it in two, Delete at its start joins it to the line above.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                introRow
                ForEach(Array(draft.lines.enumerated()), id: \.element.id) { index, line in
                    lineRow(line, index: index)
                        .id(line.id)
                }
            }
            .scrollTargetLayout()
            .frame(maxWidth: 900, alignment: .leading)
            .coordinateSpace(.named(Self.space))
            .overlay(alignment: .topLeading) { dragOverlay }
            .padding(.horizontal, Space.section)
            .padding(.vertical, Space.section)
            .frame(maxWidth: .infinity)
            // A click outside the words ends the typing.
            .background {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { endTyping() }
            }
        }
    }

    // MARK: Rows

    /// The chords before the first line, and + to add one.
    private var introRow: some View {
        WordFlow(spacing: Space.lg, lineSpacing: Space.sm) {
            ForEach(draft.intro) { chord in
                chordButton(chord, at: .intro)
            }
            AddChordButton(help: "Add a chord before the first line") { add(line: nil, word: nil) }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { rows[.intro] = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Chords before the lyrics")
    }

    /// The words in a text view, ready to type in, with the chords over them.
    /// While the words are typed, the chords follow them.
    private func lineRow(_ line: DraftLine, index: Int) -> some View {
        let typing = model.lyricsTyping == line.id
        var shown = line
        if typing, var copy = model.lyricsDraft {
            copy.setText(model.lyricsTyped, ofLine: index)
            shown.chords = copy.lines[safe: index]?.chords ?? line.chords
        }
        let text = typing ? model.lyricsTyped : line.text
        let words = LyricsEdit.words(of: text)
        return LyricLineLayout(text: text) {
            LyricLineField(text: line.text, label: String(localized: "Line \(index + 1)"), wantsFocus: model.lyricsFocusRequest == line.id,
                           focusCaret: model.lyricsFocusCaret.map { Self.utf16(characters: $0, in: line.text) }) {
                if model.lyricsFocusRequest == line.id {
                    model.lyricsFocusRequest = nil
                    model.lyricsFocusCaret = nil
                }
                model.startLyricsTyping(line)
            } onType: { typed in
                model.typeLyrics(typed, inLine: line.id)
            } onBlur: {
                model.commitLyricsTyping()
            } onCancel: {
                if model.lyricsTyping == line.id { model.lyricsTyping = nil }
            } onInsertLine: {
                insertLine(after: index)
            } onDeleteLine: {
                endTyping()
                model.lyricsDraft?.deleteLine(index)
            } onSplit: { typed, caret in
                splitLine(index, typed: typed, at: caret)
            } onJoinAbove: {
                joinLine(index)
            } onJoinBelow: {
                joinLine(index + 1)
            }
            .layoutValue(key: LinePlace.self, value: .text)
            ForEach(Array(words.indices), id: \.self) { word in
                let chords = shown.chords.filter { $0.word == word }
                if chords.isEmpty {
                    AddChordButton(help: "Add a chord on this word", hidesUntilHover: true) { add(line: index, word: word) }
                        .layoutValue(key: LinePlace.self, value: .word(word, letter: 0, pushes: false))
                }
                ForEach(chords) { chord in
                    chordButton(chord, at: .word(line: index, word: word, letter: chord.letter))
                        .layoutValue(key: LinePlace.self, value: .word(word, letter: chord.letter, pushes: true))
                }
            }
            ForEach(line.trailing) { chord in
                chordButton(chord, at: .after(line: index))
                    .layoutValue(key: LinePlace.self, value: .after)
            }
            // A blank line is a paragraph break: no chords on it.
            if !words.isEmpty {
                AddChordButton(help: "Add a chord after this line") { add(line: index, word: nil) }
                    .layoutValue(key: LinePlace.self, value: .after)
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { rows[.line(line.id)] = $0 }
    }

    /// The chord being dragged, over everything, and the spot it would go to.
    @ViewBuilder
    private var dragOverlay: some View {
        if let drag {
            if let marker = drag.marker {
                Capsule()
                    .fill(Palette.accent)
                    .frame(width: Space.xs / 2, height: LyricLineText.chordBand)
                    .offset(x: marker.x - Space.xs, y: marker.y) // grid: ok where the dragged chord would land
                    .allowsHitTesting(false)
            }
            ChordLabel(chord: drag.chord)
                .shadow(radius: Space.xs)
                .offset(x: drag.frame.minX, y: drag.frame.minY) // grid: ok follows the pointer
                .allowsHitTesting(false)
        }
    }

    /// A chord, shown at a place. Its popover follows it when it moves.
    private func chordButton(_ chord: DraftChord, at place: ChordPlace) -> some View {
        ChordChip(chord: chord, isDragged: drag?.chord.id == chord.id) {
            endTyping()
            model.openDraftChord = chord.id
        } onDrag: { frame in
            dragChord(chord, to: frame)
        } onDrop: {
            dropChord()
        }
        .popover(isPresented: Binding(get: { model.openDraftChord == chord.id }, set: { if !$0 { closeChord(chord.id, shownAt: place) } }), arrowEdge: .top) {
            ChordPopover(name: chord.name, isNew: chord.span == nil && chord.name.isEmpty) { name in
                model.lyricsDraft?.rename(chord.id, to: name)
                model.openDraftChord = nil
            } onMove: { name, delta in
                if ChordRules.harte(from: name) != nil { model.lyricsDraft?.rename(chord.id, to: name) }
                model.moveOpenChord(by: delta)
            } onDelete: {
                model.openDraftChord = nil
                model.lyricsDraft?.remove(chord.id)
            }
        }
    }

    // MARK: Dragging a chord

    private func dragChord(_ chord: DraftChord, to frame: CGRect) {
        if drag == nil { endTyping() }
        let target = place(for: frame)
        drag = ChordDrag(chord: chord, frame: frame, place: target?.place, marker: target?.marker)
    }

    private func dropChord() {
        if let drag, let place = drag.place { model.lyricsDraft?.move(drag.chord.id, to: place) }
        drag = nil
    }

    /// The place for a chord dropped with this frame: the letter its left edge
    /// is over (the next word's start over a space), after the line past its
    /// last word, or before the first line.
    private func place(for frame: CGRect) -> (place: ChordPlace, marker: CGPoint)? {
        let lines = draft.lines
        // The row under the chord's middle, or the nearest one.
        let candidates = rows.filter { key, _ in
            if case .line(let id) = key { return lines.contains { $0.id == id } }
            return true
        }
        guard let (key, row) = candidates.min(by: { distance(frame.midY, $0.value) < distance(frame.midY, $1.value) }),
              distance(frame.midY, row) < LyricLineText.chordBand * 2 else { return nil }
        guard case .line(let id) = key, let index = lines.firstIndex(where: { $0.id == id }) else {
            return (.intro, CGPoint(x: max(frame.minX, row.minX) + Space.xs, y: row.minY))
        }
        let measure = LyricLineText.measure(lines[index].text, width: row.width)
        let x = frame.minX - row.minX + Space.xs / 2, y = frame.midY - row.minY
        let band = LyricLineText.chordBand, height = band + LyricLineText.lineHeight
        // The wrapped line of words nearest the chord.
        let tops = Set(measure.words.map(\.y)).sorted()
        guard let top = tops.min(by: { abs($0 + height / 2 - y) < abs($1 + height / 2 - y) }) else {
            return (.after(line: index), CGPoint(x: row.minX + Space.xs, y: row.minY))
        }
        if top == tops.last, x > measure.end.x + Space.sm {
            return (.after(line: index), CGPoint(x: row.minX + measure.end.x + Space.xl, y: row.minY + top))
        }
        let inLine = measure.words.indices.filter { measure.words[$0].y == top }
        var word = inLine.last { measure.words[$0].x <= x } ?? inLine[0]
        var letter = (measure.letters[word].lastIndex { $0 <= x }) ?? 0
        // Past a word, over the space: the next word's start.
        if x > measure.wordEnds[word], let next = inLine.first(where: { $0 > word }) {
            word = next
            letter = 0
        }
        return (.word(line: index, word: word, letter: letter), CGPoint(x: row.minX + measure.letters[word][letter], y: row.minY + top))
    }

    /// How far a height is from a row, 0 inside it.
    private func distance(_ y: CGFloat, _ row: CGRect) -> CGFloat {
        y < row.minY ? row.minY - y : y > row.maxY ? y - row.maxY : 0
    }

    // MARK: Actions

    private func add(line: Int?, word: Int?) {
        endTyping()
        model.openDraftChord = model.lyricsDraft?.addChord(line: line, word: word)
    }

    /// A chord left without a name when its popover closes is taken out.
    /// A chord moved elsewhere keeps its popover: it opens again there.
    private func closeChord(_ id: DraftChord.ID, shownAt place: ChordPlace) {
        if let now = model.lyricsDraft?.place(of: id), now != place { return }
        if model.openDraftChord == id { model.openDraftChord = nil }
        if model.lyricsDraft?.chord(id)?.name.isEmpty == true { model.lyricsDraft?.remove(id) }
    }

    /// The typing ends: the words go into the draft.
    private func endTyping() {
        NSApp.keyWindow?.makeFirstResponder(nil)
        model.commitLyricsTyping()
    }

    private func insertLine(after index: Int) {
        endTyping()
        model.lyricsDraft?.insertLine(after: index)
        model.lyricsFocusCaret = nil
        model.lyricsFocusRequest = model.lyricsDraft?.lines[safe: index + 1]?.id
    }

    /// Return: the words after the caret go on a new line below, their
    /// chords with them, and the caret goes to its start.
    private func splitLine(_ index: Int, typed: String, at caret: Int) {
        endTyping()
        let cut = String.Index(utf16Offset: min(caret, typed.utf16.count), in: typed)
        guard let id = model.lyricsDraft?.splitLine(index, text: typed, at: typed.distance(from: typed.startIndex, to: cut)) else { return }
        model.lyricsFocusCaret = 0
        model.lyricsFocusRequest = id
    }

    /// Delete at a line's start: it goes to the end of the line above, its
    /// chords with it, and the caret stays where the two meet.
    private func joinLine(_ index: Int) {
        guard index > 0, let lines = model.lyricsDraft?.lines, lines.indices.contains(index) else { return }
        endTyping()
        guard let caret = model.lyricsDraft?.joinLine(index) else { return }
        model.lyricsFocusCaret = caret
        model.lyricsFocusRequest = model.lyricsDraft?.lines[safe: index - 1]?.id
    }

    /// A place in characters, in UTF-16 as the text view counts.
    static func utf16(characters: Int, in text: String) -> Int {
        text.index(text.startIndex, offsetBy: min(max(characters, 0), text.count)).utf16Offset(in: text)
    }
}

/// + to add a chord. Over a word, it shows only while the pointer is on it.
private struct AddChordButton: View {
    let help: LocalizedStringKey
    var hidesUntilHover = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button("Add Chord", systemImage: "plus.circle", action: action)
            .labelStyle(.iconOnly)
            .font(.title3)
            .foregroundStyle(.secondary)
            .buttonStyle(.plain)
            .opacity(!hidesUntilHover || hovering ? 1 : 0)
            .onHover { hovering = $0 }
            .help(help)
    }
}

/// The name of a chord, with Delete and Done.
private struct ChordPopover: View {
    @State var name: String
    let isNew: Bool
    let onDone: (String) -> Void
    /// Moves the chord a word to the left (-1) or right (+1).
    let onMove: (String, Int) -> Void
    let onDelete: () -> Void
    @FocusState private var focused: Bool

    private var isValid: Bool { ChordRules.harte(from: name) != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            TextField("Chord", text: $name, prompt: Text(verbatim: "Am7"))
                .textFieldStyle(.roundedBorder)
                .frame(width: 160)
                .focused($focused)
                .onSubmit { if isValid { onDone(name) } }
            if !name.isEmpty && !isValid {
                Text("Write a chord like C, Am7, or G/B.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ControlGroup {
                Button("Move Left", systemImage: "arrow.left") { onMove(name, -1) }
                    .help("Move the chord to the word before (⌥⌘←)")
                Button("Move Right", systemImage: "arrow.right") { onMove(name, 1) }
                    .help("Move the chord to the word after (⌥⌘→)")
            }
            .labelStyle(.iconOnly)
            .frame(width: 160)
            .disabled(isNew)
            HStack {
                Button(isNew ? "Cancel" : "Delete", role: isNew ? .cancel : .destructive, action: onDelete)
                Spacer()
                Button("Done") { onDone(name) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isValid)
            }
        }
        .padding(Space.md)
        .onAppear { focused = true }
    }
}

/// The toolbar while editing: Cancel, Save, and Revert to Original.
struct LyricsEditToolbar: ToolbarContent {
    @Environment(AppModel.self) private var model
    let song: Song

    var body: some ToolbarContent {
        ToolbarItem {
            Menu("More", systemImage: "ellipsis") {
                Button("Revert to Original…") { model.pendingRevert = song }
                    .disabled(!model.separation.hasOriginal(song))
            }
            .menuIndicator(.hidden)
            .help("Revert to the lyrics and chords as they were found (⇧⌥⌘E)")
        }
        ToolbarItem {
            Button("Cancel") { model.cancelLyricsEdit() }
                .help("Leave without saving (⌥⌘.)")
        }
        ToolbarItem {
            Button("Save") { model.saveLyricsEdit() }
                .buttonStyle(.borderedProminent)
                .disabled(model.lyricsDraft?.isValid != true)
                .help("Save the lyrics and chords (⌘S)")
        }
    }
}

/// A chord's name in the editor, on a light fill.
private struct ChordLabel: View {
    let chord: DraftChord

    var body: some View {
        Text(chord.name.isEmpty ? " " : chord.name)
            .font(.title3.weight(.semibold))
            .foregroundStyle(chord.isValid ? AnyShapeStyle(Palette.accentText) : AnyShapeStyle(.red))
            .padding(.horizontal, Space.xs)
            .background(.quaternary, in: .rect(cornerRadius: Space.xs))
    }
}

/// A chord over the words: a click opens its popover, a drag moves it.
private struct ChordChip: View {
    let chord: DraftChord
    let isDragged: Bool
    let onClick: () -> Void
    /// The chord's frame under the pointer, in the editor.
    let onDrag: (CGRect) -> Void
    let onDrop: () -> Void
    @State private var frame: CGRect = .zero

    var body: some View {
        ChordLabel(chord: chord)
            .opacity(isDragged ? 0.3 : 1)
            .contentShape(Rectangle())
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(LyricsEditor.space)) } action: { frame = $0 }
            .onTapGesture(perform: onClick)
            .gesture(
                DragGesture(minimumDistance: Space.xs)
                    .onChanged { onDrag(frame.offsetBy(dx: $0.translation.width, dy: $0.translation.height)) }
                    .onEnded { _ in onDrop() }
            )
            .pointerStyle(isDragged ? .grabActive : .grabIdle)
            .help("Click to change this chord, drag it to move it")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Chord \(chord.name)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onClick() }
    }
}
