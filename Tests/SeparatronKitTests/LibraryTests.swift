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
