import SwiftUI

/// What people set up once: where voice notes go, and what they need to work.
struct SettingsView: View {
    let voice: VoiceNotesModel
    let close: () -> Void
    @State private var isChoosingNote = false
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Default Note") {
                        Button(voice.defaultNote?.lastPathComponent ?? "Choose") { isChoosingNote = true }.lineLimit(1)
                    }
                } header: {
                    Text("Voice Notes")
                } footer: {
                    Text("Every voice note goes at the top of this file. The audio stays on this iPhone for \(VoiceNotesModel.daysKept) days, under Recordings.")
                }
                Section {
                    LabeledContent("Microphone") { microphone }
                }
                Section {
                    ForEach(SpeechEngine.allCases, id: \.self) { EngineRow(engine: $0, voice: voice) }
                    if voice.engine == .apple, voice.speech[.parakeet] == .ready {
                        Button("Delete Parakeet's Download", role: .destructive) { Task { await voice.deleteModels(of: .parakeet) } }
                    }
                } header: {
                    Text("Speech to Text")
                } footer: {
                    Text("Your voice never leaves this iPhone. The words you see while you talk are always Apple's; the ones saved in your note come from your choice here. Apple's steps in until Parakeet is downloaded, or if it fails.\n\nParakeet by NVIDIA and Moondream, CC BY 4.0.")
                }
                Section {
                    ForEach(SpeechLanguage.allCases, id: \.self) { language in
                        LabeledContent(language.name) { state(of: language) }
                    }
                } header: {
                    Text("Apple's Languages")
                } footer: {
                    Text("Flyder tells by itself which one you speak, also offline once they're downloaded.")
                }
                Section {} footer: {
                    Text("To start a voice note without opening Flyder, add the Voice Note button to Control Center or choose it for the Action button.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } }
            .sheet(isPresented: $isChoosingNote) { NotePrompt(voice: voice) { isChoosingNote = false } }
        }
        .task(id: scenePhase) { await voice.checkSpeech() }
    }

    @ViewBuilder private var microphone: some View {
        switch voice.microphone {
        case .allowed: Text("Allowed")
        case .notAsked: Button("Allow") { Task { await voice.requestMicrophone() } }
        case .off: Button("Turn On in Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
        }
    }

    @ViewBuilder private func state(of language: SpeechLanguage) -> some View {
        switch voice.speech[.language(language)] ?? .checking {
        case .checking: Text("Checking...")
        case .ready: Text("Ready")
        case .missing: Button("Download") { Task { await voice.downloadSpeech() } }
        case .downloading(let fraction): Text("Downloading \(fraction.formatted(.percent.precision(.fractionLength(0))))").monospacedDigit()
        case .failed: Button("Download Failed. Try Again") { Task { await voice.downloadSpeech() } }
        case .unsupported: Text("Not available on this iPhone")
        }
    }
}

/// An engine to choose: what it's good for, and how its download is going.
private struct EngineRow: View {
    let engine: SpeechEngine
    let voice: VoiceNotesModel

    var body: some View {
        // Tapping the chosen one again retries a failed download.
        Button { Task { await voice.choose(engine) } } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(engine.name).foregroundStyle(Color.primary)
                    Text(detail).font(.footnote).foregroundStyle(Color.secondary).monospacedDigit()
                }
                Spacer()
                Image(systemName: "checkmark").fontWeight(.semibold).opacity(isChosen ? 1 : 0)
            }
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var isChosen: Bool { voice.engine == engine }

    private var detail: String {
        guard engine == .parakeet else { return "Built in. English or Spanish, one per note." }
        return switch voice.speech[.parakeet] {
        case .downloading(let fraction): "Downloading \(fraction.formatted(.percent.precision(.fractionLength(0)))). Keep Flyder open."
        case .failed: "The download stopped. Tap to go on."
        case .ready: "Fewer mistakes, mixes languages. Downloaded."
        default: "Fewer mistakes, mixes languages. 630 MB."
        }
    }
}
