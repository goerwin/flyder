import SwiftUI

/// What came of a recording, over the bottom buttons for a few seconds. Looks like the one
/// on the Lock Screen.
struct NoticeBar: View {
    enum Action: Hashable {
        case undo(UUID), open(String), recordings, settings

        var title: String {
            switch self {
            case .undo: "Undo"
            case .open: "Open"
            case .recordings: "Recordings"
            case .settings: "Settings"
            }
        }
    }

    let result: VoiceNoteActivity.Result
    let actions: [Action]
    let perform: (Action) -> Void

    var body: some View {
        HStack(spacing: 12) {
            FlyderIcon(size: 44)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text("Voice Note").font(.subheadline.weight(.semibold)).fixedSize()
                    Image(systemName: result.symbol).font(.footnote.weight(.bold)).foregroundStyle(result.color).accessibilityHidden(true)
                }
                ResultText(result: result).font(.footnote).foregroundStyle(Color.whisper)
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                ForEach(actions, id: \.self) { action in
                    Button { perform(action) } label: {
                        Text(action.title).font(.subheadline.weight(.semibold)).fixedSize()
                            .padding(.horizontal, 14).frame(height: 44).background(.white.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .foregroundStyle(.white)
        .background(.voiceNoteCard, in: RoundedRectangle(cornerRadius: 34, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 12, y: 4)
        .environment(\.colorScheme, .dark)
        // Larger wouldn't fit beside the buttons.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}
