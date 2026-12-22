import SwiftUI
import SeparatronKit

/// The bar under the lyrics: the button of the track controls, and the chords
/// beside it (when View > Show Chords is on). The player is at the top, as over the tracks.
struct LyricsBar: View {
    @Environment(AppModel.self) private var model
    let song: Song

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 0) {
                TrackControlsButton(song: song)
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

/// The tracks' switches and volumes in a popover (View > Track Controls, ⌘T).
struct TrackControlsButton: View {
    @Environment(AppModel.self) private var model
    let song: Song

    var body: some View {
        @Bindable var model = model
        Button("Tracks", systemImage: "slider.horizontal.3") { model.showingTrackControls.toggle() }
            .labelStyle(.iconOnly)
            .font(.title3)
            .buttonStyle(.borderless)
            .help("Turn the tracks on or off and set their volume (⌘T)")
            .popover(isPresented: $model.showingTrackControls, arrowEdge: .top) {
                TrackControls(song: song)
            }
            .disabled(!model.player.hasTracks)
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
            ForEach(song.mixerLines) { line in
                if case .group(let group) = line {
                    groupRow(group)
                        .contentShape(Rectangle())
                        .contextMenu { TrackGroupMenu(group: group, song: song) }
                }
                if case .track(let stem) = line, model.isShown(stem) {
                    row(stem, indented: stem.group != nil)
                        .contentShape(Rectangle())
                        .contextMenu { TrackMenu(stem: stem, song: song) }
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
            Label(stem.mixerTitle, systemImage: stem.kind?.symbol ?? "waveform")
                .lineLimit(1)
                .padding(.leading, indented ? TrackGroupRow.indent : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(stem.isMuted ? 0.45 : 1)
            Slider(value: $stem.volume, in: 0...1)
                .frame(width: Self.sliderWidth)
                .accessibilityLabel("Volume \(stem.title)")
                .accessibilityValue(Text(stem.volume, format: .percent.precision(.fractionLength(0))))
                .help("Volume")
        }
    }

    private func groupRow(_ group: TrackGroup) -> some View {
        let parts = song.parts(of: group)
        let anyOn = parts.contains { !$0.isMuted }
        let expanded = model.isExpanded(group)
        return HStack(spacing: Space.md) {
            Toggle(group.switchLabel, isOn: Binding(get: { anyOn }, set: { on in parts.forEach { $0.isMuted = !on } }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .help(group.switchHelp)
            SoloButton(stems: parts, title: group.title(in: song))
                .help(group.soloHelp)
            Button {
                withAnimation { model.toggle(group) }
            } label: {
                HStack(spacing: Space.sm) {
                    Label(group.title(in: song), systemImage: group.symbol)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(anyOn ? 1 : 0.45)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(group.foldHelp(expanded: expanded))
            .accessibilityLabel(group.foldLabel(expanded: expanded))
        }
    }
}
