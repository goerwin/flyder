import FlyderCore
import XCTest
@testable import FlyderMobile

@MainActor
final class DocumentSessionTests: XCTestCase {
    private var pauses: Pauses!
    private var saved: [TextFile] = []
    /// Saves fail while set.
    private var failure: Error?

    override func setUp() {
        pauses = Pauses()
        saved = []
        failure = nil
    }

    private func makeSession(_ file: TextFile = TextFile(text: "a")) -> DocumentSession {
        DocumentSession(path: "todo.md", file: file, save: { [unowned self] file, _ in
            if let failure { throw failure }
            saved.append(file)
        }, pause: { [pauses] in await pauses!.pause() })
    }

    func testSavesOnceAfterTypingStops() async {
        let session = makeSession(TextFile(text: "a", lineEnding: .crlf, hasBOM: true))
        session.edit("ab")
        session.edit("ab\nc")
        XCTAssertEqual(session.status, .editing)
        await settle()
        pauses.endAll()
        await settle()
        XCTAssertEqual(saved, [TextFile(text: "ab\nc", lineEnding: .crlf, hasBOM: true)], "only the last text, line endings and BOM kept")
        XCTAssertEqual(session.status, .saved)
    }

    func testFlushSavesWithoutWaiting() async {
        let session = makeSession()
        session.edit("b")
        await session.flush()
        XCTAssertEqual(saved.map(\.text), ["b"])
        pauses.endAll()
        await settle()
        XCTAssertEqual(saved.count, 1, "the pending save had nothing left to do")
    }

    func testAFailedSaveIsShownAndRetried() async {
        let session = makeSession()
        failure = CocoaError(.fileWriteNoPermission)
        session.edit("b")
        await session.flush()
        guard case .failed = session.status else { return XCTFail("\(session.status)") }
        failure = nil
        await session.flush()
        XCTAssertEqual(saved.map(\.text), ["b"])
        XCTAssertEqual(session.status, .saved)
    }

    func testUndoingBackToTheSavedTextNeedsNoSave() async {
        let session = makeSession()
        session.edit("b")
        session.edit("a")
        await session.flush()
        XCTAssertEqual(saved, [])
        XCTAssertEqual(session.status, .saved)
    }
}
