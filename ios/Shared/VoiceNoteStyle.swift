import SwiftUI

/// The look of a voice note, the same in the app, on the Lock Screen and in the Dynamic Island.
extension Color {
    /// The icon's accent, a bit lighter to stand out on black.
    static let lavender = Color(red: 0.55, green: 0.58, blue: 1)
    static let violet = Color(red: 0.32, green: 0.31, blue: 0.86)
    static let night = Color(red: 0.08, green: 0.08, blue: 0.11)
    static let indigoNight = Color(red: 0.18, green: 0.18, blue: 0.4)
    /// Second-line text. `.secondary` comes out too dark on a sheet's material.
    static let whisper = Color.white.opacity(0.65)
    /// Darker than `.green`, for the white check to stand out.
    static let saveGreen = Color(red: 0.11, green: 0.6, blue: 0.3)
}

extension ShapeStyle where Self == LinearGradient {
    static var voiceNoteCard: LinearGradient {
        LinearGradient(colors: [.night, .indigoNight], startPoint: .bottomLeading, endPoint: .topTrailing)
    }
}

/// The app icon, as iOS shows it.
struct FlyderIcon: View {
    let size: Double

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        Image("Icon").resizable().frame(width: size, height: size).clipShape(shape)
            // Keeps its edge visible on black.
            .overlay { shape.strokeBorder(.white.opacity(0.16), lineWidth: size > 30 ? 1 : 0.5) }
            .accessibilityHidden(true)
    }
}

/// What came of a recording, always on one line: a long file name ends in "...".
struct ResultText: View {
    let result: VoiceNoteActivity.Result

    var body: some View {
        // A problem would rather shrink a bit than lose its last word.
        Text(result.text).lineLimit(1).minimumScaleFactor(result.kind == .problem ? 0.8 : 1)
    }
}

/// The face of the button that ends a recording and saves it. Not a red stop: beside the
/// discard button, that would look like losing it too.
struct SaveMark: View {
    let size: Double

    var body: some View {
        Image(systemName: "checkmark").font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color.saveGreen, in: Circle())
    }
}

extension VoiceNoteActivity.Result {
    var symbol: String {
        switch kind {
        case .saving: "ellipsis"
        case .saved: "checkmark"
        case .needsTap: "doc.text"
        case .discarded: "xmark"
        case .problem: "exclamationmark"
        }
    }

    var color: Color {
        switch kind {
        case .saved: .green
        case .saving, .needsTap: .lavender
        case .discarded: .white
        case .problem: .orange
        }
    }
}
