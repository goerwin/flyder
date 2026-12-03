import XCTest
import FlyderCore
import FlyderEditor
import OffscreenUI
@testable import Flyder

/// Opening a file kept only in iCloud: the window answers right away and shows "Loading..."
/// while it downloads, instead of freezing until it's there.
@MainActor
final class CloudFileTests: XCTestCase {
    private var fixture: Fixture!
    private var cloud: CloudFileSystem!
    private var window: WorkspaceWindowController!
    private var host: NSWindow { window.window! }

    /// A folder window over notes/, with `inCloud` (names in notes/) kept only in iCloud.
    private func openWindow(files: [String: String], inCloud: Set<String>) throws {
        fixture = try Fixture(self)
        for (name, text) in files { try fixture.write(text, to: "notes/" + name) }
        cloud = CloudFileSystem(inCloud: Set(inCloud.map { fixture.path("notes/" + $0) }))
        window = WorkspaceWindowController(
            session: WindowSession(folder: fixture.path("notes")), config: Config(), fileLister: FakeLister(), fileMatcher: FileFinder(),
            fileSystem: cloud, searcher: NoSearcher(), store: fixture.store, unsavedFiles: fixture.unsavedFiles, history: fixture.history
        )
        // Off every screen, but visible: an error then shows as a sheet, which doesn't wait for a click.
        host.setFrame(NSRect(x: -20_000, y: -20_000, width: 900, height: 600), display: false)
        host.orderBack(nil)
        addTeardownBlock { @MainActor [cloud, window] in
            cloud?.finishDownloads()
            window?.discard()
        }
    }

    private func open(_ name: String, preview: Bool = false) throws {
        try window.open(path: fixture.path("notes/" + name), preview: preview)
    }

    /// The tabs' names, as the tab bar shows them.
    private var tabNames: [String] {
        (host.contentView?.firstDescendant(of: TabBarView.self)?.accessibilityChildren() as? [NSView])?.compactMap { $0.accessibilityLabel() } ?? []
    }

    /// The editor's text, or nil when no editor is shown.
    private var editorText: String? {
        host.contentView?.firstDescendant(of: NSTextView.self).map(\.string)
    }

    private var saysLoading: Bool {
        host.contentView?.allDescendants(of: NSTextField.self).contains { $0.stringValue == "Loading..." && !$0.isHiddenOrHasHiddenAncestor } == true
    }

    /// Waits for the downloads to start, lets them finish, and waits for `condition`.
    private func download(until condition: () -> Bool) {
        XCTAssertTrue(wait { cloud.waiting > 0 }, "no download started")
        cloud.finishDownloads()
        XCTAssertTrue(wait(until: condition))
    }

    /// Types into whatever has the keyboard, one key at a time ("\r" is Return).
    private func type(_ text: String) {
        for character in text {
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: host.windowNumber, context: nil,
                characters: String(character), charactersIgnoringModifiers: String(character), isARepeat: false,
                keyCode: character == "\r" ? 36 : 0
            )!
            host.sendEvent(event)
        }
    }

    private func wait(until condition: () -> Bool) -> Bool {
        let deadline = Date(timeIntervalSinceNow: 2)
        while !condition(), Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
        return condition()
    }

    func testAFileInICloudShowsItsTabRightAwayAndItsTextOnceDownloaded() throws {
        try openWindow(files: ["cloud.md": "# from iCloud"], inCloud: ["cloud.md"])

        try open("cloud.md")

        XCTAssertEqual(tabNames, ["cloud.md"], "the tab shows before the download")
        XCTAssertNil(editorText, "no editor with empty text that could be typed into")
        XCTAssertFalse(saysLoading, "not right away, so quick downloads don't flash it")
        XCTAssertTrue(wait { saysLoading }, "after a moment")

        download { editorText == "# from iCloud" }
        XCTAssertFalse(saysLoading)
        XCTAssertTrue(host.firstResponder is NSTextView, "typing goes to the text")
    }

    func testFilesOnTheMacOpenInTheSameStepAsBefore() throws {
        try openWindow(files: ["local.md": "# here"], inCloud: [])

        try open("local.md")

        XCTAssertEqual(editorText, "# here", "no Loading... step")
    }

    func testOpeningAnotherFileWhileOneDownloadsShowsTheNewOne() throws {
        try openWindow(files: ["cloud.md": "# from iCloud", "local.md": "# here"], inCloud: ["cloud.md"])

        try open("cloud.md", preview: true)
        try open("local.md", preview: true)
        XCTAssertEqual(editorText, "# here")

        cloud.finishDownloads()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        XCTAssertEqual(tabNames, ["local.md"], "the preview was replaced")
        XCTAssertEqual(editorText, "# here", "the old download doesn't take over")
    }

    func testGoingToALineWaitsForTheText() throws {
        try openWindow(files: ["cloud.md": "one\ntwo\nthree"], inCloud: ["cloud.md"])

        window.goToFile(nil)
        type("cloud.md:3")
        XCTAssertTrue(wait { (host.contentView?.firstDescendant(of: NSTableView.self)?.numberOfRows ?? 0) > 0 }, "the palette found it")
        type("\r")

        download { editorText != nil }
        let text = try XCTUnwrap(host.contentView?.firstDescendant(of: NSTextView.self))
        XCTAssertEqual(text.selectedRange().location, 8, "the caret is on line 3")
    }

    func testSwitchingBackToATabStillDownloadingShowsLoadingNotAnotherRead() throws {
        try openWindow(files: ["cloud.md": "# from iCloud", "local.md": "# here"], inCloud: ["cloud.md"])
        try open("cloud.md")
        try open("local.md")
        let reads = cloud.reads

        try open("cloud.md")

        XCTAssertNil(editorText)
        XCTAssertEqual(cloud.reads, reads, "the first download is still the one")
        download { editorText == "# from iCloud" }
    }
}

extension CloudFileTests {
    func testAskingToSaveATabStillDownloadingReadsItNowAndTheLateDownloadIsDropped() throws {
        let fixture = try Fixture(self)
        let path = try fixture.write("on disk", to: "cloud.md")
        fixture.unsavedFiles.byPath[path] = try fixture.backup("unsaved")
        let cloud = CloudFileSystem(inCloud: [path])
        var list = TabList()
        let tab = list.open(path: path)
        let tabs = OpenTabs(
            session: WindowSession(tabs: list), editor: EditorConfig(), fileSystem: cloud, store: fixture.store, unsavedFiles: fixture.unsavedFiles, history: fixture.history
        )
        var loaded = 0
        tabs.onLoad = { _, _ in loaded += 1 }
        addTeardownBlock { cloud.finishDownloads() }

        guard case .loading = tabs.show(tab.id) else { return XCTFail("not loading") }
        XCTAssertTrue(wait { cloud.waiting > 0 }, "the download started")
        // Closing the window asks about the tab's unsaved text, so it's read now.
        cloud.finishDownloads()
        let document = try XCTUnwrap(tabs.document(loading: tab))
        XCTAssertEqual(loaded, 1, "the window is told, so it stops showing Loading...")
        document.engine.text = "typed meanwhile"

        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))  // the first download lands
        guard case .document(let shown, _) = tabs.show(tab.id) else { return XCTFail("not shown") }
        XCTAssertTrue(shown === document, "the late download didn't replace it")
        XCTAssertEqual(shown.engine.text, "typed meanwhile")
        XCTAssertEqual(loaded, 1)
    }
}

private struct NoSearcher: ContentSearcher {
    func search(_ options: SearchOptions, in folder: String, unsaved: [String: String], limit: Int) async throws -> SearchResults {
        SearchResults()
    }
}
