import AVFoundation
import Speech

/// Apple's on-device transcriber. Several languages listen to the same audio at once.
struct AppleTranscriber: Transcriber {
    let models = SpeechLanguage.allCases.map(SpeechModel.language)

    static func module(_ language: SpeechLanguage, live: Bool = false) -> SpeechTranscriber {
        SpeechTranscriber(
            locale: Locale(identifier: language.rawValue), transcriptionOptions: [],
            reportingOptions: live ? [.volatileResults] : [], attributeOptions: [.transcriptionConfidence]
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

    private static func collect(_ module: SpeechTranscriber) async throws -> Transcript {
        var heard = HeardText()
        for try await result in module.results { heard.add(result.text, isFinal: true) }
        return Transcript(text: heard.text, confidence: heard.confidence)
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

/// The text of one language's transcriber as results come in, and how sure it is of it.
struct HeardText {
    private struct Part {
        var text = ""
        var sureness = 0.0
        var letters = 0.0
    }

    private var settled = Part()
    /// The last words, that may still change.
    private var unsettled = Part()

    var text: String { settled.text + unsettled.text }
    /// 0...1, by letter.
    var confidence: Double {
        let letters = settled.letters + unsettled.letters
        return letters > 0 ? (settled.sureness + unsettled.sureness) / letters : 0
    }

    mutating func add(_ result: AttributedString, isFinal: Bool) {
        var part = isFinal ? settled : Part()
        part.text += String(result.characters)
        for run in result.runs {
            guard let confidence = run.transcriptionConfidence else { continue }
            let count = Double(result[run.range].characters.count)
            part.sureness += confidence * count
            part.letters += count
        }
        unsettled = isFinal ? Part() : part
        if isFinal { settled = part }
    }
}
