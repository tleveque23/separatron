import AVFoundation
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
    var isLooping = false
    /// Playback speed, 1 is normal (PlaybackSpeed). The pitch stays the same.
    var rate: Double = PlaybackSpeed.normal {
        didSet { timePitch.rate = Float(rate) }
    }

    /// The volume of the whole mix, 0...1, squared like a track's. Kept between launches.
    var masterVolume: Double {
        get { storedMasterVolume }
        set {
            storedMasterVolume = min(max(newValue, 0), 1)
            if !Store.isOverridden { UserDefaults.standard.set(storedMasterVolume, forKey: "master.volume") }
            applyMasterVolume()
        }
    }
    private var storedMasterVolume: Double = MultitrackPlayer.savedMasterVolume

    private static var savedMasterVolume: Double {
        Store.isOverridden ? 1 : UserDefaults.standard.object(forKey: "master.volume") as? Double ?? 1
    }

    private let engine = AVAudioEngine()
    /// Between the mix and the output: changes the speed, keeps the pitch.
    private let timePitch = AVAudioUnitTimePitch()
    private var tracks: [Track] = []
    /// Where the current run of the nodes started, in seconds.
    private var startPosition: Double = 0
    /// Bumped on every stop, so callbacks from older runs are ignored.
    private var generation = 0
    private var segmentsLeft = 0
    private var clock: Task<Void, Never>?
    private var configObserver: NSObjectProtocol?

    init() {
        applyMasterVolume()
        engine.attach(timePitch)
        engine.disconnectNodeOutput(engine.mainMixerNode)
        engine.connect(engine.mainMixerNode, to: timePitch, format: nil)
        engine.connect(timePitch, to: engine.outputNode, format: nil)
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            // The output device changed and the engine stopped. Carry on from where we were.
            MainActor.assumeIsolated {
                guard let self, self.isPlaying else { return }
                self.pause()
                self.play()
            }
        }
    }

    var hasTracks: Bool { !tracks.isEmpty }

    // MARK: Loading

    /// Loads the tracks of a song (or its original file), or unloads with nil.
    func load(_ song: Song?) {
        stopNodes()
        isPlaying = false
        for track in tracks { engine.detach(track.node) }
        tracks = []
        position = 0
        duration = 0
        loadError = nil
        songID = song?.id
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
                let node = AVAudioPlayerNode()
                engine.attach(node)
                engine.connect(node, to: engine.mainMixerNode, format: file.processingFormat)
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
        duration = tracks.map { Double($0.file.length) / $0.file.processingFormat.sampleRate }.max() ?? 0
        observeMix(for: songID)
    }

    // MARK: Mix

    /// Applies volume, pan, and mute, and again each time one of them changes.
    private func observeMix(for id: PersistentIdentifier?) {
        guard id == songID else { return }
        withObservationTracking {
            applyMix()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeMix(for: id) }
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

    /// The gain of the whole mix: the master volume, squared.
    var masterGain: Float { Float(MixRules.gain(volume: masterVolume, isMuted: false)) }

    private func applyMasterVolume() {
        // Started from the self-test: stay silent.
        engine.mainMixerNode.outputVolume = SelfTest.requested ? 0 : masterGain
    }

    /// The speed the audio unit plays at right now, for tests.
    var appliedRate: Float { timePitch.rate }

    /// The gain a track gets right now, for tests.
    func gain(of stem: Stem) -> Float? {
        tracks.first { $0.stem === stem }?.node.volume
    }

    // MARK: Transport

    func togglePlayback() {
        isPlaying ? pause() : play()
    }

    func play() {
        guard hasTracks, !isPlaying else { return }
        if position >= duration - 0.05 { position = 0 }
        do {
            if !engine.isRunning { try engine.start() }
        } catch {
            loadError = String(localized: "The audio output doesn’t respond: \(error.localizedDescription)")
            return
        }
        generation += 1
        let run = generation
        startPosition = position
        segmentsLeft = 0
        for track in tracks {
            let rate = track.file.processingFormat.sampleRate
            let first = AVAudioFramePosition(position * rate)
            let count = track.file.length - first
            guard count > 0 else { continue }
            segmentsLeft += 1
            track.node.scheduleSegment(track.file, startingFrame: first, frameCount: AVAudioFrameCount(count), at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                Task { @MainActor in self?.segmentFinished(run) }
            }
        }
        guard segmentsLeft > 0 else { return }
        // Every node starts on the same host time, a little ahead, so they stay in sync.
        let start = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: 0.05))
        for track in tracks { track.node.play(at: start) }
        isPlaying = true
        startClock()
    }

    func pause() {
        guard isPlaying else { return }
        position = renderedPosition() ?? position
        stopNodes()
        isPlaying = false
    }

    /// Moves the playhead. Playback carries on from there if it was running.
    func seek(to seconds: Double) {
        let wasPlaying = isPlaying
        stopNodes()
        isPlaying = false
        position = MixRules.clamp(seconds, duration: duration)
        if wasPlaying { play() }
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
        if isLooping { play() }
    }

    private func stopNodes() {
        generation += 1
        clock?.cancel()
        clock = nil
        for track in tracks { track.node.stop() }
    }

    private func renderedPosition() -> Double? {
        guard let node = tracks.first?.node, let nodeTime = node.lastRenderTime,
              let time = node.playerTime(forNodeTime: nodeTime), time.sampleRate > 0 else { return nil }
        let played = max(0, Double(time.sampleTime) / time.sampleRate)
        return MixRules.clamp(startPosition + played, duration: duration)
    }

    private func startClock() {
        clock?.cancel()
        clock = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if let now = self.renderedPosition() { self.position = now }
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }
}
