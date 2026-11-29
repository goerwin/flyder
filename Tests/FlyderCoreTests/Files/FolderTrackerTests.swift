import XCTest
@testable import FlyderCore

/// Runs against the real disk, like `DiskCheckTests`.
final class FolderTrackerTests: XCTestCase {
    private var root: String!
    private let fileSystem = LocalFileSystem()
    private let manager = FileManager.default

    override func setUpWithError() throws {
        // Real path: the temp folder is behind a symlink, and moves report real paths.
        root = try XCTUnwrap(realpath(manager.temporaryDirectory.path, nil).map { path in
            defer { free(path) }
            return String(cString: path)
        }) + "/flyder-folder-\(UUID().uuidString)"
        try manager.createDirectory(atPath: root + "/notes", withIntermediateDirectories: true)
        try manager.createDirectory(atPath: root + "/.Trash", withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? manager.removeItem(atPath: root) }

    func testFollowsTheFolderAndSaysWhileItsInTheTrash() throws {
        var tracker = FolderTracker(folder: root + "/notes", in: fileSystem)
        XCTAssertNil(tracker.check(in: fileSystem))

        try manager.moveItem(atPath: root + "/notes", toPath: root + "/journal")
        XCTAssertEqual(tracker.check(in: fileSystem), .moved(from: root + "/notes"))
        XCTAssertEqual(tracker.folder, root + "/journal")

        try manager.moveItem(atPath: root + "/journal", toPath: root + "/.Trash/journal")
        XCTAssertEqual(tracker.check(in: fileSystem), .goneChanged)
        XCTAssertTrue(tracker.isGone)
        XCTAssertNil(tracker.check(in: fileSystem), "reported once")

        try manager.moveItem(atPath: root + "/.Trash/journal", toPath: root + "/journal")
        XCTAssertEqual(tracker.check(in: fileSystem), .goneChanged)
        XCTAssertFalse(tracker.isGone)
        XCTAssertEqual(tracker.folder, root + "/journal")
    }
}
