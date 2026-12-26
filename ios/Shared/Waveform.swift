import SwiftUI

/// Sound levels (0...1) as bars, newest last.
struct Waveform: View {
    let levels: [Float]
    let height: Double
    /// The width of a bar, and of the space between two.
    var bar = 3.0

    var body: some View {
        HStack(spacing: bar) {
            ForEach(levels.indices, id: \.self) { index in
                Capsule().frame(width: bar, height: bar + (height - bar) * Double(levels[index]))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
