import SwiftUI
import SeparatronKit

/// The chords of a song in a grid, as on Chordify (View > Chord Grid, ⌘3): a cell per beat, a bar
/// line between bars, four bars in a row, each section from a new row under its colored label. A chord
/// is written where it starts. The beat playing is filled with the accent and its row stays in view.
/// A click goes to a beat, a drag over beats loops them, a double click opens Change Chord, and a
/// right click on a bar starts, changes, renames, or removes a section.
struct ChordGridView: View {
    static let metrics = ChordGridMetrics(labelWidth: Space.xxl, labelGap: Space.xs, cellGap: Space.xs, barGap: Space.md,
                                          rowHeight: 48, rowGap: Space.xs, blockGap: Space.lg, minCell: 40)
    /// Wider than this, the grid stays this wide, in the middle.
    static let maxWidth: CGFloat = 1200
    private static let barLineWidth = Space.xs
    /// How small a text gets to fit, before it takes more room or is cut.
    private static let smallestText = 0.7
    private static let unlimited = CGSize(width: CGFloat.infinity, height: CGFloat.infinity)

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let song: Song

    @State private var scroll = ScrollPosition()
    /// The part of the grid on screen, in the scroll view's content.
    @State private var visible: CGRect = .zero
    /// The bar under the mouse, for the menu of a right click.
    @State private var hoveredBar: Int?
    /// The cell under the mouse, for Change, Add and Remove Chord in the menu of a right click.
    @State private var hoveredBeat: Int?
    /// The beat a drag started on: the loop goes from it to the beat under the mouse.
    @State private var dragStart: Int?
    /// A section's label being dragged, and the bar it would start on.
    @State private var sectionDrag: (section: Int, bar: Int?)?
    /// The section whose panel is open, from a click on its label.
    @State private var panelSection: Int?
    @State private var lastClick: (time: Date, beat: Int)?

    var body: some View {
        let queue = model.separation
        let grid = model.chordGrid(of: song)
        Group {
            if queue.isFindingChords(song) {
                let running = queue.isRunning(.chords, for: song)
                AnalysisProgress(label: running ? String(localized: "Finding the chords…") : String(localized: "Waiting to find the chords…"),
                                 fraction: running ? queue.analysisProgress : nil)
                    .frame(maxWidth: 400)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if queue.isFindingTempo(song) {
                AnalysisProgress(label: String(localized: "Finding the tempo…"),
                                 fraction: queue.isRunning(.tempo, for: song) ? queue.analysisProgress : nil)
                    .frame(maxWidth: 400)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = queue.chordErrors[song.id] {
                ContentUnavailableView {
                    Label("Chords Not Found", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { queue.findChords(song) }
                }
            } else if grid.beats.isEmpty {
                ContentUnavailableView {
                    Label("No Beats", systemImage: "metronome")
                } description: {
                    Text(queue.tempoErrors[song.id] ?? String(localized: "Find the beats of this song to see its chords in a grid."))
                } actions: {
                    Button("Find Tempo") { queue.findTempo(song) }
                        .disabled(!model.canFindTempo(song))
                }
            } else if !grid.hasChords {
                ContentUnavailableView {
                    Label("No Chords", systemImage: "music.quarternote.3")
                } description: {
                    Text("Find the chords of this song to see them in a grid.")
                } actions: {
                    Button("Find Chords") { queue.findChords(song) }
                }
            } else {
                content(grid)
            }
        }
        .task(id: song.id) { model.findLyricsIfNeeded(song) }
        .alert("Guess the sections again?",
               isPresented: Binding(get: { model.pendingGuessSections != nil }, set: { if !$0 { model.pendingGuessSections = nil } })) {
            Button("Guess Again", role: .destructive) { model.confirmGuessSectionsAgain() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The sections you changed in this song will be lost.")
        }
    }

    /// Caches `ChordGridGeometry` by `(grid, width)` so 30 Hz playhead ticks don't rebuild the grid layout.
    private final class GeometryCache {
        var grid: ChordGridData?
        var width: Double = -1
        var geometry: ChordGridGeometry?

        func geometry(for grid: ChordGridData, width: Double, metrics: ChordGridMetrics) -> ChordGridGeometry {
            if let geometry, self.width == width, self.grid == grid { return geometry }
            let perRow = ChordGridRules.barsPerRow(width: width, meter: grid.meter, metrics: metrics)
            let blocks = ChordGridRules.blocks(bars: grid.bars, sections: grid.sections, perRow: perRow)
            let built = ChordGridGeometry(bars: grid.bars, blocks: blocks, meter: grid.meter, perRow: perRow,
                                          width: width, metrics: metrics)
            self.grid = grid
            self.width = width
            self.geometry = built
            return built
        }
    }

    @State private var geometryCache = GeometryCache()

    // MARK: The grid

    private func content(_ grid: ChordGridData) -> some View {
        GeometryReader { proxy in
            let width = min(Double(proxy.size.width) - 2 * Space.section, Self.maxWidth)
            let geometry = geometryCache.geometry(for: grid, width: width, metrics: Self.metrics)
            let playing = ChordGridRules.beat(at: model.player.position, in: grid.beats)
            let row = playing.flatMap { geometry.cells[$0] }.map(\.y)
            ScrollView {
                canvas(grid, geometry: geometry, playing: playing)
                    .popover(isPresented: Binding(get: { panelSection != nil }, set: { if !$0 { panelSection = nil } }),
                             attachmentAnchor: .rect(.rect(panelAnchor(geometry))), arrowEdge: .trailing) {
                        if let panelSection {
                            SectionPanel(index: panelSection) { self.panelSection = nil }
                                .environment(model)
                        }
                    }
                    .frame(width: width, height: geometry.height)
                    .padding(.horizontal, Space.section)
                    .padding(.vertical, Space.xl)
                    .frame(maxWidth: .infinity)
            }
            .scrollPosition($scroll)
            .onScrollGeometryChange(for: CGRect.self) { $0.visibleRect } action: { _, rect in visible = rect }
            .onChange(of: row) { _, row in follow(row) }
        }
    }

    /// The label of the section whose panel is open.
    private func panelAnchor(_ geometry: ChordGridGeometry) -> CGRect {
        guard let rect = geometry.labels.first(where: { $0.section == panelSection })?.rect else { return .zero }
        return CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }

    /// The section whose label is at a point.
    private func label(at point: CGPoint, in geometry: ChordGridGeometry) -> Int? {
        geometry.labels.first { $0.rect.contains(x: point.x, y: point.y) }?.section
    }

    /// The row playing stays in view: when it leaves, it goes a third of the way down.
    private func follow(_ row: Double?) {
        guard let row, visible.height > 0 else { return }
        let top = row + Space.xl
        let bottom = top + Self.metrics.rowHeight
        guard top < visible.minY || bottom > visible.maxY - Self.metrics.rowHeight else { return }
        let target = max(top - visible.height * 0.3, 0)
        if reduceMotion {
            scroll.scrollTo(y: target)
        } else {
            withAnimation(.easeInOut) { scroll.scrollTo(y: target) }
        }
    }

    /// The size of a chord's name: smaller to fit its cell, down to `smallestText`, then over the empty
    /// cells after it (`room`), and smaller again only when the next chord is too near.
    private static func nameScale(width: Double, cell: Double, room: Double) -> Double {
        let scale = max(min(cell / width, 1), smallestText)
        return width * scale <= room ? scale : room / width
    }

    private func canvas(_ grid: ChordGridData, geometry: ChordGridGeometry, playing: Int?) -> some View {
        let loop = model.player.loopRegion
        let shown = model.player.isLooping ? loop : nil
        return Canvas { context, _ in
            // Cull offscreen elements against the ScrollView's visible rect (with vertical margin).
            let hasVisible = visible.height > 0
            let minY = hasVisible ? Double(visible.minY - Space.xl - Self.metrics.rowHeight) : -Double.infinity
            let maxY = hasVisible ? Double(visible.maxY + Self.metrics.rowHeight) : Double.infinity
            for line in geometry.barLines where line.maxY >= minY && line.y <= maxY {
                let rect = CGRect(x: line.x + (line.width - Self.barLineWidth) / 2, y: line.y, width: Self.barLineWidth, height: line.height)
                context.fill(Path(roundedRect: rect, cornerRadius: Self.barLineWidth / 2), with: .style(.secondary))
            }
            for bar in grid.bars {
                guard let firstBeat = bar.cells.first?.beat, let firstFrame = geometry.cells[firstBeat],
                      firstFrame.maxY >= minY, firstFrame.y <= maxY else { continue }
                for cell in bar.cells {
                    guard let frame = geometry.cells[cell.beat] else { continue }
                    let rect = CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
                    let shape = Path(roundedRect: rect, cornerRadius: Space.xs, style: .continuous)
                    let isPlaying = cell.beat == playing
                    if isPlaying {
                        context.fill(shape, with: .color(Palette.accent))
                    } else if let shown, shown.contains(cell.time + 0.001) {
                        context.fill(shape, with: .color(Palette.accent.opacity(0.25)))
                    } else {
                        context.fill(shape, with: .style(.quaternary))
                    }
                }
            }
            // The names over every cell: a long one can go on over the empty cells after its own.
            for bar in grid.bars {
                guard let firstBeat = bar.cells.first?.beat, let firstFrame = geometry.cells[firstBeat],
                      firstFrame.maxY >= minY, firstFrame.y <= maxY else { continue }
                for (place, cell) in bar.cells.enumerated() {
                    guard let label = cell.label, let frame = geometry.cells[cell.beat] else { continue }
                    let text = context.resolve(Text(label).font(.title2.weight(.medium))
                        .foregroundStyle(cell.beat == playing ? AnyShapeStyle(Palette.onAccent) : AnyShapeStyle(.primary)))
                    let left = frame.x + Space.sm
                    let last = bar.cells[place...].dropFirst().prefix { $0.label == nil }.last ?? cell
                    let room = (geometry.cells[last.beat] ?? frame).maxX - Space.xs - left
                    let width = text.measure(in: Self.unlimited).width
                    let scale = Self.nameScale(width: width, cell: frame.maxX - Space.xs - left, room: room)
                    var scaled = context
                    scaled.translateBy(x: left, y: frame.midY)
                    scaled.scaleBy(x: scale, y: scale)
                    scaled.draw(text, at: .zero, anchor: .leading)
                }
            }
            for label in geometry.labels where label.rect.maxY >= minY && label.rect.y <= maxY {
                let rect = CGRect(x: label.rect.x, y: label.rect.y, width: label.rect.width, height: label.rect.height)
                let kind = grid.sections[label.section].kind
                context.fill(Path(roundedRect: rect, cornerRadius: Space.xs, style: .continuous),
                             with: .color(kind.color.opacity(0.35)))
                let title = context.resolve(Text(grid.titles[label.section]).font(.callout.weight(.medium)).foregroundStyle(.primary))
                // Read from the top, as on Chordify.
                var turned = context
                turned.translateBy(x: rect.midX, y: rect.midY)
                turned.rotate(by: .degrees(90))
                // A long title in a short section is smaller, then cut with an ellipsis.
                let size = title.measure(in: Self.unlimited)
                let room = rect.height - Space.xs
                let scale = max(min(room / size.width, 1), Self.smallestText)
                let width = min(size.width, room / scale)
                turned.scaleBy(x: scale, y: scale)
                turned.draw(title, in: CGRect(x: -width / 2, y: -size.height / 2, width: width, height: size.height))
            }
            // A label dragged: a line before the bar the section would start on.
            if let drag = sectionDrag, let bar = drag.bar, grid.bars.indices.contains(bar),
               let beat = grid.bars[bar].cells.first?.beat, let frame = geometry.cells[beat] {
                let rect = CGRect(x: frame.x - Self.barLineWidth * 2, y: frame.y - Space.xs, width: Self.barLineWidth * 2,
                                  height: frame.height + Space.xs * 2)
                context.fill(Path(roundedRect: rect, cornerRadius: Self.barLineWidth), with: .color(Palette.accent))
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active(let point):
                let bar = geometry.bar(atX: point.x, y: point.y, in: grid.bars)
                if bar != hoveredBar { hoveredBar = bar }
                let beat = geometry.beat(atX: point.x, y: point.y)
                if beat != hoveredBeat { hoveredBeat = beat }
            case .ended:
                break
            }
        }
        .onTapGesture { point in
            if let section = label(at: point, in: geometry), model.canChangeSections(song) {
                panelSection = section
            } else {
                click(at: point, grid: grid, geometry: geometry)
            }
        }
        .gesture(
            DragGesture(minimumDistance: Space.sm)
                .onChanged { drag in
                    // A label dragged moves its section's start, along the bars it can start on.
                    if sectionDrag != nil || (dragStart == nil && model.canChangeSections(song)),
                       let section = sectionDrag?.section ?? label(at: drag.startLocation, in: geometry) {
                        let range = SectionRules.movableBars(section, sections: grid.sections, bars: grid.bars)
                        let bar = geometry.bar(atX: max(drag.location.x, Self.metrics.labelWidth + Self.metrics.labelGap + 1),
                                               y: drag.location.y, in: grid.bars)
                        sectionDrag = (section, bar.flatMap { bar in range.map { min(max(bar, $0.lowerBound), $0.upperBound) } })
                        return
                    }
                    let start = dragStart ?? geometry.nearestBeat(toX: drag.startLocation.x, y: drag.startLocation.y)
                    dragStart = start
                    guard let start, let end = geometry.nearestBeat(toX: drag.location.x, y: drag.location.y),
                          let region = ChordGridRules.loop(from: start, to: end, in: grid.beats, duration: model.player.duration) else { return }
                    model.player.loopRegion = region
                    model.player.isLooping = true
                }
                .onEnded { _ in
                    if let drag = sectionDrag, let bar = drag.bar { model.moveSection(drag.section, toBar: bar) }
                    sectionDrag = nil
                    dragStart = nil
                }
        )
        .contextMenu {
            if let beat = hoveredBeat {
                let written = model.gridChord(atBeat: beat) != nil
                Button(written ? LocalizedStringKey("Change Chord…") : "Add Chord…") { model.editGridChord(atBeat: beat) }
                    .disabled(!model.canChangeChord(song))
                Button("Remove Chord") { model.removeGridChord(atBeat: beat) }
                    .disabled(!written || !model.canChangeChord(song))
                Divider()
            }
            SectionMenu(bar: hoveredBar)
        }
        .accessibilityElement()
        .accessibilityLabel("Chord Grid")
        .accessibilityValue(accessibilityValue(grid, playing: playing))
        .accessibilityHint("Click a beat to play from there, double-click it to change or add its chord, drag over beats to loop them. Click a section's label to change it, drag it to move where the section starts.")
    }

    /// A click goes to the beat; a second one on the same beat opens Change Chord on its chord.
    private func click(at point: CGPoint, grid: ChordGridData, geometry: ChordGridGeometry) {
        guard let beat = geometry.beat(atX: point.x, y: point.y), grid.beats.indices.contains(beat) else { return }
        let now = Date()
        if let last = lastClick, last.beat == beat, now.timeIntervalSince(last.time) < NSEvent.doubleClickInterval {
            lastClick = nil
            model.editGridChord(atBeat: beat)
            return
        }
        lastClick = (now, beat)
        model.player.seek(to: grid.beats[beat].time)
    }

    /// The section and the chords of the bar playing.
    private func accessibilityValue(_ grid: ChordGridData, playing: Int?) -> String {
        guard let playing, let place = ChordGridRules.place(ofBeat: playing, in: grid.bars) else { return "" }
        let chords = grid.bars[place.bar].cells.compactMap(\.chord)
        var unique: [String] = []
        for chord in chords where unique.last != chord { unique.append(chord) }
        let section = SectionRules.section(containingBar: place.bar, sections: grid.sections, bars: grid.bars).map { grid.titles[$0] }
        return ([section] + [unique.joined(separator: ", ")]).compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ": ")
    }
}

/// The sections of the chord grid, from a right click on a bar (`bar`) or the Song menu (the bar playing).
struct SectionMenu: View {
    @Environment(AppModel.self) private var model
    /// Nil: the bar playing, from the Song menu.
    var bar: Int?

    var body: some View {
        let song = model.selectedSong
        let enabled = model.canChangeSections(song)
        let grid = song.map { model.chordGrid(of: $0) }
        let target = bar ?? song.flatMap { model.gridBarPlaying(of: $0) }
        let section = enabled ? model.section(atBar: target) : nil
        let title = section.flatMap { index in grid?.titles[index] }
        Button("Split Section Here") { model.splitSection(atBar: target) }
            .disabled(!model.canSplitSection(atBar: target))
        if bar != nil {
            Menu("Section Kind") {
                ForEach(SectionKind.allCases) { kind in
                    Toggle(kind.title, isOn: Binding(get: { section.map { grid?.sections[$0].kind == kind } ?? false },
                                                     set: { _ in if let section { model.changeSection(section, to: kind) } }))
                }
            }
            .disabled(section == nil)
        }
        Button(title.map { String(localized: "Rename “\($0)”…") } ?? String(localized: "Rename Section…")) {
            if let section { model.renameSection(section) }
        }
        .disabled(section == nil)
        Button("Merge with Previous") { if let section { model.mergeSection(section, withNext: false) } }
            .disabled(!model.canMergeSection(section, withNext: false))
        Button("Merge with Next") { if let section { model.mergeSection(section, withNext: true) } }
            .disabled(!model.canMergeSection(section, withNext: true))
        Divider()
        Button("Guess Sections Again…") { model.guessSectionsAgain() }
            .disabled(!enabled || !(grid?.sectionsSaved ?? false))
    }
}

/// The panel a click on a section's label opens: its kind, its name, and the sections around it.
struct SectionPanel: View {
    @Environment(AppModel.self) private var model
    let index: Int
    let close: () -> Void
    @State private var name = ""

    var body: some View {
        let grid = model.selectedSong.map { model.chordGrid(of: $0) }
        if let grid, grid.sections.indices.contains(index) {
            let section = grid.sections[index]
            VStack(alignment: .leading, spacing: Space.md) {
                Text(grid.titles[index])
                    .font(.headline)
                Picker("Section Kind", selection: Binding(get: { section.kind }, set: { model.changeSection(index, to: $0) })) {
                    ForEach(SectionKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                TextField("Name", text: $name, prompt: Text(section.kind.title))
                    .onSubmit { model.saveSectionName(name, ofSection: index) }
                Divider()
                Button("Merge with Previous") {
                    model.mergeSection(index, withNext: false)
                    close()
                }
                .disabled(!model.canMergeSection(index, withNext: false))
                Button("Merge with Next") {
                    model.mergeSection(index, withNext: true)
                    close()
                }
                .disabled(!model.canMergeSection(index, withNext: true))
                Button("Split at Bar Playing") {
                    model.splitSection()
                    close()
                }
                .disabled(!model.canSplitSection() || model.section() != index)
                .help("Play or click a bar of this section, then split it there.")
            }
            .buttonStyle(.link)
            .padding(Space.lg)
            .frame(width: 260)
            .onAppear { name = section.name ?? "" }
            .onDisappear {
                // A name typed and not submitted is kept too.
                if model.selectedSong.map({ model.chordGrid(of: $0).sections.indices.contains(index) }) == true,
                   name != (section.name ?? "") {
                    model.saveSectionName(name, ofSection: index)
                }
            }
        }
    }
}

/// Rename Section: a name for a section of the grid; an empty one gives back its kind's title.
struct RenameSectionSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let rename: SectionRename
    @State private var name: String

    init(rename: SectionRename) {
        self.rename = rename
        _name = State(initialValue: rename.title)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Name", text: $name)
                } header: {
                    Text("Rename Section")
                }
            }
            .formStyle(.grouped)
            .fitsContent()

            HStack(spacing: Space.md) {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Rename") {
                    model.saveSectionName(name, for: rename)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(Space.xl)
        }
        .frame(width: 420)
        .noInitialFocus()
    }
}

extension SectionKind {
    /// The label's color in the grid: a system color per kind.
    var color: Color {
        switch self {
        case .intro: .gray
        case .verse: .blue
        case .preChorus: .teal
        case .chorus: .mint
        case .bridge: .orange
        case .solo: .purple
        case .instrumental: .cyan
        case .outro: .indigo
        case .other: .brown
        }
    }
}
