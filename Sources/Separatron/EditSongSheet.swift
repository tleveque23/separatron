import SwiftUI
import SeparatronKit

/// Edit Song: the title and the artist of a song, from its context menu,
/// Edit > Edit Song…, or Return in the list.
struct EditSongSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var artist: String
    let song: Song

    init(song: Song) {
        self.song = song
        _title = State(initialValue: song.title)
        _artist = State(initialValue: song.artist)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Title", text: $title)
                    ArtistField(text: $artist)
                } header: {
                    Text("Edit Song")
                }
            }
            .formStyle(.grouped)
            .fitsContent()

            HStack(spacing: Space.md) {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { model.edit(song, title: title, artist: artist) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(LibraryRules.cleanText(title).isEmpty)
            }
            .padding(Space.xl)
        }
        .frame(width: 420)
        .noInitialFocus()
    }
}

/// The artist field, with a list of the library's artists that match what is
/// typed. Arrow keys move in the list; Return or a click picks one.
struct ArtistField: View {
    @Environment(AppModel.self) private var model
    @Binding var text: String
    /// Read once when the field appears, not on every key.
    @State private var artists: [String] = []

    var body: some View {
        TextField("Artist", text: $text, prompt: Text("Optional"))
            .textInputSuggestions {
                ForEach(LibraryRules.artistSuggestions(for: text, among: artists), id: \.self) { name in
                    Text(name)
                        .textInputCompletion(name)
                }
            }
            .onAppear { artists = model.artists }
    }
}
