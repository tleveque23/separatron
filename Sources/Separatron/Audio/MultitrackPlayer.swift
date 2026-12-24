import AVFoundation
import os
import SwiftData
import SeparatronKit

/// Plays every track of a song in sync: one AVAudioPlayerNode per track,
/// all started on the same host time, mixed by the engine's main mixer.
/// A song with no tracks yet plays its original file.
@Observable
final class MultitrackPlayer {
    private struct Track {
        let stem: Stem?
        let file: AVAudioFile
        let node: AVAudioPlayerNode
    }

    private(set) var songID: PersistentIdentifier?
    private(set) var duration: Double = 0
    private(set) var isPlaying = false
    /// Seconds from the start. Updated about 30 times a second while playing.
    private(set) var position: Double = 0 {
        didSet {
            let second = Int(position)
            if second != wholeSeconds { wholeSeconds = second }
        }
    }
    /// The position in whole seconds: views that show only the time read this, and update once a second.
    private(set) var wholeSeconds = 0
    /// Files that could not be opened, for the transport bar.
    private(set) var loadError: String?
    /// Loop: plays the loop region over and over, or the whole song without one.
    var isLooping = false {
        didSet {
            guard isLooping != oldValue else { return }
            restartIfPlaying()
        }
    }
    /// The part of the song Loop plays, chosen on the time ruler; nil: the whole song.
    var loopRegion: LoopRegion? {
        didSet { if loopRegion != oldValue, isLooping { restartIfPlaying() } }
    }
    /// What Loop plays now: the loop region, the whole song, or nothing with Loop off.
    var activeLoop: LoopRegion? {
        guard isLooping else { return nil }
        return loopRegion ?? LoopRegion(from: 0, to: duration, duration: duration)
    }
    /// Playback speed, 1 is normal (PlaybackSpeed). The pitch stays the same.
    var rate: Double = PlaybackSpeed.normal {
        didSet {
            timePitch.rate = Float(rate)
            drumsPitch.rate = Float(rate)
            guard rate != oldValue else { return }
            // The metronome counts from where the tracks started at this speed: start again from here
            // when clicks or count-in are audible, otherwise mark it to re-anchor seamlessly if turned on.
            if metronomeOn || isCounting {
                restartIfPlaying()
            } else if isPlaying {
                metronomeNeedsAnchor = true
            }
        }
    }

    // MARK: Key

    /// How far the song is transposed, in semitones (KeyRules.range); 0: as recorded. The drums keep their
    /// pitch. Set by the app for the song loaded (`Song.keyShift`).
    var key: Int = 0 {
        didSet {
            guard key != oldValue else { return }
            timePitch.pitch = Float(key * 100)
            restartIfPlaying()
        }
    }

    // MARK: Metronome

    /// True when playback speed changed while the metronome was off, so turning it on re-anchors in place.
    @ObservationIgnored private var metronomeNeedsAnchor = false

    /// The beats the metronome clicks on (TempoRules.grid), set by the app for the song shown.
    var metronomeBeats: [Beat] = [] {
        didSet { metronome.update { [metronomeBeats] in $0.beats = metronomeBeats } }
    }
    /// The metronome track's switch, volume (0...1, squared like a track's), and sound. Kept between launches.
    var metronomeOn: Bool = MultitrackPlayer.saved("metronome.on", false) {
        didSet {
            save("metronome.on", metronomeOn)
            if metronomeOn, !oldValue, isPlaying, metronomeNeedsAnchor {
                reanchorMetronome()
            } else {
                metronome.update { [metronomeOn] in $0.isOn = metronomeOn }
            }
        }
    }
    var metronomeVolume: Double = MultitrackPlayer.saved("metronome.volume", 0.8) {
        didSet {
            saveDebounced("metronome.volume", metronomeVolume)
            metronomeNode.volume = Float(MixRules.gain(volume: metronomeVolume, isMuted: false))
        }
    }
    var metronomeSound: MetronomeSound = MetronomeSound(rawValue: MultitrackPlayer.saved("metronome.sound", "")) ?? .click {
        didSet {
            save("metronome.sound", metronomeSound.rawValue)
            let sounds = MetronomeVoice.sounds(metronomeSound)
            metronome.update { $0.sound = sounds }
        }
    }

    // MARK: Count-in

    /// The count before the song starts (CountIn), when Play is pressed: its switch, how many bars, and
    /// its volume (0...1, squared like a track's). Kept between launches.
    var countInOn: Bool = MultitrackPlayer.saved("countIn.on", false) {
        didSet { save("countIn.on", countInOn) }
    }
    var countInBars: Int = MultitrackPlayer.saved("countIn.bars", 1) {
        didSet { save("countIn.bars", countInBars) }
    }
    var countInVolume: Double = MultitrackPlayer.saved("countIn.volume", 0.8) {
        didSet {
            saveDebounced("countIn.volume", countInVolume)
            countInNode.volume = Float(MixRules.gain(volume: countInVolume, isMuted: false))
        }
    }
    /// The number counted now (4, 3, 2, 1), from the moment it is heard; nil when the song plays or is stopped.
    private(set) var countNumber: Int?
    /// From Play to the start of the song, when it counts.
    var isCounting: Bool { runningCount != nil }
    /// The count of the current run, and the host time of its first click.
    @ObservationIgnored private var runningCount: (count: CountIn, start: Double)?
    private let countIn = MetronomeVoice()
    private let countInNode: AVAudioSourceNode

    private static func saved<Value>(_ key: String, _ fallback: Value) -> Value {
        Store.isOverridden ? fallback : UserDefaults.standard.object(forKey: key) as? Value ?? fallback
    }

    private func save(_ key: String, _ value: Any) {
        if !Store.isOverridden { UserDefaults.standard.set(value, forKey: key) }
    }

    @ObservationIgnored private var pendingDefaults: [String: Task<Void, Never>] = [:]

    private func saveDebounced(_ key: String, _ value: Double) {
        guard !Store.isOverridden else { return }
        pendingDefaults[key]?.cancel()
        pendingDefaults[key] = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            UserDefaults.standard.set(value, forKey: key)
        }
    }

    private let metronome = MetronomeVoice()
    private let metronomeNode: AVAudioSourceNode

    /// The volume of the whole mix, 0...2 (MixRules.maxMasterVolume), squared like a track's: above 1 it
    /// amplifies, and the limiter keeps the loudest moments under full scale. Kept between launches.
    var masterVolume: Double {
        get { storedMasterVolume }
        set {
            storedMasterVolume = newValue.isFinite ? min(max(newValue, 0), MixRules.maxMasterVolume) : 1
            saveDebounced("master.volume", storedMasterVolume)
            applyMasterVolume()
        }
    }
    private var storedMasterVolume: Double = MultitrackPlayer.savedMasterVolume

    private static var savedMasterVolume: Double {
        // APP_VOLUME=0 with a test library: a test on someone's Mac makes no sound.
        let saved = Store.isOverridden ? ProcessInfo.processInfo.environment["APP_VOLUME"].flatMap(Double.init) ?? 1
            : UserDefaults.standard.object(forKey: "master.volume") as? Double ?? 1
        return min(max(saved, 0), MixRules.maxMasterVolume)
    }

    private let engine = AVAudioEngine()
    /// Between the mix and the output: changes the speed, keeps the pitch.
    private let timePitch = AVAudioUnitTimePitch()
    /// The drums, mixed apart and through a speed change of their own: a new key moves everything but them.
    private let drumsMixer = AVAudioMixerNode()
    private let drumsPitch = AVAudioUnitTimePitch()
    /// After the speed change: the tracks and the metronome, then the master volume up to 100 %.
    private let output = AVAudioMixerNode()
    /// The master volume above 100 %, in dB (up to +12). The level meter measures what comes out of it.
    private let boost = AVAudioUnitEQ(numberOfBands: 0)
    /// Last before the device: Apple's peak limiter keeps the loudest moments under full scale instead of
    /// letting them crackle.
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    /// The level after the master volume, before the limiter, for the level meter.
    let levels = LevelTap()
    private var tracks: [Track] = []
    /// Where the current run of the nodes started, in seconds.
    private var startPosition: Double = 0
    /// How long the tracks wait for the count after the nodes start, in seconds of the song.
    private var startDelay = 0.0
    /// How far ahead the nodes are started, in seconds.
    private static let startMargin = 0.05
    /// How far ahead the first click of the count is.
    private static let countMargin = 0.1
    /// Bumped on every stop, so callbacks from older runs are ignored.
    private var generation = 0
    /// Bumped on every `load(_:)`, so `observeMix` never stacks duplicate chains.
    @ObservationIgnored private var loadGeneration = 0
    /// Index of the longest track, used as the timing/playhead reference.
    @ObservationIgnored private var clockTrackIndex = 0
    private var segmentsLeft = 0
    /// The loop of the current run, so the position wraps as the audio does.
    private var runningLoop: LoopRegion?
    private var clock: Task<Void, Never>?
    private var configObserver: NSObjectProtocol?

    init() {
        metronomeNode = metronome.makeNode()
        countInNode = countIn.makeNode()
        engine.attach(timePitch)
        engine.attach(drumsMixer)
        engine.attach(drumsPitch)
        engine.attach(output)
        engine.attach(metronomeNode)
        engine.attach(countInNode)
        engine.attach(boost)
        engine.attach(limiter)
        engine.disconnectNodeOutput(engine.mainMixerNode)
        engine.connect(engine.mainMixerNode, to: timePitch, format: nil)
        engine.connect(timePitch, to: output, format: nil)
        engine.connect(drumsMixer, to: drumsPitch, format: nil)
        engine.connect(drumsPitch, to: output, format: nil)
        engine.connect(metronomeNode, to: output, format: AVAudioFormat(standardFormatWithSampleRate: MetronomeVoice.sampleRate, channels: 1))
        engine.connect(countInNode, to: output, format: AVAudioFormat(standardFormatWithSampleRate: MetronomeVoice.sampleRate, channels: 1))
        engine.connect(output, to: boost, format: nil)
        engine.connect(boost, to: limiter, format: nil)
        engine.connect(limiter, to: engine.outputNode, format: nil)
        levels.attach(to: boost.audioUnit)
        applyMasterVolume()
        metronomeNode.volume = Float(MixRules.gain(volume: metronomeVolume, isMuted: false))
        let sounds = MetronomeVoice.sounds(metronomeSound)
        metronome.update { [metronomeOn] in
            $0.isOn = metronomeOn
            $0.sound = sounds
        }
        countInNode.volume = Float(MixRules.gain(volume: countInVolume, isMuted: false))
        let counts = (normal: CountIn.samples(rate: MetronomeVoice.sampleRate, last: false),
                      accent: CountIn.samples(rate: MetronomeVoice.sampleRate, last: true))
        countIn.update { $0.sound = counts }
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            // The output device changed and the engine stopped. Carry on from where we were.
            MainActor.assumeIsolated {
                guard let self, self.isPlaying else { return }
                let counting = self.isCounting
                self.pause()
                self.play(countingIn: counting)
            }
        }
    }

    isolated deinit {
        clock?.cancel()
        for task in pendingDefaults.values { task.cancel() }
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        engine.stop()
        levels.detach(from: boost.audioUnit)
    }

    var hasTracks: Bool { !tracks.isEmpty }

    // MARK: Loading

    /// Loads the tracks of a song (or its original file), or unloads with nil.
    func load(_ song: Song?) {
        stopNodes()
        isPlaying = false
        loopRegion = nil
        for track in tracks { engine.detach(track.node) }
        tracks = []
        position = 0
        duration = 0
        loadError = nil
        songID = song?.id
        key = song?.keyShift ?? 0
        guard let song else { return }

        var sources: [(Stem?, URL)] = []
        if song.state == .separated, !song.stems.isEmpty {
            for stem in song.orderedStems {
                guard let kind = stem.kind else { continue }
                sources.append((stem, song.folder.stem(kind)))
            }
        } else {
            sources.append((nil, song.folder.original(extension: song.sourceExtension)))
        }
        var missing: [String] = []
        for (stem, url) in sources {
            do {
                let file = try AVAudioFile(forReading: url)
                let rate = file.processingFormat.sampleRate
                guard rate.isFinite, rate > 0, file.length > 0 else {
                    missing.append(stem?.title ?? song.sourceFileName)
                    continue
                }
                let node = AVAudioPlayerNode()
                engine.attach(node)
                let isDrums = stem?.kind?.keepsPitch ?? false
                engine.connect(node, to: isDrums ? drumsMixer : engine.mainMixerNode, format: file.processingFormat)
                tracks.append(Track(stem: stem, file: file, node: node))
            } catch {
                missing.append(stem?.title ?? song.sourceFileName)
            }
        }
        if !missing.isEmpty {
            loadError = missing.count == sources.count
                ? String(localized: "The audio files of this song can’t be found.")
                : String(localized: "Files not found: \(missing.joined(separator: ", "))")
        }
        let durations = tracks.map { Double($0.file.length) / $0.file.processingFormat.sampleRate }
        duration = durations.max() ?? 0
        clockTrackIndex = durations.indices.max(by: { durations[$0] < durations[$1] }) ?? 0
        loadGeneration += 1
        observeMix(for: loadGeneration)
    }

    // MARK: Mix

    /// Applies volume, pan, and mute, and again each time one of them changes.
    private func observeMix(for load: Int) {
        guard load == loadGeneration else { return }
        withObservationTracking {
            applyMix()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeMix(for: load) }
        }
    }

    private func applyMix() {
        for track in tracks {
            guard let stem = track.stem else {
                track.node.volume = 1
                continue
            }
            guard !stem.isDeleted else { continue }
            track.node.volume = Float(MixRules.gain(volume: stem.volume, isMuted: stem.isMuted))
            track.node.pan = Float(stem.pan)
        }
    }

    /// The gain of the whole mix, 0...4: the master volume, squared.
    var masterGain: Float { Float(MixRules.masterGain(volume: masterVolume)) }

    /// The gain above 100 %, in dB, for tests.
    var appliedBoost: Float { boost.globalGain }

    private func applyMasterVolume() {
        // Up to 100 % on the mixer; above, the boost (the mixer's volume stops at 1).
        let gain = masterGain
        // Started from the self-test: stay silent.
        output.outputVolume = SelfTest.requested ? 0 : min(gain, 1)
        boost.globalGain = gain > 1 ? 20 * log10(gain) : 0
    }

    /// The key change of the tracks and of the drums right now, in cents, for tests.
    var appliedPitch: (tracks: Float, drums: Float) { (timePitch.pitch, drumsPitch.pitch) }

    /// The speed the audio unit plays at right now, for tests.
    var appliedRate: Float { timePitch.rate }

    /// The gain a track gets right now, for tests.
    func gain(of stem: Stem) -> Float? {
        tracks.first { $0.stem === stem }?.node.volume
    }

    /// What `measureCountIn` finds, times in seconds of host time.
    struct CountInMeasure {
        /// When each click of the count starts, and its loudest sample.
        var clicks: [Double]
        var peaks: [Float]
        /// When the tracks come out of the speed change; nil: never.
        var song: Double?
        /// How far apart the tracks are, in seconds.
        var spread: Double
    }

    /// For tests: plays from `position` with the count and measures what the audio thread makes, before the
    /// volumes (so the self-test stays silent). `cold` stops the engine first, as at the first Play.
    func measureCountIn(from position: Double, seconds: Double, cold: Bool = false) async -> CountInMeasure {
        pause()
        seek(to: position)
        // The speed change still lets out the end of what played before.
        try? await Task.sleep(for: .seconds(0.4))
        let clicks = OnsetTap(silence: 0.1), song = OnsetTap(silence: 0.1)
        clicks.install(on: countInNode)
        song.install(on: timePitch)
        if cold { engine.stop() }
        play(countingIn: true)
        try? await Task.sleep(for: .seconds(seconds))
        let played = playedByTrack
        pause()
        countInNode.removeTap(onBus: 0)
        timePitch.removeTap(onBus: 0)
        return CountInMeasure(clicks: clicks.onsets, peaks: clicks.peaks, song: song.onsets.first,
                              spread: (played.max() ?? 0) - (played.min() ?? 0))
    }

    /// For tests: how many seconds each track has played, all at the same moment of the audio thread.
    private var playedByTrack: [Double] {
        guard let now = tracks.first?.node.lastRenderTime else { return [] }
        return tracks.map { track in
            track.node.playerTime(forNodeTime: now).map { Double($0.sampleTime) / $0.sampleRate } ?? -1
        }
    }

    // MARK: Transport

    /// Play and pause, as people ask for it: with the count before the song when it is on. Pausing
    /// during the count calls it off.
    func togglePlayback() {
        isPlaying ? pause() : play(countingIn: countInOn)
    }

    /// Plays from the playhead, after the count with `countingIn`.
    func play(countingIn: Bool = false) {
        guard hasTracks, !isPlaying else { return }
        let loop = activeLoop
        if let loop {
            // Before the loop, playback goes on into it; after it, it starts at its start.
            if position >= loop.end - 0.01 { position = loop.start }
        } else if position >= duration - 0.05 {
            position = 0
        }
        do {
            if !engine.isRunning { try engine.start() }
        } catch {
            loadError = String(localized: "The audio output doesn’t respond: \(error.localizedDescription)")
            return
        }
        generation += 1
        let run = generation
        startPosition = position
        runningLoop = loop
        segmentsLeft = 0
        let counting = countingIn ? CountIn(beats: metronomeBeats, position: position, rate: rate, bars: countInBars) : nil
        // How long from now the song starts; the first click of the count is `countMargin` from now.
        let songIn = counting.map { Self.countMargin + $0.length } ?? Self.startMargin
        // The tracks wait for the count in their own time, which the speed change stretches like the song.
        startDelay = (songIn - Self.startMargin) * rate
        for track in tracks {
            let rate = track.file.processingFormat.sampleRate
            let first = AVAudioFramePosition(position * rate)
            let last = loop.map { min(AVAudioFramePosition($0.end * rate), track.file.length) } ?? track.file.length
            let count = last - first
            guard count > 0 else { continue }
            segmentsLeft += 1
            let start = counting == nil ? nil : AVAudioTime(sampleTime: AVAudioFramePosition(startDelay * rate), atRate: rate)
            if let loop {
                // Queue enough loop iterations to cover >= 1.5 s even on very short loops at 1.5x speed.
                let extra = min(12, max(2, Int(ceil(1.5 * self.rate / max(loop.length, 0.05)))))
                track.node.scheduleSegment(track.file, startingFrame: first, frameCount: AVAudioFrameCount(count), at: start)
                for _ in 0..<extra { scheduleLoop(of: track, loop, run: run) }
            } else {
                track.node.scheduleSegment(track.file, startingFrame: first, frameCount: AVAudioFrameCount(count), at: start, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                    Task { @MainActor in self?.segmentFinished(run) }
                }
            }
        }
        guard segmentsLeft > 0 else { return }
        // The speed change starts afresh: what it still holds from an earlier speed would shift the tracks
        // from the count and the metronome, by up to a tenth of a second. Just before the nodes start, so
        // it always fills up again after them (the self-test measures where the song comes out).
        timePitch.reset()
        drumsPitch.reset()
        // Every node starts at the same moment of the time they share, counted in samples from the audio
        // thread's last turn, so they stay in sync. With a host time each start waits for that thread (about
        // 10 ms a track, too late for the first click of the count with 12 tracks) and is read again before
        // the speed change, where the tracks drift apart at any speed but 100 %.
        let refTrack = tracks.indices.contains(clockTrackIndex) ? tracks[clockTrackIndex] : tracks[0]
        let sameSampleRate = tracks.allSatisfy { $0.file.processingFormat.sampleRate == refTrack.file.processingFormat.sampleRate }
        var now = mach_absolute_time()
        let hostStart = now + AVAudioTime.hostTime(forSeconds: Self.startMargin)
        var start = AVAudioTime(hostTime: hostStart)
        if sameSampleRate, let last = refTrack.node.lastRenderTime, last.isSampleTimeValid {
            start = AVAudioTime(sampleTime: last.sampleTime + AVAudioFramePosition(Self.startMargin * rate * last.sampleRate), atRate: last.sampleRate)
            if last.isHostTimeValid { now = last.hostTime }
        }
        let host = now + AVAudioTime.hostTime(forSeconds: songIn)
        let latency = timePitch.latency
        // The clicks are ready before the nodes start, which takes a while with many tracks.
        if let count = counting {
            // The counts are beats of the song before the playhead, so they run on into it.
            let lead = count.length * rate
            let clicks = count.clicks.map { [position, rate] in
                Beat(time: position - lead + $0.time * rate, isDownbeat: $0.isLast)
            }
            countIn.update { [position, rate] state in
                state.isOn = true
                state.isRunning = true
                state.beats = clicks
                state.anchorHost = MetronomeVoice.seconds(ofHost: host)
                state.anchorTime = position
                state.lead = lead
                state.rate = rate
                state.latency = latency
                state.run += 1
            }
            runningCount = (count, MetronomeVoice.seconds(ofHost: host) + latency - count.length)
        }
        metronomeNeedsAnchor = false
        metronome.update { [position, rate] state in
            state.isRunning = true
            state.anchorHost = MetronomeVoice.seconds(ofHost: host)
            state.anchorTime = position
            state.rate = rate
            state.loop = loop
            state.latency = latency
            state.run += 1
        }
        for track in tracks { track.node.play(at: start) }
        isPlaying = true
        startClock()
    }

    /// Queues the loop once more on a track's node, and again when it has been read.
    private func scheduleLoop(of track: Track, _ loop: LoopRegion, run: Int) {
        let rate = track.file.processingFormat.sampleRate
        let first = AVAudioFramePosition(loop.start * rate)
        let count = min(AVAudioFramePosition(loop.end * rate), track.file.length) - first
        guard count > 0 else { return }
        track.node.scheduleSegment(track.file, startingFrame: first, frameCount: AVAudioFrameCount(count), at: nil, completionCallbackType: .dataConsumed) { [weak self] _ in
            Task { @MainActor in
                guard let self, run == self.generation else { return }
                self.scheduleLoop(of: track, loop, run: run)
            }
        }
    }

    /// Starts again from where playback is, after a change to the loop or the speed.
    private func restartIfPlaying() {
        guard isPlaying else { return }
        let counting = isCounting
        position = renderedPosition() ?? position
        stopNodes()
        isPlaying = false
        play(countingIn: counting)
    }

    func pause() {
        guard isPlaying else { return }
        position = renderedPosition() ?? position
        stopNodes()
        isPlaying = false
    }

    /// Moves the playhead. Playback carries on from there if it was running, and the count starts again.
    func seek(to seconds: Double) {
        let wasPlaying = isPlaying
        let counting = isCounting
        stopNodes()
        isPlaying = false
        position = MixRules.clamp(seconds, duration: duration)
        if wasPlaying { play(countingIn: counting) }
    }

    func skip(by seconds: Double) {
        seek(to: (renderedPosition() ?? position) + seconds)
    }

    func returnToStart() {
        seek(to: 0)
    }

    private func segmentFinished(_ run: Int) {
        guard run == generation else { return }
        segmentsLeft -= 1
        guard segmentsLeft <= 0 else { return }
        stopNodes()
        isPlaying = false
        position = 0
    }

    private func stopNodes() {
        generation += 1
        clock?.cancel()
        clock = nil
        metronome.update { $0.isRunning = false }
        countIn.update { $0.isRunning = false }
        runningCount = nil
        if countNumber != nil { countNumber = nil }
        for track in tracks { track.node.stop() }
    }

    private func renderedPosition() -> Double? {
        guard tracks.indices.contains(clockTrackIndex) else { return nil }
        let node = tracks[clockTrackIndex].node
        guard let nodeTime = node.lastRenderTime,
              let time = node.playerTime(forNodeTime: nodeTime), time.sampleRate > 0 else { return nil }
        let played = max(0, Double(time.sampleTime) / time.sampleRate - startDelay)
        let linear = startPosition + played
        return MixRules.clamp(runningLoop?.wrap(linear) ?? linear, duration: duration)
    }

    /// Re-anchors the metronome in place to the current audio clock without interrupting playback.
    private func reanchorMetronome() {
        metronomeNeedsAnchor = false
        guard tracks.indices.contains(clockTrackIndex) else {
            metronome.update { $0.isOn = true }
            return
        }
        let node = tracks[clockTrackIndex].node
        let nodeTime = node.lastRenderTime
        let host = (nodeTime?.isHostTimeValid == true ? nodeTime?.hostTime : nil) ?? mach_absolute_time()
        let songTime: Double
        if let nodeTime, let time = node.playerTime(forNodeTime: nodeTime), time.sampleRate > 0 {
            let played = max(0, Double(time.sampleTime) / time.sampleRate - startDelay)
            let linear = startPosition + played
            songTime = MixRules.clamp(runningLoop?.wrap(linear) ?? linear, duration: duration)
        } else {
            songTime = position
        }
        let rate = self.rate
        let loop = runningLoop
        let latency = timePitch.latency
        metronome.update { state in
            state.isOn = true
            state.isRunning = true
            state.anchorHost = MetronomeVoice.seconds(ofHost: host)
            state.anchorTime = songTime
            state.rate = rate
            state.loop = loop
            state.latency = latency
            state.run += 1
        }
    }

    /// The number shown, from the clock the clicks follow; written only when it changes.
    private func updateCount() {
        guard let running = runningCount else { return }
        let elapsed = MetronomeVoice.seconds(ofHost: mach_absolute_time()) - running.start
        guard elapsed >= 0 else { return }
        let number = running.count.number(at: elapsed)
        if number != countNumber { countNumber = number }
        if number == nil { runningCount = nil }
    }

    private func startClock() {
        clock?.cancel()
        clock = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if let now = self.renderedPosition() { self.position = now }
                self.updateCount()
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }
}

/// For tests: the host times (seconds) at which a node's sound starts again after some silence.
private nonisolated final class OnsetTap: Sendable {
    private struct Found {
        var onsets: [Double] = []
        var peaks: [Float] = []
        var lastLoud = -Double.infinity
    }
    private let silence: Double
    private let found = OSAllocatedUnfairLock(initialState: Found())

    init(silence: Double) { self.silence = silence }

    var onsets: [Double] { found.withLock { $0.onsets } }
    /// The loudest sample of each.
    var peaks: [Float] { found.withLock { $0.peaks } }

    func install(on node: AVAudioNode) {
        node.installTap(onBus: 0, bufferSize: 4096, format: nil) { [self] buffer, time in
            guard time.isHostTimeValid, let data = buffer.floatChannelData?[0] else { return }
            let start = MetronomeVoice.seconds(ofHost: time.hostTime)
            let rate = buffer.format.sampleRate
            let samples = Array(UnsafeBufferPointer(start: data, count: Int(buffer.frameLength)))
            found.withLock { found in
                for (frame, sample) in samples.enumerated() where abs(sample) > 0.2 {
                    let now = start + Double(frame) / rate
                    if now - found.lastLoud > silence {
                        found.onsets.append(now)
                        found.peaks.append(0)
                    }
                    found.lastLoud = now
                    found.peaks[found.peaks.count - 1] = max(found.peaks[found.peaks.count - 1], abs(sample))
                }
            }
        }
    }
}
