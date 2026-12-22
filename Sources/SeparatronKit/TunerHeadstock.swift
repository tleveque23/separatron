import Foundation

/// The headstock drawn under the gauge: its outline, and where each string and its button go. From
/// FretBinder's `TunerHeadstockView.swift`; the Rust app has the same (`separatron-core/src/tuner_headstock.rs`).
/// Places are fractions of the drawing's size, from its top left corner.
public enum TunerHeadstock: String, CaseIterable, Identifiable, Sendable {
    case acoustic, classical, electric, ukulele

    /// The ones a person chooses from; the ukulele has its own.
    public static let guitars: [TunerHeadstock] = [.acoustic, .classical, .electric]

    public var id: String { rawValue }

    public struct Place: Equatable, Sendable {
        public let x: Double
        public let y: Double

        init(_ x: Double, _ y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// A step of the outline, in points of `size`.
    public enum Step: Equatable, Sendable {
        case move(Place)
        case line(Place)
        case curve(Place, Place, Place)
        case close
    }

    /// The drawing's width and height.
    public var size: (width: Double, height: Double) {
        switch self {
        case .acoustic: (53, 93)
        case .classical: (38, 92)
        case .electric: (41, 93)
        case .ukulele: (67, 92)
        }
    }

    public var aspectRatio: Double { size.width / size.height }

    public var strings: Int { self == .ukulele ? 4 : 6 }

    /// How far the drawing sits right of the middle, in points: the electric one has all its buttons on the left.
    public var shift: Double { self == .electric ? 38 : 0 }

    /// Where a string crosses the nut.
    public func nut(_ string: Int) -> Place {
        let (first, last, y): (Double, Double, Double) = switch self {
        case .acoustic: (0.3302, 0.6660, 82.539 / 93)
        case .classical: (0.2895, 0.6842, 81.586 / 92)
        case .electric: (0.3220, 0.6780, 81.996 / 93)
        case .ukulele: (0.3701, 0.6239, 81.529 / 92)
        }
        return Place(first + Double(strings - string) * (last - first) / Double(strings - 1), y)
    }

    /// Where a string goes around its post.
    public func post(_ string: Int) -> Place { place(string, in: posts) }

    /// The middle of a string's button, beside its key.
    public func button(_ string: Int) -> Place { place(string, in: buttons) }

    private func place(_ string: Int, in places: [Place]) -> Place {
        places[min(max(string, 1), places.count) - 1]
    }

    /// From string 1.
    private var posts: [Place] {
        switch self {
        case .acoustic: [.init(0.7312, 0.6081), .init(0.7125, 0.4228), .init(0.7361, 0.2354),
                         .init(0.2609, 0.2354), .init(0.2845, 0.4228), .init(0.2658, 0.6081)]
        case .classical: [.init(0.6825, 0.6399), .init(0.6655, 0.4109), .init(0.6583, 0.2228),
                          .init(0.3400, 0.2228), .init(0.3328, 0.4109), .init(0.3158, 0.6399)]
        case .electric: [.init(0.6488, 0.1377), .init(0.5782, 0.2483), .init(0.5055, 0.3570),
                         .init(0.4379, 0.4633), .init(0.3682, 0.5690), .init(0.2947, 0.6757)]
        // The outer strings go to the keys nearest the nut.
        case .ukulele: [.init(0.6322, 0.5791), .init(0.6322, 0.2225), .init(0.3630, 0.2225), .init(0.3630, 0.5791)]
        }
    }

    /// From string 1.
    private var buttons: [Place] {
        switch self {
        case .acoustic: [.init(1.15, 0.6081), .init(1.15, 0.4228), .init(1.15, 0.2354),
                         .init(-0.15, 0.2354), .init(-0.15, 0.4228), .init(-0.15, 0.6081)]
        case .classical: [.init(1.21, 0.6399), .init(1.21, 0.4109), .init(1.21, 0.2228),
                          .init(-0.21, 0.2228), .init(-0.21, 0.4109), .init(-0.21, 0.6399)]
        case .electric: [.init(0.11, 0.090), .init(0.04, 0.190), .init(-0.03, 0.292),
                         .init(-0.10, 0.392), .init(-0.17, 0.490), .init(-0.23, 0.582)]
        case .ukulele: [.init(1.13, 0.5791), .init(1.13, 0.2225), .init(-0.13, 0.2225), .init(-0.13, 0.5791)]
        }
    }

    /// The height at which the drawing and its buttons fit in a room, for buttons this wide.
    public func height(width: Double, height: Double, buttonWidth: Double) -> Double {
        let xs = (1...strings).map { button($0).x }
        let left = min(0, xs.min() ?? 0), right = max(1, xs.max() ?? 1)
        let half = width / 2 - 4 - buttonWidth / 2
        let byWidth = min((half + shift) / (0.5 - left), (half - shift) / (right - 0.5)) / aspectRatio
        return max(120, min(height * 0.94, 520, byWidth))
    }

    /// The outline and the nut.
    public var outline: [Step] {
        let path = switch self {
        case .acoustic: TunerHeadstockPaths.acoustic
        case .classical: TunerHeadstockPaths.classical
        case .electric: TunerHeadstockPaths.electric
        case .ukulele: TunerHeadstockPaths.ukulele
        }
        var steps: [Step] = []
        var command: Character = " "
        var numbers = ""
        func add() {
            let values = numbers.split(separator: " ").compactMap { Double($0) }
            let places = stride(from: 0, to: values.count - 1, by: 2).map { Place(values[$0], values[$0 + 1]) }
            switch (command, places.count) {
            case ("M", 1): steps.append(.move(places[0]))
            case ("L", 1): steps.append(.line(places[0]))
            case ("C", 3): steps.append(.curve(places[0], places[1], places[2]))
            case ("Z", 0): steps.append(.close)
            default: break
            }
        }
        for character in path {
            if character.isLetter {
                add()
                command = character
                numbers = ""
            } else {
                numbers.append(character)
            }
        }
        add()
        return steps
    }
}
