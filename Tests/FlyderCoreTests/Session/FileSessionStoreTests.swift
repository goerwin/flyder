import XCTest
@testable import FlyderCore

final class FileSessionStoreTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "flyder-session-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testSessionWithUnsavedChangesRoundTrips() throws {
        let store = FileSessionStore(url: folder.appending(path: "nested/session.json"))
        var tabs = TabList()
        let saved = tabs.open(path: "/notes/a.md")
        let untitled = tabs.openUntitled()
        var recents = RecentItems()
        recents.add("/notes")
        let session = Session(
            windows: [WindowSession(
                folder: "/notes",
                frame: [10, 20, 800, 600],
                tabs: tabs,
                tabStates: [
                    saved.id: TabSession(selection: 12, scrollY: 340),
                    untitled.id: TabSession(unsaved: TextFile(text: "draft ñ\n", lineEnding: .crlf))
                ]
            )],
            recents: recents
        )

        try store.save(session)

        XCTAssertEqual(store.load(), session)
    }

    func testMissingOrCorruptFileLoadsAsNil() throws {
        let store = FileSessionStore(url: folder.appending(path: "session.json"))
        XCTAssertNil(store.load())
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{not json".utf8).write(to: store.url)
        XCTAssertNil(store.load())
    }
}
