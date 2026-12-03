import CryptoKit
import Foundation

/// Where file histories and the text of their versions are kept (port). The app uses `FileHistoryStore`.
public protocol HistoryStore: Sendable {
    func load(_ path: String) -> FileHistory?
    /// Every file with history, including files that no longer exist.
    func loadAll() -> [FileHistory]
    /// Saving a history without versions removes it.
    func save(_ history: FileHistory) throws
    func readText(_ id: UUID, of path: String) -> String?
    func writeText(_ text: String, id: UUID, of path: String) throws
    func removeTexts(_ ids: [UUID], of path: String)
    /// The history of `path` becomes the history of `destination`.
    func move(_ path: String, to destination: String) throws
}

/// One folder per file, named after a hash of its path, with `history.json` and a `.txt` per version.
public struct FileHistoryStore: HistoryStore {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public static func applicationSupport() -> FileHistoryStore {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return FileHistoryStore(root: support.appending(path: "Flyder/History", directoryHint: .isDirectory))
    }

    public func load(_ path: String) -> FileHistory? {
        load(index: folder(path).appending(path: "history.json"))
    }

    public func loadAll() -> [FileHistory] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { load(index: $0.appending(path: "history.json")) }
    }

    public func save(_ history: FileHistory) throws {
        let folder = folder(history.path)
        guard !history.versions.isEmpty else {
            try? FileManager.default.removeItem(at: folder)
            return
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(history).write(to: folder.appending(path: "history.json"), options: .atomic)
    }

    public func readText(_ id: UUID, of path: String) -> String? {
        try? String(contentsOf: textURL(id, of: path), encoding: .utf8)
    }

    public func writeText(_ text: String, id: UUID, of path: String) throws {
        try FileManager.default.createDirectory(at: folder(path), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: textURL(id, of: path), options: .atomic)
    }

    public func removeTexts(_ ids: [UUID], of path: String) {
        for id in ids { try? FileManager.default.removeItem(at: textURL(id, of: path)) }
    }

    public func move(_ path: String, to destination: String) throws {
        guard var history = load(path) else { return }
        try? FileManager.default.removeItem(at: folder(destination))
        try FileManager.default.moveItem(at: folder(path), to: folder(destination))
        history.path = destination
        try save(history)
    }

    private func load(index: URL) -> FileHistory? {
        guard let data = try? Data(contentsOf: index) else { return nil }
        return try? JSONDecoder().decode(FileHistory.self, from: data)
    }

    private func folder(_ path: String) -> URL {
        let hash = SHA256.hash(data: Data(path.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return root.appending(path: hash, directoryHint: .isDirectory)
    }

    private func textURL(_ id: UUID, of path: String) -> URL {
        folder(path).appending(path: id.uuidString + ".txt")
    }
}
