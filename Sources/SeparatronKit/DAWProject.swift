import Foundation

// A song's tracks as a project another audio app opens: Audacity (`.aup3`, `.aup4`) or SoundCraft
// (`.scraft`). The documents and the audio blocks' summaries are made here; the app reads the tracks
// and writes the files (`DAWExporter`). The same as the Rust app's `daw_project.rs`: both write the
// fixtures in `Tests/SeparatronKitTests/Fixtures/`.
//
// Neither format has a published specification. The Audacity project is a SQLite database: the
// project as a binary XML document (names in a dictionary, values in their own types), and the
// audio in blocks of up to 262 144 float samples, each with its summaries for the waveform.
// Audacity 4 opens `.aup3` too, converting it; Audacity 3 doesn't open `.aup4`. A SoundCraft
// session is a JSON document with its audio in `Audio Files/` beside it; we write version 1,
// which every SoundCraft reads.

/// A track of the project: one stem, as it is set in the mixer.
public struct DAWTrack: Sendable, Equatable {
    public var name: String
    public var kind: StemKind
    /// The mixer's volume, 0...1 (its slider, not yet squared).
    public var volume: Double
    /// -1 (left) ... 1 (right)
    public var pan: Double
    public var muted: Bool

    public init(name: String, kind: StemKind, volume: Double, pan: Double, muted: Bool) {
        self.name = name
        self.kind = kind
        self.volume = volume
        self.pan = pan
        self.muted = muted
    }

    /// The track's gain, 0...1, as the mixer plays it when on.
    public var gain: Double { MixRules.gain(volume: volume, isMuted: false) }

    /// The gain in decibels, -144 for silence (SoundCraft's lowest).
    public var gainDB: Double {
        gain <= 0 ? -144 : min(max(20 * log10(gain), -144), 12)
    }
}

/// A label on the timeline: a chord, or a line of the lyrics.
public struct DAWLabel: Sendable, Equatable {
    public var start: Double
    public var end: Double
    public var title: String

    public init(start: Double, end: Double, title: String) {
        self.start = start
        self.end = end
        self.title = title
    }
}

/// What goes in the project besides the audio.
public struct DAWProject: Sendable, Equatable {
    public var title: String
    public var sampleRate: Int
    /// The song's tempo, when known.
    public var bpm: Double?
    public var tracks: [DAWTrack]
    /// The chords as the app shows them (as shapes with a capo), in time order.
    public var chords: [DAWLabel]
    /// The lines of the lyrics, in time order.
    public var lyrics: [DAWLabel]
    /// The names of the chords' and the lyrics' label tracks, in the person's language.
    public var labelTracks: [String]

    public init(title: String, sampleRate: Int, bpm: Double?, tracks: [DAWTrack], chords: [DAWLabel], lyrics: [DAWLabel],
                labelTracks: [String] = [String(localized: "Chords"), String(localized: "Lyrics")]) {
        self.title = title
        self.sampleRate = sampleRate
        self.bpm = bpm
        self.tracks = tracks
        self.chords = chords
        self.lyrics = lyrics
        self.labelTracks = labelTracks
    }

    /// The chord labels: one per chord, named as the app shows it with the song's capo.
    public static func chordLabels(_ spans: [ChordSpan], capo: Int) -> [DAWLabel] {
        ChordRules.shapes(spans, capo: capo).compactMap { span in
            span.name.map { DAWLabel(start: span.start, end: max(span.end, span.start), title: $0) }
        }
    }

    /// The lyric labels: one per line that has words.
    public static func lyricLabels(_ lines: [LyricLine]) -> [DAWLabel] {
        lines.compactMap { line in
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : DAWLabel(start: line.start, end: max(line.end, line.start), title: text)
        }
    }

    /// The color of a track kind in the projects, the same as its waveform in the Rust app.
    public static func color(of kind: StemKind) -> [UInt8] {
        switch kind {
        case .vocals, .leadVocals: [255, 45, 85]
        case .backingVocals: [175, 82, 222]
        case .instrumental: [0, 122, 255]
        case .drums, .kick, .snare, .toms: [255, 149, 0]
        case .hihat, .ride, .crash: [255, 204, 0]
        case .bass: [88, 86, 214]
        case .guitar, .acousticGuitar: [52, 199, 89]
        case .electricGuitar: [0, 199, 190]
        case .piano: [48, 176, 199]
        case .other, .otherGuitar: [142, 142, 147]
        }
    }
}

// MARK: - Audacity

/// The Audacity project versions people choose from.
public enum AudacityVersion: String, CaseIterable, Sendable, Identifiable {
    /// `.aup3`: opened by Audacity 3 and 4 (which converts it).
    case aup3
    /// `.aup4`: Audacity 4's own, which Audacity 3 doesn't open.
    case aup4

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .aup3: String(localized: "Audacity 3 and 4 (.aup3)")
        case .aup4: String(localized: "Audacity 4 (.aup4)")
        }
    }

    public var fileExtension: String { rawValue }

    /// `PRAGMA user_version`: the oldest Audacity that reads the file, packed as four bytes. Audacity
    /// refuses a newer one, and updates an older one when it opens it.
    public var userVersion: UInt32 {
        switch self {
        case .aup3: 3 << 24
        case .aup4: 4 << 24
        }
    }
}

/// The Audacity project file's layout.
public enum AudacityFormat {
    /// `PRAGMA application_id`: "AUDY".
    public static let applicationID: Int32 = 0x4155_4459
    /// Float samples, the format of every block.
    public static let floatSamples: Int64 = 0x0004_000F
    /// The most samples in a block of floats (1 MB).
    public static let maxBlockSamples = 262_144

    /// The tables, as Audacity makes them.
    public static let schema = """
        CREATE TABLE IF NOT EXISTS project (id INTEGER PRIMARY KEY, dict BLOB, doc BLOB);\
        CREATE TABLE IF NOT EXISTS autosave (id INTEGER PRIMARY KEY, dict BLOB, doc BLOB);\
        CREATE TABLE IF NOT EXISTS sampleblocks (blockid INTEGER PRIMARY KEY AUTOINCREMENT, sampleformat INTEGER, \
        summin REAL, summax REAL, sumrms REAL, summary256 BLOB, summary64k BLOB, samples BLOB);
        """
}

/// One block of samples with what Audacity keeps to draw it quickly: min, max and RMS for every 256
/// samples and every 65 536 samples, and for the whole block.
public struct AudacityBlock: Sendable, Equatable {
    public var min: Float
    public var max: Float
    public var rms: Float
    /// Little-endian floats, (min, max, rms) per 256 samples, padded to 256 of them per 64k.
    public var summary256: Data
    /// Little-endian floats, (min, max, rms) per 65 536 samples.
    public var summary64k: Data
    /// The samples, little-endian floats.
    public var samples: Data

    public init(_ samples: [Float]) {
        let count = samples.count
        let frames64k = (count + 65_535) / 65_536
        let frames256 = frames64k * 256
        let used256 = (count + 255) / 256

        var summary256: [Float] = []
        summary256.reserveCapacity(frames256 * 3)
        var totalSquares = 0.0
        var start = 0
        while start < count {
            let end = Swift.min(start + 256, count)
            var low = samples[start], high = samples[start], squares: Float = 0
            for index in start..<end {
                let sample = samples[index]
                if sample < low { low = sample }
                if sample > high { high = sample }
                squares += sample * sample
            }
            totalSquares += Double(squares)
            summary256.append(low)
            summary256.append(high)
            summary256.append((squares / Float(end - start)).squareRoot())
            start = end
        }
        // Frames past the samples count for nothing: a min above every sample, a max below.
        for _ in used256..<Swift.max(frames256, used256) {
            summary256.append(Float.greatestFiniteMagnitude)
            summary256.append(-Float.greatestFiniteMagnitude)
            summary256.append(0)
        }

        // The last 64k frame's RMS is over the 256-frames it holds, the last one counted in part.
        let partial = count % 256 == 0 ? 0.0 : 1.0 - Double(count % 256) / 256.0
        let usedInLast = frames64k == 0 ? 0.0 : Double(used256 - (frames64k - 1) * 256)
        var summary64k: [Float] = []
        summary64k.reserveCapacity(frames64k * 3)
        for index in 0..<frames64k {
            var low = Float.greatestFiniteMagnitude, high = -Float.greatestFiniteMagnitude, squares: Float = 0
            for frame in (index * 256)..<((index + 1) * 256) {
                let base = frame * 3
                low = Swift.min(low, summary256[base])
                high = Swift.max(high, summary256[base + 1])
                let rms = summary256[base + 2]
                squares += rms * rms
            }
            let frames = index + 1 < frames64k ? 256.0 : usedInLast - partial
            summary64k.append(low)
            summary64k.append(high)
            summary64k.append(Float((Double(squares) / frames).squareRoot()))
        }

        let lows = stride(from: 0, to: summary64k.count, by: 3).map { summary64k[$0] }
        let highs = stride(from: 1, to: summary64k.count, by: 3).map { summary64k[$0] }
        self.min = count == 0 ? 0 : lows.reduce(Float.greatestFiniteMagnitude, Swift.min)
        self.max = count == 0 ? 0 : highs.reduce(-Float.greatestFiniteMagnitude, Swift.max)
        self.rms = count == 0 ? 0 : Float((totalSquares / Double(count)).squareRoot())
        self.summary256 = Self.bytes(summary256)
        self.summary64k = Self.bytes(summary64k)
        self.samples = Self.bytes(samples)
    }

    /// Floats as little-endian bytes.
    public static func bytes(_ values: [Float]) -> Data {
        #if _endian(big)
        var data = Data(capacity: values.count * 4)
        for value in values {
            withUnsafeBytes(of: value.bitPattern.littleEndian) { data.append(contentsOf: $0) }
        }
        return data
        #else
        return values.withUnsafeBufferPointer { Data(buffer: $0) }
        #endif
    }
}

/// Audacity's binary XML: a dictionary of the names, then the document, names by number.
public struct BinaryXML {
    private var names: [String: UInt16] = [:]
    private(set) var dict = Data([Field.charSize, 1]) // Strings are UTF-8: one byte per character unit.
    private(set) var doc = Data()

    private enum Field {
        static let charSize: UInt8 = 0
        static let startTag: UInt8 = 1
        static let endTag: UInt8 = 2
        static let string: UInt8 = 3
        static let int: UInt8 = 4
        static let bool: UInt8 = 5
        static let long: UInt8 = 6
        static let longLong: UInt8 = 7
        static let sizeT: UInt8 = 8
        static let double: UInt8 = 10
        static let raw: UInt8 = 12
        static let name: UInt8 = 15
    }

    public init() {}

    private static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

    private mutating func name(_ name: String) {
        let id: UInt16
        if let known = names[name] {
            id = known
        } else {
            id = UInt16(names.count)
            names[name] = id
            dict.append(Field.name)
            Self.append(id, to: &dict)
            Self.append(UInt16(name.utf8.count), to: &dict)
            dict.append(contentsOf: Array(name.utf8))
        }
        Self.append(id, to: &doc)
    }

    private mutating func text(_ value: String) {
        Self.append(Int32(value.utf8.count), to: &doc)
        doc.append(contentsOf: Array(value.utf8))
    }

    public mutating func raw(_ value: String) {
        doc.append(Field.raw)
        text(value)
    }

    public mutating func start(_ tag: String) {
        doc.append(Field.startTag)
        name(tag)
    }

    public mutating func end(_ tag: String) {
        doc.append(Field.endTag)
        name(tag)
    }

    public mutating func string(_ name: String, _ value: String) {
        doc.append(Field.string)
        self.name(name)
        text(value)
    }

    public mutating func int(_ name: String, _ value: Int32) {
        doc.append(Field.int)
        self.name(name)
        Self.append(value, to: &doc)
    }

    public mutating func bool(_ name: String, _ value: Bool) {
        doc.append(Field.bool)
        self.name(name)
        doc.append(value ? 1 : 0)
    }

    public mutating func long(_ name: String, _ value: Int32) {
        doc.append(Field.long)
        self.name(name)
        Self.append(value, to: &doc)
    }

    public mutating func longLong(_ name: String, _ value: Int64) {
        doc.append(Field.longLong)
        self.name(name)
        Self.append(value, to: &doc)
    }

    public mutating func size(_ name: String, _ value: UInt32) {
        doc.append(Field.sizeT)
        self.name(name)
        Self.append(value, to: &doc)
    }

    /// A double; `digits` is how many to show in text, -1 for all.
    public mutating func double(_ name: String, _ value: Double, digits: Int32) {
        doc.append(Field.double)
        self.name(name)
        Self.append(value.bitPattern, to: &doc)
        Self.append(digits, to: &doc)
    }

    /// The `dict` and `doc` columns of the project table.
    public var columns: (dict: Data, doc: Data) { (dict, doc) }
}

/// The audio of one channel of a track: its blocks' ids and lengths, in order.
public struct AudacityChannel: Sendable, Equatable {
    public var blocks: [(id: Int64, length: Int)]

    public init(blocks: [(id: Int64, length: Int)] = []) {
        self.blocks = blocks
    }

    public var samples: Int { blocks.reduce(0) { $0 + $1.length } }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.blocks.map(\.id) == rhs.blocks.map(\.id) && lhs.blocks.map(\.length) == rhs.blocks.map(\.length)
    }
}

/// The project document of an Audacity project.
public enum AudacityDocument {
    /// The document for `project`, its tracks' channels in `channels` (one or two per track), with a
    /// label track for the chords and one for the lyrics when there are any.
    public static func build(_ project: DAWProject, channels: [[AudacityChannel]], version: AudacityVersion) -> (dict: Data, doc: Data) {
        var xml = BinaryXML()
        for raw in [
            "<?xml ", "version=\"1.0\" ", "standalone=\"no\" ", "?>\n", "<!DOCTYPE ", "project ", "PUBLIC ",
            "\"-//audacityproject-1.3.0//DTD//EN\" ", "\"http://audacity.sourceforge.net/xml/audacityproject-1.3.0.dtd\" ", ">\n",
        ] {
            xml.raw(raw)
        }
        let rate = Double(project.sampleRate)
        xml.start("project")
        xml.string("xmlns", "http://audacity.sourceforge.net/xml/")
        xml.string("version", "1.3.0")
        xml.string("audacityversion", "3.0.0")
        xml.double("rate", rate, digits: -1)
        if let bpm = project.bpm, bpm.isFinite, bpm > 0 {
            xml.double("time_signature_tempo", bpm, digits: -1)
            xml.int("time_signature_upper", 4)
            xml.int("time_signature_lower", 4)
        }
        xml.start("tags")
        xml.end("tags")

        for (track, channels) in zip(project.tracks, channels) {
            let stereo = channels.count == 2
            for (index, channel) in channels.enumerated() {
                xml.start("wavetrack")
                xml.string("name", track.name)
                xml.bool("isSelected", false)
                // 0 left, 1 right, 2 mono; the left channel of a stereo pair is linked to the right.
                xml.int("channel", stereo ? Int32(index) : 2)
                xml.int("linked", stereo && index == 0 ? 1 : 0)
                xml.bool("mute", track.muted)
                xml.bool("solo", false)
                if version == .aup4 {
                    let rgb = DAWProject.color(of: track.kind)
                    xml.string("color", String(format: "#%02X%02X%02X", rgb[0], rgb[1], rgb[2]))
                }
                xml.double("rate", rate, digits: -1)
                xml.double("gain", track.gain, digits: -1)
                xml.double("pan", min(max(track.pan, -1), 1), digits: -1)
                xml.long("sampleformat", Int32(AudacityFormat.floatSamples))

                xml.start("waveclip")
                xml.double("offset", 0, digits: 8)
                xml.string("name", track.name)
                xml.start("sequence")
                xml.size("maxsamples", UInt32(AudacityFormat.maxBlockSamples))
                xml.size("sampleformat", UInt32(AudacityFormat.floatSamples))
                xml.longLong("numsamples", Int64(channel.samples))
                var start: Int64 = 0
                for block in channel.blocks {
                    xml.start("waveblock")
                    xml.longLong("start", start)
                    xml.longLong("blockid", block.id)
                    xml.end("waveblock")
                    start += Int64(block.length)
                }
                xml.end("sequence")
                xml.start("envelope")
                xml.size("numpoints", 0)
                xml.end("envelope")
                xml.end("waveclip")
                xml.end("wavetrack")
            }
        }

        for (name, labels) in zip(project.labelTracks, [project.chords, project.lyrics]) where !labels.isEmpty {
            xml.start("labeltrack")
            xml.string("name", name)
            xml.bool("isSelected", false)
            xml.int("numlabels", Int32(labels.count))
            for label in labels {
                xml.start("label")
                xml.double("t", label.start, digits: 8)
                xml.double("t1", label.end, digits: 8)
                xml.string("title", label.title)
                xml.end("label")
            }
            xml.end("labeltrack")
        }
        xml.end("project")
        return xml.columns
    }
}

// MARK: - SoundCraft

/// A track's audio file in a SoundCraft session.
public struct SoundCraftSource: Sendable, Equatable {
    /// The file's name in `Audio Files/`.
    public var file: String
    public var channels: Int
    public var frames: Int

    public init(file: String, channels: Int, frames: Int) {
        self.file = file
        self.channels = channels
        self.frames = frames
    }
}

/// A SoundCraft session document, version 1.
public enum SoundCraftSession {
    public static let fileExtension = "scraft"
    public static let audioFolder = "Audio Files"
    public static let formatVersion = 1

    /// The two panners of a stereo track for a balance, -1...1: the far one moves toward the near one.
    public static func stereoPan(_ pan: Double) -> [Double] {
        let pan = pan.isFinite ? min(max(pan, -1), 1) : 0
        return pan >= 0 ? [-1 + 2 * pan, 1] : [-1, 1 + 2 * pan]
    }

    /// The session's JSON: one track per source, then markers for the lyrics (first ruler) and the
    /// chords (second ruler).
    public static func json(_ project: DAWProject, sources: [SoundCraftSource]) -> Data {
        let rate = project.sampleRate
        func samples(_ seconds: Double) -> Int { Int((max(seconds, 0) * Double(rate)).rounded()) }
        var nextID = 1
        func alloc() -> Int {
            defer { nextID += 1 }
            return nextID
        }
        let null = NSNull()

        var sourceValues: [Any] = []
        var trackValues: [Any] = []
        for (track, source) in zip(project.tracks, sources) {
            let sourceID = alloc()
            sourceValues.append([
                "id": sourceID, "name": track.name, "path": "\(audioFolder)/\(source.file)", "channels": source.channels,
                "frames": source.frames, "sample_rate": rate, "format": "Wav", "time_reference": 0, "unsaved": false,
            ] as [String: Any])
            let trackID = alloc()
            let clipID = alloc()
            let fade: [String: Any] = ["len": 0, "shape": "EqualPower", "curvature": 0.0]
            let stereo = source.channels == 2
            let clip: [String: Any] = [
                "id": clipID, "name": track.name, "start": 0, "length": max(source.frames, 1),
                "content": ["Audio": ["source": sourceID, "offset": 0]], "gain_db": 0.0, "gain_env": [Any](),
                "fade_in": fade, "fade_out": fade, "muted": false, "edit_locked": false, "time_locked": false, "rating": 0,
                "sync_point": 0, "color": null, "auto_name": null, "stretch": 1.0, "group": null, "loop_id": null,
            ]
            let mixer: [String: Any] = [
                "volume_db": track.gainDB, "pan": stereo ? stereoPan(track.pan) : [min(max(track.pan, -1), 1)],
                "mute": track.muted, "solo": false, "solo_safe": false, "phase_invert": false, "input": "None", "output": "Main",
                "inserts": [Any](repeating: null, count: 10), "sends": [Any](repeating: null, count: 10),
                "automation_mode": "Read", "trim_db": 0.0, "vca": null, "surround": null,
            ]
            trackValues.append([
                "id": trackID, "name": track.name, "kind": "Audio", "format": stereo ? "Stereo" : "Mono",
                "color": DAWProject.color(of: track.kind).map(Int.init), "height": "Medium",
                "playlists": [["name": track.name, "clips": [clip]]], "active_playlist": 0, "mixer": mixer,
                "automation": [Any](), "view": "waveform", "hidden": false, "inactive": false, "frozen": false, "comments": "",
                "folder": null, "folder_open": true, "instrument": null, "ticks_timebase": false, "elastic": null, "pinned": false,
            ] as [String: Any])
        }

        var markers: [Any] = []
        var number = 0
        for (ruler, labels) in [(1, project.lyrics), (2, project.chords)] {
            for label in labels {
                number += 1
                markers.append([
                    "id": alloc(), "number": number, "name": label.title, "kind": "Marker", "start": samples(label.start),
                    "end": samples(label.start), "comments": "", "color": null, "ruler": ruler, "track": null,
                ] as [String: Any])
            }
        }

        let bpm = project.bpm.flatMap { $0.isFinite && (20...999).contains($0) ? $0 : nil } ?? 120
        let session: [String: Any] = [
            "format_version": formatVersion, "name": project.title, "sample_rate": rate, "bit_depth": "Float32",
            "frame_rate": "Fps30", "timecode_start": 0,
            "tempo": [
                "tempos": [["tick": 0, "bpm": bpm]], "meters": [["tick": 0, "numerator": 4, "denominator": 4]], "first_bar": 1,
            ],
            "key_signatures": [Any](), "tracks": trackValues, "sources": sourceValues, "videos": [Any](), "busses": [Any](),
            "outputs": [["name": "Out 1-2", "first_channel": 0, "format": "Stereo"]], "markers": markers, "groups": [Any](),
            "auto_names": [String: Any](), "edit": editState(rate: rate), "next_id": nextID, "comments": "",
            "midi_originals": [String: Any](),
        ]
        return (try? JSONSerialization.data(withJSONObject: session, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
    }

    /// The Edit window as a new SoundCraft session opens it.
    private static func editState(rate: Int) -> [String: Any] {
        [
            "tool": "Smart", "edit_mode": "Slip", "selection": ["start": 0, "end": 0], "selected_tracks": [Any](),
            "selected_clips": [Any](), "selected_sources": [Any](), "playhead": 0,
            "grid": ["Note": ["value": "Sixteenth", "dotted": false, "triplet": false]], "nudge": ["Seconds": 1.0],
            "grid_follow_main": false, "nudge_follow_main": false, "grid_clips_markers": false, "grid_lines": true,
            "main_counter": "MinSecs", "sub_counter": "Samples",
            "zoom": ["samples_per_px": 1024.0, "scroll": 0, "waveform_zoom": 1.0, "presets": [64.0, 256.0, 1024.0, 4096.0, 16384.0]],
            "zoom_toggle": NSNull(), "rulers": ["bars_beats", "min_secs", "tempo", "meter", "markers"],
            "link_timeline_edit": true, "link_track_edit": false, "insertion_follows_playback": false, "loop_playback": false,
            "pre_post_roll": false, "pre_roll": rate * 2, "post_roll": rate * 2, "tab_to_transient": false,
            "automation_follows_edit": true, "markers_follow_edit": false, "layered_editing": false, "mirrored_midi": false,
            "click": false, "countoff": false, "countoff_bars": 2, "midi_merge": false, "record_mode": "normal",
            "loop_record": false, "quickpunch": false, "scrolling": "page", "solo_mode": "sip", "pre_fader_metering": false,
            "delay_compensation": true, "keyboard_focus": "commands", "timeline_selection": ["start": 0, "end": 0],
            "flags": ["view.clip.gain_line", "view.clip.name", "view.clip.overlap_shadows", "view.marker.ruler_lines", "waveform.peak"],
            "values": [String: Any](),
        ]
    }
}
