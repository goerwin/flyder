import FlyderCore
import XCTest
@testable import FlyderMobile

final class CoordinatedFolderTests: XCTestCase {
    func testListsAndReadsTextFiles() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try FileManager.default.createDirectory(at: url.appending(path: "work"), withIntermediateDirectories: true)
        try Data("a\r\nb".utf8).write(to: url.appending(path: "work/plan.md"))
        try Data([0, 1, 2]).write(to: url.appending(path: "blob.bin"))
        let folder = CoordinatedFolder(url: url)

        let listing = try await folder.list()
        XCTAssertEqual(Set(listing.files), ["work/plan.md", "blob.bin"])
        let file = try await folder.read("work/plan.md")
        XCTAssertEqual(file.text, "a\nb")
        XCTAssertEqual(file.lineEnding, .crlf)
        do {
            _ = try await folder.read("blob.bin")
            XCTFail("expected binary")
        } catch {
            XCTAssertEqual(error as? TextFileError, .binary)
        }
    }

    func testAMissingFolderFailsToList() async {
        do {
            _ = try await CoordinatedFolder(url: URL(fileURLWithPath: "/nope/\(UUID())")).list()
            XCTFail("expected an error")
        } catch {}
    }

    func testWatchingReportsOtherAppsButNotItsOwnWrites() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try FileManager.default.createDirectory(at: url.appending(path: "work"), withIntermediateDirectories: true)
        let file = url.appending(path: "todo.md")
        try Data("a".utf8).write(to: file)
        let folder = CoordinatedFolder(url: url)
        let events = Events()
        let watch = folder.watch("todo.md") { events.add($0) }
        defer { watch.stop() }

        try await folder.write(TextFile(text: "mine"), to: "todo.md")
        _ = try await folder.read("todo.md")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(events.all, [], "the app's own reads and writes")

        // Another app: its own coordinator, not the watch's.
        NSFileCoordinator().coordinate(writingItemAt: file, options: .forReplacing, error: nil) { try? Data("theirs".utf8).write(to: $0) }
        try await events.waitFor(.changed)

        let moved = url.appending(path: "work/todo.md")
        let other = NSFileCoordinator()
        other.coordinate(writingItemAt: file, options: .forMoving, writingItemAt: moved, options: .forReplacing, error: nil) { from, to in
            try? FileManager.default.moveItem(at: from, to: to)
            other.item(at: from, didMoveTo: to)
        }
        try await events.waitFor(.moved(to: "work/todo.md"))
    }
}

/// Events from a watch, which arrive on another thread.
private final class Events: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [FileEvent] = []

    var all: [FileEvent] { lock.withLock { events } }

    func add(_ event: FileEvent) { lock.withLock { events.append(event) } }

    func waitFor(_ event: FileEvent) async throws {
        for _ in 0..<50 where !all.contains(event) { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertTrue(all.contains(event), "\(event) in \(all)")
    }
}
