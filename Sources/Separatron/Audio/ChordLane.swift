import SwiftUI
import SeparatronKit

/// The chords under the tracks, when View > Show Chords is on. On the left,
/// the chord playing now and the next one; on the right, one box per chord,
/// lined up with the waveforms when every name fits (ChordScale), else scrolling
/// past its own playhead. The chord playing is filled with the accent.
/// A click on a box moves the playhead to that chord.
struct ChordLane: View {
    static let height: CGFloat = 44
    private static let playheadWidth: CGFloat = 1.5

    @Environment(AppModel.self) private var model
    let song: Song
    /// The chords from the song's chords.json, cleaned. Nil when there is no file.
    @State private var spans: [ChordSpan]?

    var body: some View {
        let queue = model.separation
        VStack(spacing: 0) {
            Divider()
            GeometryReader { geometry in
                let origin = geometry.frame(in: .global).minX
                let laneX = max(model.rulerFrame.minX - origin, 0)
                let laneWidth = max(min(model.rulerFrame.width, geometry.size.width - laneX), 0)
                HStack(spacing: 0) {
                    header
                        .frame(width: max(laneX - Space.md, 0), alignment: .leading)
                        .padding(.trailing, Space.md)
                    Group {
                        if let spans, !spans.isEmpty {
                            boxes(spans)
                        } else {
                            status
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        }
                    }
                    .frame(width: laneWidth)
                    Spacer(minLength: 0)
                }
            }
            .frame(height: Self.height)
            .padding(.vertical, Space.sm)
        }
        .background(.bar)
        .task(id: "\(song.id.hashValue) \(queue.chordsVersion)") {
            spans = ChordRules.load(from: song.folder.chords).map { ChordRules.clean($0) }
            model.findChordsIfNeeded(song)
        }
    }

    // MARK: Now and next

    private var header: some View {
        let position = model.player.position
        let now = spans.flatMap { list in ChordRules.index(at: position, in: list).flatMap { list[$0].name } }
        let next = spans.flatMap { ChordRules.next(after: position, in: $0)?.name }
        return HStack(alignment: .firstTextBaseline, spacing: Space.md) {
            Label("Chords", systemImage: "music.quarternote.3")
                .labelStyle(.iconOnly)
                .foregroundStyle(.secondary)
            Text(now ?? "–")
                .font(.title.weight(.semibold))
                .foregroundStyle(now == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(Palette.accentText))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
                .animation(.default, value: now)
            if let next {
                Text("then \(next)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.leading, Space.lg)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Chord now: \(now ?? String(localized: "none"))")
    }

    // MARK: The boxes

    private func boxes(_ spans: [ChordSpan]) -> some View {
        let player = model.player
        let window = model.timeline
        let playing = ChordRules.index(at: player.position, in: spans)
        return GeometryReader { geometry in
            let scale = ChordScale(spans: spans, window: window, duration: player.duration,
                                   position: player.position, width: Double(geometry.size.width))
            Canvas { context, size in
                let lastTime = scale.time(atX: Double(size.width))
                for (index, span) in spans.enumerated() {
                    guard let name = span.name, span.end > scale.start, span.start < lastTime else { continue }
                    let left = CGFloat(scale.x(of: span.start))
                    let right = CGFloat(scale.x(of: span.end))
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
                    let x = CGFloat(scale.x(of: player.position))
                    context.fill(Path(CGRect(x: x - Self.playheadWidth / 2, y: 0, width: Self.playheadWidth, height: size.height)), with: .color(.primary))
                }
            }
            .overlay { if scale.followsTimeline { PlayheadLine() } }
            .contentShape(Rectangle())
            .onTapGesture { location in
                let time = scale.time(atX: Double(location.x))
                if let index = ChordRules.index(at: time, in: spans) { player.seek(to: spans[index].start) }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Chords")
        .accessibilityValue(spans.compactMap(\.name).prefix(40).joined(separator: ", "))
    }

    // MARK: Not ready

    @ViewBuilder private var status: some View {
        let queue = model.separation
        if queue.isFindingChords(song) {
            HStack(spacing: Space.sm) {
                ProgressView()
                    .controlSize(.small)
                Text(queue.chordsCurrent == song.id ? "Finding the chords…" : "Waiting to find the chords…")
                    .foregroundStyle(.secondary)
            }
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
