import SwiftUI
import SeparatronKit

/// The bar under the tracks: back to start, play or pause, loop, the
/// playhead slider, and the time.
struct TransportBar: View {
    @Environment(AppModel.self) private var model
    /// The slider position while it is being dragged.
    @State private var scrub: Double?
    let fallbackDuration: Double

    var body: some View {
        let player = model.player
        let duration = player.duration > 0 ? player.duration : fallbackDuration
        let shown = scrub ?? player.position
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.md) {
                Button("Revenir au début", systemImage: "backward.end.fill") { player.returnToStart() }
                    .labelStyle(.iconOnly)
                    .help("Revenir au début (⌘←)")
                Button(player.isPlaying ? "Pause" : "Lire", systemImage: player.isPlaying ? "pause.fill" : "play.fill") {
                    player.togglePlayback()
                }
                .labelStyle(.iconOnly)
                .font(.title2)
                .frame(width: 28)
                .help(player.isPlaying ? "Pause (Espace)" : "Lire (Espace)")
                Toggle("Boucle", systemImage: "repeat", isOn: Binding(get: { player.isLooping }, set: { player.isLooping = $0 }))
                    .toggleStyle(.button)
                    .labelStyle(.iconOnly)
                    .help("Lire en boucle (⌘L)")
                Text(MixRules.timecode(shown))
                    .monospacedDigit()
                    .frame(minWidth: 44, alignment: .trailing)
                Slider(value: Binding(get: { shown }, set: { scrub = $0 }), in: 0...max(duration, 0.01)) { editing in
                    if !editing, let target = scrub {
                        player.seek(to: target)
                        scrub = nil
                    }
                }
                .accessibilityLabel("Position de lecture")
                .accessibilityValue(MixRules.timecode(shown))
                Text(MixRules.timecode(duration))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, alignment: .leading)
                Divider()
                    .frame(height: 16)
                Button("Zoom arrière", systemImage: "minus.magnifyingglass") { model.zoom(by: 0.5) }
                    .labelStyle(.iconOnly)
                    .disabled(model.timeline.zoom <= 1)
                    .help("Zoom arrière (⌘-)")
                Button("Zoom avant", systemImage: "plus.magnifyingglass") { model.zoom(by: 2) }
                    .labelStyle(.iconOnly)
                    .disabled(model.timeline.zoom >= TimelineWindow.maxZoom)
                    .help("Zoom avant (⌘+)")
            }
            .buttonStyle(.borderless)
            .disabled(!player.hasTracks)
            if let error = player.loadError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.md)
        .background(.bar)
    }
}
