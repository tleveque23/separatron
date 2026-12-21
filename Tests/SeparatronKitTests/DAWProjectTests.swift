import Foundation
import Testing
@testable import SeparatronKit

// The Rust app writes the same files: `Fixtures/` holds copies of its
// `crates/separatron-core/tests/fixtures/`, which its tests check too.

private func fixtureProject() -> DAWProject {
    DAWProject(
        title: "Fast Car", sampleRate: 44_100, bpm: 104,
        tracks: [
            DAWTrack(name: "Vocals", kind: .vocals, volume: 0.5, pan: -0.5, muted: false),
            DAWTrack(name: "Bass", kind: .bass, volume: 1, pan: 0, muted: true),
        ],
        chords: [DAWLabel(start: 0.5, end: 2, title: "C")],
        lyrics: [DAWLabel(start: 1, end: 3, title: "You got a fast car")],
        labelTracks: ["Chords", "Lyrics"])
}

private let fixtureChannels: [[AudacityChannel]] = [
    [AudacityChannel(blocks: [(1, 262_144), (3, 1_000)]), AudacityChannel(blocks: [(2, 262_144), (4, 1_000)])],
    [AudacityChannel(blocks: [(5, 4_410)]), AudacityChannel(blocks: [(6, 4_410)])],
]

private func fixture(_ name: String) throws -> Data {
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")
    return try Data(contentsOf: folder.appendingPathComponent(name))
}

private func floats(_ data: Data) -> [Float] {
    stride(from: 0, to: data.count, by: 4).map { at in
        Float(bitPattern: data[data.startIndex + at..<data.startIndex + at + 4].enumerated()
            .reduce(UInt32(0)) { $0 | UInt32($1.element) << (8 * $1.offset) })
    }
}

@Test func audacityDocumentsMatchTheRustApp() throws {
    for version in AudacityVersion.allCases {
        let (dict, doc) = AudacityDocument.build(fixtureProject(), channels: fixtureChannels, version: version)
        #expect(dict + doc == (try fixture("audacity-\(version.fileExtension).bin")), "\(version)")
    }
}

@Test func blockSummariesMatchTheRustApp() throws {
    let samples = (0..<70_000).map { Float($0 * 37 % 1_000) / 500 - 1 }
    let block = AudacityBlock(samples)
    let head = AudacityBlock.bytes([block.min, block.max, block.rms])
    #expect(head + block.summary256 + block.summary64k == (try fixture("audacity-block-summaries.bin")))
}

@Test func blockSummariesCoverEvery256And65536Samples() {
    let block = AudacityBlock((0..<70_000).map { $0 == 300 ? 0.9 : ($0 == 66_000 ? -0.8 : 0.1) })
    let s256 = floats(block.summary256), s64k = floats(block.summary64k)
    #expect(s256.count == 2 * 256 * 3)
    #expect(s64k.count == 2 * 3)
    #expect(s256[3 + 1] == 0.9) // the second 256 holds sample 300
    #expect(s64k[1] == 0.9 && s64k[3] == -0.8)
    #expect(block.max == 0.9 && block.min == -0.8)
    // Past the samples: a min above everything, a max below.
    #expect(s256[s256.count - 3] == .greatestFiniteMagnitude)
    #expect(floats(block.samples).count == 70_000)
}

@Test func aSilentBlockIsZero() {
    let block = AudacityBlock([Float](repeating: 0, count: 1_000))
    #expect(block.min == 0 && block.max == 0 && block.rms == 0)
}

@Test func soundCraftSessionMatchesTheRustApp() throws {
    let sources = [
        SoundCraftSource(file: "Vocals.wav", channels: 2, frames: 263_144),
        SoundCraftSource(file: "Bass.wav", channels: 2, frames: 4_410),
    ]
    let ours = try JSONSerialization.jsonObject(with: SoundCraftSession.json(fixtureProject(), sources: sources)) as? NSDictionary
    let theirs = try JSONSerialization.jsonObject(with: try fixture("soundcraft.scraft")) as? NSDictionary
    #expect(ours != nil)
    #expect(ours == theirs)
}

@Test func stereoPanMovesTheFarSide() {
    #expect(SoundCraftSession.stereoPan(0) == [-1, 1])
    #expect(SoundCraftSession.stereoPan(-0.5) == [-1, 0])
    #expect(SoundCraftSession.stereoPan(1) == [1, 1])
    #expect(SoundCraftSession.stereoPan(.nan) == [-1, 1])
}

@Test func labelsFromChordsAndLyrics() {
    let chords = DAWProject.chordLabels(
        [ChordSpan(start: 0, end: 1, chord: "N"), ChordSpan(start: 1, end: 2, chord: "D:maj")], capo: 2)
    #expect(chords == [DAWLabel(start: 1, end: 2, title: "C")])
    let word = { (text: String) in LyricWord(text: text, start: 0, end: 1) }
    let lyrics = DAWProject.lyricLabels([
        LyricLine(start: 0, end: 1, words: [word("Hello"), word("you")]),
        LyricLine(start: 2, end: 1, words: [word(" ")]),
    ])
    #expect(lyrics == [DAWLabel(start: 0, end: 1, title: "Hello you")])
}

@Test func audacityVersionsAndNames() {
    #expect(AudacityVersion(rawValue: "aup4") == .aup4)
    #expect(AudacityVersion.aup3.userVersion == 0x0300_0000)
    #expect(ExportNaming.projectFile(song: "AC/DC", extension: AudacityVersion.aup3.fileExtension) == "AC DC.aup3")
    #expect(ExportNaming.sessionTrackFile(track: "Lead Vocals") == "Lead Vocals.wav")
    #expect(!ExportKind.mix.choosesTracks && ExportKind.soundCraft.choosesTracks)
}

@Test func trackGainInDecibels() {
    #expect(DAWTrack(name: "", kind: .bass, volume: 0, pan: 0, muted: false).gainDB == -144)
    #expect(DAWTrack(name: "", kind: .bass, volume: 1, pan: 0, muted: true).gainDB == 0)
}
