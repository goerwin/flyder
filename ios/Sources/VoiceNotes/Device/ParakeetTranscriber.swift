import AVFoundation
import CoreML
import FluidAudio

/// Parakeet Ultra: NVIDIA's multilingual model, trained further by Moondream.
struct ParakeetTranscriber: Transcriber {
    let models = [SpeechModel.parakeet]
    /// Where downloaded models are kept.
    let folder: URL

    private var modelFolder: URL { folder.appending(path: Repo.parakeetUltra.folderName) }

    func transcribe(_ audio: URL, in languages: [SpeechLanguage]) async throws -> [Transcript] {
        guard await modelState(.parakeet) == .ready else { throw SpeechModelMissing() }
        guard try AVAudioFile(forReading: audio).length > 0 else { return [] }
        // Only the processor: iOS keeps apps in the background off the GPU, and since iOS 27 off
        // the Neural Engine too. It's still many times faster than speech.
        let processor = MLModelConfiguration()
        processor.computeUnits = .cpuOnly
        // Loaded each time: a few hundred MB are a lot to hold on to in the background.
        let model = AsrManager(config: .default, models: try AsrModels.loadLocal(from: modelFolder, version: .ultra, configuration: processor))
        var state = TdtDecoderState.make()
        let heard = try await model.transcribe(audio, decoderState: &state)
        return [Transcript(text: heard.text, confidence: Double(heard.confidence))]
    }

    func modelState(_ model: SpeechModel) async -> SpeechModelState {
        AsrModels.modelsExist(at: modelFolder, version: .ultra) ? .ready : .missing
    }

    func downloadModel(_ model: SpeechModel, onProgress: @escaping @MainActor (Double) -> Void) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = folder
        try folder.setResourceValues(values)
        try await ModelHub.download(.parakeetUltra, to: folder) { progress in
            // The library keeps the second half for loading the model, which isn't done here.
            Task { @MainActor in onProgress(min(progress.fractionCompleted * 2, 1)) }
        }
    }

    func deleteModels() async { try? FileManager.default.removeItem(at: modelFolder) }
}
