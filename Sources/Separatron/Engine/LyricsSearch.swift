import Foundation
import SeparatronKit

/// Looks a song's lyrics up on LRCLIB (lrclib.net). Only the title and the
/// artist leave the Mac. Never in tests, snapshots, or seed runs.
enum LyricsSearch {
    static func find(title: String, artist: String, duration: Double) async -> LRCLib.Found? {
        guard !Store.isOverridden, let url = LRCLib.searchURL(title: title, artist: artist) else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("Separatron", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let results = try? JSONDecoder().decode([LRCLib.Result].self, from: data) else { return nil }
        return LRCLib.pick(results, duration: duration)
    }
}
