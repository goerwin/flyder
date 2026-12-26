import SwiftUI

/// The recording being made: time, where it goes, how loud it is, and the save button in
/// thumb reach.
struct RecordingSheet: View {
    static let height = 252.0

    let voice: VoiceNotesModel
    @State private var isConfirmingCancel = false

    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: 12) {
                FlyderIcon(size: 44)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Voice Note").font(.headline).fixedSize()
                    Text(voice.live?.startedAt ?? .now, style: .timer).font(.subheadline).monospacedDigit().foregroundStyle(Color.whisper)
                        .accessibilityLabel("Recording time")
                }
                Spacer()
                if let note = voice.defaultNote {
                    Text("To \(note.lastPathComponent)").font(.subheadline).foregroundStyle(Color.whisper).lineLimit(1)
                }
            }
            Waveform(levels: voice.live?.levels ?? VoiceNoteActivity.silence, height: 72, bar: 6)
                .foregroundStyle(Color.lavender)
                .animation(.linear(duration: 0.1), value: voice.live?.levels)
            controls
        }
        .padding(.horizontal, 22)
        // The space for the home indicator is enough at the bottom.
        .padding(.top, 26)
        .voiceNoteSheet()
        .confirmationDialog("Discard this recording?", isPresented: $isConfirmingCancel, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { Task { await voice.cancel() } }
            Button("Keep Recording", role: .cancel) {}
        }
    }

    private var controls: some View {
        ZStack {
            HStack {
                Button("Cancel") {
                    if voice.isBrief { Task { await voice.cancel() } } else { isConfirmingCancel = true }
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.whisper)
                .frame(minHeight: 44)
                Spacer()
            }
            Button { Task { await voice.stop() } } label: {
                SaveMark(size: 70)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Save")
        }
    }
}

extension View {
    /// The Lock Screen card's look, light or dark mode alike.
    func voiceNoteSheet() -> some View {
        background { Rectangle().fill(.voiceNoteCard).ignoresSafeArea() }.environment(\.colorScheme, .dark)
    }
}
