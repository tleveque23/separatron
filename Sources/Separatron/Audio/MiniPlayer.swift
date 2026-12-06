import SwiftUI
import SeparatronKit

/// The bar under the lyrics: the player on the left, the chords beside it
/// (when View > Show Chords is on).
struct LyricsBar: View {
    @Environment(AppModel.self) private var model
    let song: Song

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 0) {
                MiniPlayer(song: song)
                    .padding(.horizontal, Space.lg)
                    .frame(height: ChordLane.height)
                    .padding(.vertical, Space.sm)
                if model.showsChords {
                    Divider()
                    ChordLane(song: song, followsTimeline: false, isEmbedded: true)
                } else {
                    Spacer(minLength: 0)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .background(.bar)
    }
}

/// Back to start, play or pause, the song, the master volume, and the tracks
/// (View > Track Controls, ⌘T).
struct MiniPlayer: View {
    static let titleWidth: CGFloat = 200

    @Environment(AppModel.self) private var model
    let song: Song

    var body: some View {
        @Bindable var model = model
        let player = model.player
        HStack(spacing: Space.md) {
            Button("Go to Start", systemImage: "backward.end.fill") { player.returnToStart() }
                .labelStyle(.iconOnly)
                .font(.title3)
                .help("Go to start (⌘←)")
            Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.circle.fill" : "play.circle.fill") {
                player.togglePlayback()
            }
            .labelStyle(.iconOnly)
            .font(.largeTitle)
            .help(player.isPlaying ? "Pause (Space)" : "Play (Space)")
            VStack(alignment: .leading, spacing: 0) {
                Text(song.title)
                    .font(.headline)
                    .lineLimit(1)
                if !song.artist.isEmpty {
                    Text(song.artist)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(width: Self.titleWidth, alignment: .leading)
            MasterVolume()
            Button("Tracks", systemImage: "slider.horizontal.3") { model.showingTrackControls.toggle() }
                .labelStyle(.iconOnly)
                .font(.title3)
                .help("Turn the tracks on or off and set their volume (⌘T)")
                .popover(isPresented: $model.showingTrackControls, arrowEdge: .top) {
                    TrackControls(song: song)
                }
        }
        .buttonStyle(.borderless)
        .disabled(!player.hasTracks)
    }
}

/// Every track of the song, with its switch, S, and volume: the mixer of the
/// track list, small enough for a popover.
struct TrackControls: View {
    static let width: CGFloat = 360
    static let sliderWidth: CGFloat = 96

    @Environment(AppModel.self) private var model
    let song: Song

    var body: some View {
        let drumParts = song.orderedStems.filter { $0.kind?.isDrumPart == true }
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Text("Tracks")
                    .font(.headline)
                Spacer()
                Button("All Off", systemImage: "speaker.slash") { model.muteAll() }
                    .disabled(!model.hasUnmutedTrack)
                    .help("Turn every track off (⌥⇧⌘M)")
                Button("All On", systemImage: "speaker.wave.2") { model.unmuteAll() }
                    .disabled(!model.hasMutedTrack)
                    .help("Turn every track on (⇧⌘M)")
            }
            .controlSize(.small)
            Divider()
            ForEach(song.orderedStems) { stem in
                let isDrumPart = stem.kind?.isDrumPart == true
                if isDrumPart && stem === drumParts.first {
                    drumsRow(drumParts)
                }
                if !isDrumPart || model.drumsExpanded {
                    row(stem, indented: isDrumPart)
                }
            }
        }
        .padding(Space.md)
        .frame(width: Self.width)
    }

    private func row(_ stem: Stem, indented: Bool) -> some View {
        @Bindable var stem = stem
        return HStack(spacing: Space.md) {
            Toggle("\(stem.title) On", isOn: Binding(get: { !stem.isMuted }, set: { stem.isMuted = !$0 }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .help("Turn the track on or off")
            SoloButton(stems: [stem], title: stem.title)
                .help("Solo: only this track on, click again for all")
            Label(stem.title, systemImage: stem.kind?.symbol ?? "waveform")
                .lineLimit(1)
                .padding(.leading, indented ? DrumGroupRow.indent : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(stem.isMuted ? 0.45 : 1)
            Slider(value: $stem.volume, in: 0...1)
                .frame(width: Self.sliderWidth)
                .accessibilityLabel("Volume \(stem.title)")
                .accessibilityValue(Text(stem.volume, format: .percent.precision(.fractionLength(0))))
                .help("Volume")
        }
    }

    private func drumsRow(_ parts: [Stem]) -> some View {
        let anyOn = parts.contains { !$0.isMuted }
        return HStack(spacing: Space.md) {
            Toggle("Drum Tracks On", isOn: Binding(get: { anyOn }, set: { on in parts.forEach { $0.isMuted = !on } }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .help("Turn every drum track on or off (⌥⇧⌘D)")
            SoloButton(stems: parts, title: String(localized: "Drums"))
                .help("Solo: only the drum tracks on, click again for all")
            Button {
                withAnimation { model.drumsExpanded.toggle() }
            } label: {
                HStack(spacing: Space.sm) {
                    Label("Drums", systemImage: StemKind.drums.symbol)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(model.drumsExpanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(anyOn ? 1 : 0.45)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(model.drumsExpanded ? "Hide the drum tracks (⇧⌘D)" : "Show the drum tracks (⇧⌘D)")
            .accessibilityLabel(model.drumsExpanded ? "Hide Drum Tracks" : "Show Drum Tracks")
        }
    }
}
