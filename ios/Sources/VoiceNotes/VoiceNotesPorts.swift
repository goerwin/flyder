import Foundation

enum MicrophonePermission { case notAsked, off, allowed }

enum RecorderEvent: Sendable {
    /// How loud it is now, 0...1.
    case level(Float)
    /// Everything heard so far, to show while recording. The saved text comes from the `Transcriber`.
    case heard(String)
    /// iOS took the microphone away (a phone call).
    case interrupted
}

/// The microphone (port).
@MainActor
protocol VoiceRecorder: AnyObject {
    var permission: MicrophonePermission { get }
    func requestPermission() async -> Bool
    /// The file must be readable even if the app is killed while recording.
    func start(writingTo file: URL, onEvent: @escaping @MainActor (RecorderEvent) -> Void) async throws
    func stop() async
}

enum SpeechModelState: Equatable, Sendable {
    case checking, ready, missing, unsupported
    case downloading(Double)
    case failed(String)
}

/// A `SpeechEngine`: speech to text on the device, and the models it needs (port).
protocol Transcriber: Sendable {
    /// All it needs downloaded.
    var models: [SpeechModel] { get }
    /// What it may have heard, to pick the surest. Throws `SpeechModelMissing` if a model isn't there yet.
    func transcribe(_ audio: URL, in languages: [SpeechLanguage]) async throws -> [Transcript]
    func modelState(_ model: SpeechModel) async -> SpeechModelState
    func downloadModel(_ model: SpeechModel, onProgress: @escaping @MainActor (Double) -> Void) async throws
    func deleteModels() async
}

struct SpeechModelMissing: Error {}

/// Where recordings are kept (port).
protocol RecordingStore {
    func load() -> [VoiceRecording]
    func save(_ recordings: [VoiceRecording])
    func audio(of id: UUID) -> URL
    func duration(of id: UUID) -> TimeInterval
    func deleteAudio(of id: UUID)
}

/// Shows the recording outside the app: Lock Screen and Dynamic Island (port).
@MainActor
protocol RecordingIndicator: AnyObject {
    /// iOS only lets the app record in the background while this shows.
    func start(at date: Date) throws
    /// The latest levels, many times a second.
    func hearing(_ levels: [Float])
    func saving()
    /// It can't go on until the app opens.
    func waiting(_ result: VoiceNoteActivity.Result) async
    /// - Parameter result: what happened, for when the app isn't on screen. Nil for nothing to tell.
    func end(result: VoiceNoteActivity.Result?)
}

/// The notes a voice note can go to (port).
@MainActor
protocol Notebook: AnyObject {
    /// The default note. Nil when there's none yet, or it's gone.
    var voiceNote: URL? { get }
    /// Throws when it's not a text file, or can't be read.
    func setVoiceNote(_ note: URL) async throws
    /// Changes a note's text. When `change` returns nil the note stays as it is, and the result is false.
    func edit(_ note: URL, _ change: (String) -> String?) async throws -> Bool
    /// Looks again at which files exist.
    func refresh() async
}
