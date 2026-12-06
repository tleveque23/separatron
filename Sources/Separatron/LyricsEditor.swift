import SwiftUI
import SeparatronKit

/// The lyrics with their chords while they are edited (Song > Edit Lyrics and
/// Chords, ⌥⌘E). A click on a chord renames or deletes it; + above a word or
/// after a line adds one. The words are always ready to type in: a click puts
/// the caret there, and nothing moves; a click elsewhere ends the typing.
/// Nothing is written until Save.
///
/// The draft lives in the model and is read there each time: Save and
/// Cancel take it away while this view is still on screen.
struct LyricsEditor: View {
    @Environment(AppModel.self) private var model

    /// The draft as it is now; empty for the moment after Save or Cancel.
    private var draft: LyricsDraft { model.lyricsDraft ?? LyricsDraft(lyrics: LyricsFile(source: .edited, lines: []), chords: []) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                Text("Click a chord to change or delete it, or + to add one. Click a line to edit its words.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                introRow
                ForEach(Array(draft.lines.enumerated()), id: \.element.id) { index, line in
                    lineRow(line, index: index)
                }
            }
            .frame(maxWidth: 900, alignment: .leading)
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
                chordButton(chord)
            }
            AddChordButton(help: "Add a chord before the first line") { add(line: nil, word: nil) }
        }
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
            LyricLineField(text: line.text, label: String(localized: "Line \(index + 1)"), wantsFocus: model.lyricsFocusRequest == line.id) {
                if model.lyricsFocusRequest == line.id { model.lyricsFocusRequest = nil }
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
            }
            .layoutValue(key: ChordPlace.self, value: .text)
            ForEach(Array(words.indices), id: \.self) { word in
                let chords = shown.chords.filter { $0.word == word }
                if chords.isEmpty {
                    AddChordButton(help: "Add a chord on this word", hidesUntilHover: true) { add(line: index, word: word) }
                        .layoutValue(key: ChordPlace.self, value: .word(word, pushes: false))
                }
                ForEach(chords) { chord in
                    chordButton(chord)
                        .layoutValue(key: ChordPlace.self, value: .word(word, pushes: true))
                }
            }
            ForEach(line.trailing) { chord in
                chordButton(chord)
                    .layoutValue(key: ChordPlace.self, value: .after)
            }
            AddChordButton(help: "Add a chord after this line") { add(line: index, word: nil) }
                .layoutValue(key: ChordPlace.self, value: .after)
        }
    }

    private func chordButton(_ chord: DraftChord) -> some View {
        Button {
            model.openDraftChord = chord.id
        } label: {
            Text(chord.name.isEmpty ? " " : chord.name)
                .font(.title3.weight(.semibold))
                .foregroundStyle(chord.isValid ? AnyShapeStyle(Palette.accentText) : AnyShapeStyle(.red))
                .padding(.horizontal, Space.xs)
                .background(.quaternary, in: .rect(cornerRadius: Space.xs))
        }
        .buttonStyle(.plain)
        .help("Rename or delete this chord")
        .accessibilityLabel("Chord \(chord.name)")
        .popover(isPresented: Binding(get: { model.openDraftChord == chord.id }, set: { if !$0 { closeChord(chord.id) } }), arrowEdge: .top) {
            ChordPopover(name: chord.name, isNew: chord.span == nil && chord.name.isEmpty) { name in
                model.lyricsDraft?.rename(chord.id, to: name)
                model.openDraftChord = nil
            } onDelete: {
                model.openDraftChord = nil
                model.lyricsDraft?.remove(chord.id)
            }
        }
    }

    // MARK: Actions

    private func add(line: Int?, word: Int?) {
        model.commitLyricsTyping()
        model.openDraftChord = model.lyricsDraft?.addChord(line: line, word: word)
    }

    /// A chord left without a name when its popover closes is taken out.
    private func closeChord(_ id: DraftChord.ID) {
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
        model.lyricsFocusRequest = model.lyricsDraft?.lines[safe: index + 1]?.id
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
