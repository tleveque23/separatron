import SwiftUI
import SeparatronKit

/// Change Chord (a double click on a chord in the lane under the tracks, or Song > Change Chord…, ⌥⌘G): a search,
/// the root, quality and bass of the chord, and its guitar positions, ← → from one to the
/// next. Save changes the chord in the song (here, or every one like it) and keeps the
/// position chosen with the song. New Position and Edit Position draw a position on the
/// diagram itself: a click on a string at a fret puts a dot, then a finger; a click over
/// the nut opens or mutes the string; its Barre checkbox makes the dots of a fret a barre. The person's positions are kept for every song
/// (`GuitarChordLibrary`). The Rust app's `chord_picker.rs` is the same.
struct ChordPickerSheet: View {
    static let diagramHeight: CGFloat = 220
    /// Between the arrows: room for the longest chord name.
    static let diagramWidth: CGFloat = 280

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let change: ChordChange
    @State private var chord: String
    @State private var query = ""
    @State private var positions: [GuitarPosition] = []
    @State private var index = 0
    @State private var everywhere = false
    /// While the search is typed in, ← and → move in it, not from one position to the next.
    @FocusState private var searching: Bool
    /// The position being made or changed, and the one it changes (nil for a new one).
    @State private var editing: (shape: GuitarChord, edited: GuitarPosition?)?
    /// The editor's Barre checkbox: it stays on before two dots are on a fret.
    @State private var hasBarre = false

    init(change: ChordChange) {
        self.change = change
        _chord = State(initialValue: change.chord)
    }

    private var parts: (root: Int, quality: String, bass: Int) {
        ChordRules.parts(of: chord) ?? (0, "maj", 0)
    }

    private var position: GuitarPosition? {
        positions.indices.contains(index) ? positions[index] : nil
    }

    private var flats: Bool { chord.contains("b") }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text(change.adding ? LocalizedStringKey("Add Chord") : "Change Chord")
                .font(.headline)
            if let editing {
                editor(editing.shape, isNew: editing.edited == nil)
            } else {
                search
                chordChoice
                Divider()
                positionsView
            }
            buttons
        }
        .padding(Space.xl)
        .frame(width: 600)
        .noInitialFocus()
        .onAppear {
            loadPositions()
            if model.chordPickerSample {
                var shape = GuitarChordEditor.blank
                // F, with its barre.
                for (string, row, taps) in [(0, 1, 1), (5, 1, 1), (3, 2, 2), (1, 3, 3), (2, 3, 4)] {
                    for _ in 0..<taps { shape = GuitarChordEditor.tap(shape, string: string, row: row, barre: true) }
                }
                edit(shape, nil)
            }
        }
    }

    // MARK: Choosing

    private var search: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            TextField("Search", text: $query, prompt: Text("Search: Am7, F#m, D/F#…"))
                .textFieldStyle(.roundedBorder)
                .focused($searching)
            if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                let results = Array(ChordPicker.search(query).prefix(20))
                if results.isEmpty {
                    Text("No chord by that name.")
                        .foregroundStyle(.secondary)
                } else {
                    chips(results.map { ($0, ChordRules.display($0) ?? $0) }, chosen: { ChordRules.isSameChord($0, chord) }) { setChord($0) }
                }
            }
        }
    }

    private var chordChoice: some View {
        let parts = self.parts
        let rootName = ChordPicker.rootName(parts.root, like: change.chord)
        return VStack(alignment: .leading, spacing: Space.sm) {
            Picker("Root", selection: Binding(get: { parts.root }, set: { root in
                setChord(ChordPicker.harte(root: root, quality: parts.quality, bass: parts.bass, like: change.chord))
            })) {
                ForEach(0..<12, id: \.self) { root in
                    Text(verbatim: ChordRules.display(ChordPicker.rootName(root, like: change.chord) + ":maj") ?? "").tag(root)
                }
            }
            .pickerStyle(.segmented)
            .buttonSizing(.flexible)
            .labelsHidden()
            chips(ChordPicker.qualities.map { ($0, ChordRules.display("\(rootName):\($0)") ?? $0) }, chosen: { $0 == parts.quality }) { quality in
                setChord(ChordPicker.harte(root: parts.root, quality: quality, bass: parts.bass, like: change.chord))
            }
            Picker("Bass", selection: Binding(get: { parts.bass }, set: { bass in
                setChord(ChordPicker.harte(root: parts.root, quality: parts.quality, bass: bass, like: change.chord))
            })) {
                Text("No Bass").tag(0)
                ForEach(1..<12, id: \.self) { bass in
                    Text(verbatim: "/" + ChordPicker.noteName(parts.root + bass, flats: rootName.contains("b"))).tag(bass)
                }
            }
            .fixedSize()
        }
    }

    private struct Chip: Identifiable {
        let value: String
        let label: String
        var id: String { value }
    }

    /// Buttons in rows that wrap: the chosen one prominent.
    private func chips(_ items: [(String, String)], chosen: @escaping (String) -> Bool,
                       action: @escaping (String) -> Void) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: Space.xs)], alignment: .leading, spacing: Space.xs) {
            ForEach(items.map { Chip(value: $0.0, label: $0.1) }) { item in
                if chosen(item.value) {
                    Button { action(item.value) } label: { Text(verbatim: item.label).frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button { action(item.value) } label: { Text(verbatim: item.label).frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                }
            }
        }
        .controlSize(.small)
    }

    private var positionsView: some View {
        VStack(spacing: Space.sm) {
            HStack(spacing: Space.md) {
                Button { step(-1) } label: { Image(systemName: "chevron.left") }
                    .keyboardShortcut(searching ? nil : KeyboardShortcut(.leftArrow, modifiers: []))
                    .disabled(positions.count < 2)
                    .help("Previous Position (←)")
                DiagramView(name: ChordRules.display(chord) ?? "", shape: position?.shape)
                    .frame(width: Self.diagramWidth, height: Self.diagramHeight)
                Button { step(1) } label: { Image(systemName: "chevron.right") }
                    .keyboardShortcut(searching ? nil : KeyboardShortcut(.rightArrow, modifiers: []))
                    .disabled(positions.count < 2)
                    .help("Next Position (→)")
            }
            .controlSize(.large)
            Text(caption)
                .font(.callout)
            Text(verbatim: position.map { GuitarChordEditor.noteNames($0.shape, flats: flats).joined(separator: " ") } ?? "")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(spacing: Space.sm) {
                Button("New Position") { edit(GuitarChordEditor.blank, nil) }
                Button("Edit Position") { if let position { edit(position.shape, position) } }
                    .disabled(position == nil)
                switch position?.origin {
                case .mine?:
                    Button("Delete Position") { remove() }
                case .corrected?:
                    Button("Restore Original") { remove() }
                default:
                    EmptyView()
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var caption: String {
        guard let position else { return String(localized: "No position yet for this chord.") }
        let place = String(localized: "Position \(index + 1) of \(positions.count)")
        switch position.origin {
        case .mine: return place + " · " + String(localized: "Yours")
        case .corrected: return place + " · " + String(localized: "Corrected")
        case .database: return place
        }
    }

    // MARK: Making a position

    private func editor(_ shape: GuitarChord, isNew: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text(isNew ? "New Position" : "Edit Position")
                .font(.callout.weight(.semibold))
            Text("Click a string at a fret to put a finger there, again to number it. Click over the nut to open or mute a string. Check Barre to hold the strings of a fret with one finger.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            DiagramView(name: ChordRules.display(chord) ?? "", shape: shape) { string, row in
                let next = row == 0 ? GuitarChordEditor.tapNut(shape, string: string, barre: hasBarre)
                    : GuitarChordEditor.tap(shape, string: string, row: row, barre: hasBarre)
                editing = (next, editing?.edited)
            }
            .frame(maxWidth: .infinity)
            .frame(height: Self.diagramHeight)
            HStack(spacing: Space.xl) {
                Spacer()
                Toggle("Barre", isOn: Binding(get: { hasBarre }, set: { on in
                    hasBarre = on
                    editing = (GuitarChordEditor.setBarre(shape, on), editing?.edited)
                }))
                .toggleStyle(.checkbox)
                Stepper("First Fret: \(shape.firstFret)", value: Binding(get: { shape.firstFret }, set: { fret in
                    editing = (GuitarChordEditor.moveFirstFret(shape, by: fret - shape.firstFret), editing?.edited)
                }), in: 1...GuitarChordEditor.highestFirstFret)
                Spacer()
            }
            Text(verbatim: GuitarChordEditor.noteNames(shape, flats: flats).joined(separator: " "))
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: Buttons

    private var buttons: some View {
        HStack(spacing: Space.md) {
            if let editing {
                Spacer()
                Button("Cancel", role: .cancel) { self.editing = nil }
                    .keyboardShortcut(.cancelAction)
                Button("Save Position") { savePosition(editing.shape, editing: editing.edited) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!GuitarChordEditor.isPlayable(editing.shape))
            } else {
                if !ChordRules.isSameChord(chord, change.chord), change.same > 1 {
                    Toggle("Change all \(change.same) \(ChordRules.display(change.chord) ?? "") chords of the song", isOn: $everywhere)
                        .toggleStyle(.checkbox)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    model.saveChordChange(change, chord: chord, shape: position?.shape, everywhere: everywhere)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    // MARK: Actions

    private func setChord(_ harte: String) {
        // Out of the search: ← and → go through the positions of the chord chosen.
        searching = false
        chord = harte
        editing = nil
        loadPositions()
    }

    /// The chord's positions, the one its diagrams show chosen.
    private func loadPositions() {
        positions = model.guitarLibrary.positions(for: chord)
        let shown = model.guitarLibrary.shape(for: chord, in: SongGuitarChords.load(from: change.guitar))
        index = shown.flatMap { shown in positions.firstIndex { $0.shape.isSamePosition(as: shown) } } ?? 0
    }

    private func edit(_ shape: GuitarChord, _ edited: GuitarPosition?) {
        hasBarre = !shape.barres.isEmpty
        editing = (shape, edited)
    }

    private func step(_ by: Int) {
        guard editing == nil, !positions.isEmpty else { return }
        index = ((index + by) % positions.count + positions.count) % positions.count
    }

    private func remove() {
        guard let position, model.guitarLibrary.remove(position, for: chord) else { return }
        model.saveGuitarLibrary()
        loadPositions()
    }

    private func savePosition(_ shape: GuitarChord, editing edited: GuitarPosition?) {
        editing = nil
        model.guitarLibrary.save(shape, for: chord, editing: edited)
        model.saveGuitarLibrary()
        positions = model.guitarLibrary.positions(for: chord)
        index = positions.firstIndex { $0.shape.isSamePosition(as: shape) } ?? 0
    }
}

/// One big diagram in the middle; with `onTap`, its clicks (a string and a row, 0 over the nut).
private struct DiagramView: View {
    let name: String
    let shape: GuitarChord?
    var onTap: ((Int, Int) -> Void)?

    var body: some View {
        GeometryReader { geometry in
            let layout = DiagramLayout(height: geometry.size.height)
            let left = (geometry.size.width - layout.width) / 2
            Canvas { context, _ in
                context.translateBy(x: left, y: 0)
                layout.draw(name: name, shape: shape, isPlaying: true, in: &context)
            }
            .contentShape(Rectangle())
            .onTapGesture { location in
                guard let onTap, let hit = layout.hit(CGPoint(x: location.x - left, y: location.y)) else { return }
                onTap(hit.string, hit.row)
            }
            .pointerStyle(onTap == nil ? nil : .link)
        }
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: name))
    }
}
