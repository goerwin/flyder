import FlyderCore
import Foundation
import Observation

/// A file being edited. Edits are saved a moment after typing stops, or right away with
/// `flush()`. The file keeps its line endings and BOM.
@MainActor
@Observable
final class DocumentSession {
    enum Status: Equatable {
        case saved
        /// Changed since the last save.
        case editing
        /// The last save failed; the next edit or flush tries again.
        case failed(String)
    }

    let path: String
    private(set) var status = Status.saved
    /// The text the editor shows.
    private(set) var text: String

    /// The file as last read or saved.
    private var file: TextFile
    private let save: (TextFile) async throws -> Void
    /// The pause after the last edit before saving.
    private let pause: () async throws -> Void
    private var pending: Task<Void, Never>?
    /// The save being written; saves run one after the other.
    private var writing: Task<Void, Never>?

    init(path: String, file: TextFile, save: @escaping (TextFile) async throws -> Void, pause: @escaping () async throws -> Void) {
        self.path = path
        self.file = file
        text = file.text
        self.save = save
        self.pause = pause
    }

    func edit(_ newText: String) {
        guard newText != text else { return }
        text = newText
        status = .editing
        pending?.cancel()
        pending = Task { [weak self, pause] in
            guard (try? await pause()) != nil, !Task.isCancelled else { return }
            await self?.writeIfChanged()
        }
    }

    /// Saves now, if there's anything to save.
    func flush() async {
        pending?.cancel()
        await writeIfChanged()
    }

    private func writeIfChanged() async {
        let previous = writing
        let task = Task { [weak self] in
            await previous?.value
            await self?.write()
        }
        writing = task
        await task.value
    }

    private func write() async {
        guard text != file.text else {
            status = .saved
            return
        }
        var next = file
        next.text = text
        do {
            try await save(next)
            file = next
            status = text == next.text ? .saved : .editing
        } catch {
            status = .failed(error.localizedDescription)
        }
    }
}
