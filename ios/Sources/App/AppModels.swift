import FlyderCore
import UIKit

/// The app's models, wired to the device. They live as long as the app's process, not its
/// window: a voice note from Control Center runs with no window at all.
@MainActor
final class AppModels {
    let folder: FolderModel
    let voice: VoiceNotesModel

    init(_ launch: LaunchOptions) {
        let history = HistoryWriter(store: launch.history)
        history.pruneSoon()
        let folder = FolderModel(
            bookmarks: SecurityScopedBookmarks(),
            memory: AppStateStore(url: launch.stateURL),
            connect: { CoordinatedFolder(url: $0) },
            history: history
        )
        self.folder = folder
        let opening = Task {
            guard let test = launch.testFolder else { return await folder.launch() }
            await folder.choose(test)
            if let note = launch.testNote { try? await folder.setVoiceNote(test.appending(path: note)) }
        }
        var recorder: VoiceRecorder = MicrophoneRecorder()
        var apple: Transcriber = AppleTranscriber()
        let speechModels = URL.applicationSupportDirectory.appending(path: "SpeechModels")
        var parakeet: Transcriber = ParakeetTranscriber(folder: speechModels)
        var cohere: Transcriber = CohereTranscriber(folder: speechModels)
        #if DEBUG
        if let speech = launch.testSpeech {
            recorder = ScriptedRecorder()
            apple = ScriptedTranscriber(speech)
            parakeet = ScriptedTranscriber("Parakeet: \(speech)", models: [.parakeet], state: .missing)
            cohere = ScriptedTranscriber("Cohere: \(speech)", models: [.cohere], state: .missing)
        }
        #endif
        let voice = VoiceNotesModel(
            notebook: folder, recorder: recorder,
            transcriber: { [apple, parakeet, cohere] engine in
                switch engine {
                case .apple: apple
                case .parakeet: parakeet
                case .cohere: cohere
                }
            },
            settings: launch.settings, store: launch.recordings, indicator: RecordingActivity(),
            folderReady: { await opening.value },
            stayAwake: { onTimeUp in
                var task = UIBackgroundTaskIdentifier.invalid
                func end() {
                    UIApplication.shared.endBackgroundTask(task)
                    task = .invalid
                }
                task = UIApplication.shared.beginBackgroundTask(withName: "Save voice note") {
                    // Ended in time, iOS pauses the app. Otherwise it kills it.
                    Task {
                        await onTimeUp()
                        end()
                    }
                }
                return end
            }
        )
        self.voice = voice
        SaveVoiceNoteIntent.save = { await voice.stop() }
        DiscardVoiceNoteIntent.discard = { await voice.discard() }
        ToggleVoiceNoteIntent.toggle = {
            await voice.toggle()
            switch voice.notice {
            case .microphoneOff, .couldNotRecord: throw VoiceNoteFailure(voice.notice?.summary ?? "")
            default: break
            }
        }
    }
}

/// Shown by Siri and Shortcuts.
private struct VoiceNoteFailure: Error, CustomLocalizedStringResourceConvertible {
    let localizedStringResource: LocalizedStringResource

    init(_ message: String) { localizedStringResource = "\(message)" }
}

extension FolderModel: Notebook {}
