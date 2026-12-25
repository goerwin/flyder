import SwiftUI

/// Sound levels (0...1) as bars, newest last.
struct Waveform: View {
    let levels: [Float]
    let height: Double

    var body: some View {
        HStack(spacing: 3) {
            ForEach(levels.indices, id: \.self) { index in
                Capsule().frame(width: 3, height: 4 + (height - 4) * Double(levels[index]))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
