#if DEBUG
import AVFoundation

/// Stands in for the microphone in tests: records a second of silence and "hears" a text.
@MainActor
final class ScriptedRecorder: VoiceRecorder {
    var permission = MicrophonePermission.allowed
    var failure: Error?
    private let text: String
    private var onEvent: ((RecorderEvent) -> Void)?

    init(hears text: String = "") { self.text = text }

    func requestPermission() async -> Bool { permission == .allowed }

    func start(writingTo file: URL, onEvent: @escaping @MainActor (RecorderEvent) -> Void) async throws {
        if let failure { throw failure }
        try Self.writeSilence(to: file)
        self.onEvent = onEvent
        Task {
            for level in [0.1, 0.35, 0.2, 0.6, 0.9, 0.5, 0.75, 1, 0.4, 0.55, 0.2] as [Float] { send(.level(level)) }
            send(.heard(text))
        }
    }

    func stop() async { onEvent = nil }

    func send(_ event: RecorderEvent) { onEvent?(event) }

    private static func writeSilence(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1]
        let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000)!
        silence.frameLength = 16_000
        let file = try AVAudioFile(forWriting: url, settings: settings)
        try file.write(from: silence)
        file.close()
    }
}

/// Understands `text` in Spanish, and badly in English. As another engine, `text` as it is.
final class ScriptedTranscriber: Transcriber, @unchecked Sendable {
    var text: String
    var failure: Error?
    let models: [SpeechModel]
    var states: [SpeechModel: SpeechModelState]

    init(_ text: String = "", models: [SpeechModel] = SpeechLanguage.allCases.map(SpeechModel.language), state: SpeechModelState = .ready) {
        self.text = text
        self.models = models
        states = Dictionary(uniqueKeysWithValues: models.map { ($0, state) })
    }

    func transcribe(_ audio: URL, in languages: [SpeechLanguage]) async throws -> [Transcript] {
        for model in models where states[model] != .ready { throw SpeechModelMissing() }
        if let failure { throw failure }
        guard models != [.parakeet] else { return [Transcript(text: text, confidence: 1)] }
        let isBlank = text.allSatisfy(\.isWhitespace)
        return languages.map {
            Transcript(text: $0 == .spanish || isBlank ? text : "English: \(text)", confidence: $0 == .spanish ? 0.9 : 0.3)
        }
    }

    func modelState(_ model: SpeechModel) async -> SpeechModelState { states[model] ?? .unsupported }

    func downloadModel(_ model: SpeechModel, onProgress: @escaping @MainActor (Double) -> Void) async throws {
        if let failure { throw failure }
        states[model] = .ready
    }

    func deleteModels() async { models.forEach { states[$0] = .missing } }
}
#endif
