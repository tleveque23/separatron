import AppKit
import SwiftUI
import SeparatronKit

/// The song's tempo in the transport bar ("♩ 120"): a click opens the tempo popover.
struct TempoButton: View {
    @Environment(AppModel.self) private var model
    let song: Song

    var body: some View {
        @Bindable var model = model
        let tempo = model.tempo(of: song)
        Button {
            model.showingTempo.toggle()
        } label: {
            HStack(spacing: Space.xs) {
                Image(systemName: "metronome")
                if let tempo {
                    Text("\(TempoRules.label(tempo)) BPM")
                        .monospacedDigit()
                } else if model.separation.isFindingTempo(song) {
                    ProgressView().controlSize(.mini)
                } else {
                    Text(verbatim: "– BPM")
                }
            }
            .fixedSize()
        }
        .foregroundStyle(song.bpm == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(Palette.accentText))
        .accessibilityLabel("Tempo")
        .accessibilityValue(tempo.map { "\(TempoRules.label($0)) BPM" } ?? String(localized: "Unknown"))
        .help("Tempo in beats per minute: click to set it (⇧⌘B)")
        .popover(isPresented: $model.showingTempo, arrowEdge: .bottom) {
            TempoPopover(song: song)
                .environment(model)
        }
    }
}

/// Sets the song's tempo: typed, halved or doubled, tapped, or back to the one found.
struct TempoPopover: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var taps: [Double] = []
    let song: Song

    var body: some View {
        let queue = model.separation
        let tempo = model.tempo(of: song)
        let found = model.foundTempo
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(spacing: Space.sm) {
                TextField("Tempo", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 72)
                    .onSubmit(apply)
                    .accessibilityLabel("Tempo in BPM")
                Text(verbatim: "BPM")
                    .foregroundStyle(.secondary)
                Stepper("Tempo", value: Binding(get: { tempo ?? 120 }, set: { set($0.rounded()) }), in: TempoRules.range, step: 1)
                    .labelsHidden()
            }
            HStack(spacing: Space.sm) {
                Button("Half") { if let tempo { set(tempo / 2) } }
                    .disabled(tempo.map { $0 / 2 < TempoRules.range.lowerBound } ?? true)
                    .help("Half the tempo")
                Button("Double") { if let tempo { set(tempo * 2) } }
                    .disabled(tempo.map { $0 * 2 > TempoRules.range.upperBound } ?? true)
                    .help("Double the tempo")
                Button("Tap") { tap() }
                    .help("Click on each beat, a few times, to set the tempo")
            }
            if model.player.rate != PlaybackSpeed.normal, let tempo {
                Text("At \(PlaybackSpeed.label(model.player.rate)): \(TempoRules.label(tempo * model.player.rate)) BPM")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Divider()
            if queue.isFindingTempo(song) {
                let running = queue.isRunning(.tempo, for: song)
                AnalysisProgress(label: running ? String(localized: "Finding the tempo…") : String(localized: "Waiting to find the tempo…"),
                                 fraction: running ? queue.analysisProgress : nil)
            } else if let error = queue.tempoErrors[song.id] {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                Button("Try Again") { queue.findTempo(song) }
            } else if let found {
                HStack(spacing: Space.sm) {
                    Text("Found: \(TempoRules.label(found)) BPM")
                        .foregroundStyle(.secondary)
                    Spacer(minLength: Space.sm)
                    Button("Use") { model.setTempo(nil, of: song) }
                        .disabled(song.bpm == nil)
                        .help("Go back to the tempo found, with the beats as the band plays them")
                }
            } else {
                Button("Find Tempo") { queue.findTempo(song) }
                    .disabled(!model.canFindTempo(song))
                    .help("Find the tempo and the beats in the song (⌥⌘B)")
            }
        }
        .controlSize(.small)
        .padding(Space.md)
        .frame(width: 240)
        .onAppear { text = tempo.map(TempoRules.label) ?? "" }
        .onChange(of: tempo) { _, value in text = value.map(TempoRules.label) ?? "" }
        .noInitialFocus()
    }

    private func set(_ bpm: Double) {
        model.setTempo(min(max(bpm, TempoRules.range.lowerBound), TempoRules.range.upperBound), of: song)
    }

    private func apply() {
        if let bpm = TempoRules.parse(text) {
            set(bpm)
        } else {
            text = model.tempo(of: song).map(TempoRules.label) ?? ""
        }
    }

    private func tap() {
        let now = ProcessInfo.processInfo.systemUptime
        taps.append(now)
        taps = Array(taps.suffix(8))
        if let bpm = TempoRules.tapped(taps) { set(bpm) }
    }
}

/// The metronome as a track under the others: its switch, volume, and sound, and the
/// beats it clicks on in its lane.
struct MetronomeRow: View {
    @Environment(AppModel.self) private var model
    let song: Song

    var body: some View {
        let player = model.player
        let on = player.metronomeOn
        HStack(spacing: Space.md) {
            HStack(spacing: Space.md) {
                Toggle("Metronome On", isOn: Binding(get: { player.metronomeOn }, set: { player.metronomeOn = $0 }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .help("Turn the metronome on or off (⌘B)")
                // Where the other tracks have their Solo button.
                Color.clear
                    .frame(width: Space.xxl, height: 1)
                    .accessibilityHidden(true)
                Label("Metronome", systemImage: "metronome")
                    .lineLimit(1)
                    .frame(width: StemRow.labelWidth, alignment: .leading)
                    .opacity(on ? 1 : 0.45)
                Slider(value: Binding(get: { player.metronomeVolume }, set: { player.metronomeVolume = $0 }), in: 0...1)
                    .frame(width: 96)
                    .accessibilityLabel("Metronome Volume")
                    .accessibilityValue(Text(player.metronomeVolume, format: .percent.precision(.fractionLength(0))))
                    .help("Volume")
                Menu {
                    Picker("Sound", selection: Binding(get: { player.metronomeSound }, set: { player.metronomeSound = $0 })) {
                        ForEach(MetronomeSound.allCases) { sound in
                            Text(sound.displayName).tag(sound)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: {
                    Image(systemName: "speaker.wave.2")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 48)
                .accessibilityLabel("Metronome Sound")
                .accessibilityValue(player.metronomeSound.displayName)
                .help("Sound: \(player.metronomeSound.displayName)")
            }
            .frame(width: StemRow.headerWidth, alignment: .leading)
            BeatLane(song: song)
                .frame(minWidth: 80, maxWidth: .infinity, minHeight: 32, maxHeight: 32)
                .opacity(on ? 1 : 0.5)
        }
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Metronome")
    }
}

/// The beats in the part of the song shown: a tick on each beat, longer on the first beat of
/// a bar. Without beats, what finding them is doing.
struct BeatLane: View {
    @Environment(AppModel.self) private var model
    let song: Song

    var body: some View {
        let beats = model.player.metronomeBeats
        ZStack {
            RoundedRectangle(cornerRadius: Space.xs)
                .fill(.quaternary.opacity(0.5))
            if beats.isEmpty {
                status
            } else {
                let duration = model.player.duration
                let window = model.timeline
                Canvas { context, size in
                    let visible = window.length(duration: duration)
                    guard visible > 0 else { return }
                    let shown = TempoRules.beats(from: window.start, to: window.start + visible, in: beats)
                    // Too close together to read: the first beats of the bars only.
                    let crowded = Double(size.width) / Double(max(shown.count, 1)) < 4
                    var bars = Path(), others = Path()
                    for beat in shown where !crowded || beat.isDownbeat {
                        let x = CGFloat((beat.time - window.start) / visible) * size.width
                        if beat.isDownbeat {
                            bars.addRect(CGRect(x: x - 1, y: Space.xs, width: 2, height: size.height - Space.sm))
                        } else {
                            others.addRect(CGRect(x: x - 0.5, y: size.height / 3, width: 1, height: size.height / 3))
                        }
                    }
                    context.fill(others, with: .color(.secondary))
                    context.fill(bars, with: .color(Palette.accent))
                }
                .modifier(ScrubsPlayhead())
            }
            LoopShade()
            PlayheadLine()
        }
        .clipShape(RoundedRectangle(cornerRadius: Space.xs))
        .accessibilityElement()
        .accessibilityLabel("Beats")
    }

    @ViewBuilder private var status: some View {
        let queue = model.separation
        if queue.isFindingTempo(song) {
            let running = queue.isRunning(.tempo, for: song)
            AnalysisProgress(label: running ? String(localized: "Finding the tempo…") : String(localized: "Waiting to find the tempo…"),
                             fraction: running ? queue.analysisProgress : nil, barWidth: 160)
                .font(.callout)
        } else if let error = queue.tempoErrors[song.id] {
            HStack(spacing: Space.sm) {
                Label(error, systemImage: "exclamationmark.triangle")
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                    .help(error)
                Button("Try Again") { queue.findTempo(song) }
            }
            .font(.callout)
            .controlSize(.small)
        } else {
            Button("Find Tempo") { queue.findTempo(song) }
                .controlSize(.small)
                .disabled(!model.canFindTempo(song))
                .help("Find the tempo and the beats in the song (⌥⌘B)")
        }
    }
}

/// The loop region over a lane: tinted, with its edges marked. Draws nothing without one.
struct LoopShade: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let player = model.player
        if let loop = player.loopRegion, player.duration > 0 {
            let window = model.timeline
            let start = window.fraction(of: loop.start, duration: player.duration)
            let end = window.fraction(of: loop.end, duration: player.duration)
            if end > 0, start < 1 {
                Canvas { context, size in
                    let left = CGFloat(max(start, 0)) * size.width
                    let right = CGFloat(min(end, 1)) * size.width
                    let tint = Palette.accent.opacity(player.isLooping ? 0.16 : 0.07)
                    context.fill(Path(CGRect(x: left, y: 0, width: right - left, height: size.height)), with: .color(tint))
                    let edge = Palette.accent.opacity(player.isLooping ? 0.8 : 0.35)
                    if start >= 0 { context.fill(Path(CGRect(x: left, y: 0, width: 1, height: size.height)), with: .color(edge)) }
                    if end <= 1 { context.fill(Path(CGRect(x: right - 1, y: 0, width: 1, height: size.height)), with: .color(edge)) }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

/// On the time ruler: drag to choose the part to loop (on the beats; ⌥ for anywhere), drag its
/// edges to move them, click to move the playhead.
struct ChoosesLoop: ViewModifier {
    /// A drag shorter than this is a click.
    private static let clickDistance: CGFloat = 3
    /// How close to an edge of the loop a drag moves that edge.
    private static let edgeReach: CGFloat = 6

    @Environment(AppModel.self) private var model
    @State private var width: CGFloat = 1
    /// The time the drag holds still (the other edge), once it is a drag.
    @State private var anchor: Double?

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let player = model.player
                        let duration = player.duration
                        guard duration > 0 else { return }
                        if anchor == nil {
                            guard abs(value.translation.width) >= Self.clickDistance else { return }
                            anchor = anchorTime(startX: value.startLocation.x)
                        }
                        guard let anchor else { return }
                        let here = time(atX: value.location.x)
                        if let region = LoopRegion(from: anchor, to: here, duration: duration), region != player.loopRegion {
                            player.loopRegion = region
                        }
                    }
                    .onEnded { value in
                        if anchor == nil {
                            model.player.seek(to: model.timeline.time(atFraction: fraction(value.location.x), duration: model.player.duration))
                        } else if model.player.loopRegion != nil {
                            model.player.isLooping = true
                        }
                        anchor = nil
                    }
            )
    }

    /// Where a drag starts: on an edge of the loop, the other edge holds still; elsewhere, a new loop from there.
    private func anchorTime(startX x: CGFloat) -> Double {
        let player = model.player
        if let loop = player.loopRegion {
            let window = model.timeline
            let startX = CGFloat(window.fraction(of: loop.start, duration: player.duration)) * width
            let endX = CGFloat(window.fraction(of: loop.end, duration: player.duration)) * width
            if abs(x - endX) <= Self.edgeReach { return loop.start }
            if abs(x - startX) <= Self.edgeReach { return loop.end }
        }
        return time(atX: x)
    }

    private func fraction(_ x: CGFloat) -> Double { Double(min(max(x / max(width, 1), 0), 1)) }

    /// The time under x, on the nearest beat unless ⌥ is held.
    private func time(atX x: CGFloat) -> Double {
        let time = model.timeline.time(atFraction: fraction(x), duration: model.player.duration)
        if NSEvent.modifierFlags.contains(.option) { return time }
        return TempoRules.snap(time, to: model.player.metronomeBeats)
    }
}
