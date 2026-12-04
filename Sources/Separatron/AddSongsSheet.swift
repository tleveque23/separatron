import SwiftData
import SwiftUI
import SeparatronKit

/// The + button of a playlist: the library songs that are not in it yet,
/// to check and add in one go.
struct AddSongsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<PersistentIdentifier> = []
    @State private var search = ""
    let playlist: Playlist

    var body: some View {
        let candidates = model.songsMissing(from: playlist)
        let shown = candidates.filter { LibraryRules.matches(search, title: $0.title, artist: $0.artist) }
        VStack(spacing: 0) {
            Text("Add to “\(playlist.name)”")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding([.horizontal, .top], Space.xl)
            if candidates.isEmpty {
                ContentUnavailableView(
                    "Every Song Is Already Here",
                    systemImage: "checkmark.circle",
                    description: Text("All the songs of the library are in “\(playlist.name)”.")
                )
                .frame(height: 240)
            } else {
                TextField("Title or artist", text: $search, prompt: Text("Title or artist"))
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal, Space.xl)
                    .padding(.vertical, Space.sm)
                List(shown) { song in
                    Toggle(isOn: Binding(
                        get: { chosen.contains(song.persistentModelID) },
                        set: { on in
                            if on { chosen.insert(song.persistentModelID) } else { chosen.remove(song.persistentModelID) }
                        })) {
                        HStack(spacing: Space.xs) {
                            Text(song.title)
                                .lineLimit(1)
                                .layoutPriority(1)
                            if !song.artist.isEmpty {
                                Text("·")
                                    .foregroundStyle(.secondary)
                                Text(song.artist)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .toggleStyle(.checkbox)
                }
                .listStyle(.inset)
                .frame(height: 320)
                .overlay {
                    if shown.isEmpty { ContentUnavailableView.search(text: search) }
                }
            }
            HStack(spacing: Space.md) {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(chosen.count > 1 ? "Add \(chosen.count) Songs" : "Add") {
                    model.add(candidates.filter { chosen.contains($0.persistentModelID) }, to: playlist)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            }
            .padding(Space.xl)
        }
        .frame(width: 440)
        .noInitialFocus()
    }
}
