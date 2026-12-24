import AppKit
import SwiftUI
import SeparatronKit

/// The guitar chord diagrams under the tracks, with the chords shown (View > Show Chord Diagrams, ⇧⌘G):
/// the chord playing in the middle, the ones before and after fading away on
/// each side, sliding along as the song plays (ChordDiagramStrip). Its own
/// checkbox turns it on and off; its top edge sets its height.
/// With a capo, the shapes played, as in the chord lane.
struct ChordDiagramPanel: View {
    static let defaultHeight: Double = 168
    static let heights: ClosedRange<Double> = 96...420

    @Environment(AppModel.self) private var model
    let song: Song
    /// The chords with a name, from the song's chords.json. Nil when there is no file.
    @State private var chords: [ChordSpan]?
    /// Precomputed display names for `chords`.
    @State private var names: [String] = []
    /// The position each chord's diagram shows: the one chosen in the song, else the first one.
    @State private var shapes: [GuitarChord?] = []
    /// The height when the drag on the top edge started.
    @State private var dragStart: Double?

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            Divider()
                // Centered on the divider, half above it and half below.
                .overlay { if model.showsChordDiagrams { resizeHandle } }
            HStack {
                Toggle("Chord Diagrams", isOn: $model.showsChordDiagrams)
                    .toggleStyle(.checkbox)
                    .help("Show how to play the chords on the guitar as the song plays (⇧⌘G)")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.lg)
            .padding(.vertical, Space.xs)
            if model.showsChordDiagrams {
                content
                    .frame(height: model.chordDiagramsHeight)
                    .padding(.bottom, Space.sm)
            }
        }
        .task(id: "\(song.id.hashValue) \(model.separation.chordsVersion) \(song.chordOffset) \(model.guitarLibraryVersion)") {
            let loaded = song.shownChords().map(ChordDiagramStrip.chords)
            chords = loaded
            names = (loaded ?? []).map { $0.name ?? "" }
            let guitar = SongGuitarChords.load(from: song.folder.guitar)
            var cache: [String: GuitarChord?] = [:]
            shapes = (loaded ?? []).map { span in
                if let cached = cache[span.chord] { return cached }
                let shape = model.guitarLibrary.shape(for: span.chord, in: guitar)
                cache[span.chord] = shape
                return shape
            }
        }
    }

    /// Drag the top edge to make the diagrams taller or shorter.
    private var resizeHandle: some View {
        Color.clear
            .frame(height: Space.sm)
            .contentShape(Rectangle())
            .pointerStyle(.rowResize)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        let start = dragStart ?? model.chordDiagramsHeight
                        dragStart = start
                        let height = start - Double(value.translation.height)
                        model.chordDiagramsHeight = min(max(height, Self.heights.lowerBound), Self.heights.upperBound)
                    }
                    .onEnded { _ in dragStart = nil }
            )
            .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        let queue = model.separation
        if let chords, !chords.isEmpty, !queue.isFindingChords(song) {
            ChordDiagramStripView(chords: chords, names: names, shapes: shapes)
        } else {
            Group {
                if queue.isFindingChords(song) {
                    let running = queue.isRunning(.chords, for: song)
                    AnalysisProgress(label: running ? String(localized: "Finding the chords…") : String(localized: "Waiting to find the chords…"),
                                     fraction: running ? queue.analysisProgress : nil, barWidth: 240)
                } else if let error = queue.chordErrors[song.id] {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .lineLimit(1)
                        .help(error)
                } else {
                    Text("No chords found in this song.")
                }
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The row of diagrams. Only this view reads the playhead, 30 times a second while playing.
/// A click goes to a chord, as a click on it in the chord lane.
private struct ChordDiagramStripView: View {
    @Environment(AppModel.self) private var model
    let chords: [ChordSpan]
    let names: [String]
    let shapes: [GuitarChord?]

    var body: some View {
        let player = model.player
        let focus = ChordDiagramStrip.focus(at: player.position, in: chords)
        let middle = Int(focus.rounded())
        GeometryReader { geometry in
            let size = geometry.size
            let layout = DiagramLayout(height: size.height)
            Canvas { context, size in
                // Whole diagrams only: none cut by the edge.
                let room = Double((size.width / 2 - layout.width / 2) / layout.pitch).rounded(.down)
                for item in ChordDiagramStrip.visible(focus: focus, count: chords.count, room: room) {
                    var diagram = context
                    let opacity = ChordDiagramStrip.opacity(distance: item.offset)
                    diagram.opacity = opacity
                    diagram.translateBy(x: size.width / 2 + CGFloat(item.offset) * layout.pitch - layout.width / 2, y: 0)
                    let name = names.indices.contains(item.index) ? names[item.index] : (chords[item.index].name ?? "")
                    let shape = shapes.indices.contains(item.index) ? shapes[item.index] : nil
                    let isPlaying = abs(item.offset) < 0.5
                    if opacity < 0.999 {
                        // In a layer, so a faded diagram fades as a whole: no string seen through its dots.
                        diagram.drawLayer { layer in
                            layout.draw(name: name, shape: shape, isPlaying: isPlaying, in: &layer)
                        }
                    } else {
                        layout.draw(name: name, shape: shape, isPlaying: isPlaying, in: &diagram)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { location in
                // The diagram clicked: its chord starts playing.
                let index = Int((focus + Double((location.x - size.width / 2) / layout.pitch)).rounded())
                guard chords.indices.contains(index) else { return }
                player.seek(to: chords[index].start)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Chord Diagrams")
        .accessibilityValue(names.indices.contains(middle) ? names[middle] : "")
    }
}

/// Where everything of one diagram goes, from the height it has: its name on
/// top, the open and muted strings, then four frets of six strings.
struct DiagramLayout {
    /// Room between two strings and between two frets.
    let stringGap: CGFloat
    let fretGap: CGFloat
    let nameHeight: CGFloat
    let markHeight: CGFloat
    /// Room at the left for the first fret's number.
    let margin: CGFloat

    init(height: CGFloat) {
        nameHeight = height * 0.2
        markHeight = height * 0.12
        fretGap = max((height - nameHeight - markHeight - Space.xs) / CGFloat(GuitarChord.fretsShown), 1)
        stringGap = fretGap * 0.78
        margin = stringGap
    }

    /// The width of one diagram, its margins on both sides.
    var width: CGFloat { stringGap * 5 + margin * 2 }
    /// From one diagram to the next.
    var pitch: CGFloat { width + stringGap * 0.5 }

    private var gridTop: CGFloat { nameHeight + markHeight }
    private func x(_ string: Int) -> CGFloat { margin + CGFloat(string) * stringGap }
    private func y(_ row: Int) -> CGFloat { gridTop + CGFloat(row) * fretGap }

    /// Where a click goes in the diagram: a string and a row (0 over the nut, 1 to
    /// `GuitarChord.fretsShown` on the frets). Nil away from the strings.
    func hit(_ point: CGPoint) -> (string: Int, row: Int)? {
        let string = Int(((point.x - x(0)) / stringGap).rounded())
        guard (0..<6).contains(string), point.y >= nameHeight else { return nil }
        if point.y < gridTop { return (string, 0) }
        let row = Int(((point.y - gridTop) / fretGap).rounded(.up))
        return (1...GuitarChord.fretsShown).contains(row) ? (string, row) : nil
    }

    func draw(name chordName: String, shape: GuitarChord?, isPlaying: Bool, in context: inout GraphicsContext) {
        let nameSize = max(nameHeight * 0.72, 9)
        let name = Text(verbatim: chordName).font(.system(size: nameSize, weight: isPlaying ? .bold : .semibold))
        context.draw(context.resolve(name.foregroundStyle(.primary)), at: CGPoint(x: width / 2, y: nameHeight / 2), anchor: .center)

        let line = max(fretGap / 40, 1)
        var grid = Path()
        for string in 0..<6 {
            grid.move(to: CGPoint(x: x(string), y: y(0)))
            grid.addLine(to: CGPoint(x: x(string), y: y(GuitarChord.fretsShown)))
        }
        for row in 0...GuitarChord.fretsShown {
            grid.move(to: CGPoint(x: x(0), y: y(row)))
            grid.addLine(to: CGPoint(x: x(5), y: y(row)))
        }
        context.stroke(grid, with: .style(.secondary), lineWidth: line)

        guard let chord = shape else {
            // No shape for this chord: its name only.
            let unknown = Text(verbatim: "?").font(.system(size: fretGap * 1.4, weight: .semibold)).foregroundStyle(.secondary)
            context.draw(context.resolve(unknown), at: CGPoint(x: width / 2, y: y(2)), anchor: .center)
            return
        }
        if chord.firstFret == 1 {
            // The nut.
            let nut = CGRect(x: x(0) - line / 2, y: y(0) - line * 4, width: x(5) - x(0) + line, height: line * 4)
            context.fill(Path(nut), with: .style(.primary))
        } else {
            let fret = Text(verbatim: "\(chord.firstFret)fr").font(.system(size: max(fretGap * 0.42, 8))).foregroundStyle(.secondary)
            context.draw(context.resolve(fret), at: CGPoint(x: x(0) - stringGap * 0.35, y: (y(0) + y(1)) / 2), anchor: .trailing)
        }

        let radius = min(stringGap, fretGap) * 0.4
        let fingerSize = max(radius * 1.15, 7)
        // Open and muted strings over the nut.
        let markRadius = min(markHeight * 0.32, radius * 0.8)
        for (string, fret) in chord.frets.enumerated() where fret <= 0 {
            let center = CGPoint(x: x(string), y: gridTop - markHeight / 2 - line * 2)
            if fret == 0 {
                context.stroke(Path(ellipseIn: CGRect(x: center.x - markRadius, y: center.y - markRadius,
                                                      width: markRadius * 2, height: markRadius * 2)),
                               with: .style(.primary), lineWidth: line * 1.5)
            } else {
                var cross = Path()
                cross.move(to: CGPoint(x: center.x - markRadius, y: center.y - markRadius))
                cross.addLine(to: CGPoint(x: center.x + markRadius, y: center.y + markRadius))
                cross.move(to: CGPoint(x: center.x + markRadius, y: center.y - markRadius))
                cross.addLine(to: CGPoint(x: center.x - markRadius, y: center.y + markRadius))
                context.stroke(cross, with: .style(.secondary), lineWidth: line * 1.5)
            }
        }

        // Barres, then the other fingers.
        var barred = Set<Int>()
        for barre in chord.barres {
            guard let strings = chord.barreStrings(barre) else { continue }
            let rowY = (y(barre - 1) + y(barre)) / 2
            let rect = CGRect(x: x(strings.lowerBound) - radius, y: rowY - radius,
                              width: x(strings.upperBound) - x(strings.lowerBound) + radius * 2, height: radius * 2)
            context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(Palette.accent))
            for string in strings where chord.frets[string] == barre { barred.insert(string) }
            finger(chord.fingers[strings.lowerBound], at: CGPoint(x: x(strings.lowerBound), y: rowY), size: fingerSize, in: &context)
        }
        for (string, fret) in chord.frets.enumerated() where fret > 0 && !barred.contains(string) {
            let center = CGPoint(x: x(string), y: (y(fret - 1) + y(fret)) / 2)
            context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                         with: .color(Palette.accent))
            finger(chord.fingers[string], at: center, size: fingerSize, in: &context)
        }
    }

    private func finger(_ finger: Int, at point: CGPoint, size: CGFloat, in context: inout GraphicsContext) {
        guard finger > 0 else { return }
        let label = Text(verbatim: "\(finger)").font(.system(size: size, weight: .semibold)).foregroundStyle(Palette.onAccent)
        context.draw(context.resolve(label), at: point, anchor: .center)
    }
}
