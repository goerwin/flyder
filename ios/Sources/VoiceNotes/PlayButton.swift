import SwiftUI

/// Plays or stops a recording. The ring around it fills as it plays.
struct PlayButton: View {
    /// Apple recommends 44 or more for a finger, and a half-height sheet shows it a bit smaller.
    static let size = 46.0

    let id: UUID
    let voice: VoiceNotesModel
    let player: RecordingPlayer

    var body: some View {
        let isPlaying = player.playing == id
        Button { player.toggle(id, at: voice.audio(of: id)) } label: {
            Image(systemName: isPlaying ? "stop.fill" : "play.fill").font(.system(size: 17))
                .frame(width: Self.size, height: Self.size)
                .background { ring(isPlaying) }
                .foregroundStyle(.tint)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(isPlaying ? "Stop" : "Play")
    }

    private func ring(_ isPlaying: Bool) -> some View {
        ZStack {
            Circle().fill(.tint.opacity(0.12))
            if isPlaying {
                Circle().strokeBorder(.tint.opacity(0.2), lineWidth: 3)
                TimelineView(.animation) { _ in
                    Circle().inset(by: 1.5).trim(from: 0, to: player.progress).stroke(.tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
        }
    }
}
