import SwiftUI

/// The recording being made: time, where it goes, the words as they are heard, and the save
/// button in thumb reach.
struct RecordingSheet: View {
    static let height = 340.0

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
            VStack(alignment: .leading, spacing: 4) {
                // Rough on purpose: the saved text comes from listening to it all again.
                Text("Preview").font(.footnote.weight(.semibold)).foregroundStyle(Color.lavender)
                    .opacity(isPlaceholder ? 0 : 1)
                    .accessibilityHidden(isPlaceholder)
                ScrollView {
                    Text(text).font(.title3).foregroundStyle(Color.whisper)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                // From the top, then following the last words once they don't fit.
                .defaultScrollAnchor(.bottom)
                .defaultScrollAnchor(.top, for: .alignment)
            }
            controls
        }
        .padding(.horizontal, 22)
        .padding(.top, 26)
        .padding(.bottom, 14)
        .voiceNoteSheet()
        .confirmationDialog("Discard this recording?", isPresented: $isConfirmingCancel, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { Task { await voice.cancel() } }
            Button("Keep Recording", role: .cancel) {}
        }
    }

    private var isPlaceholder: Bool { voice.live?.text.isEmpty ?? true }

    private var text: String {
        guard isPlaceholder else { return voice.live?.text ?? "" }
        // The words shown here are always Apple's.
        let isMissingSpeech = SpeechLanguage.allCases.contains { voice.speech[.language($0)] ?? .ready != .ready }
        return isMissingSpeech ? "Speech isn't ready yet. Your voice is being recorded, and the text comes later." : "Listening..."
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
                Waveform(levels: voice.live?.levels ?? VoiceNoteActivity.silence, height: 32)
                    .foregroundStyle(Color.lavender)
                    .animation(.linear(duration: 0.1), value: voice.live?.levels)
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
