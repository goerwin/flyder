import AVFoundation
import FluidAudio

/// Cohere Transcribe 2 Nano. It hears which of its 14 languages is spoken, or is told.
struct CohereTranscriber: Transcriber {
    let models = [SpeechModel.cohere]
    /// Where downloaded models are kept.
    let folder: URL

    /// Only there once everything is downloaded.
    private var modelFolder: URL { folder.appending(path: "cohere-transcribe-2.0-nano") }
    /// A download that stops halfway goes on from here.
    private var unfinished: URL { folder.appending(path: "cohere-unfinished") }

    func transcribe(_ audio: URL, in languages: [SpeechLanguage]) async throws -> [Transcript] {
        guard await modelState(.cohere) == .ready else { throw SpeechModelMissing() }
        guard try AVAudioFile(forReading: audio).length > 0 else { return [] }
        var samples = try AudioConverter().resampleAudioFile(audio)
        // Up to this long it's never cut into pieces (see below). The added silence is skipped.
        let uncut = CohereAsrConfig.maxSamples
        if samples.count <= uncut { samples += [Float](repeating: 0, count: uncut + 1 - samples.count) }
        // Loaded each time, like Parakeet, and only on the processor for the same reason.
        let model = try await CoherePipeline.loadModels(
            encoderDir: modelFolder, decoderDir: modelFolder, vocabDir: modelFolder,
            model: .transcribe2Nano, computeUnits: .cpuOnly, wordTimestamps: false
        )
        // It hears one language per piece and leaves out the others, so the pieces are short. They
        // are cut at pauses, and doing three at a time takes about half as long.
        let heard = try await CoherePipeline().transcribeLong(
            audio: samples, models: model, language: languages.count == 1 ? languages[0].cohere : nil,
            chunking: .pauseAligned(maxSeconds: 12, searchSeconds: 6), skipSilentWindows: true, maxConcurrency: 3
        )
        return [Transcript(text: heard.text, confidence: 1)]
    }

    func modelState(_ model: SpeechModel) async -> SpeechModelState {
        FileManager.default.fileExists(atPath: modelFolder.path) ? .ready : .missing
    }

    func downloadModel(_ model: SpeechModel, onProgress: @escaping @MainActor (Double) -> Void) async throws {
        let repo = Repo.cohereTranscribe2NanoCoreml
        // "base" leaves out the times of each word.
        try await ModelHub.fetch(repo, variant: "base", to: unfinished, onProgress: onProgress)
        try FileManager.default.moveItem(at: unfinished.appending(path: repo.folderName), to: modelFolder)
        try? FileManager.default.removeItem(at: unfinished)
    }

    func deleteModels() async {
        for folder in [modelFolder, unfinished] { try? FileManager.default.removeItem(at: folder) }
    }
}

private extension SpeechLanguage {
    var cohere: CohereAsrConfig.Language {
        switch self {
        case .english: .english
        case .spanish: .spanish
        }
    }
}
