import Foundation
import Testing
@testable import SeparatronKit

@Test("Titles from file names", arguments: [
    ("Hotel California.mp3", "Hotel California"),
    ("01_My  Song.flac", "01 My Song"),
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
