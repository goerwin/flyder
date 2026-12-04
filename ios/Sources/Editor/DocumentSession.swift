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
    /// The text when the file was opened ("Revert to opened version").
    let openedText: String
    /// Goes up when `replace(with:)` changes the text, so the editor shows it.
    private(set) var replacements = 0

    /// The file as last read or saved.
    private var file: TextFile
    /// Writes the file; also gets the text it replaces (the file as last read or saved).
    private let save: (_ file: TextFile, _ previous: String) async throws -> Void
    /// The pause after the last edit before saving.
    private let pause: () async throws -> Void
    private var pending: Task<Void, Never>?
    /// The save being written; saves run one after the other.
    private var writing: Task<Void, Never>?
    private var isStopped = false

    init(
        path: String, file: TextFile, openedText: String? = nil,
        save: @escaping (_ file: TextFile, _ previous: String) async throws -> Void, pause: @escaping () async throws -> Void
    ) {
        self.path = path
        self.file = file
        text = file.text
        self.openedText = openedText ?? file.text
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

    /// Replaces the whole text (a restored version) and saves it now.
    func replace(with newText: String) async {
        edit(newText)
        replacements += 1
        await flush()
    }

    /// The text on disk as last read or saved.
    var savedText: String { file.text }

    /// While true, nothing is saved (the file changed elsewhere and the choice is pending).
    var isHeld = false

    /// The file changed elsewhere: shows its new text, with no save.
    func reload(_ newFile: TextFile) {
        pending?.cancel()
        file = newFile
        text = newFile.text
        status = .saved
        replacements += 1
    }

    /// No more saves, pending or new (the file is being deleted).
    func stop() {
        pending?.cancel()
        isStopped = true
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
        guard !isStopped, !isHeld else { return }
        guard text != file.text else {
            status = .saved
            return
        }
        var next = file
        next.text = text
        do {
            try await save(next, file.text)
            file = next
            status = text == next.text ? .saved : .editing
        } catch {
            status = .failed(error.localizedDescription)
        }
    }
}
