import FluidAudio
import Foundation

extension ModelHub {
    /// Downloads a model from Hugging Face, and keeps it out of the iPhone's backup.
    static func fetch(_ repo: Repo, variant: String? = nil, to folder: URL, onProgress: @escaping @MainActor (Double) -> Void) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = folder
        try folder.setResourceValues(values)
        try await download(repo, to: folder, variant: variant) { progress in
            // The library keeps the second half for loading the model, which isn't done here.
            Task { @MainActor in onProgress(min(progress.fractionCompleted * 2, 1)) }
        }
    }
}
