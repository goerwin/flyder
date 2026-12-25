import SwiftUI

/// The voice notes of the last 30 days: read, play, share, transcribe again, delete.
struct RecordingsView: View {
    let voice: VoiceNotesModel
    let close: () -> Void
    @State private var player = RecordingPlayer()
    @State private var opened: VoiceRecording?
    @State private var isChoosingNote = false

    private var recordings: [VoiceRecording] { voice.recordings.filter { $0.id != voice.live?.id } }

    var body: some View {
        NavigationStack {
            List(recordings) { recording in
                row(recording)
                    .solidRows()
                    .swipeActions { Button("Delete", role: .destructive) { delete(recording) } }
            }
            .overlay {
                if recordings.isEmpty {
                    ContentUnavailableView("No Recordings", systemImage: "waveform", description: Text("Voice notes stay here for \(VoiceNotesModel.daysKept) days.").foregroundStyle(Color.quiet))
                }
            }
            .solidSheet()
            .navigationTitle("Recordings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
                ToolbarItem(placement: .bottomBar) {
                    Button { isChoosingNote = true } label: {
                        // The bar doesn't shorten a long file name by itself.
                        Text(voice.defaultNote.map { "Saved to \($0.lastPathComponent)" } ?? "Choose Default Note").lineLimit(1).frame(maxWidth: 280).fixedSize()
                    }
                }
            }
            .sheet(isPresented: $isChoosingNote) { NotePrompt(voice: voice) { isChoosingNote = false } }
        }
        .sheet(item: $opened) { recording in
            RecordingDetail(id: recording.id, voice: voice, player: player) { delete(recording) }
        }
        .onDisappear { player.stop() }
    }

    private func row(_ recording: VoiceRecording) -> some View {
        HStack(alignment: .top, spacing: 12) {
            PlayButton(id: recording.id, voice: voice, player: player)
            Button { opened = recording } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(recording.date.formatted(date: .abbreviated, time: .shortened)) · \(recording.length)").font(.footnote).foregroundStyle(Color.quiet)
                    if let text = recording.text { Text(text).lineLimit(4).foregroundStyle(Color.primary) }
                    RecordingStatus(recording: recording, voice: voice)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: PlayButton.size, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityHint("Shows the whole text")
            RecordingActions(recording: recording, voice: voice) { delete(recording) }
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 4)
    }

    private func delete(_ recording: VoiceRecording) {
        if player.playing == recording.id { player.stop() }
        voice.delete(recording.id)
    }
}
