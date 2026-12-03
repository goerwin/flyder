import XCTest
@testable import FlyderCore

final class VersionHistoryTests: XCTestCase {
    private var root: URL!
    private var history: VersionHistory!
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "flyder-history-\(UUID().uuidString)")
        history = VersionHistory(store: FileHistoryStore(root: root))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func minutes(_ count: Double) -> Date { start.addingTimeInterval(count * 60) }
    private func texts(of path: String) -> [String?] { history.versions(of: path).map { history.text(of: $0, of: path) } }
    private func storedTextFiles() -> Int {
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        return (enumerator?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "txt" }.count
    }

    func testVersionsAreNewestFirstWithTheirTextAndReason() throws {
        try history.record("original", of: "/n/a.md", reason: .original, at: minutes(0))
        try history.record("draft", of: "/n/a.md", reason: .discarded, at: minutes(1))

        XCTAssertEqual(texts(of: "/n/a.md"), ["draft", "original"])
        XCTAssertEqual(history.versions(of: "/n/a.md").map(\.reason), [.discarded, .original])
        XCTAssertEqual(history.versions(of: "/n/a.md").map(\.date), [minutes(1), minutes(0)])
        XCTAssertEqual(history.versions(of: "/n/other.md"), [])
    }

    func testTextSameAsTheNewestVersionIsNotKeptAgain() throws {
        try history.record("same", of: "/n/a.md", reason: .original, at: minutes(0))
        try history.record("same", of: "/n/a.md", reason: .saved, at: minutes(10))

        XCTAssertEqual(history.versions(of: "/n/a.md").map(\.reason), [.original])
    }

    func testSavesWithinFiveMinutesKeepOnlyTheLastOne() throws {
        try history.record("one", of: "/n/a.md", reason: .saved, at: minutes(0))
        try history.record("two", of: "/n/a.md", reason: .saved, at: minutes(2))
        try history.record("three", of: "/n/a.md", reason: .saved, at: minutes(4.9))

        XCTAssertEqual(texts(of: "/n/a.md"), ["three"])
        XCTAssertEqual(storedTextFiles(), 1, "replaced versions' text is deleted")
    }

    func testTheFiveMinutesCountFromTheFirstSaveSoSteadySavingStillKeepsVersions() throws {
        for (minute, text) in [(0.0, "a"), (3, "b"), (6, "c"), (9, "d"), (12, "e")] {
            try history.record(text, of: "/n/a.md", reason: .saved, at: minutes(minute))
        }

        XCTAssertEqual(texts(of: "/n/a.md"), ["e", "d", "b"])
    }

    func testOnlySavesReplaceEachOther() throws {
        try history.record("original", of: "/n/a.md", reason: .original, at: minutes(0))
        try history.record("saved", of: "/n/a.md", reason: .saved, at: minutes(1))
        try history.record("draft", of: "/n/a.md", reason: .discarded, at: minutes(2))
        try history.record("saved again", of: "/n/a.md", reason: .saved, at: minutes(3))

        XCTAssertEqual(texts(of: "/n/a.md"), ["saved again", "draft", "saved", "original"])
    }

    func testVersionsOlderThanAWeekAreDeleted() throws {
        let week = 7 * 24 * 60.0
        try history.record("old", of: "/n/a.md", reason: .original, at: minutes(0))
        try history.record("gone", of: "/n/gone.md", reason: .original, at: minutes(0))
        try history.record("newer", of: "/n/a.md", reason: .saved, at: minutes(60))

        try history.prune(now: minutes(week + 1))

        XCTAssertEqual(texts(of: "/n/a.md"), ["newer"])
        XCTAssertEqual(history.files(), ["/n/a.md"])
        XCTAssertEqual(storedTextFiles(), 1)
    }

    func testRecordingAlsoDeletesTheFilesOldVersions() throws {
        try history.record("old", of: "/n/a.md", reason: .original, at: minutes(0))
        try history.record("new", of: "/n/a.md", reason: .saved, at: minutes(7 * 24 * 60))

        XCTAssertEqual(texts(of: "/n/a.md"), ["new"])
        XCTAssertEqual(storedTextFiles(), 1)
    }

    func testFilesOverAMegabyteAreNotKept() throws {
        try history.record(String(repeating: "x", count: FileHistory.maxBytes + 1), of: "/n/big.log", reason: .original)

        XCTAssertEqual(history.files(), [])
    }

    func testHistoryFollowsARenamedFileAndTheFilesOfAMovedFolder() throws {
        try history.record("a", of: "/n/a.md", reason: .original, at: minutes(0))
        try history.record("b", of: "/n/docs/b.md", reason: .original, at: minutes(0))
        try history.record("c", of: "/n/docs/sub/c.md", reason: .original, at: minutes(0))
        try history.record("d", of: "/n/docsy/d.md", reason: .original, at: minutes(0))

        try history.moved("/n/a.md", to: "/n/renamed.md")
        try history.moved("/n/docs", to: "/n/archive/docs")

        XCTAssertEqual(history.files(), ["/n/archive/docs/b.md", "/n/archive/docs/sub/c.md", "/n/docsy/d.md", "/n/renamed.md"])
        XCTAssertEqual(texts(of: "/n/renamed.md"), ["a"])
        XCTAssertEqual(texts(of: "/n/archive/docs/sub/c.md"), ["c"])
    }

    func testHistoryIsKeptAcrossLaunches() throws {
        try history.record("kept", of: "/n/a.md", reason: .original, at: minutes(0))

        let relaunched = VersionHistory(store: FileHistoryStore(root: root))

        XCTAssertEqual(relaunched.versions(of: "/n/a.md").compactMap { relaunched.text(of: $0, of: "/n/a.md") }, ["kept"])
    }
}
