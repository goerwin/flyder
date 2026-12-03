import XCTest
import FlyderCore
@testable import Flyder

/// A window catching up with files and folders moved outside Flyder.
@MainActor
final class WindowDiskChangeTests: XCTestCase {
    func testUnsavedTextFollowsAFileRenamedOutsideFlyder() throws {
        let fixture = try Fixture(self)
        let path = try fixture.write("on disk", to: "notes/a.md")
        let (window, app) = try openWindow(fixture, folder: fixture.path("notes"), unsaved: path)

        try FileManager.default.moveItem(atPath: path, toPath: fixture.path("notes/b.md"))
        window.checkDisk()

        XCTAssertEqual(window.window?.isDocumentEdited, true, "the unsaved text is still there")
        XCTAssertEqual(Array(app.unsavedFiles.byPath.keys), [fixture.path("notes/b.md")], "not left behind for whatever is next at a.md")
    }

    func testUnsavedTextFollowsTheWindowsFolderRenamedOutsideFlyder() throws {
        let fixture = try Fixture(self)
        let path = try fixture.write("on disk", to: "notes/a.md")
        let (window, app) = try openWindow(fixture, folder: fixture.path("notes"), unsaved: path)

        try FileManager.default.moveItem(atPath: fixture.path("notes"), toPath: fixture.path("renamed"))
        window.checkDisk()

        XCTAssertEqual(window.window?.isDocumentEdited, true, "the unsaved text is still there")
        XCTAssertEqual(Array(app.unsavedFiles.byPath.keys), [fixture.path("renamed/a.md")])
    }

    /// A window restored with `unsaved` in a tab behind the active one (not read yet), and
    /// checked once after launch like the app does.
    private func openWindow(_ fixture: Fixture, folder: String, unsaved: String) throws -> (WorkspaceWindowController, FakeApp) {
        fixture.unsavedFiles.byPath[unsaved] = try fixture.backup("unsaved text")
        var list = TabList()
        list.open(path: unsaved)
        list.open(path: try fixture.write("other", to: "notes/other.md"))
        let window = WorkspaceWindowController(
            session: WindowSession(folder: folder, tabs: list), config: Config(), fileLister: FakeLister(), fileMatcher: FileFinder(),
            fileSystem: fixture.fileSystem, searcher: NoSearcher(), store: fixture.store, unsavedFiles: fixture.unsavedFiles, history: fixture.history
        )
        let app = FakeApp(unsavedFiles: fixture.unsavedFiles, window: window)
        window.delegate = app
        window.checkDisk()
        addTeardownBlock { window.discard() }
        return (window, app)
    }
}

/// Does what the app does with a window's moves: the unsaved text and the window follow.
@MainActor
private final class FakeApp: WorkspaceWindowDelegate {
    let unsavedFiles: UnsavedFiles
    weak var window: WorkspaceWindowController?

    init(unsavedFiles: UnsavedFiles, window: WorkspaceWindowController) {
        self.unsavedFiles = unsavedFiles
        self.window = window
    }

    func workspace(_ workspace: WorkspaceWindowController, didMove source: String, to destination: String) {
        unsavedFiles.pathDidMove(from: source, to: destination)
        window?.pathDidMove(from: source, to: destination)
    }

    func workspaceDidChange(_ workspace: WorkspaceWindowController) {}
    func workspaceDidChangeWatchedPaths(_ workspace: WorkspaceWindowController) {}
    func workspaceShouldHideInsteadOfClosing(_ workspace: WorkspaceWindowController) -> Bool { false }
    func workspaceRequestsHide(_ workspace: WorkspaceWindowController) {}
    func workspaceDidClose(_ workspace: WorkspaceWindowController) {}
    func workspace(_ workspace: WorkspaceWindowController, didOpen path: String) {}
    func workspace(_ workspace: WorkspaceWindowController, didReceiveDrop paths: [String]) {}
    func workspace(_ workspace: WorkspaceWindowController, didTrash path: String) {}
}

private struct NoSearcher: ContentSearcher {
    func search(_ options: SearchOptions, in folder: String, unsaved: [String: String], limit: Int) async throws -> SearchResults {
        SearchResults()
    }
}
