import AppKit
import SwiftUI
import SeparatronKit

extension StemKind {
    /// System colors, one family per instrument group, so lanes read at a glance.
    var color: Color {
        switch self {
        case .vocals, .leadVocals: .pink
        case .backingVocals: .purple
        case .instrumental: .blue
        case .drums, .kick, .snare, .toms: .orange
        case .hihat, .ride, .crash: .yellow
        case .bass: .indigo
        case .guitar, .acousticGuitar: .green
        case .electricGuitar: .mint
        case .piano: .teal
        case .other, .otherGuitar: .gray
        }
    }
}

/// The peaks of one track between two times, one column per point.
/// Holds no playhead, so it does not redraw while the song plays.
struct WaveformCanvas: View {
    let peaks: Peaks?
    let start: Double
    let end: Double
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard let peaks, size.width >= 1 else { return }
            let columns = peaks.columns(from: start, to: end, count: Int(size.width))
            let middle = size.height / 2
            var path = Path()
            for (index, column) in columns.enumerated() {
                let top = middle - CGFloat(min(column.max, 1)) * middle
                let bottom = middle - CGFloat(max(column.min, -1)) * middle
                path.addRect(CGRect(x: CGFloat(index), y: top, width: 1, height: max(bottom - top, 0.5)))
            }
            context.fill(path, with: .color(color))
        }
    }
}

/// One track's lane: its waveform, the playhead, and click or drag to move it.
struct WaveformLane: View {
    @Environment(AppModel.self) private var model
    @State private var peaks: Peaks?
    let audio: URL
    let cache: URL
    let color: Color
    /// The track name VoiceOver reads.
    var title = ""

    var body: some View {
        let duration = model.player.duration
        let window = model.timeline
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: Space.xs)
                    .fill(.quaternary.opacity(0.5))
                WaveformCanvas(peaks: peaks, start: window.start, end: window.start + window.length(duration: duration), color: color)
                    .padding(.vertical, Space.xs)
                if peaks == nil {
                    ProgressView()
                        .controlSize(.small)
                        .frame(maxWidth: .infinity)
                }
            }
            .modifier(ScrubsPlayhead())
            .onAppear { model.laneWidth = geometry.size.width }
            .onChange(of: geometry.size.width) { _, width in model.laneWidth = width }
        }
        .clipShape(RoundedRectangle(cornerRadius: Space.xs))
        .task(id: audio) {
            peaks = await model.peaks.peaks(for: audio, cache: cache)
        }
        // The playhead time for VoiceOver is read in its own view: the lane is not built
        // again 30 times a second while the song plays.
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(true)
        .overlay { LaneAccessibility(title: title) }
    }
}

/// What VoiceOver reads and does on a lane: the playhead time, swipe to move it.
private struct LaneAccessibility: View {
    @Environment(AppModel.self) private var model
    let title: String

    var body: some View {
        let player = model.player
        Color.clear
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(title.isEmpty ? "Waveform" : "Waveform \(title)")
            .accessibilityValue("Playhead at \(MixRules.timecode(Double(player.wholeSeconds))) of \(MixRules.timecode(player.duration))")
            .accessibilityHint("Click to move the playhead. Swipe up or down to move 5 seconds forward or back.")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: player.skip(by: 5)
                case .decrement: player.skip(by: -5)
                @unknown default: break
                }
            }
    }
}

/// Click to move the playhead, drag to scrub, on a waveform or the time ruler.
/// Playback pauses while dragging and goes on after.
struct ScrubsPlayhead: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var resumeAfterDrag: Bool?
    /// It was still counting when the drag started: the count starts again.
    @State private var countAfterDrag = false
    @State private var width: CGFloat = 1

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let player = model.player
                        if resumeAfterDrag == nil {
                            countAfterDrag = player.isCounting
                            resumeAfterDrag = player.isPlaying
                            player.pause()
                        }
                        let fraction = Double(min(max(value.location.x / max(width, 1), 0), 1))
                        player.seek(to: model.timeline.time(atFraction: fraction, duration: player.duration))
                    }
                    .onEnded { _ in
                        if resumeAfterDrag == true { model.player.play(countingIn: countAfterDrag) }
                        resumeAfterDrag = nil
                    }
            )
    }
}

/// The playhead in one lane. Only this redraws as the song plays.
struct PlayheadLine: View {
    private static let lineWidth: CGFloat = 1.5
    @Environment(AppModel.self) private var model

    var body: some View {
        let player = model.player
        let fraction = model.timeline.fraction(of: player.position, duration: player.duration)
        if player.hasTracks, (0...1).contains(fraction) {
            // Drawn, not laid out: a hairline at any x, not snapped to the grid.
            Canvas { context, size in
                let x = CGFloat(fraction) * size.width
                context.fill(Path(CGRect(x: x - Self.lineWidth / 2, y: 0, width: Self.lineWidth, height: size.height)), with: .color(.primary))
            }
            .allowsHitTesting(false)
        }
    }
}

/// Time marks above the lanes. The step grows with the visible length.
struct TimeRuler: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let duration = model.player.duration
        let window = model.timeline
        Canvas { context, size in
            let visible = window.length(duration: duration)
            guard visible > 0, size.width > 0 else { return }
            let steps: [Double] = [0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600]
            let wanted = visible / max(Double(size.width) / 80, 1)
            let step = steps.first { $0 >= wanted } ?? 600
            var time = (window.start / step).rounded(.up) * step
            while time <= window.start + visible {
                let x = CGFloat((time - window.start) / visible) * size.width
                context.fill(Path(CGRect(x: x, y: size.height - Space.sm, width: 1, height: Space.sm)), with: .color(.secondary))
                let label = step < 1 ? String(format: "%.1f", time) : MixRules.timecode(time)
                context.draw(Text(label).font(.caption2).monospacedDigit().foregroundStyle(.secondary),
                             at: CGPoint(x: x + Space.xs, y: 0), anchor: .topLeading)
                time += step
            }
        }
        .frame(height: 28)
        .background { LoopBand() }
        .overlay { PlayheadHandle() }
        .modifier(ChoosesLoop())
        .contextMenu {
            Toggle("Loop", isOn: Binding(get: { model.player.isLooping }, set: { model.player.isLooping = $0 }))
            Button("Clear Loop") { model.clearLoop() }
                .disabled(model.player.loopRegion == nil)
        }
        .help("Click to move the playhead, drag to choose a part to loop (⌥ to leave the beats)")
        .accessibilityHidden(true)
    }
}

/// Two-finger horizontal swipes and Shift-scroll over the lanes move the view
/// sideways. Vertical scrolling still scrolls the track list.
struct HorizontalPan: ViewModifier {
    @State private var monitor: Any?
    @State private var hovering = false
    let onPan: (CGFloat) -> Void

    func body(content: Content) -> some View {
        content
            .onHover { hovering = $0 }
            .onAppear {
                guard monitor == nil else { return }
                monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                    guard hovering, abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return event }
                    onPan(event.scrollingDeltaX * (event.hasPreciseScrollingDeltas ? 1 : 10))
                    return nil
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }
}
