import AVFoundation
import Speech

/// Apple's on-device transcriber. Several languages listen to the same audio at once.
struct AppleTranscriber: Transcriber {
    let models = SpeechLanguage.allCases.map(SpeechModel.language)

    private static func module(_ language: SpeechLanguage) -> SpeechTranscriber {
        SpeechTranscriber(
            locale: Locale(identifier: language.rawValue), transcriptionOptions: [],
            reportingOptions: [], attributeOptions: [.transcriptionConfidence]
        )
    }

    func transcribe(_ audio: URL, in languages: [SpeechLanguage]) async throws -> [Transcript] {
        for language in languages where await modelState(.language(language)) != .ready { throw SpeechModelMissing() }
        let file = try AVAudioFile(forReading: audio)
        guard file.length > 0 else { return [] }
        let modules = languages.map { Self.module($0) }
        let results = modules.map { module in Task { try await Self.collect(module) } }
        let analyzer = SpeechAnalyzer(modules: modules)
        do {
            if let end = try await analyzer.analyzeSequence(from: file) {
                try await analyzer.finalizeAndFinish(through: end)
            } else {
                await analyzer.cancelAndFinishNow()
            }
        } catch {
            results.forEach { $0.cancel() }
            throw error
        }
        var transcripts: [Transcript] = []
        for result in results { transcripts.append(try await result.value) }
        return transcripts
    }

    /// Its confidence is the average by letter.
    private static func collect(_ module: SpeechTranscriber) async throws -> Transcript {
        var text = "", sureness = 0.0, letters = 0.0
        for try await result in module.results.map(\.text) {
            text += String(result.characters)
            for run in result.runs {
                guard let confidence = run.transcriptionConfidence else { continue }
                let count = Double(result[run.range].characters.count)
                sureness += confidence * count
                letters += count
            }
        }
        return Transcript(text: text, confidence: letters > 0 ? sureness / letters : 0)
    }

    func modelState(_ model: SpeechModel) async -> SpeechModelState {
        guard SpeechTranscriber.isAvailable, case .language(let language) = model else { return .unsupported }
        return switch await AssetInventory.status(forModules: [Self.module(language)]) {
        case .installed: .ready
        case .unsupported: .unsupported
        case .downloading, .supported: .missing
        @unknown default: .missing
        }
    }

    func downloadModel(_ model: SpeechModel, onProgress: @escaping @MainActor (Double) -> Void) async throws {
        guard case .language(let language) = model, let request = try await AssetInventory.assetInstallationRequest(supporting: [Self.module(language)]) else { return }
        let observation = request.progress.observe(\.fractionCompleted) { progress, _ in
            let fraction = progress.fractionCompleted
            Task { @MainActor in onProgress(fraction) }
        }
        defer { observation.invalidate() }
        try await request.downloadAndInstall()
    }

    /// iOS looks after its own models.
    func deleteModels() async {}
}
