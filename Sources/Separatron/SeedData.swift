import Foundation
import SwiftData
import SeparatronKit

/// Sample data for snapshots: APP_SEED=1 with APP_STORE in /tmp fills an empty
/// store with songs in every state (short and long titles, separated and not).
/// The songs have no audio files: they only show how the library looks.
@MainActor
enum SeedData {
    static func insertIfRequested(into model: AppModel) {
        guard ProcessInfo.processInfo.environment["APP_SEED"] == "1" else { return }
        guard Store.isOverridden else {
            print("APP_SEED ignored: APP_STORE must be a file in /tmp")
            return
        }
        let context = model.container.mainContext
        guard ((try? context.fetchCount(FetchDescriptor<Song>())) ?? 0) == 0 else { return }
        let samples: [(title: String, artist: String, seconds: Double, preset: SeparationPreset?, state: SeparationState, daysAgo: Double)] = [
            ("Bohemian Rhapsody", "Queen", 355, .maximum, .separated, 0),
            ("Hotel California", "Eagles", 391, .standard, .separated, 1),
            ("Une très longue prise de répétition enregistrée au local le mardi soir", "", 1_284, nil, .notSeparated, 2),
            ("Superstition", "Stevie Wonder", 266, .fast, .separating, 3),
            ("Take Five", "The Dave Brubeck Quartet", 324, .standard, .failed, 12),
            ("Clair de lune", "Claude Debussy", 300, nil, .notSeparated, 30),
        ]
        for (index, sample) in samples.enumerated() {
            let song = Song(title: sample.title)
            song.artist = sample.artist
            song.duration = sample.seconds
            song.sourceFileName = "\(sample.title).mp3"
            song.sourceExtension = "mp3"
            song.preset = sample.preset
            song.state = sample.state
            song.createdAt = Date.now.addingTimeInterval(-sample.daysAgo * 86_400 - Double(index) * 60)
            if sample.state == .failed { song.lastError = "Le modèle n'a pas pu être téléchargé." }
            context.insert(song)
            if sample.state == .separated, let preset = sample.preset {
                song.processingSeconds = preset == .maximum ? 312 : 104
                for kind in preset.finalStems {
                    let stem = Stem(kind: kind)
                    context.insert(stem)
                    stem.song = song
                }
            }
        }
        try? context.save()
        // APP_SEED_SELECT=<title> picks the song shown in the detail, to snapshot its state.
        let wanted = ProcessInfo.processInfo.environment["APP_SEED_SELECT"]
        let songs = (try? context.fetch(FetchDescriptor<Song>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
        if let song = songs.first(where: { $0.title == wanted }) ?? songs.first {
            model.selection = song.id
        }
    }
}
