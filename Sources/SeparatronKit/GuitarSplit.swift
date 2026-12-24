import Foundation

/// A guitar track split into acoustic guitar, electric guitar, and what the model put in neither.
/// The three together are the guitar track again. The worker writes how loud each one is in
/// `<song>/guitar-split.json`, and the rules here say which of them the mixer shows.
/// The Rust app has the same (`guitar_split.rs`).
public struct GuitarSplit: Codable, Equatable, Sendable {
    /// What a split found.
    public enum Result: Equatable, Sendable {
        /// Both sorts of guitar: these tracks, in order.
        case split([StemKind])
        /// Only one sort of guitar (or none it knows): the guitar track says it all.
        case single(StemKind?)
    }

    /// The model: MVSep Mega 53 (Roman Solovyev), only its two guitar outputs.
    public static let model = "mvsep_mega53_guitars.pt"
    /// The model's outputs, and "remainder": the guitar track less the two.
    public static let modelStems: [String: StemKind] = [
        "acoustic-guitar": .acousticGuitar, "electric-guitar": .electricGuitar, "remainder": .otherGuitar,
    ]
    public static let parts: [StemKind] = [.acousticGuitar, .electricGuitar, .otherGuitar]

    /// A part is nearly silent when its loudest second is this far under the guitar track's…
    static let quietUnderGuitar = 30.0
    /// …or under this level.
    static let quiet = -60.0

    /// The loudest second of the guitar track and of each part, in dBFS (RMS), by track kind.
    public var loudest: [String: Double]

    public init(loudest: [String: Double]) {
        self.loudest = loudest
    }

    public static func load(from url: URL) -> GuitarSplit? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(GuitarSplit.self, from: $0) }
    }

    /// The split made before, when its files are still there: splitting again takes no time.
    public static func saved(in folder: SongFolder) -> GuitarSplit? {
        guard let split = load(from: folder.guitarSplit),
              parts.allSatisfy({ FileManager.default.fileExists(atPath: folder.stem($0).path) }) else { return nil }
        return split
    }

    /// True when nobody would hear this part. A part without a level counts as heard.
    public func isQuiet(_ part: StemKind) -> Bool {
        guard let level = loudest[part.rawValue] else { return false }
        return level < Self.quiet || level < (loudest[StemKind.guitar.rawValue] ?? 0) - Self.quietUnderGuitar
    }

    public var result: Result {
        switch (isQuiet(.acousticGuitar), isQuiet(.electricGuitar)) {
        case (false, false): .split(shownParts)
        case (false, true): .single(.acousticGuitar)
        case (true, false): .single(.electricGuitar)
        case (true, true): .single(nil)
        }
    }

    /// The tracks to show: both guitars, and the remainder when it can be heard.
    public var shownParts: [StemKind] {
        Self.parts.filter { $0 != .otherGuitar || !isQuiet($0) }
    }
}
