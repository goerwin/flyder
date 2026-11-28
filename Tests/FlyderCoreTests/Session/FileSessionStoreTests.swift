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
        let backup = UUID()
        var recents = RecentItems()
        recents.add("/notes")
        let session = Session(
            windows: [WindowSession(
                folder: "/notes",
                frame: [10, 20, 800, 600],
                tabs: tabs,
                tabStates: [
                    saved.id: TabSession(selection: 12, scrollY: 340),
                    untitled.id: TabSession(unsaved: UnsavedText(backup: backup, lineEnding: .crlf))
                ],
                sidebar: SidebarSession(isVisible: false, width: 300, expanded: ["docs", "docs/notes"])
            )],
            recents: recents
        )

        try store.save(session)
        try store.writeBackup(backup, text: "draft ñ\n")

        XCTAssertEqual(store.load(), session)
        XCTAssertEqual(store.readBackup(backup), "draft ñ\n")
    }

    func testBackupsNoLongerReferredToAreRemoved() throws {
        let store = FileSessionStore(url: folder.appending(path: "session.json"))
        let (kept, dropped) = (UUID(), UUID())
        try store.writeBackup(kept, text: "kept")
        try store.writeBackup(dropped, text: "dropped")
        store.removeBackups(except: [kept])
        XCTAssertEqual(store.readBackup(kept), "kept")
        XCTAssertNil(store.readBackup(dropped))
    }

    func testUnsavedTextKeptInlineByOlderVersionsMovesToABackup() throws {
        let store = FileSessionStore(url: folder.appending(path: "session.json"))
        let tab = UUID()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = """
        {"windows":[{"id":"\(UUID().uuidString)","tabs":{"tabs":[],"closedPaths":[]},
        "tabStates":["\(tab.uuidString)",{"unsaved":{"text":"old draft","lineEnding":"\\r\\n","hasBOM":true},"selection":3,"scrollY":0}]}],
        "recents":{"paths":[]}}
        """
        try Data(old.utf8).write(to: store.url)

        let state = try XCTUnwrap(store.load()?.windows.first?.tabStates[tab])
        let unsaved = try XCTUnwrap(state.unsaved)
        XCTAssertEqual(store.readBackup(unsaved.backup), "old draft")
        XCTAssertEqual(unsaved.lineEnding, .crlf)
        XCTAssertTrue(unsaved.hasBOM)
        XCTAssertEqual(state.selection, 3)
    }

    func testSessionSavedBeforeTheSidebarExistedStillLoads() throws {
        let url = folder.appending(path: "old.json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = FileSessionStore(url: url)
        try store.save(Session(windows: [WindowSession(folder: "/notes")], recents: RecentItems()))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var windows = try XCTUnwrap(json["windows"] as? [[String: Any]])
        windows[0]["sidebar"] = nil
        json["windows"] = windows
        try JSONSerialization.data(withJSONObject: json).write(to: url)

        XCTAssertEqual(store.load()?.windows.first?.folder, "/notes")
    }

    func testMissingOrCorruptFileLoadsAsNil() throws {
        let store = FileSessionStore(url: folder.appending(path: "session.json"))
        XCTAssertNil(store.load())
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{not json".utf8).write(to: store.url)
        XCTAssertNil(store.load())
    }
}
