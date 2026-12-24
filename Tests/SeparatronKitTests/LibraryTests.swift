import Foundation
import Testing
@testable import SeparatronKit

@Test("Titles from file names", arguments: [
    ("Hotel California.mp3", "Hotel California"),
    ("01_My  Song.flac", "My Song"),
    ("01 Hotel California.mp3", "Hotel California"),
    ("02 - Hotel California.mp3", "Hotel California"),
    ("3. Hotel California.mp3", "Hotel California"),
    ("12 Long Road.mp3", "Long Road"),
    ("1-04 Song.flac", "Song"),
    ("05_my_song.wav", "my song"),
    ("7 Seconds.mp3", "7 Seconds"),
    ("1979.mp3", "1979"),
    ("2-4-6-8 Motorway.mp3", "2-4-6-8 Motorway"),
    ("1.5 Miles.mp3", "1.5 Miles"),
    ("01.mp3", "01"),
    ("99 Luftballons.mp3", "Luftballons"),
    ("  .wav", "Untitled"),
    ("No Extension", "No Extension"),
])
func titles(_ name: String, expected: String) {
    #expect(LibraryRules.title(fromFileName: name) == expected)
}

@Test func acceptsAudioFilesOnly() {
    #expect(LibraryRules.isAudioFile(URL(fileURLWithPath: "/a/b.MP3")))
    #expect(LibraryRules.isAudioFile(URL(fileURLWithPath: "/a/b.flac")))
    #expect(!LibraryRules.isAudioFile(URL(fileURLWithPath: "/a/b.pdf")))
}

@Test func songFolderLayout() {
    let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    let folder = SongFolder(root: URL(fileURLWithPath: "/lib"), id: id)
    #expect(folder.original(extension: "MP3").path == "/lib/songs/\(id.uuidString)/original.mp3")
    #expect(folder.stem(.bass).path == "/lib/songs/\(id.uuidString)/stems/bass.flac")
    #expect(folder.peaks(.kick).path == "/lib/songs/\(id.uuidString)/peaks/kick.bin")
}

@Test("Search matches title and artist", arguments: [
    ("", true),
    ("queen", true),
    ("bohemian queen", true),
    ("BOHÉMIAN", true),
    ("rhapsody eagles", false),
])
func search(_ query: String, expected: Bool) {
    #expect(LibraryRules.matches(query, title: "Bohemian Rhapsody", artist: "Queen") == expected)
}

@Test func uniqueNamesGetANumber() {
    #expect(LibraryRules.uniqueName("Untitled Playlist", taken: []) == "Untitled Playlist")
    #expect(LibraryRules.uniqueName("Untitled Playlist", taken: ["untitled playlist"]) == "Untitled Playlist 2")
    #expect(LibraryRules.uniqueName("Untitled Playlist", taken: ["Untitled Playlist", "Untitled Playlist 2"]) == "Untitled Playlist 3")
}

@Test func optionalTextIsTrimmedAndCanBeEmpty() {
    #expect(LibraryRules.cleanText("  Les   Cowboys Fringants ") == "Les Cowboys Fringants")
    #expect(LibraryRules.cleanText("   ") == "")
}

@Test func artistSuggestionsMatchWhatIsTyped() {
    let artists = ["Les Cowboys Fringants", "Queen", "les cowboys fringants", "Céline Dion", "Eagles", "", "The Dave Brubeck Quartet"]
    #expect(LibraryRules.artistSuggestions(for: "", among: artists).isEmpty)
    #expect(LibraryRules.artistSuggestions(for: "cow", among: artists) == ["Les Cowboys Fringants"])
    #expect(LibraryRules.artistSuggestions(for: "celine", among: artists) == ["Céline Dion"])
    // A word that starts with the text comes before a name that only contains it.
    #expect(LibraryRules.artistSuggestions(for: "e", among: artists) == ["Eagles", "Céline Dion", "Les Cowboys Fringants", "Queen", "The Dave Brubeck Quartet"])
    // The exact name already typed needs no suggestion.
    #expect(LibraryRules.artistSuggestions(for: "queen ", among: artists).isEmpty)
    #expect(LibraryRules.artistSuggestions(for: "zzz", among: artists).isEmpty)
}

@Test("What's New opens at the first launch of a newer version")
func whatsNewAtLaunch() {
    #expect(WhatsNewRules.showsAtLaunch(lastSeen: "0.8", installed: "0.9", hasSongs: true))
    #expect(WhatsNewRules.showsAtLaunch(lastSeen: "0.8", installed: "0.9", hasSongs: false))
    #expect(!WhatsNewRules.showsAtLaunch(lastSeen: "0.9", installed: "0.9", hasSongs: true))
    #expect(!WhatsNewRules.showsAtLaunch(lastSeen: "0.10", installed: "0.9", hasSongs: true))
    // Before the window existed: an older version was used when there are songs.
    #expect(WhatsNewRules.showsAtLaunch(lastSeen: nil, installed: "0.9", hasSongs: true))
    #expect(!WhatsNewRules.showsAtLaunch(lastSeen: nil, installed: "0.9", hasSongs: false))
}

@Test("A newer release is found")
func newerRelease() throws {
    #expect(UpdateRules.version("v0.5.2") == [0, 5, 2])
    #expect(UpdateRules.version("0.6-beta") == [0, 6])
    #expect(UpdateRules.version("nightly") == nil)
    #expect(UpdateRules.isNewer("v0.5.2", than: "0.5.1"))
    #expect(UpdateRules.isNewer("v0.6", than: "0.5.9"))
    #expect(UpdateRules.isNewer("v0.10", than: "0.9.1"))
    #expect(!UpdateRules.isNewer("v0.5.1", than: "0.5.1"))
    #expect(!UpdateRules.isNewer("v0.5", than: "0.5.0"))
    #expect(!UpdateRules.isNewer("v0.5", than: "0.5.1"))
    #expect(!UpdateRules.isNewer("latest", than: "0.5.1"))
    let json = #"{"tag_name": "v0.6", "html_url": "https://github.com/tleveque23/separatron/releases/tag/v0.6", "body": "notes"}"#
    let release = try JSONDecoder().decode(AppRelease.self, from: Data(json.utf8))
    #expect(release.tag == "v0.6")
    #expect(UpdateRules.newer(release, than: "0.5.1"))
    #expect(!UpdateRules.newer(AppRelease(tag: "v0.6", page: URL(string: "https://example.com/x")!), than: "0.5.1"))
}

@Test func sortsSongs() {
    let day: TimeInterval = 86_400
    let songs: [SongSortKey] = [
        .init(title: "Song 10", artist: "Zoé", duration: 200, createdAt: Date(timeIntervalSince1970: 3 * day)),
        .init(title: "song 2", artist: "", duration: 100, createdAt: Date(timeIntervalSince1970: 1 * day)),
        .init(title: "Été", artist: "Ariane", duration: 300, createdAt: Date(timeIntervalSince1970: 2 * day)),
    ]
    func titles(_ field: SongSortField, _ ascending: Bool) -> [String] {
        SongSortRules.sorted(songs, by: field, ascending: ascending) { $0 }.map(\.title)
    }
    #expect(titles(.title, true) == ["Été", "song 2", "Song 10"])
    #expect(titles(.title, false) == ["Song 10", "song 2", "Été"])
    #expect(titles(.artist, true) == ["Été", "Song 10", "song 2"])
    #expect(titles(.artist, false) == ["Song 10", "Été", "song 2"])
    #expect(titles(.duration, true) == ["song 2", "Song 10", "Été"])
    #expect(titles(.dateAdded, false) == ["Song 10", "Été", "song 2"])
    #expect(!SongSortField.dateAdded.startsAscending && SongSortField.title.startsAscending)
}

@Test("Patch releases include earlier notes in the same x.y series and strip install tables")
func releaseNotesAggregation() {
    let url = URL(string: "https://github.com/tleveque23/separatron/releases/tag/v1.5.1")!
    let releases = [
        AppRelease(tag: "v1.5.1", page: url, body: "Fix metronome.\n\n## Installer\n| OS | File |"),
        AppRelease(tag: "v1.5.0", page: url, body: "## Nouveau\n- Accordeur\n\n## Limites connues\n- None"),
        AppRelease(tag: "v1.4.1", page: url, body: "Older series"),
        AppRelease(tag: "v1.6.0-beta", page: url, body: "Prerelease", prerelease: true),
    ]
    let update = UpdateRules.update(from: releases, installed: "1.5.0")
    #expect(update?.tag == "v1.5.1")
    #expect(update?.notes.map(\.version) == ["1.5.1", "1.5.0"])
    #expect(update?.notes[0].body == "Fix metronome.")
    #expect(update?.notes[1].body == "## Nouveau\n- Accordeur")

    let major = UpdateRules.update(from: Array(releases.dropFirst()), installed: "1.4.1")
    #expect(major?.tag == "v1.5.0")
    #expect(major?.notes.map(\.version) == ["1.5.0"])
}

@Test("Release notes in two languages: the app's own only")
func releaseNotesLanguage() {
    let body = "- Tuner\n\n## Install\nTable\n\n---\n\n- Accordeur\n\n## Installer\nTableau"
    #expect(UpdateRules.extractNotes(from: body) == "- Tuner")
    #expect(UpdateRules.extractNotes(from: body, french: true) == "- Accordeur")
    #expect(UpdateRules.extractNotes(from: "- Accordeur") == "- Accordeur")
}

@Test("A patch release whose notes already have the earlier versions shows them once")
func releaseNotesOnce() {
    let url = URL(string: "https://github.com/tleveque23/separatron/releases/tag/v1.5.1")!
    let releases = [
        AppRelease(tag: "v1.5.1", page: url, body: "## New in 1.5.1\n- Loop\n\n## New in 1.5.0\n- Tuner"),
        AppRelease(tag: "v1.5.0", page: url, body: "- Tuner"),
    ]
    #expect(UpdateRules.update(from: releases, installed: "1.4.1")?.notes.map(\.version) == ["1.5.1"])
}
