import SwiftUI

/// The whole text of a recording, with its audio.
struct RecordingDetail: View {
    let id: UUID
    let voice: VoiceNotesModel
    let player: RecordingPlayer
    let delete: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            // Gone for a moment while it closes after a delete.
            if let recording = voice.recordings.first(where: { $0.id == id }) { content(recording) }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        // Glass would let the list below show through the text.
        .presentationBackground(Color(.systemBackground))
    }

    private func content(_ recording: VoiceRecording) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                RecordingStatus(recording: recording, voice: voice)
                if let text = recording.text { Text(text).textSelection(.enabled) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .scrollEdgeEffectStyle(.hard, for: .bottom)
        .navigationTitle(recording.date.formatted(date: .abbreviated, time: .shortened))
        .navigationSubtitle([recording.length, recording.engine?.name].compactMap(\.self).joined(separator: " · "))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .bottomBar) {
                PlayButton(id: id, voice: voice, player: player).buttonStyle(.plain)
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) {
                RecordingActions(recording: recording, voice: voice) {
                    dismiss()
                    delete()
                }
            }
        }
    }
}
