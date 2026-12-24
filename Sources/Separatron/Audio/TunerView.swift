import AppKit
import SwiftUI
import SeparatronKit

/// Tools > Tuner (⇧⌘T): the guitar and ukulele tuner of FretBinder, in a window that stays over the
/// others. Play a string: the needle shows how far it is, and the zone in the middle fills up in green
/// while it is in tune, until it locks with a bell.
struct TunerView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let tuner = model.tuner
        VStack(spacing: Space.md) {
            TunerBar(tuner: tuner)
            TunerReadout(tuner: tuner)
            TunerHeadstockView(tuner: tuner)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            TunerStatus(tuner: tuner)
        }
        .padding(Space.margin)
        .frame(minWidth: 440, minHeight: 640)
        .noInitialFocus()
        .onAppear {
            // The song would be heard by the microphone.
            model.player.pause()
            tuner.start()
        }
        .onDisappear { tuner.stop() }
        // A closed window may keep its views: its own notices decide too, so the microphone never stays on.
        .background(WindowWatch(closed: { tuner.stop() }, shown: {
            guard tuner.state == .stopped else { return }
            model.player.pause()
            tuner.start()
        }))
    }
}

/// Tells when its window closes, and when it comes to the front.
private struct WindowWatch: NSViewRepresentable {
    let closed: () -> Void
    let shown: () -> Void

    func makeNSView(context: Context) -> Watcher { Watcher() }

    func updateNSView(_ view: Watcher, context: Context) {
        view.closed = closed
        view.shown = shown
    }

    final class Watcher: NSView {
        var closed: () -> Void = {}
        var shown: () -> Void = {}

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(willClose),
                                                   name: NSWindow.willCloseNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(didBecomeKey),
                                                   name: NSWindow.didBecomeKeyNotification, object: window)
        }

        @objc private func willClose(_ note: Notification) { closed() }
        @objc private func didBecomeKey(_ note: Notification) { shown() }
    }
}

/// Tools in the menu bar.
struct ToolsCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandMenu("Tools") {
            Button("Tuner") { openWindow(id: "tuner") }
                .keyboardShortcut("t", modifiers: [.command, .shift])
        }
    }
}

/// The toolbar's button.
struct TunerButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Tuner", systemImage: "tuningfork") { openWindow(id: "tuner") }
            .help("Tune a guitar or a ukulele with the microphone (⇧⌘T)")
    }
}

extension InstrumentTuning {
    /// "Drop D (DADGBE)".
    var title: String { notes.isEmpty ? localizedName : "\(localizedName) (\(notes))" }

    var localizedName: String {
        switch id {
        case "guitar_standard": String(localized: "Standard")
        case "guitar_half_step_down": String(localized: "Half Step Down")
        case "guitar_full_step_down": String(localized: "Full Step Down")
        case "ukulele_standard": String(localized: "Standard (High G)")
        case "ukulele_low_g": String(localized: "Low G")
        case "ukulele_d_tuning": String(localized: "D Tuning (Canadian)")
        case "ukulele_baritone": String(localized: "Baritone")
        // Drop D, Open G, and DADGAD are the same in every language.
        default: name
        }
    }
}

extension TunerHeadstock {
    var title: String {
        switch self {
        case .acoustic: String(localized: "Acoustic Guitar")
        case .classical: String(localized: "Classical Guitar")
        case .electric: String(localized: "Electric Guitar")
        case .ukulele: String(localized: "Ukulele")
        }
    }
}

extension TunerNeedle {
    var title: String {
        switch self {
        case .smooth: String(localized: "Smooth")
        case .normal: String(localized: "Medium")
        case .fast: String(localized: "Fast")
        }
    }
}

/// The tuning, the headstock, AUTO, and the settings.
private struct TunerBar: View {
    @Bindable var tuner: TunerModel
    @State private var showsSettings = false

    var body: some View {
        HStack(spacing: Space.sm) {
            Menu {
                Picker("Guitar", selection: $tuner.tuning) {
                    ForEach(InstrumentTuning.guitar) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                Picker("Ukulele", selection: $tuner.tuning) {
                    ForEach(InstrumentTuning.ukulele) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Text(tuner.tuning.instrument == .ukulele
                     ? "\(TunerHeadstock.ukulele.title) – \(tuner.tuning.localizedName)" : tuner.tuning.title)
            }
            .fixedSize()
            .help("Tuning")
            .accessibilityLabel("Tuning")
            Spacer(minLength: 0)
            Toggle("Auto", isOn: $tuner.isAuto)
                .toggleStyle(.switch)
                .controlSize(.small)
                .fixedSize()
                .help("Finds the string you play. Click a string below to stay on it.")
            Button("Tuner Settings", systemImage: "gearshape") {
                tuner.refreshInputs()
                showsSettings.toggle()
            }
            .labelStyle(.iconOnly)
            .help("Tuner Settings")
            .popover(isPresented: $showsSettings, arrowEdge: .bottom) { TunerSettings(tuner: tuner) }
        }
    }
}

/// The gear's popover: the microphone, the headstock, and how the tuner locks.
struct TunerSettings: View {
    @Bindable var tuner: TunerModel

    var body: some View {
        Form {
            Section {
                Picker("Microphone", selection: $tuner.input) {
                    Text(String(localized: "microphone.system", defaultValue: "System Default")).tag(String?.none)
                    ForEach(tuner.inputs) { Text($0.name).tag(String?.some($0.id)) }
                    // Chosen, and unplugged since.
                    if let input = tuner.input, !tuner.inputs.contains(where: { $0.id == input }) {
                        Text("Not Connected").tag(String?.some(input))
                    }
                }
                Picker("Headstock", selection: $tuner.headstock) {
                    ForEach(TunerHeadstock.guitars) { Text($0.title).tag($0) }
                }
            }
            Section {
                LabeledContent("In tune within") {
                    slider($tuner.tolerance, in: TunerEngine.toleranceRange, step: 0.5,
                           value: "±\(number(tuner.tolerance)) ¢", label: "In tune within")
                }
                LabeledContent("Hold before it locks") {
                    slider($tuner.lockDelay, in: TunerEngine.lockDelayRange, step: 0.1,
                           value: "\(number(tuner.lockDelay)) s", label: "Hold before it locks")
                }
                Picker("Needle", selection: $tuner.needle) {
                    ForEach(TunerNeedle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("A cent (¢) is a hundredth of a semitone. The microphone is only on while this window is open, and nothing is recorded.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .fitsContent()
        .frame(width: 400)
    }

    private func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }

    private func slider(_ binding: Binding<Double>, in range: ClosedRange<Double>, step: Double, value: String, label: LocalizedStringKey) -> some View {
        HStack(spacing: Space.sm) {
            // Rounded here: a stepped slider draws a mark at each of its 30 steps.
            Slider(value: Binding(get: { binding.wrappedValue }, set: { binding.wrappedValue = ($0 / step).rounded() * step }), in: range)
                .labelsHidden()
                .accessibilityLabel(label)
                .accessibilityValue(value)
            Text(verbatim: value)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .trailing)
        }
    }
}

/// The string, its frequency, and the gauge.
private struct TunerReadout: View {
    let tuner: TunerModel

    var body: some View {
        let engine = tuner.engine
        VStack(spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(verbatim: engine.string?.note ?? "–")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(engine.isTuned ? AnyShapeStyle(.green) : engine.string == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                if let string = engine.string {
                    Text(verbatim: "\(string.octave)")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: Space.lg) {
                if let string = engine.string {
                    if engine.isHearing { Text("Heard: \(hertz(engine.frequency))") }
                    Text("Target: \(hertz(string.frequency))")
                } else {
                    // Keeps the line's height.
                    Text(verbatim: " ")
                }
            }
            .monospacedDigit()
            .foregroundStyle(.secondary)
            TunerGauge(engine: engine, isListening: tuner.state == .listening)
                .frame(maxWidth: 560)
        }
    }

    private func hertz(_ value: Double) -> String { "\(value.formatted(.number.precision(.fractionLength(1)))) Hz" }
}

/// The needle over a scale from -50 to +50 cents. The zone in the middle is what counts as in tune.
private struct TunerGauge: View {
    let engine: TunerEngine
    let isListening: Bool
    @State private var needle = Needle()

    /// Kept between frames, not observed: only the canvas moves it.
    private final class Needle {
        var spring = TunerNeedleSpring()
    }

    var body: some View {
        let target = engine.isHearing ? engine.cents / 50 : 0
        // Slowly back to the middle in silence.
        let response = engine.isHearing ? engine.needle.response : 0.8
        VStack(spacing: Space.xs) {
            TimelineView(.animation(paused: !isListening && !engine.isHearing)) { context in
                Canvas { graphics, size in
                    let now = context.date.timeIntervalSinceReferenceDate
                    draw(in: &graphics, size: size, at: needle.spring.move(to: target, response: response, at: now), now: now)
                }
            }
            .frame(height: 64)
            Text(verbatim: cents)
                .font(.title3.monospacedDigit().weight(.semibold))
                .foregroundStyle(engine.isHearing ? AnyShapeStyle(color) : AnyShapeStyle(.tertiary))
        }
        .accessibilityElement()
        .accessibilityLabel("Tuner")
        .accessibilityValue(engine.isHearing ? Text("\(Int(engine.cents.rounded())) cents") : Text("Silence"))
    }

    private var cents: String {
        guard engine.isHearing else { return "–" }
        let value = Int(engine.cents.rounded())
        return value > 0 ? "+\(value)" : "\(value)"
    }

    private var color: Color {
        if engine.isTuned || engine.countdownStart != nil { return .green }
        return abs(engine.cents) < 10 ? .orange : .red
    }

    private func draw(in graphics: inout GraphicsContext, size: CGSize, at position: Double, now: TimeInterval) {
        let scale: CGFloat = 48
        let middle = size.width / 2
        let half = middle - Space.lg
        func line(_ x: CGFloat, height: CGFloat, width: CGFloat) -> Path {
            Path(roundedRect: CGRect(x: x - width / 2, y: (scale - height) / 2, width: width, height: height), cornerRadius: width / 2)
        }
        for cents in stride(from: -50, through: 50, by: 5) where cents != 0 {
            let height: CGFloat = abs(cents) == 50 ? 22 : cents.isMultiple(of: 10) ? 18 : 10
            graphics.fill(line(middle + half * CGFloat(cents) / 50, height: height, width: 1.5), with: .style(.tertiary)) // grid: ok a hairline
        }
        // The zone fills up from below while the note is held in tune.
        let zone = CGRect(x: middle - half * engine.tolerance / 50, y: 2, width: 2 * half * engine.tolerance / 50, height: scale - 4)
        let shape = Path(roundedRect: zone, cornerRadius: 4)
        graphics.fill(shape, with: engine.isTuned ? .color(.green) : .style(.quaternary))
        if let share = engine.countdown(at: now) {
            graphics.drawLayer { layer in
                layer.clip(to: shape)
                layer.fill(Path(CGRect(x: zone.minX, y: zone.maxY - zone.height * share, width: zone.width, height: zone.height * share)), with: .color(.green))
            }
        }
        if !engine.isTuned { graphics.fill(line(middle, height: scale - 4, width: 2), with: .style(.secondary)) }
        let x = middle + half * position
        graphics.fill(line(x, height: scale - 8, width: 4), with: engine.isHearing ? .color(engine.isTuned ? .white : color) : .style(.tertiary))

        for (cents, label) in [(-50, "♭ −50"), (-20, "−20"), (0, "0"), (20, "+20"), (50, "+50 ♯")] {
            let text = Text(verbatim: label).font(.caption2).monospacedDigit().foregroundStyle(.secondary)
            // The ends stay inside.
            let anchor: UnitPoint = cents == -50 ? .topLeading : cents == 50 ? .topTrailing : .top
            let x = cents == -50 ? 0 : cents == 50 ? size.width : middle + half * CGFloat(cents) / 50
            graphics.draw(text, at: CGPoint(x: x, y: scale + 2), anchor: anchor)
        }
    }
}

/// The headstock, a line for each string, and a button beside each key to choose its string.
private struct TunerHeadstockView: View {
    let tuner: TunerModel
    private static let buttonWidth: CGFloat = 56

    var body: some View {
        let headstock = tuner.shownHeadstock
        GeometryReader { geometry in
            let height = headstock.height(width: geometry.size.width, height: geometry.size.height, buttonWidth: Self.buttonWidth)
            let width = height * headstock.aspectRatio
            let frame = CGRect(x: (geometry.size.width - width) / 2 + headstock.shift, y: (geometry.size.height - height) / 2,
                               width: width, height: height)
            // The electric guitar's six buttons follow each other: lower in a small window, so none overlap.
            let button = CGSize(width: Self.buttonWidth, height: headstock == .electric ? min(40, height * 0.088) : 40)
            Canvas { graphics, _ in draw(headstock, in: &graphics, frame: frame) }
                .accessibilityHidden(true)
            ForEach(tuner.tuning.strings) { string in
                let place = point(headstock.button(string.number), in: frame)
                TunerStringButton(string: string, state: state(string), size: button) { tuner.choose(string) }
                    .position(place) // grid: ok beside its key
            }
        }
        .frame(minHeight: 320)
    }

    private func state(_ string: TunerString) -> TunerStringButton.State {
        guard tuner.engine.string?.id == string.id else { return .idle }
        return tuner.engine.isTuned ? .tuned : .active
    }

    private func point(_ place: TunerHeadstock.Place, in frame: CGRect) -> CGPoint {
        CGPoint(x: frame.minX + frame.width * place.x, y: frame.minY + frame.height * place.y)
    }

    private func draw(_ headstock: TunerHeadstock, in graphics: inout GraphicsContext, frame: CGRect) {
        let scale = frame.height / headstock.size.height
        func at(_ place: TunerHeadstock.Place) -> CGPoint {
            CGPoint(x: frame.minX + place.x * scale, y: frame.minY + place.y * scale)
        }
        var outline = Path()
        for step in headstock.outline {
            switch step {
            case .move(let place): outline.move(to: at(place))
            case .line(let place): outline.addLine(to: at(place))
            case .curve(let a, let b, let end): outline.addCurve(to: at(end), control1: at(a), control2: at(b))
            case .close: outline.closeSubpath()
            }
        }
        graphics.fill(outline, with: .color(.primary.opacity(0.05)))
        graphics.stroke(outline, with: .color(.primary.opacity(0.75)), style: StrokeStyle(lineWidth: max(1, 0.5 * scale), lineJoin: .round))

        for string in tuner.tuning.strings {
            let post = point(headstock.post(string.number), in: frame)
            let nut = point(headstock.nut(string.number), in: frame)
            var line = Path()
            line.move(to: CGPoint(x: nut.x, y: frame.maxY))
            line.addLine(to: nut)
            line.addLine(to: post)
            let state = state(string)
            let color: GraphicsContext.Shading = state == .idle ? .color(.primary.opacity(0.35)) : .color(state == .tuned ? .green : Palette.accent)
            graphics.stroke(line, with: color, lineWidth: state == .idle ? 1.5 : 3)
            graphics.fill(Path(ellipseIn: CGRect(x: post.x - 3, y: post.y - 3, width: 6, height: 6)), with: color) // grid: ok a post
        }
    }
}

private struct TunerStringButton: View {
    enum State { case idle, active, tuned }

    let string: TunerString
    let state: State
    let size: CGSize
    let action: () -> Void

    var body: some View {
        let color: Color = state == .tuned ? .green : Palette.accent
        let shape = RoundedRectangle(cornerRadius: 8)
        Button(action: action) {
            VStack(spacing: 0) {
                Text(verbatim: string.note)
                    .font(.headline)
                Text(verbatim: "\(string.frequency.formatted(.number.precision(.fractionLength(1)))) Hz")
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .frame(width: size.width, height: size.height)
            .background(state == .idle ? AnyShapeStyle(.background) : AnyShapeStyle(color.opacity(0.2)), in: shape)
            .background(.background, in: shape)
            .overlay { shape.strokeBorder(state == .idle ? AnyShapeStyle(.tertiary) : AnyShapeStyle(color), lineWidth: state == .idle ? 1 : 2) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .help("Tune this string")
        .accessibilityLabel("String \(string.number), \(string.note)")
        .accessibilityAddTraits(state == .idle ? [] : .isSelected)
    }
}

/// What to do, or why the microphone isn't heard.
private struct TunerStatus: View {
    let tuner: TunerModel

    var body: some View {
        Group {
            switch tuner.state {
            case .refused:
                problem("Separatron can’t use the microphone. Allow it in System Settings > Privacy & Security > Microphone.") {
                    Button("Open System Settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            case .failed:
                problem("The microphone didn’t start. Check that one is connected, or choose another in the tuner’s settings.") {}
            case .stopped, .starting, .listening:
                advice
            }
        }
        .frame(maxWidth: .infinity, minHeight: 24)
    }

    @ViewBuilder private var advice: some View {
        switch tuner.engine.advice {
        case .play: Text("Play a string").foregroundStyle(.secondary)
        case .tuned: Label("In tune", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .hold: Text("Hold it…").foregroundStyle(.green)
        case .low: Label("Too low: tighten the string", systemImage: "arrow.up")
        case .high: Label("Too high: loosen the string", systemImage: "arrow.down")
        case .close: Text("Almost there")
        }
    }

    private func problem(_ text: LocalizedStringKey, @ViewBuilder button: () -> some View) -> some View {
        VStack(spacing: Space.sm) {
            Label(text, systemImage: "mic.slash")
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.sm) {
                button()
                Button("Try Again") { tuner.start() }
            }
        }
    }
}
