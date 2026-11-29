import XCTest
import FlyderCore
@testable import Flyder

final class SessionWriterTests: XCTestCase {
    /// Counts writes; fails them while `fails` is set.
    private final class CountingStore: SessionStore, @unchecked Sendable {
        var saves = 0
        var fails = false
        func load() -> Session? { nil }
        func save(_ session: Session) throws {
            if fails { throw CocoaError(.fileWriteNoPermission) }
            saves += 1
        }
        func readBackup(_ id: UUID) -> String? { nil }
        func writeBackup(_ id: UUID, text: String) throws {}
        func removeBackups(except ids: Set<UUID>) {}
    }

    /// Each write is a change on disk; saving it again when a window watches the session's
    /// folder used to rewrite the session every second while idle.
    func testWritesOnlyWhatChanged() {
        let store = CountingStore()
        let writer = SessionWriter(store: store)
        let session = Session(windows: [WindowSession()])

        writer.save(session, backups: [:], wait: true)
        writer.save(session, backups: [:], wait: true)
        XCTAssertEqual(store.saves, 1)

        writer.save(session, backups: [UUID(): "new text"], wait: true)
        XCTAssertEqual(store.saves, 2, "new unsaved text is written")

        store.fails = true
        writer.save(Session(), backups: [:], wait: true)
        store.fails = false
        writer.save(Session(), backups: [:], wait: true)
        XCTAssertEqual(store.saves, 3, "a failed write is tried again")
    }
}
