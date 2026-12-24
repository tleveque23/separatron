import SwiftUI
import SeparatronKit

/// The chords under the tracks, when View > Show Chords is on: one box per
/// chord, the one playing filled with the accent. Lined up with the waveforms
/// when the view is zoomed in enough to read every chord (ChordScale); else
/// across the whole width, scrolling past its own playhead.
/// A click on a box moves the playhead to that chord, and its diagram to the
/// middle of the row; a double click opens Change Chord on it.
struct ChordLane: View {
    static let height: CGFloat = 44
    private static let playheadWidth: CGFloat = 1.5

    @Environment(AppModel.self) private var model
    let song: Song
    /// Under the tracks, the chords line up with the waveforms when the zoom
    /// lets them be read. Elsewhere (lyrics), they keep their own scale.
    var followsTimeline = true
    /// Inside another bar (beside the player under the lyrics): no divider or background of its own.
    var isEmbedded = false
    /// The chords from the song's chords.json, cleaned. Nil when there is no file.
    @State private var spans: [ChordSpan]?
    /// Precomputed display names for each span (avoids reparsing Harte strings at 30 Hz).
    @State private var names: [String?] = []
    /// The points each chord needs to show its whole name.
    @State private var labelWidths: [Double] = []
    /// Precomputed accessibility summary so it isn't rebuilt at 30 Hz.
    @State private var accessibilitySummary = ""

    var body: some View {
        let queue = model.separation
        VStack(spacing: 0) {
            if !isEmbedded { Divider() }
            GeometryReader { geometry in
                let alignedX = max(model.rulerFrame.minX - geometry.frame(in: .global).minX, 0)
                let alignedWidth = max(min(model.rulerFrame.width, geometry.size.width - alignedX), 0)
                // Found again: the old chords go away while the new ones are found.
                if let spans, !spans.isEmpty, !queue.isFindingChords(song) {
                    let aligned = followsTimeline && ChordScale.canFollowTimeline(
                        spans: spans, window: model.timeline, duration: model.player.duration,
                        width: Double(alignedWidth), labelWidths: labelWidths
                    )
                    if aligned {
                        ChordLaneBoxes(spans: spans, names: names, labelWidths: labelWidths,
                                       followsTimeline: true, accessibilitySummary: accessibilitySummary)
                            .frame(width: alignedWidth)
                            .padding(.leading, alignedX)
                    } else {
                        ChordLaneBoxes(spans: spans, names: names, labelWidths: labelWidths,
                                       followsTimeline: false, accessibilitySummary: accessibilitySummary)
                            .padding(.horizontal, Space.lg)
                    }
                } else {
                    status
                        .padding(.horizontal, Space.lg)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                }
            }
            .frame(height: Self.height)
            .padding(.vertical, Space.sm)
        }
        .background(isEmbedded ? AnyShapeStyle(.clear) : AnyShapeStyle(.bar))
        .task(id: "\(song.id.hashValue) \(queue.chordsVersion) \(song.chordOffset)") {
            let loaded = song.shownChords()
            let displayNames = (loaded ?? []).map(\.name)
            spans = loaded
            names = displayNames
            labelWidths = displayNames.map { Self.labelWidth($0 ?? "") }
            accessibilitySummary = displayNames.compactMap { $0 }.prefix(40).joined(separator: ", ")
            model.findChordsIfNeeded(song)
        }
    }

    // MARK: The boxes

    /// The box a name needs: the text in the label's font, its margins, and the gap between boxes.
    static func labelWidth(_ name: String) -> Double {
        let size = NSFont.preferredFont(forTextStyle: .callout).pointSize
        let font = NSFont.systemFont(ofSize: size, weight: .semibold)
        let text = (name as NSString).size(withAttributes: [.font: font]).width
        return ceil(text) + Double(Space.sm + Space.xs)
    }

    // MARK: Not ready

    @ViewBuilder private var status: some View {
        let queue = model.separation
        if queue.isFindingChords(song) {
            let running = queue.isRunning(.chords, for: song)
            AnalysisProgress(label: running ? String(localized: "Finding the chords…") : String(localized: "Waiting to find the chords…"),
                             fraction: running ? queue.analysisProgress : nil, barWidth: 240)
        } else if let error = queue.chordErrors[song.id] {
            HStack(spacing: Space.sm) {
                Label(error, systemImage: "exclamationmark.triangle")
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                    .help(error)
                Button("Try Again") { queue.findChords(song) }
                    .controlSize(.small)
            }
        } else if spans?.isEmpty == true {
            Text("No chords found in this song.")
                .foregroundStyle(.secondary)
        } else {
            Button("Find Chords") { queue.findChords(song) }
                .controlSize(.small)
        }
    }
}

/// Isolated subview that reads `player.position` at 30 Hz so `ChordLane` itself stays static.
private struct ChordLaneBoxes: View {
    private static let playheadWidth: CGFloat = 1.5

    @Environment(AppModel.self) private var model
    let spans: [ChordSpan]
    let names: [String?]
    let labelWidths: [Double]
    let followsTimeline: Bool
    let accessibilitySummary: String
    @State private var lastClick: (time: Date, location: CGPoint, index: Int)?

    var body: some View {
        let player = model.player
        let window = model.timeline
        let position = player.position
        let playing = ChordRules.index(at: position, in: spans)
        GeometryReader { geometry in
            let scale = ChordScale(spans: spans, window: window, duration: player.duration, position: position,
                                   width: Double(geometry.size.width), labelWidths: labelWidths, allowsTimeline: followsTimeline)
            Canvas { context, size in
                for (index, span) in spans.enumerated() {
                    guard index < names.count, let name = names[index] else { continue }
                    let left = CGFloat(scale.x(of: span.start))
                    let right = CGFloat(scale.x(of: span.end))
                    guard right > 0, left < size.width else { continue }
                    let rect = CGRect(x: left + 1, y: 0, width: max(right - left - 2, 1), height: size.height)
                    let shape = Path(roundedRect: rect, cornerRadius: Space.xs, style: .continuous)
                    let isPlaying = index == playing
                    context.fill(shape, with: isPlaying ? .color(Palette.accent) : .style(.quaternary))
                    let label = context.resolve(Text(name).font(.callout.weight(.semibold))
                        .foregroundStyle(isPlaying ? AnyShapeStyle(Palette.onAccent) : AnyShapeStyle(.primary)))
                    let textSize = label.measure(in: size)
                    guard textSize.width + Space.sm <= rect.width else { continue }
                    // The name stays in view while the start of a long chord scrolls away.
                    let x = min(max(rect.minX, 0) + Space.xs, rect.maxX - textSize.width - Space.xs)
                    context.draw(label, at: CGPoint(x: x, y: rect.midY), anchor: .leading)
                }
                if !scale.followsTimeline, player.hasTracks {
                    // Its own playhead, where the boxes scroll past it.
                    let x = CGFloat(scale.x(of: position))
                    context.fill(Path(CGRect(x: x - Self.playheadWidth / 2, y: 0, width: Self.playheadWidth, height: size.height)), with: .color(.primary))
                }
            }
            .overlay { if scale.followsTimeline { PlayheadLine() } }
            .contentShape(Rectangle())
            .onTapGesture { location in
                let now = Date()
                if let last = lastClick, now.timeIntervalSince(last.time) < NSEvent.doubleClickInterval,
                   hypot(location.x - last.location.x, location.y - last.location.y) < Space.sm {
                    lastClick = nil
                    if spans.indices.contains(last.index), last.index < names.count, names[last.index] != nil {
                        model.changeChord(at: ChordDiagramStrip.chords(Array(spans[..<last.index])).count)
                    }
                    return
                }
                let time = scale.time(atX: Double(location.x))
                guard let index = ChordRules.index(at: time, in: spans) else { return }
                lastClick = (now, location, index)
                player.seek(to: spans[index].start)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Chords")
        .accessibilityValue(accessibilitySummary)
    }
}
