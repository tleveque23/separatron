import AppKit
import SwiftUI
import SeparatronKit

/// The bar above the tracks and the lyrics: back to start, play or pause, loop,
/// the playhead slider, the time, the count-in's checkbox, the speed, and zoom (not over the lyrics).
struct TransportBar: View {
    @Environment(AppModel.self) private var model
    let fallbackDuration: Double
    var zooms = true
    /// The song, for its tempo; nil hides it.
    var song: Song?

    var body: some View {
        let player = model.player
        let duration = player.duration > 0 ? player.duration : fallbackDuration
        VStack(alignment: .leading, spacing: Space.xs) {
            // In a narrow window the count-in is an icon, so the playhead slider keeps its room.
            ViewThatFits(in: .horizontal) {
                controls(duration: duration, compact: false)
                controls(duration: duration, compact: true)
            }
            .buttonStyle(.borderless)
            .disabled(!player.hasTracks)
            if let error = player.loadError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.sm)
        .background(.bar)
    }

    private func controls(duration: Double, compact: Bool) -> some View {
        let player = model.player
        return HStack(spacing: Space.md) {
            Button("Go to Start", systemImage: "backward.end.fill") { player.returnToStart() }
                .labelStyle(.iconOnly)
                .font(.title2)
                .help("Go to start (⌘←)")
            Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.circle.fill" : "play.circle.fill") {
                player.togglePlayback()
            }
            .labelStyle(.iconOnly)
            .font(.largeTitle)
            .help(player.isPlaying ? "Pause (Space)" : "Play (Space)")
            Toggle("Loop", systemImage: "repeat", isOn: Binding(get: { player.isLooping }, set: { player.isLooping = $0 }))
                .toggleStyle(.button)
                .labelStyle(.iconOnly)
                .font(.title2)
                .help(model.player.loopRegion == nil ? "Loop the song (⌘L). Drag on the time ruler to loop a part." : "Loop \(model.player.loopRegion?.label ?? "") (⌘L)")
            PlaybackPosition(duration: duration, minWidth: compact ? 0 : 120)
            Text(MixRules.timecode(duration))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 44, alignment: .leading)
            HStack(spacing: Space.xs) {
                CountInToggle(compact: compact)
                CountInMenu()
            }
            Divider()
                .frame(height: Space.xxl)
            MasterVolume()
            Divider()
                .frame(height: Space.xxl)
            SpeedControl()
            if let song {
                Divider()
                    .frame(height: Space.xxl)
                TempoButton(song: song)
            }
            if zooms {
                Divider()
                    .frame(height: Space.xxl)
                Button("Zoom Out", systemImage: "minus.magnifyingglass") { model.zoom(by: 0.5) }
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .disabled(model.timeline.zoom <= 1)
                    .help("Zoom out (⌘-)")
                Button("Zoom In", systemImage: "plus.magnifyingglass") { model.zoom(by: 2) }
                    .labelStyle(.iconOnly)
                    .font(.title3)
                    .disabled(model.timeline.zoom >= TimelineWindow.maxZoom)
                    .help("Zoom in (⌘+)")
            }
        }
    }
}

/// The time played and the playhead slider: the only part of the bar that reads the playhead,
/// so the rest of it is not built again 30 times a second while the song plays.
private struct PlaybackPosition: View {
    @Environment(AppModel.self) private var model
    /// The slider position while it is being dragged.
    @State private var scrub: Double?
    let duration: Double
    /// The least room the slider asks for: with less, the bar takes its narrow form.
    let minWidth: CGFloat

    var body: some View {
        let player = model.player
        let shown = scrub ?? player.position
        Text(MixRules.timecode(shown))
            .monospacedDigit()
            .frame(minWidth: 44, alignment: .trailing)
        Slider(value: Binding(get: { shown }, set: { scrub = $0 }), in: 0...max(duration, 0.01)) { editing in
            if !editing, let target = scrub {
                player.seek(to: target)
                scrub = nil
            }
        }
        .frame(minWidth: minWidth, idealWidth: minWidth, maxWidth: .infinity)
        .accessibilityLabel("Playback position")
        .accessibilityValue(MixRules.timecode(shown))
    }
}

/// The count before the song: a checkbox and the menu of its options (its length and its volume), or
/// in a narrow window one icon with everything in its menu.
private struct CountInToggle: View {
    @Environment(AppModel.self) private var model
    let compact: Bool

    var body: some View {
        @Bindable var player = model.player
        if compact {
            Menu {
                Toggle("Count-In", isOn: $player.countInOn)
                CountInOptions(player: player)
            } label: {
                Image(systemName: "timer")
                    .font(.title3)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .foregroundStyle(player.countInOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .fixedSize()
            .accessibilityLabel("Count-In")
            .help("Count 4, 3, 2, 1 before the song starts (⌥⇧⌘B)")
        } else {
            HStack(spacing: Space.xs) {
                Toggle("Count-In", isOn: $player.countInOn)
                    .toggleStyle(.checkbox)
                    .help("Count 4, 3, 2, 1 before the song starts (⌥⇧⌘B)")
                Menu {
                    CountInOptions(player: player)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.caption)
                        .frame(width: Space.lg, height: Space.xl)
                        .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .accessibilityLabel("Count-In Options")
                .help("Count-In Options")
            }
            .fixedSize()
        }
    }
}

/// The small menu beside the count-in's checkbox: how many bars, and its volume in steps (the tempo
/// popover has a slider for the rest).
private struct CountInMenu: View {
    @Environment(AppModel.self) private var model
    private static let volumes = [0.2, 0.4, 0.6, 0.8, 1.0]

    var body: some View {
        @Bindable var player = model.player
        // The step nearest the volume set with the slider is the one checked.
        let volume = Binding(
            get: { Self.volumes.min { abs($0 - player.countInVolume) < abs($1 - player.countInVolume) } ?? 1 },
            set: { player.countInVolume = $0 }
        )
        Menu {
            Section("Count-In Length") {
                Picker("Count-In Length", selection: $player.countInBars) {
                    ForEach(CountIn.barChoices, id: \.self) { bars in
                        Text(bars == 1 ? "1 Bar" : "2 Bars").tag(bars)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Section("Count-In Volume") {
                Picker("Count-In Volume", selection: volume) {
                    ForEach(Self.volumes, id: \.self) { level in
                        Text(level, format: .percent.precision(.fractionLength(0))).tag(level)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
        } label: {
            Image(systemName: "chevron.down")
                .font(.caption.weight(.semibold))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Count-In Options")
        .help("Count-in options: its length and volume")
    }
}

/// Slower, the speed (a menu of common speeds), Faster, and back to normal.
struct SpeedControl: View {
    @Environment(AppModel.self) private var model
    private static let presets = [0.5, 0.75, 0.9, 1.0, 1.1, 1.25, 1.5]

    var body: some View {
        let player = model.player
        HStack(spacing: Space.sm) {
            Button("Slower", systemImage: "tortoise.fill") { player.rate = PlaybackSpeed.slower(than: player.rate) }
                .labelStyle(.iconOnly)
                .font(.title3)
                .disabled(player.rate <= PlaybackSpeed.range.lowerBound)
                .help("Slower (⌘[)")
            Menu {
                ForEach(Self.presets, id: \.self) { rate in
                    Toggle(PlaybackSpeed.label(rate), isOn: Binding(get: { player.rate == rate }, set: { _ in player.rate = rate }))
                }
            } label: {
                Text(PlaybackSpeed.label(player.rate))
                    .monospacedDigit()
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .foregroundStyle(player.rate == PlaybackSpeed.normal ? AnyShapeStyle(.primary) : AnyShapeStyle(Palette.accentText))
            .accessibilityLabel("Playback speed")
            .accessibilityValue(PlaybackSpeed.label(player.rate))
            .help("Playback speed")
            Button("Faster", systemImage: "hare.fill") { player.rate = PlaybackSpeed.faster(than: player.rate) }
                .labelStyle(.iconOnly)
                .font(.title3)
                .disabled(player.rate >= PlaybackSpeed.range.upperBound)
                .help("Faster (⌘])")
            Button("Normal Speed", systemImage: "arrow.counterclockwise") { player.rate = PlaybackSpeed.normal }
                .labelStyle(.iconOnly)
                .font(.title3)
                .disabled(player.rate == PlaybackSpeed.normal)
                .help("Back to normal speed (⌥⌘0)")
        }
    }
}

/// The volume of the whole mix: a speaker button that opens a vertical slider.
struct MasterVolume: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let player = model.player
        Button {
            model.showingMasterVolume.toggle()
        } label: {
            Image(systemName: player.masterVolume == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill",
                  variableValue: min(player.masterVolume, 1))
                .frame(width: Space.xxl)
        }
        .font(.title3)
        .accessibilityLabel("Master Volume")
        .accessibilityValue(Text(player.masterVolume, format: .percent.precision(.fractionLength(0))))
        .help("Master volume (⌘↑ louder, ⌘↓ softer)")
        .popover(isPresented: $model.showingMasterVolume, arrowEdge: .bottom) {
            VStack(spacing: Space.sm) {
                // Up to 200 %, a mark at 100 %: above it amplifies, and the level meter shows when that goes too far.
                VerticalSlider(value: Binding(get: { player.masterVolume }, set: { player.masterVolume = $0 }),
                               resetValue: 1, maxValue: MixRules.maxMasterVolume)
                    .frame(width: Space.xl, height: 200)
                    .accessibilityLabel("Master Volume")
                    .accessibilityValue(Text(player.masterVolume, format: .percent.precision(.fractionLength(0))))
                    .help("Up to 200%: above 100% it amplifies, keep the level meter out of the red. Double-click for 100%.")
                Text(player.masterVolume, format: .percent.precision(.fractionLength(0)))
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 40)
            }
            .padding(Space.md)
        }
    }
}

/// A vertical NSSlider, 0...`maxValue` (1 unless given). A double-click puts it back at `resetValue`.
/// Above 1, tick marks show where 1 (100 %) is.
struct VerticalSlider: NSViewRepresentable {
    @Binding var value: Double
    var resetValue: Double
    var maxValue: Double = 1

    func makeNSView(context: Context) -> ResettingSlider {
        let slider = ResettingSlider(value: value, minValue: 0, maxValue: maxValue,
                                     target: context.coordinator, action: #selector(Coordinator.moved(_:)))
        slider.isVertical = true
        if maxValue > 1, maxValue == maxValue.rounded() {
            slider.numberOfTickMarks = Int(maxValue) + 1
            slider.allowsTickMarkValuesOnly = false
        }
        slider.isContinuous = true
        slider.resetValue = resetValue
        slider.onReset = { [coordinator = context.coordinator] in coordinator.value.wrappedValue = resetValue }
        return slider
    }

    func updateNSView(_ slider: ResettingSlider, context: Context) {
        context.coordinator.value = $value
        if slider.doubleValue != value { slider.doubleValue = value }
    }

    func makeCoordinator() -> Coordinator { Coordinator(value: $value) }

    final class Coordinator: NSObject {
        var value: Binding<Double>

        init(value: Binding<Double>) { self.value = value }

        @objc func moved(_ sender: NSSlider) { value.wrappedValue = sender.doubleValue }
    }
}

final class ResettingSlider: NSSlider {
    var resetValue: Double = 0
    var onReset: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            doubleValue = resetValue
            onReset?()
        } else {
            super.mouseDown(with: event)
        }
    }
}

/// Space plays and pauses from anywhere in the main window, except while
/// typing in a text field. The Playback menu's Space shortcut alone does not
/// get the key when nothing in the window has focus.
struct SpaceToPlay: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard monitor == nil else { return }
                let model = model
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
                    guard event.keyCode == 49, modifiers.isEmpty, !event.isARepeat else { return event }
                    let windowNumber = event.windowNumber
                    let handled = MainActor.assumeIsolated {
                        guard let window = NSApp.mainWindow, window.windowNumber == windowNumber, window.attachedSheet == nil,
                              !(window.firstResponder is NSText), model.player.hasTracks else { return false }
                        model.player.togglePlayback()
                        return true
                    }
                    return handled ? nil : event
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }
}
