import SwiftUI

/// A circle in the tint color that fills clockwise from the top.
struct ProgressRing: View {
    /// 0...1
    let progress: Double
    private let width = 3.0

    var body: some View {
        ZStack {
            Circle().strokeBorder(.tint.opacity(0.2), lineWidth: width)
            Circle().inset(by: width / 2).trim(from: 0, to: progress).stroke(.tint, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}
