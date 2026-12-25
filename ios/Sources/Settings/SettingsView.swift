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
                Group {
                    Section {
                        LabeledContent("Default Note") {
                            Button(voice.defaultNote?.lastPathComponent ?? "Choose") { isChoosingNote = true }.lineLimit(1)
                        }
                    } header: {
                        Text("Voice Notes").foregroundStyle(Color.quiet)
                    } footer: {
                        Text("Every voice note goes at the top of this file. The audio stays on this iPhone for \(VoiceNotesModel.daysKept) days, under Recordings.").foregroundStyle(Color.quiet)
                    }
                    Section {
                        LabeledContent("Microphone") { microphone }
                    }
                    Section {
                        ForEach(SpeechEngine.allCases, id: \.self) { EngineRow(engine: $0, voice: voice) }
                    } header: {
                        Text("Speech to Text").foregroundStyle(Color.quiet)
                    } footer: {
                        Text("Your voice never leaves this iPhone. The words you see while you talk are always Apple's; the ones saved in your note come from your choice here. Apple's steps in until Parakeet is downloaded, or if it fails.\n\nParakeet by NVIDIA and Moondream, CC BY 4.0.").foregroundStyle(Color.quiet)
                    }
                    Section {
                        Picker("Finish Notes Up To", selection: Bindable(voice).backgroundMinutes) {
                            ForEach(VoiceNotesModel.backgroundMinutesChoices, id: \.self) { Text("\($0) Minutes") }
                        }
                        .tint(.accentColor)
                    } header: {
                        Text("With Flyder Closed").foregroundStyle(Color.quiet)
                    } footer: {
                        Text("iOS gives a closed app about 30 seconds to turn a voice note into text. Longer notes save the audio, and get their text when you open Flyder. At 20 minutes the time may run out, and then the note waits for you too.").foregroundStyle(Color.quiet)
                    }
                    Section {
                        ForEach(SpeechLanguage.allCases, id: \.self) { language in
                            LabeledContent(language.name) { state(of: language) }
                        }
                    } header: {
                        Text("Apple's Languages").foregroundStyle(Color.quiet)
                    } footer: {
                        Text("Flyder tells by itself which one you speak, also offline once they're downloaded.").foregroundStyle(Color.quiet)
                    }
                    Section {} footer: {
                        Text("To start a voice note without opening Flyder, add the Voice Note button to Control Center or choose it for the Action button.").foregroundStyle(Color.quiet)
                    }
                }
                .solidRows()
            }
            .solidSheet()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) } }
            .sheet(isPresented: $isChoosingNote) { NotePrompt(voice: voice) { isChoosingNote = false } }
        }
        .task(id: scenePhase) { await voice.checkSpeech() }
    }

    @ViewBuilder private var microphone: some View {
        switch voice.microphone {
        case .allowed: Text("Allowed").foregroundStyle(Color.quiet)
        case .notAsked: Button("Allow") { Task { await voice.requestMicrophone() } }
        case .off: Button("Turn On in Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
        }
    }

    @ViewBuilder private func state(of language: SpeechLanguage) -> some View {
        switch voice.speech[.language(language)] ?? .checking {
        case .checking: Text("Checking...").foregroundStyle(Color.quiet)
        case .ready: Text("Ready").foregroundStyle(Color.quiet)
        case .missing: Button("Download") { Task { await voice.downloadSpeech() } }
        case .downloading(let fraction): Text("Downloading \(fraction.formatted(.percent.precision(.fractionLength(0))))").monospacedDigit().foregroundStyle(Color.quiet)
        case .failed: Button("Download Failed. Try Again") { Task { await voice.downloadSpeech() } }
        case .unsupported: Text("Not available on this iPhone").foregroundStyle(Color.quiet)
        }
    }
}

/// An engine to choose: what it's good for, and its download.
private struct EngineRow: View {
    let engine: SpeechEngine
    let voice: VoiceNotesModel
    @State private var isDeleting = false

    /// Wide enough for a finger. The icons in it are smaller, and end where the row's text does.
    private static let slot = 44.0
    private static let icon = 22.0

    var body: some View {
        HStack(spacing: 0) {
            // Only its own button downloads: a tap on the row shouldn't start hundreds of MB.
            if state == .ready {
                Button { Task { await voice.choose(engine) } } label: { label }.buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
            } else {
                label.accessibilityElement(children: .combine)
            }
            if engine != .apple {
                download.buttonStyle(.borderless)
                    .padding(.vertical, -Self.slot / 4)
                    .padding(.trailing, -(Self.slot - Self.icon) / 2)
            }
        }
    }

    private var label: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint).opacity(isChosen ? 1 : 0).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(engine.name).foregroundStyle(Color.primary)
                Text(detail).font(.footnote).foregroundStyle(Color.quiet).monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private var download: some View {
        switch state {
        case .ready:
            Button { isDeleting = true } label: { icon("trash", size: 18) }
                .foregroundStyle(Color.negative)
                .accessibilityLabel("Delete \(engine.name)")
                .confirmationDialog("Delete \(engine.name)?", isPresented: $isDeleting, titleVisibility: .visible) {
                    Button("Delete Download", role: .destructive) { Task { await voice.deleteModels(of: engine) } }
                } message: {
                    Text("Voice notes will use Apple's. You can download it again.")
                }
        case .downloading(let fraction):
            ProgressRing(progress: fraction).frame(width: Self.icon, height: Self.icon)
                .frame(width: Self.slot, height: Self.slot)
                .accessibilityHidden(true)
        case .missing, .failed:
            Button { Task { await voice.choose(engine) } } label: { icon("arrow.down.circle", size: Self.icon) }
                .foregroundStyle(.tint)
                .accessibilityLabel("Download \(engine.name)")
        case .checking, .unsupported:
            Color.clear.frame(width: Self.slot, height: Self.slot)
        }
    }

    private func icon(_ name: String, size: Double) -> some View {
        Image(systemName: name).font(.system(size: size)).frame(width: Self.slot, height: Self.slot).contentShape(Rectangle())
    }

    private var isChosen: Bool { voice.engineInUse == engine }

    /// Apple's languages have their own section.
    private var state: SpeechModelState { engine == .apple ? .ready : voice.speech[.parakeet] ?? .checking }

    private var detail: String {
        guard engine == .parakeet else { return "Built in. English or Spanish, one per note." }
        return switch state {
        case .downloading(let fraction): "Downloading \(fraction.formatted(.percent.precision(.fractionLength(0)))). Keep Flyder open."
        case .failed: "The download stopped. Try again."
        case .ready: "Fewer mistakes, mixes languages."
        default: "Fewer mistakes, mixes languages. 630 MB."
        }
    }
}
