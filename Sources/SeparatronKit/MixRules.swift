import Foundation

/// How the mixer settings of a track become what is heard.
public enum MixRules {
    /// Gain for a track, 0...1.
    /// - A track that is off (muted) is silent.
    /// - The volume slider is squared, so it feels even to the ear.
    public static func gain(volume: Double, isMuted: Bool) -> Double {
        if isMuted { return 0 }
        let clamped = min(max(volume, 0), 1)
        return clamped * clamped
    }

    /// How far the master volume goes: 200 %, four times the gain (+12 dB), for a song recorded too softly.
    public static let maxMasterVolume: Double = 2

    /// Gain for the whole mix, 0...4: the master volume, 0...2, squared like a track's. Above 100 % it
    /// amplifies; the level meter shows when that goes too far.
    public static func masterGain(volume: Double) -> Double {
        let clamped = volume.isFinite ? min(max(volume, 0), maxMasterVolume) : 1
        return clamped * clamped
    }

    /// A playback position kept inside the song.
    public static func clamp(_ seconds: Double, duration: Double) -> Double {
        guard duration > 0, seconds.isFinite else { return 0 }
        return min(max(seconds, 0), duration)
    }

    /// Pan in words for VoiceOver: "Center", "Left 40%", "Right 100%".
    public static func panDescription(_ pan: Double) -> String {
        let percent = Int((min(max(pan, -1), 1) * 100).rounded())
        if abs(percent) < 2 { return String(localized: "Center") }
        return percent < 0 ? String(localized: "Left \(-percent)%") : String(localized: "Right \(percent)%")
    }

    /// "1:05" or "1:05:09" for long recordings. Rounds down to the second.
    public static func timecode(_ seconds: Double) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0))
        let (hours, minutes, secs) = (total / 3_600, total / 60 % 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, secs)
            : String(format: "%d:%02d", minutes, secs)
    }
}
