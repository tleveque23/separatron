import Foundation

/// The part of the song the waveforms show: zoom 1 shows it all, zoom 4 a quarter.
public struct TimelineWindow: Equatable, Sendable {
    public static let maxZoom = 100.0

    public private(set) var zoom: Double
    /// First second shown.
    public private(set) var start: Double

    public init(zoom: Double = 1, start: Double = 0) {
        self.zoom = zoom
        self.start = start
    }

    public func length(duration: Double) -> Double {
        duration / zoom
    }

    /// Seconds under a point at `fraction` (0...1) of the lane width.
    public func time(atFraction fraction: Double, duration: Double) -> Double {
        start + fraction * length(duration: duration)
    }

    /// Where a time falls across the lane, 0...1 when visible.
    public func fraction(of time: Double, duration: Double) -> Double {
        let visible = length(duration: duration)
        return visible > 0 ? (time - start) / visible : 0
    }

    /// Zooms by `factor`, keeping `anchor` (seconds) at the same place on screen.
    public mutating func zoom(by factor: Double, anchor: Double, duration: Double) {
        guard duration > 0, factor > 0 else { return }
        let place = fraction(of: anchor, duration: duration)
        zoom = min(max(zoom * factor, 1), Self.maxZoom)
        start = anchor - place * length(duration: duration)
        clamp(duration: duration)
    }

    public mutating func pan(by seconds: Double, duration: Double) {
        start += seconds
        clamp(duration: duration)
    }

    /// Turns the page when the playhead leaves the view.
    public mutating func follow(_ position: Double, duration: Double) {
        let visible = length(duration: duration)
        guard position < start || position > start + visible else { return }
        start = position - visible * 0.05
        clamp(duration: duration)
    }

    public mutating func showAll() {
        zoom = 1
        start = 0
    }

    public mutating func clamp(duration: Double) {
        zoom = min(max(zoom, 1), Self.maxZoom)
        start = min(max(start, 0), max(0, duration - length(duration: duration)))
    }
}
