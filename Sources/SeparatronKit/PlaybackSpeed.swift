import Foundation

/// Playback speed as a rate: 1 is normal, 0.5 is half speed. The pitch stays the same.
public enum PlaybackSpeed {
    public static let normal = 1.0
    public static let range = 0.5...1.5
    /// One press of Faster or Slower: 5 %.
    public static let step = 1.0 / Double(stepsPerUnit)
    private static let stepsPerUnit = 20

    /// One step faster, up to the top of the range.
    public static func faster(than rate: Double) -> Double { snapped(rate + step) }

    /// One step slower, down to the bottom of the range.
    public static func slower(than rate: Double) -> Double { snapped(rate - step) }

    /// A rate inside the range, on a step, so repeated presses never drift.
    public static func snapped(_ rate: Double) -> Double {
        // Dividing a whole number of steps gives exact values like 0.95.
        let onStep = (rate * Double(stepsPerUnit)).rounded() / Double(stepsPerUnit)
        return min(max(onStep, range.lowerBound), range.upperBound)
    }

    /// "100 %", "85 %": the speed as people read it.
    public static func label(_ rate: Double) -> String {
        rate.formatted(.percent.precision(.fractionLength(0)))
    }
}
