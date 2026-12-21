import Foundation

/// What a part of a song is: its label in the chord grid, and its color there.
public enum SectionKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case intro, verse, preChorus, chorus, bridge, solo, instrumental, outro, other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .intro: String(localized: "Intro")
        case .verse: String(localized: "Verse")
        case .preChorus: String(localized: "Pre-Chorus")
        case .chorus: String(localized: "Chorus")
        case .bridge: String(localized: "Bridge")
        case .solo: String(localized: "Solo")
        case .instrumental: String(localized: "Instrumental")
        case .outro: String(localized: "Outro")
        case .other: String(localized: "Section")
        }
    }
}

/// A part of a song, from `start` (seconds) to the next one. `name`, when the person gave one,
/// replaces the kind's title ("Verse 2").
public struct SongSection: Codable, Sendable, Equatable {
    public var start: Double
    public var kind: SectionKind
    public var name: String?

    public init(start: Double, kind: SectionKind, name: String? = nil) {
        self.start = start
        self.kind = kind
        self.name = name
    }
}

/// `<song>/sections.json`: the sections the person set or changed. Without it the grid shows
/// the ones guessed (`SectionRules.guess`). The Rust app reads and writes the same file.
public struct SectionsFile: Codable, Sendable, Equatable {
    public var sections: [SongSection]

    public init(sections: [SongSection]) {
        self.sections = sections
    }
}

/// The sections of a song: guessed from its lyrics, set and changed by the person.
public enum SectionRules {
    // MARK: File

    public static func load(from url: URL) -> [SongSection]? {
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(SectionsFile.self, from: data) else { return nil }
        return sorted(file.sections)
    }

    public static func save(_ sections: [SongSection], to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(SectionsFile(sections: sorted(sections))).write(to: url, options: .atomic)
    }

    public static func sorted(_ sections: [SongSection]) -> [SongSection] {
        sections.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }.map(\.element)
    }

    // MARK: Titles

    /// What each section's label says: its name, else its kind, numbered when the kind comes back
    /// ("Verse 1", "Verse 2", "Intro").
    public static func titles(_ sections: [SongSection]) -> [String] {
        var total: [SectionKind: Int] = [:]
        for section in sections where section.name?.isEmpty ?? true { total[section.kind, default: 0] += 1 }
        var seen: [SectionKind: Int] = [:]
        return sections.map { section in
            if let name = section.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty { return name }
            seen[section.kind, default: 0] += 1
            return total[section.kind, default: 0] > 1 ? "\(section.kind.title) \(seen[section.kind, default: 0])" : section.kind.title
        }
    }

    // MARK: Changing

    /// The section a bar is in: the last one starting on it or before. Nil before the first.
    public static func section(containingBar bar: Int, sections: [SongSection], bars: [ChordGridBar]) -> Int? {
        let starts = ChordGridRules.sectionBars(sections, in: bars)
        return starts.filter { $0.key <= bar }.max { $0.key < $1.key }?.value
    }

    /// True when a section starts on the bar.
    public static func starts(atBar bar: Int, sections: [SongSection], bars: [ChordGridBar]) -> Bool {
        ChordGridRules.sectionBars(sections, in: bars)[bar] != nil
    }

    /// A section of `kind` from the bar on. One already starting there becomes that kind.
    public static func starting(_ kind: SectionKind, atBar bar: Int, in sections: [SongSection], bars: [ChordGridBar]) -> [SongSection] {
        guard bars.indices.contains(bar) else { return sections }
        var result = sections
        if let index = ChordGridRules.sectionBars(sections, in: bars)[bar] {
            result[index].kind = kind
            result[index].name = nil
            return result
        }
        result.append(SongSection(start: bars[bar].start, kind: kind))
        return sorted(result)
    }

    /// The section at `index` becomes `kind`; a name given to it goes.
    public static func changing(_ index: Int, to kind: SectionKind, in sections: [SongSection]) -> [SongSection] {
        guard sections.indices.contains(index) else { return sections }
        var result = sections
        result[index].kind = kind
        result[index].name = nil
        return result
    }

    /// Gives the section at `index` a name; an empty one goes back to its kind's title.
    public static func renaming(_ index: Int, to name: String, in sections: [SongSection]) -> [SongSection] {
        guard sections.indices.contains(index) else { return sections }
        var result = sections
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        result[index].name = trimmed.isEmpty ? nil : trimmed
        return result
    }

    /// Split Section Here: a section from `bar`, of the kind of the one it was in (Section before the first);
    /// nothing changes on a bar a section already starts on.
    public static func splitting(bar: Int, in sections: [SongSection], bars: [ChordGridBar]) -> [SongSection] {
        guard bars.indices.contains(bar), !starts(atBar: bar, sections: sections, bars: bars) else { return sections }
        let kind = section(containingBar: bar, sections: sections, bars: bars).map { sections[$0].kind } ?? .other
        return sorted(sections + [SongSection(start: bars[bar].start, kind: kind)])
    }

    /// Merge with Previous: the section at `index` joins the one before, which keeps its kind and name.
    public static func mergingWithPrevious(_ index: Int, in sections: [SongSection]) -> [SongSection] {
        guard index > 0 else { return sections }
        return removing(index, from: sections)
    }

    /// Merge with Next: the section after `index` joins it.
    public static func mergingWithNext(_ index: Int, in sections: [SongSection]) -> [SongSection] {
        removing(index + 1, from: sections)
    }

    /// The bars a section's start can be dragged to: after the start of the one before, before the start of the
    /// one after.
    public static func movableBars(_ index: Int, sections: [SongSection], bars: [ChordGridBar]) -> ClosedRange<Int>? {
        func start(_ index: Int) -> Int? {
            sections.indices.contains(index) ? ChordGridRules.nearestBar(to: sections[index].start, in: bars) : nil
        }
        guard start(index) != nil else { return nil }
        let low = start(index - 1).map { $0 + 1 } ?? 0
        let high = (start(index + 1) ?? bars.count) - 1
        return low <= high ? low...high : nil
    }

    /// The section at `index` starts at `bar` instead, kept between its neighbors.
    public static func moving(_ index: Int, bar: Int, in sections: [SongSection], bars: [ChordGridBar]) -> [SongSection] {
        guard let range = movableBars(index, sections: sections, bars: bars) else { return sections }
        var result = sections
        result[index].start = bars[min(max(bar, range.lowerBound), range.upperBound)].start
        return result
    }

    /// Without the section at `index`: its bars join the one before.
    public static func removing(_ index: Int, from sections: [SongSection]) -> [SongSection] {
        guard sections.indices.contains(index) else { return sections }
        var result = sections
        result.remove(at: index)
        return result
    }

    // MARK: Guessing

    /// A stanza this short (in words) is not compared with the others.
    static let fewestWords = 3
    /// Two stanzas sharing this much of their words are the same part (a chorus sung again).
    static let sameWords = 0.5
    /// The most bars verses in a row are merged into.
    static let longestVerse = 16

    /// Sections guessed from the lyrics: each stanza (lines between two blank lines, or after a pause
    /// of a bar and a half) is a part. The words sung most often again are the chorus, the other
    /// stanzas verses; a stanza sung once, after two choruses and before another, is the bridge. Bars
    /// before the singing make the intro, after it the outro, and a long gap between two stanzas an
    /// instrumental part. Without lyrics, no sections.
    public static func guess(lines: [LyricLine], bars: [ChordGridBar]) -> [SongSection] {
        guard bars.count >= 2 else { return [] }
        let lengths = zip(bars.dropFirst(), bars).map { $0.start - $1.start }.sorted()
        let barLength = lengths[lengths.count / 2]

        // The stanzas.
        var stanzas: [Stanza] = []
        var startsStanza = true
        for line in lines {
            if line.words.isEmpty {
                startsStanza = true
                continue
            }
            if let last = stanzas.last, line.start - last.end > max(barLength * 1.5, 3) { startsStanza = true }
            let words = line.words.map { plain($0.text) }.filter { !$0.isEmpty }
            if startsStanza || stanzas.isEmpty {
                stanzas.append(Stanza(start: line.start, end: line.end, words: words))
                startsStanza = false
            } else {
                stanzas[stanzas.count - 1].end = max(stanzas[stanzas.count - 1].end, line.end)
                stanzas[stanzas.count - 1].words += words
            }
        }
        guard !stanzas.isEmpty else { return [] }

        // The same words again: the same part.
        var group = Array(stanzas.indices)
        func root(_ group: [Int], _ index: Int) -> Int {
            var index = index
            while group[index] != index { index = group[index] }
            return index
        }
        for first in stanzas.indices {
            for second in stanzas.indices where second > first {
                if similarity(stanzas[first].words, stanzas[second].words) >= sameWords {
                    group[root(group, second)] = root(group, first)
                }
            }
        }
        var groups = stanzas.indices.map { root(group, $0) }
        // No words sung again: the same chords again make the same part, unless every stanza has them.
        if groups.enumerated().allSatisfy({ $0.element == $0.offset }), stanzas.count >= 3 {
            let chords = stanzas.map { chordsOf($0, bars: bars) }
            var byChords = Array(stanzas.indices)
            for first in stanzas.indices {
                for second in stanzas.indices where second > first {
                    if chords[first].count >= 2, chords[first] == chords[second] {
                        let (a, b) = (root(byChords, first), root(byChords, second))
                        byChords[b] = a
                    }
                }
            }
            let found = stanzas.indices.map { root(byChords, $0) }
            if found.contains(where: { $0 != found[0] }) { groups = found }
        }
        var sizes: [Int: Int] = [:]
        for id in groups { sizes[id, default: 0] += 1 }
        // The part sung most often; of two as often, the one heard first later (verses come first).
        let chorus = sizes.filter { $0.value >= 2 }.max { a, b in
            (a.value, groups.lastIndex(of: a.key) ?? 0) < (b.value, groups.lastIndex(of: b.key) ?? 0)
        }?.key
        var kinds = groups.map { $0 == chorus ? SectionKind.chorus : .verse }
        var choruses = 0
        for index in kinds.indices {
            if kinds[index] == .chorus {
                choruses += 1
            } else if choruses >= 2, sizes[groups[index]] == 1, index + 1 < kinds.count, kinds[index + 1] == .chorus {
                kinds[index] = .bridge
            }
        }

        // A chorus sung twice in a row is one chorus.
        var parts: [(stanza: Stanza, kind: SectionKind)] = []
        for (stanza, kind) in zip(stanzas, kinds) {
            if kind == .chorus, parts.last?.kind == .chorus {
                parts[parts.count - 1].stanza.end = stanza.end
            } else {
                parts.append((stanza, kind))
            }
        }

        // On the bars.
        var sections: [(bar: Int, kind: SectionKind)] = []
        var starts = parts.map { ChordGridRules.nearestBar(to: $0.stanza.start, in: bars) ?? 0 }
        if starts[0] >= 2 {
            sections.append((0, .intro))
        } else {
            starts[0] = 0
        }
        for (index, part) in parts.enumerated() {
            if let last = sections.last, last.bar >= starts[index] { continue }
            sections.append((starts[index], part.kind))
            let after = (ChordGridRules.bar(at: part.stanza.end, in: bars) ?? 0) + 1
            if index + 1 < parts.count {
                if starts[index + 1] - after >= 4 { sections.append((after, .instrumental)) }
            } else if bars.count - after >= 2 {
                sections.append((after, .outro))
            }
        }
        // Verses in a row are one verse, as long as it stays under 16 bars: a stanza of four bars is not a part.
        var merged: [(bar: Int, kind: SectionKind)] = []
        for (index, section) in sections.enumerated() {
            let end = index + 1 < sections.count ? sections[index + 1].bar : bars.count
            if let last = merged.last, last.kind == .verse, section.kind == .verse, end - last.bar <= longestVerse { continue }
            merged.append(section)
        }
        return merged.map { SongSection(start: bars[$0.bar].start, kind: $0.kind) }
    }

    /// The chords of a stanza's bars, each once where it changes.
    private static func chordsOf(_ stanza: Stanza, bars: [ChordGridBar]) -> [String] {
        let first = ChordGridRules.nearestBar(to: stanza.start, in: bars) ?? 0
        let last = max(ChordGridRules.bar(at: stanza.end, in: bars) ?? first, first)
        var chords: [String] = []
        for bar in bars[first...min(last, bars.count - 1)] {
            for cell in bar.cells {
                if let chord = cell.chord, chords.last != chord { chords.append(chord) }
            }
        }
        return chords
    }

    private struct Stanza {
        var start: Double
        var end: Double
        var words: [String]
    }

    /// A word without case or punctuation.
    static func plain(_ word: String) -> String {
        word.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// The share of words two stanzas have in common (of all their different words).
    static func similarity(_ first: [String], _ second: [String]) -> Double {
        guard first.count >= fewestWords, second.count >= fewestWords else { return 0 }
        let a = Set(first), b = Set(second)
        return Double(a.intersection(b).count) / Double(max(a.union(b).count, 1))
    }
}
