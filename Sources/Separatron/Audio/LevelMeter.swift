import AudioToolbox
import Accelerate
import SeparatronKit
import Synchronization
import SwiftUI

/// The highest sample of each channel since the screen last looked. Written on the audio thread after each
/// render of the unit it is attached to (one atomic max per channel), taken by the meter about 30 times a
/// second: no lock, no allocation, nothing observed. Nonisolated: the audio thread is not the main actor, and
/// an isolated callback would stop the app there.
nonisolated final class LevelTap: Sendable {
    /// Amplitudes as Float bits: for numbers from 0 up, the bits order as the numbers do.
    private let left = Atomic<UInt32>(0)
    private let right = Atomic<UInt32>(0)

    func record(left newLeft: Float, right newRight: Float) {
        if newLeft.isFinite { left.max(abs(newLeft).bitPattern, ordering: .relaxed) }
        if newRight.isFinite { right.max(abs(newRight).bitPattern, ordering: .relaxed) }
    }

    /// The highest amplitude of each channel since the last call (1 is full scale), and starts again from silence.
    func take() -> (left: Float, right: Float) {
        (Float(bitPattern: left.exchange(0, ordering: .relaxed)), Float(bitPattern: right.exchange(0, ordering: .relaxed)))
    }

    /// Measures what `unit` renders from now on. The tap must live as long as the unit (the player keeps both).
    func attach(to unit: AudioUnit) {
        AudioUnitAddRenderNotify(unit, levelTapCallback, Unmanaged.passUnretained(self).toOpaque())
    }

    /// Stops measuring `unit` (called when the player tears down).
    func detach(from unit: AudioUnit) {
        AudioUnitRemoveRenderNotify(unit, levelTapCallback, Unmanaged.passUnretained(self).toOpaque())
    }
}

/// The render notify, formed outside any actor (a closure written in the main actor's methods would check it
/// runs there).
nonisolated private let levelTapCallback: AURenderCallback = { refCon, flags, _, _, _, ioData in
    levelTapNotify(refCon: refCon, flags: flags, ioData: ioData)
}

/// Called on the audio thread before and after each render of the unit: after, reads the peaks of its output.
nonisolated private func levelTapNotify(
    refCon: UnsafeMutableRawPointer,
    flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
    ioData: UnsafeMutablePointer<AudioBufferList>?
) -> OSStatus {
    guard flags.pointee.contains(.unitRenderAction_PostRender), let ioData else { return noErr }
    let buffers = UnsafeMutableAudioBufferListPointer(ioData)
    // A tuple, not an array: nothing allocated on the audio thread.
    var peaks: (Float, Float) = (0, 0)
    var channel = 0
    for buffer in buffers {
        guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
        let channels = max(Int(buffer.mNumberChannels), 1)
        let samples = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
        for offset in 0..<channels where channel < 2 {
            var peak: Float = 0
            vDSP_maxmgv(data + offset, vDSP_Stride(channels), &peak, vDSP_Length(samples / channels))
            if channel == 0 { peaks.0 = peak } else { peaks.1 = peak }
            channel += 1
        }
    }
    if channel == 1 { peaks.1 = peaks.0 }
    Unmanaged<LevelTap>.fromOpaque(refCon).takeUnretainedValue().record(left: peaks.0, right: peaks.1)
    return noErr
}

/// What the meter shows, kept between frames. Not observed: only the meter's own canvas reads and changes it.
private final class MeterModel {
    var channels = [MeterChannel(), MeterChannel()]
    var now: Double = 0
    /// Snapshots (APP_SEED_METER=on): a fixed level, the left channel over.
    let isSeeded: Bool

    init() {
        isSeeded = Store.isOverridden && ProcessInfo.processInfo.environment["APP_SEED_METER"] == "on"
        if isSeeded {
            for (peak, now) in [(0.3, 0.0), (1.4, 0.0), (0.7, 0.5)] { channels[0].update(peak: peak, now: now) }
            for (peak, now) in [(0.4, 0.0), (0.8, 0.0), (0.15, 0.5)] { channels[1].update(peak: peak, now: now) }
            now = 0.5
        }
    }

    func advance(playing: Bool, tap: LevelTap, at now: Double) {
        guard !isSeeded else { return }
        self.now = now
        guard playing else {
            channels = [MeterChannel(), MeterChannel()]
            return
        }
        let (left, right) = tap.take()
        channels[0].update(peak: Double(left), now: now)
        channels[1].update(peak: Double(right), now: now)
    }

    var isOver: Bool { channels.contains { $0.isOver(at: now) } }

    func clearOver() {
        for index in channels.indices { channels[index].clearOver() }
    }
}

/// The level meter in its column at the right of the tracks: one bar per channel that follows what is heard,
/// green, then yellow near full scale, red above it (LevelMeterRules), with a mark that holds the highest
/// level a moment and a red light on top that stays on two seconds after the sound went over (a click turns
/// it off). The red zone is tinted even in silence, so people see where not to go. Only this view redraws,
/// 30 times a second while the song plays.
struct LevelMeterView: View {
    @Environment(AppModel.self) private var model
    @State private var meter = MeterModel()

    static let width: CGFloat = 48
    private static let bar: CGFloat = 8
    private static let barGap: CGFloat = 2
    private static let light: CGFloat = 8
    /// Room under the bars for the channels' letters.
    private static let foot: CGFloat = 16

    var body: some View {
        let player = model.player
        let playing = player.isPlaying
        ZStack {
            // Static scale ticks and L/R labels drawn once, outside the 30 Hz TimelineView.
            Canvas { graphics, size in
                drawStaticChrome(in: &graphics, size: size)
            }
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !playing)) { context in
                Canvas { graphics, size in
                    meter.advance(playing: playing, tap: player.levels, at: context.date.timeIntervalSinceReferenceDate)
                    drawBars(in: &graphics, size: size)
                }
            }
        }
        .frame(width: Self.width)
        .padding(.vertical, Space.md)
        .padding(.horizontal, Space.xs)
        .contentShape(Rectangle())
        .onTapGesture { location in
            if location.y <= Space.md + Self.light + Space.sm { meter.clearOver() }
        }
        .help("Level of what you hear. Red is too loud: the sound is squeezed, lower the volume. Click the red light to turn it off.")
        .accessibilityElement()
        .accessibilityLabel("Level Meter")
        .accessibilityValue(meter.isOver ? Text("Too loud") : Text("Fine"))
    }

    private func y(_ decibels: Double, top: CGFloat, bottom: CGFloat) -> CGFloat {
        bottom - (bottom - top) * LevelMeterRules.fraction(decibels)
    }

    private func color(_ zone: LevelZone) -> Color {
        switch zone {
        case .normal: .green
        case .high: .yellow
        case .over: .red
        }
    }

    private func drawStaticChrome(in graphics: inout GraphicsContext, size: CGSize) {
        let top = Self.light + Space.sm
        let bottom = max(size.height - Self.foot, top + 1)
        for index in 0..<2 {
            let x = CGFloat(index) * (Self.bar + Self.barGap)
            let letter = index == 0
                ? Text("L", comment: "One letter under the level meter's left bar")
                : Text("R", comment: "One letter under the level meter's right bar")
            graphics.draw(letter.font(.caption2).foregroundStyle(.secondary),
                          at: CGPoint(x: x + Self.bar / 2, y: bottom + Space.xs), anchor: .top)
        }
        let labelsX = 2 * Self.bar + Self.barGap + Space.xs
        for tick in LevelMeterRules.ticks {
            let label = Text(verbatim: LevelMeterRules.tickLabel(tick)).font(.caption2).monospacedDigit()
                .foregroundStyle(tick == LevelMeterRules.overDB ? .primary : .secondary)
            graphics.draw(label, at: CGPoint(x: labelsX, y: y(tick, top: top, bottom: bottom)), anchor: .leading)
        }
    }

    private func drawBars(in graphics: inout GraphicsContext, size: CGSize) {
        let top = Self.light + Space.sm
        let bottom = max(size.height - Self.foot, top + 1)
        let overY = y(LevelMeterRules.overDB, top: top, bottom: bottom)
        let highY = y(LevelMeterRules.highDB, top: top, bottom: bottom)
        let ground = GraphicsContext.Shading.style(.quaternary)

        // The red light.
        let light = CGRect(x: 0, y: 0, width: 2 * Self.bar + Self.barGap, height: Self.light)
        graphics.fill(Path(roundedRect: light, cornerRadius: 2), with: meter.isOver ? .color(.red) : ground)

        for (index, channel) in meter.channels.enumerated() {
            let x = CGFloat(index) * (Self.bar + Self.barGap)
            graphics.fill(Path(CGRect(x: x, y: top, width: Self.bar, height: bottom - top)), with: ground)
            graphics.fill(Path(CGRect(x: x, y: top, width: Self.bar, height: overY - top)), with: .color(.red.opacity(0.22)))
            let levelY = y(channel.level, top: top, bottom: bottom)
            for (from, to, zone) in [(bottom, highY, LevelZone.normal), (highY, overY, .high), (overY, top, .over)] {
                let upper = max(to, levelY)
                if upper < from {
                    graphics.fill(Path(CGRect(x: x, y: upper, width: Self.bar, height: from - upper)), with: .color(color(zone)))
                }
            }
            if channel.hold > LevelMeterRules.floorDB {
                let markY = max(y(channel.hold, top: top, bottom: bottom) - 1, top)
                graphics.fill(Path(CGRect(x: x, y: markY, width: Self.bar, height: 2)),
                              with: .color(color(LevelMeterRules.zone(channel.hold))))
            }
        }
    }
}
