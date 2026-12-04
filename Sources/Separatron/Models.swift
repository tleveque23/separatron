import Foundation
import SwiftData
import SeparatronKit

/// A song in the library. Its files live in `SongFolder(root: Store.libraryRoot, id: uuid)`.
@Model
final class Song {
    /// A stable id for the song folder, links, and the agent CLI.
    var uuid: UUID = UUID()
    var title: String
    var artist: String = ""
    var notes: String = ""
    var createdAt: Date = Date.now
    /// Name of the file the person imported, kept for display.
    var sourceFileName: String = ""
    /// Extension of `original.<ext>` in the song folder.
    var sourceExtension: String = ""
    /// Length in seconds.
    var duration: Double = 0
    var stateRaw: String = SeparationState.notSeparated.rawValue
    var presetRaw: String?
    var lastError: String?
    var processingSeconds: Double?
    @Relationship(deleteRule: .cascade, inverse: \Stem.song) var stems: [Stem] = []

    init(title: String) {
        self.title = title
    }

    var state: SeparationState {
        get { SeparationState(rawValue: stateRaw) ?? .notSeparated }
        set { stateRaw = newValue.rawValue }
    }

    var preset: SeparationPreset? {
        get { presetRaw.flatMap(SeparationPreset.init(rawValue:)) }
        set { presetRaw = newValue?.rawValue }
    }

    var folder: SongFolder { SongFolder(root: Store.libraryRoot, id: uuid) }

    /// Tracks in mixer order.
    var orderedStems: [Stem] {
        stems.sorted { ($0.kind?.sortIndex ?? .max) < ($1.kind?.sortIndex ?? .max) }
    }
}

/// One separated track of a song, with its mixer settings.
@Model
final class Stem {
    var kindRaw: String
    /// 0...1
    var volume: Double = 1
    /// -1 (left) ... 1 (right)
    var pan: Double = 0
    var isMuted: Bool = false
    var isSoloed: Bool = false
    var song: Song?

    init(kind: StemKind) {
        kindRaw = kind.rawValue
    }

    var kind: StemKind? { StemKind(rawValue: kindRaw) }
    var title: String { kind?.displayName ?? kindRaw }
}

/// The library filters at the top of the sidebar. Snapshot mode walks through every case.
enum SidebarItem: String, CaseIterable, Identifiable {
    case all, recent, separated

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "Tous"
        case .recent: "Récents"
        case .separated: "Séparés"
        }
    }

    var symbol: String {
        switch self {
        case .all: "music.note.list"
        case .recent: "clock"
        case .separated: "square.3.layers.3d"
        }
    }

    func includes(_ song: Song, now: Date = .now) -> Bool {
        switch self {
        case .all: true
        case .recent: song.createdAt > now.addingTimeInterval(-7 * 24 * 3_600)
        case .separated: song.state == .separated
        }
    }
}

/// App-wide state that menus, toolbars, and views share.
@Observable
final class AppModel {
    let container: ModelContainer
    var sidebar: SidebarItem? = .all
    var selection: PersistentIdentifier?
    var showInspector = false
    /// Settings reopens on the last tab. Test and snapshot runs leave it alone.
    var settingsTab: SettingsTab = SettingsTab(rawValue: UserDefaults.standard.string(forKey: "settings.tab") ?? "") ?? .general {
        didSet { if !Store.isOverridden { UserDefaults.standard.set(settingsTab.rawValue, forKey: "settings.tab") } }
    }

    init(container: ModelContainer) {
        self.container = container
    }

    var selectedSong: Song? {
        guard let selection else { return nil }
        let song = container.mainContext.registeredModel(for: selection) as Song?
        return song?.isDeleted == false ? song : nil
    }

    /// Deletes a song and its tracks. Clears the selection first, so no view
    /// reads a deleted song. Its audio files are removed in the library phase.
    func delete(_ song: Song) {
        if selection == song.id { selection = nil }
        container.mainContext.delete(song)
        try? container.mainContext.save()
    }
}
