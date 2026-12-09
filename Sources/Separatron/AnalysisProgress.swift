import SwiftUI

/// What finding the chords or the lyrics is doing: the stage, then how far it is, as a bar and in
/// percent, once the worker says (nil while it waits or starts: a spinner).
struct AnalysisProgress: View {
    let label: String
    let fraction: Double?
    /// A bar this wide beside the label (the chord bar); nil: a bar under it, as wide as the view.
    var barWidth: CGFloat?

    var body: some View {
        if let fraction {
            let percent = Text(min(max(fraction, 0), 1), format: .percent.precision(.fractionLength(0)))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            if let barWidth {
                HStack(spacing: Space.md) {
                    Text(label).foregroundStyle(.secondary).lineLimit(1)
                    ProgressView(value: min(max(fraction, 0), 1)).frame(width: barWidth)
                    percent
                }
            } else {
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack {
                        Text(label).foregroundStyle(.secondary)
                        Spacer()
                        percent
                    }
                    ProgressView(value: min(max(fraction, 0), 1))
                }
            }
        } else {
            HStack(spacing: Space.sm) {
                ProgressView().controlSize(.small)
                Text(label).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}
