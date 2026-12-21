import Foundation
import Testing
@testable import SeparatronKit

/// Beats every half second; the first beat of a bar at each index in `downbeats`, then every `meter` beats.
private func beats(_ count: Int, firstDownbeat: Int = 0, meter: Int = 4) -> [Beat] {
    (0..<count).map { Beat(time: Double($0) * 0.5, isDownbeat: $0 >= firstDownbeat && ($0 - firstDownbeat) % meter == 0) }
}

private func line(_ start: Double, _ end: Double, _ text: String) -> LyricLine {
    let words = text.split(separator: " ").map(String.init)
    let step = (end - start) / Double(max(words.count, 1))
    return LyricLine(start: start, end: end, words: words.enumerated().map { index, word in
        LyricWord(text: word, start: start + Double(index) * step, end: start + Double(index + 1) * step)
    })
}

private let blank = LyricLine(start: 0, end: 0, words: [])

@Test func chordGridMeter() {
    #expect(ChordGridRules.meter(of: beats(16)) == 4)
    #expect(ChordGridRules.meter(of: beats(15, meter: 3)) == 3)
    #expect(ChordGridRules.meter(of: beats(16, firstDownbeat: 99)) == 4)
}

@Test func chordGridBarsAndChords() {
    // A pickup of two beats, then bars of four.
    let grid = beats(10, firstDownbeat: 2)
    let chords = [
        ChordSpan(start: 0, end: 1, chord: "N"),
        ChordSpan(start: 1, end: 3, chord: "C:maj"),
        // Nearest to the C's beat, but shorter: the C stays.
        ChordSpan(start: 1.2, end: 1.4, chord: "G:maj"),
        ChordSpan(start: 3, end: 4, chord: "A:min"),
        // The same chord again: not written again.
        ChordSpan(start: 4, end: 5, chord: "A:min"),
    ]
    let bars = ChordGridRules.bars(beats: grid, chords: chords, meter: 4)
    #expect(bars.count == 3)
    #expect(bars[0].lead == 2)
    #expect(bars[0].cells.map(\.label) == ["N.C.", nil])
    #expect(bars[1].lead == 0)
    #expect(bars[1].cells.map(\.label) == ["C", nil, nil, nil])
    #expect(bars[2].cells.map(\.label) == ["Am", nil, nil, nil])
    #expect(bars[1].cells[3].chord == "C")
    #expect(bars[2].cells.map(\.beat) == [6, 7, 8, 9])
    #expect(bars[1].start == 1)
}

@Test func chordGridBarsAlwaysHaveTheMeter() {
    // First beats found every 4 beats from beat 1, but one heard 2 beats early (at 7) and one missed (at 13):
    // the bars still have 4 beats each, from beat 1.
    var grid = beats(20, firstDownbeat: 1)
    grid[7].isDownbeat = true
    grid[13].isDownbeat = false
    #expect(ChordGridRules.phase(of: grid, meter: 4) == 1)
    let bars = ChordGridRules.bars(beats: grid, chords: [], meter: 4)
    #expect(bars.map(\.lead) == [3, 0, 0, 0, 0, 0])
    #expect(bars.map(\.cells.count) == [1, 4, 4, 4, 4, 3])
    #expect(bars[2].cells[0].beat == 5)
    // A tie goes to the first one found; none starts at 0.
    var tie = beats(8, firstDownbeat: 99)
    tie[2].isDownbeat = true
    tie[5].isDownbeat = true
    #expect(ChordGridRules.phase(of: tie, meter: 4) == 2)
    #expect(ChordGridRules.phase(of: beats(8, firstDownbeat: 99), meter: 4) == 0)
}

@Test func chordGridFindsBeatsAndBars() {
    let grid = beats(10, firstDownbeat: 2)
    let bars = ChordGridRules.bars(beats: grid, chords: [], meter: 4)
    #expect(ChordGridRules.nearestBeat(to: 1.26, in: grid) == 3)
    #expect(ChordGridRules.nearestBeat(to: -1, in: grid) == 0)
    #expect(ChordGridRules.nearestBeat(to: 99, in: grid) == 9)
    #expect(ChordGridRules.beat(at: 3.2, in: grid) == 6)
    #expect(ChordGridRules.beat(at: 3, in: grid) == 6)
    #expect(ChordGridRules.beat(at: -0.1, in: grid) == nil)
    #expect(ChordGridRules.place(ofBeat: 7, in: bars)! == (2, 1))
    #expect(ChordGridRules.place(ofBeat: 1, in: bars)! == (0, 1))
    #expect(ChordGridRules.place(ofBeat: 10, in: bars) == nil)
    #expect(ChordGridRules.bar(at: 2.9, in: bars) == 1)
    #expect(ChordGridRules.nearestBar(to: 2.8, in: bars) == 2)
    let loop = ChordGridRules.loop(from: 7, to: 2, in: grid, duration: 6)
    #expect(loop?.start == 1 && loop?.end == 4)
    #expect(ChordGridRules.loop(from: 9, to: 9, in: grid, duration: 6)?.end == 6)
}

@Test func chordGridBlocks() {
    let bars = ChordGridRules.bars(beats: beats(40), chords: [], meter: 4)
    #expect(bars.count == 10)
    let sections = [SongSection(start: 0, kind: .verse), SongSection(start: 12.1, kind: .chorus)]
    let blocks = ChordGridRules.blocks(bars: bars, sections: sections, perRow: 4)
    #expect(blocks == [ChordGridBlock(section: 0, rows: [[0, 1, 2, 3], [4, 5]]),
                       ChordGridBlock(section: 1, rows: [[6, 7, 8, 9]])])
    let unlabeled = ChordGridRules.blocks(bars: bars, sections: [SongSection(start: 16, kind: .outro)], perRow: 4)
    #expect(unlabeled == [ChordGridBlock(section: nil, rows: [[0, 1, 2, 3], [4, 5, 6, 7]]),
                          ChordGridBlock(section: 0, rows: [[8, 9]])])
}

@Test func chordGridGeometry() {
    let metrics = ChordGridMetrics(labelWidth: 24, labelGap: 4, cellGap: 4, barGap: 12, rowHeight: 48, rowGap: 4,
                                   blockGap: 16, minCell: 36)
    // 28 for the labels, 3 bar gaps of 12, 12 cell gaps of 4: 112 points, then 16 cells of 50.
    #expect(ChordGridGeometry.cellWidth(width: 912, perRow: 4, meter: 4, metrics: metrics) == 50)
    #expect(ChordGridRules.barsPerRow(width: 912, meter: 4, metrics: metrics) == 4)
    #expect(ChordGridRules.barsPerRow(width: 500, meter: 4, metrics: metrics) == 2)
    #expect(ChordGridRules.barsPerRow(width: 200, meter: 4, metrics: metrics) == 1)

    let bars = ChordGridRules.bars(beats: beats(26, firstDownbeat: 2), chords: [], meter: 4)
    let blocks = ChordGridRules.blocks(bars: bars, sections: [SongSection(start: 1, kind: .verse), SongSection(start: 9, kind: .chorus)])
    let geometry = ChordGridGeometry(bars: bars, blocks: blocks, meter: 4, perRow: 4, width: 912, metrics: metrics)
    // The pickup's two beats in the last two places of the first bar, in a block before the verse.
    #expect(blocks.first?.section == nil)
    #expect(geometry.leads.count == 2)
    #expect(geometry.cells[0] == GridRect(x: 28 + 2 * 54, y: 0, width: 50, height: 48))
    // The verse: from a new block, 16 below; its second bar after a bar gap.
    #expect(geometry.cells[2] == GridRect(x: 28, y: 64, width: 50, height: 48))
    #expect(geometry.cells[6] == GridRect(x: 28 + 4 * 54 - 4 + 12, y: 64, width: 50, height: 48))
    #expect(geometry.labels.map(\.section) == [0, 1])
    #expect(geometry.labels[0].rect == GridRect(x: 0, y: 64, width: 24, height: 48))
    #expect(geometry.beat(atX: 30, y: 70) == 2)
    #expect(geometry.beat(atX: 80, y: 70) == nil)
    #expect(geometry.nearestBeat(toX: 81, y: 70) == 3)
    #expect(geometry.bar(atX: 30, y: 70, in: bars) == 1)
    #expect(geometry.height == geometry.rows.last!.rect.maxY)
}

@Test func sectionTitles() {
    let sections = [SongSection(start: 0, kind: .intro), SongSection(start: 8, kind: .verse), SongSection(start: 16, kind: .chorus),
                    SongSection(start: 24, kind: .verse), SongSection(start: 32, kind: .chorus, name: " Big One ")]
    #expect(SectionRules.titles(sections) == ["Intro", "Verse 1", "Chorus", "Verse 2", "Big One"])
}

@Test func sectionsChanged() {
    let bars = ChordGridRules.bars(beats: beats(40), chords: [], meter: 4)
    var sections = [SongSection(start: 0, kind: .verse)]
    sections = SectionRules.starting(.chorus, atBar: 4, in: sections, bars: bars)
    #expect(sections == [SongSection(start: 0, kind: .verse), SongSection(start: 8, kind: .chorus)])
    sections = SectionRules.starting(.intro, atBar: 0, in: sections, bars: bars)
    #expect(sections.map(\.kind) == [.intro, .chorus])
    #expect(SectionRules.section(containingBar: 6, sections: sections, bars: bars) == 1)
    #expect(SectionRules.starts(atBar: 4, sections: sections, bars: bars))
    #expect(!SectionRules.starts(atBar: 5, sections: sections, bars: bars))
    sections = SectionRules.renaming(1, to: "Hook", in: sections)
    #expect(SectionRules.titles(sections) == ["Intro", "Hook"])
    sections = SectionRules.changing(1, to: .bridge, in: sections)
    #expect(sections[1] == SongSection(start: 8, kind: .bridge))
    sections = SectionRules.removing(0, from: sections)
    #expect(sections == [SongSection(start: 8, kind: .bridge)])
    #expect(SectionRules.section(containingBar: 2, sections: sections, bars: bars) == nil)

    let url = FileManager.default.temporaryDirectory.appending(path: "sections-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: url) }
    try? SectionRules.save([SongSection(start: 8, kind: .chorus), SongSection(start: 0, kind: .intro, name: "Count-in")], to: url)
    #expect(SectionRules.load(from: url) == [SongSection(start: 0, kind: .intro, name: "Count-in"), SongSection(start: 8, kind: .chorus)])
}

@Test func sectionsSplitMergedAndMoved() {
    // Bars of 2 s, 10 of them.
    let bars = ChordGridRules.bars(beats: beats(40), chords: [], meter: 4)
    var sections = [SongSection(start: 2, kind: .verse), SongSection(start: 10, kind: .chorus, name: "Hook")]
    // Split: the kind of the section it was in; before the first, Section; on a start, nothing.
    sections = SectionRules.splitting(bar: 3, in: sections, bars: bars)
    #expect(sections[1] == SongSection(start: 6, kind: .verse))
    #expect(SectionRules.splitting(bar: 0, in: sections, bars: bars)[0] == SongSection(start: 0, kind: .other))
    #expect(SectionRules.splitting(bar: 5, in: sections, bars: bars) == sections)
    #expect(SectionRules.splitting(bar: 10, in: sections, bars: bars) == sections)
    // Merge: the one before keeps its kind and name.
    #expect(SectionRules.mergingWithPrevious(2, in: sections)[1] == SongSection(start: 6, kind: .verse))
    #expect(SectionRules.mergingWithPrevious(0, in: sections) == sections)
    #expect(SectionRules.mergingWithNext(1, in: sections) == [SongSection(start: 2, kind: .verse), SongSection(start: 6, kind: .verse)])
    #expect(SectionRules.mergingWithNext(2, in: sections) == sections)
    // Move: between its neighbors' starts.
    #expect(SectionRules.movableBars(1, sections: sections, bars: bars) == 2...4)
    #expect(SectionRules.movableBars(0, sections: sections, bars: bars) == 0...2)
    #expect(SectionRules.movableBars(2, sections: sections, bars: bars) == 4...9)
    #expect(SectionRules.moving(1, bar: 4, in: sections, bars: bars)[1].start == 8)
    #expect(SectionRules.moving(1, bar: 9, in: sections, bars: bars)[1].start == 8)
    #expect(SectionRules.moving(1, bar: 0, in: sections, bars: bars)[1].start == 4)
    #expect(SectionRules.moving(2, bar: 7, in: sections, bars: bars)[2] == SongSection(start: 14, kind: .chorus, name: "Hook"))
    #expect(SectionRules.moving(5, bar: 7, in: sections, bars: bars) == sections)
}

@Test func sectionsGuessedMergeVersesAndHearChords() {
    // Bars of 2 s, 40 of them; stanzas of 4 bars with nothing sung again: one verse up to 16 bars.
    let bars = ChordGridRules.bars(beats: beats(160), chords: [], meter: 4)
    let words = ["sun rises high", "rain falls down", "wind blows cold", "night comes soon", "birds fly far", "snow lies deep"]
    let lines = (0..<6).flatMap { index -> [LyricLine] in
        let start = Double(index) * 8
        return [line(start, start + 7, words[index]), blank]
    }
    let guessed = SectionRules.guess(lines: lines, bars: bars)
    #expect(guessed.map(\.start) == [0, 32, 48] && guessed.map(\.kind) == [.verse, .verse, .outro], "\(guessed)")

    // The same chords again where no words are: a chorus.
    var chords: [ChordSpan] = []
    for part in 0..<6 {
        let start = Double(part) * 16
        let names = part % 2 == 1 ? ["G", "D", "Em", "C"] : ["A", "B", "C", "D"].map { "\($0)\(part)" }
        for (index, name) in names.enumerated() {
            chords.append(ChordSpan(start: start + Double(index) * 4, end: start + Double(index) * 4 + 2, chord: name))
        }
    }
    let chordBars = ChordGridRules.bars(beats: beats(192), chords: chords, meter: 4)
    let sung = ["one two three", "four five six", "seven eight nine", "ten eleven twelve", "red green blue", "cat dog bird"]
    let chordLines = (0..<6).flatMap { index -> [LyricLine] in
        let start = Double(index) * 16
        return [line(start, start + 15, sung[index]), blank]
    }
    #expect(SectionRules.guess(lines: chordLines, bars: chordBars).map(\.kind) == [.verse, .chorus, .verse, .chorus, .verse, .chorus])
}

@Test func sectionsGuessedFromTheLyrics() {
    // Bars of 2 s, 40 of them.
    let bars = ChordGridRules.bars(beats: beats(160), chords: [], meter: 4)
    let chorus = ["na na hey hey", "goodbye my friend tonight"]
    let lines = [
        line(8, 11, "the sun is rising"), line(11, 15, "over this little town"), blank,
        line(16, 19, chorus[0]), line(19, 23, chorus[1]), blank,
        line(24, 27, "a river runs beside"), line(27, 31, "the road we used to walk"), blank,
        line(32, 35, chorus[0]), line(35, 39, chorus[1]), blank,
        line(40, 43, "and when the night"), line(43, 47, "is falling down on me"), blank,
        line(48, 51, chorus[0]), line(51, 55, chorus[1]),
    ]
    let guessed = SectionRules.guess(lines: lines, bars: bars)
    #expect(guessed.map(\.kind) == [.intro, .verse, .chorus, .verse, .chorus, .bridge, .chorus, .outro])
    #expect(guessed.map(\.start) == [0, 8, 16, 24, 32, 40, 48, 56])
    #expect(SectionRules.titles(guessed) == ["Intro", "Verse 1", "Chorus 1", "Verse 2", "Chorus 2", "Bridge", "Chorus 3", "Outro"])

    // Without blank lines, a pause of more than a bar and a half starts a stanza; a long gap is an instrumental part.
    let paused = [line(0.2, 4, chorus[0]), line(4, 7.5, chorus[1]),
                  line(20, 22.5, "some other words here"),
                  line(26, 30, chorus[0]), line(30, 34, chorus[1])]
    let second = SectionRules.guess(lines: paused, bars: bars)
    #expect(second.map(\.kind) == [.chorus, .instrumental, .verse, .chorus, .outro])
    #expect(second.map(\.start) == [0, 8, 20, 26, 36])

    #expect(SectionRules.guess(lines: [], bars: bars).isEmpty)
}
