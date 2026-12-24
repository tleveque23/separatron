import AVFoundation
import CoreAudio
import Observation
import SeparatronKit

/// Tools > Tuner: listens to the microphone while its window is open and follows the string played
/// (`TunerEngine`). From FretBinder's `AudioPitchEngine.swift`. Nothing is recorded or kept.
@Observable
final class TunerModel {
    enum State: Equatable {
        case stopped, starting, listening
        /// macOS doesn't let Separatron use the microphone.
        case refused
        /// No microphone, or it didn't start.
        case failed
    }

    /// A microphone or an audio interface.
    struct Input: Identifiable, Hashable {
        let id: String
        let name: String
    }

    private(set) var state = State.stopped
    private(set) var engine = TunerEngine()
    private(set) var inputs: [Input] = []

    /// The microphone chosen, nil for the Mac's own choice.
    var input: String? = TunerModel.saved("tuner.input") {
        didSet {
            guard input != oldValue else { return }
            Self.save("tuner.input", input)
            if state != .stopped { restart() }
        }
    }
    var headstock = TunerHeadstock(rawValue: TunerModel.saved("tuner.headstock") ?? "") ?? .acoustic {
        didSet { Self.save("tuner.headstock", headstock.rawValue) }
    }
    var tuning: InstrumentTuning {
        get { engine.tuning }
        set {
            engine.tuning = newValue
            Self.save("tuner.tuning", newValue.id)
        }
    }
    var isAuto: Bool {
        get { engine.isAuto }
        set { engine.isAuto = newValue }
    }
    var tolerance: Double {
        get { engine.tolerance }
        set {
            engine.tolerance = newValue
            Self.save("tuner.tolerance", engine.tolerance)
        }
    }
    var lockDelay: Double {
        get { engine.lockDelay }
        set {
            engine.lockDelay = newValue
            Self.save("tuner.lockDelay", engine.lockDelay)
        }
    }
    var needle: TunerNeedle {
        get { engine.needle }
        set {
            engine.needle = newValue
            Self.save("tuner.needle", newValue.rawValue)
        }
    }

    /// The bell's volume: Separatron's own, at most 100%.
    @ObservationIgnored var chimeVolume: () -> Double = { 1 }

    @ObservationIgnored private var audio: AVAudioEngine?
    @ObservationIgnored private var changes: NSObjectProtocol?
    @ObservationIgnored private var chime: AVAudioPlayer?
    /// Goes up at each start and stop: what an older start still brings is left out.
    @ObservationIgnored private var session = 0

    init() {
        engine.tuning = .named(Self.saved("tuner.tuning"))
        engine.tolerance = Self.saved("tuner.tolerance") ?? TunerEngine.defaultTolerance
        engine.lockDelay = Self.saved("tuner.lockDelay") ?? TunerEngine.defaultLockDelay
        engine.needle = TunerNeedle(rawValue: Self.saved("tuner.needle") ?? "") ?? .smooth
    }

    isolated deinit {
        close()
    }

    /// The seconds the engine counts in.
    static var now: TimeInterval { Date.now.timeIntervalSinceReferenceDate }

    /// The headstock drawn: the ukulele has its own.
    var shownHeadstock: TunerHeadstock { tuning.instrument == .ukulele ? .ukulele : headstock }

    func choose(_ string: TunerString) { engine.choose(string) }

    /// Listens, after macOS asked for the microphone the first time.
    func start() {
        guard state != .starting && state != .listening else { return }
        refreshInputs()
        // Snapshots and the self-test never open the microphone.
        guard !Self.isSilentRun else { return }
        session += 1
        let session = session
        state = .starting
        Task {
            let allowed = await AVCaptureDevice.requestAccess(for: .audio)
            guard session == self.session else { return }
            guard allowed else {
                state = .refused
                return
            }
            state = open(session: session) ? .listening : .failed
        }
    }

    func stop() {
        session += 1
        close()
        engine.reset()
        state = .stopped
    }

    func refreshInputs() {
        inputs = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified)
            .devices
            // Core Audio's own, made for the player while it runs.
            .filter { !$0.localizedName.hasPrefix("CADefaultDeviceAggregate") }
            .map { Input(id: $0.uniqueID, name: $0.localizedName) }
    }

    /// Takes what the microphone gave. The self-test and the snapshots call it too.
    func take(_ readings: [TunerReading], at now: TimeInterval = TunerModel.now) {
        for reading in readings where engine.take(reading, at: now) { ring() }
    }

    private func restart() {
        stop()
        start()
    }

    private func open(session: Int) -> Bool {
        let audio = AVAudioEngine()
        let node = audio.inputNode
        // The one chosen; the Mac's when it is no longer there.
        if let input, let device = Self.device(uid: input) { try? node.auAudioUnit.setDeviceID(device) }
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return false }
        Self.listen(to: node, format: format) { [weak self] readings in
            guard let self, session == self.session else { return }
            self.take(readings)
        }
        do {
            try audio.start()
        } catch {
            node.removeTap(onBus: 0)
            return false
        }
        self.audio = audio
        // Another microphone, or the one used unplugged: the engine stopped, so it starts again.
        changes = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: audio, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, session == self.session, self.audio?.isRunning == false else { return }
                self.restart()
            }
        }
        return true
    }

    private func close() {
        if let changes { NotificationCenter.default.removeObserver(changes) }
        changes = nil
        audio?.inputNode.removeTap(onBus: 0)
        audio?.stop()
        audio = nil
    }

    /// The pitch is found on the audio's thread; the readings come to the main one.
    private nonisolated static func listen(to node: AVAudioInputNode, format: AVAudioFormat,
                                           then use: @escaping @MainActor @Sendable ([TunerReading]) -> Void) {
        let ear = Ear(rate: format.sampleRate, channels: Int(format.channelCount))
        node.installTap(onBus: 0, bufferSize: AVAudioFrameCount(TunerPitch.frameSize), format: format) { buffer, _ in
            let readings = ear.hear(buffer)
            if !readings.isEmpty { Task { @MainActor in use(readings) } }
        }
    }

    /// Only used on the tap's thread.
    private nonisolated final class Ear: @unchecked Sendable {
        private var listener: TunerListener
        private let channels: Int

        init(rate: Double, channels: Int) {
            self.channels = channels
            listener = TunerListener(rate: rate, channels: channels)
        }

        func hear(_ buffer: AVAudioPCMBuffer) -> [TunerReading] {
            guard let data = buffer.floatChannelData else { return [] }
            let frames = Int(buffer.frameLength)
            guard frames > 0 else { return [] }
            if buffer.format.isInterleaved {
                let count = frames * channels
                let samples = Array(UnsafeBufferPointer(start: data[0], count: count))
                return listener.add(samples)
            }
            let channelCount = min(channels, Int(buffer.format.channelCount))
            return listener.add(nonInterleaved: data, channelCount: channelCount, frames: frames, stride: buffer.stride)
        }
    }

    private static func device(uid: String) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var name = uid as CFString
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafeMutablePointer(to: &name) {
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<CFString>.size), $0, &size, &device)
        }
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    private func ring() {
        guard !Self.isSilentRun else { return }
        if chime == nil { chime = try? AVAudioPlayer(data: Self.wav(TunerChime.samples(), rate: TunerChime.rate)) }
        chime?.volume = Float(min(chimeVolume(), 1))
        chime?.currentTime = 0
        chime?.play()
    }

    /// A 16-bit mono WAV file.
    private static func wav(_ samples: [Float], rate: Int) -> Data {
        var data = Data()
        func add(_ value: some FixedWidthInteger) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let size = UInt32(samples.count * 2)
        data.append(contentsOf: "RIFF".utf8)
        add(36 + size)
        data.append(contentsOf: "WAVEfmt ".utf8)
        add(UInt32(16))
        add(UInt16(1))
        add(UInt16(1))
        add(UInt32(rate))
        add(UInt32(rate * 2))
        add(UInt16(2))
        add(UInt16(16))
        data.append(contentsOf: "data".utf8)
        add(size)
        for sample in samples { add(Int16(max(-1, min(1, sample)) * 32767)) }
        return data
    }

    private static var isSilentRun: Bool {
        SelfTest.requested || !(ProcessInfo.processInfo.environment["APP_SNAPSHOT"] ?? "").isEmpty
    }

    /// Test and snapshot runs leave the person's choices alone.
    private static func saved<Value>(_ key: String) -> Value? {
        Store.isOverridden ? nil : UserDefaults.standard.object(forKey: key) as? Value
    }

    private static func save(_ key: String, _ value: Any?) {
        if !Store.isOverridden { UserDefaults.standard.set(value, forKey: key) }
    }
}
