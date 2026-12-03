import XCTest
import FlyderCore
@testable import Flyder

/// A window's world on the real disk, in a temporary folder removed after the test: files,
/// the session store with its backups, and the unsaved text kept by path. Real files, not a
/// fake: renames are followed by file identity, which a fake would only imitate.
@MainActor
struct Fixture {
    let folder: String
    let store: FileSessionStore
    let unsavedFiles = UnsavedFiles()
    let fileSystem = LocalFileSystem()
    /// File versions, kept inside the folder.
    let history: HistoryWriter

    init(_ test: XCTestCase) throws {
        // Real path: the temp folder is behind a symlink, and moves report real paths.
        let temp = try XCTUnwrap(realpath(FileManager.default.temporaryDirectory.path, nil).map { path in
            defer { free(path) }
            return String(cString: path)
        })
        folder = temp + "/flyder-tests-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        store = FileSessionStore(url: URL(fileURLWithPath: folder + "/.session/session.json"))
        history = HistoryWriter(store: FileHistoryStore(root: URL(fileURLWithPath: folder + "/.history")))
        test.addTeardownBlock { [folder] in try? FileManager.default.removeItem(atPath: folder) }
    }

    func path(_ name: String) -> String { folder + "/" + name }

    @discardableResult
    func write(_ text: String, to name: String) throws -> String {
        let path = path(name)
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try text.write(toFile: path, atomically: true, encoding: .utf8)
        return path
    }

    func read(_ name: String) -> String? { try? String(contentsOfFile: path(name), encoding: .utf8) }

    /// Unsaved text as the session keeps it: in a backup.
    func backup(_ text: String) throws -> UnsavedText {
        let unsaved = UnsavedText(backup: UUID())
        try store.writeBackup(unsaved.backup, text: text)
        return unsaved
    }

    /// The tabs of a window restored from a session, none of them read yet.
    func restore(_ list: TabList, states: [UUID: TabSession] = [:]) -> OpenTabs {
        OpenTabs(session: WindowSession(tabs: list, tabStates: states), editor: EditorConfig(), fileSystem: fileSystem, store: store, unsavedFiles: unsavedFiles, history: history)
    }
}
