import SwiftUI

/// What can be done with a recording, in the list and with its text open.
struct RecordingActions: View {
    let recording: VoiceRecording
    let voice: VoiceNotesModel
    let delete: () -> Void
    @State private var isChoosingNote = false

    var body: some View {
        Menu {
            ShareLink("Share Audio", item: voice.audio(of: recording.id))
            if let text = recording.text {
                Button("Copy Text", systemImage: "doc.on.doc") { UIPasteboard.general.string = text }
            }
            if voice.engine.takesLanguage {
                Menu("Transcribe Again", systemImage: "arrow.clockwise") {
                    Button("Pick Language Automatically") { Task { await voice.transcribeAgain(recording.id) } }
                    ForEach(SpeechLanguage.allCases, id: \.self) { language in
                        Button("In \(language.name)") { Task { await voice.transcribeAgain(recording.id, in: language) } }
                    }
                }
            } else {
                Button("Transcribe Again", systemImage: "arrow.clockwise") { Task { await voice.transcribeAgain(recording.id) } }
            }
            if canAdd {
                Button("Add to Note", systemImage: "text.badge.plus") {
                    if voice.defaultNote == nil { isChoosingNote = true } else { Task { await voice.addToNote(recording.id) } }
                }
            }
            Button("Delete", systemImage: "trash", role: .destructive, action: delete)
        } label: {
            Image(systemName: "ellipsis").frame(width: PlayButton.size, height: PlayButton.size).contentShape(Rectangle())
        }
        .accessibilityLabel("Recording Actions")
        .sheet(isPresented: $isChoosingNote) { NotePrompt(voice: voice) { isChoosingNote = false } }
    }

    private var canAdd: Bool {
        if case .saved = recording.status { return false }
        return recording.text != nil
    }
}

/// Why a recording isn't in the note, or that it's being transcribed again.
struct RecordingStatus: View {
    let recording: VoiceRecording
    let voice: VoiceNotesModel

    var body: some View {
        if voice.busy.contains(recording.id) {
            Text("Transcribing...").font(.footnote).foregroundStyle(Color.quiet)
        } else if let problem = recording.problem {
            // A label in a list leaves a wide gap after its icon.
            HStack(spacing: 4) {
                Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
                Text(problem)
            }
            .font(.footnote).foregroundStyle(Color.caution)
        }
    }
}
