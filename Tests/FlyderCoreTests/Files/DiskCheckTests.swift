import XCTest
@testable import FlyderCore

/// Runs against the real disk: the point is how macOS reports renames, moves and deletes.
final class DiskCheckTests: XCTestCase {
    private var folder: String!
    private let fileSystem = LocalFileSystem()
    private let manager = FileManager.default

    override func setUpWithError() throws {
        folder = manager.temporaryDirectory.appending(path: "flyder-disk-\(UUID().uuidString)").path
        try manager.createDirectory(atPath: folder + "/docs", withIntermediateDirectories: true)
        try write("one", to: "docs/a.md")
    }

    override func tearDownWithError() throws { try? manager.removeItem(atPath: folder) }

    private func write(_ text: String, to name: String) throws {
        try text.write(toFile: "\(folder!)/\(name)", atomically: true, encoding: .utf8)
    }

    private func change(of name: String, since stamp: FileStamp) -> DiskChange {
        DiskCheck.change(of: "\(folder!)/\(name)", known: stamp, in: fileSystem)
    }

    private func stamp(_ name: String) throws -> FileStamp {
        try XCTUnwrap(fileSystem.stamp(of: "\(folder!)/\(name)"))
    }

    /// The new path, compared by real location (the temp folder is behind a symlink).
    private func movedPath(_ change: DiskChange) -> String? {
        guard case .moved(let path) = change else { return nil }
        return URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    }

    private func real(_ name: String) -> String { URL(fileURLWithPath: "\(folder!)/\(name)").resolvingSymlinksInPath().path }

    func testAnotherFileInTheSameFolderIsNotTheSameFile() throws {
        try write("two", to: "docs/b.md")
        XCTAssertFalse(try stamp("docs/a.md").isSameFile(as: try stamp("docs/b.md")))
    }

    func testAnUntouchedFileIsUnchanged() throws {
        XCTAssertEqual(change(of: "docs/a.md", since: try stamp("docs/a.md")), .unchanged)
    }

    func testAnEditedFileIsModified() throws {
        let before = try stamp("docs/a.md")
        try write("two, longer", to: "docs/a.md")
        guard case .modified(let after) = change(of: "docs/a.md", since: before) else { return XCTFail() }
        XCTAssertEqual(after, try stamp("docs/a.md"))
    }

    func testARenamedFileIsFoundAtItsNewPath() throws {
        let before = try stamp("docs/a.md")
        try manager.moveItem(atPath: folder + "/docs/a.md", toPath: folder + "/b.md")
        XCTAssertEqual(movedPath(change(of: "docs/a.md", since: before)), real("b.md"))
    }

    func testFilesAndTheFolderItselfFollowARenamedFolder() throws {
        let file = try stamp("docs/a.md"), docs = try stamp("docs")
        try manager.moveItem(atPath: folder + "/docs", toPath: folder + "/notes")
        XCTAssertEqual(movedPath(change(of: "docs/a.md", since: file)), real("notes/a.md"))
        XCTAssertEqual(movedPath(change(of: "docs", since: docs)), real("notes"))
    }

    func testARenameThatOnlyChangesCaseIsAMove() throws {
        let before = try stamp("docs/a.md")
        try fileSystem.move(folder + "/docs/a.md", to: folder + "/docs/A.md")
        XCTAssertEqual(change(of: "docs/a.md", since: before), .moved(to: folder + "/docs/A.md"))
    }

    func testADeletedFileIsDeleted() throws {
        let before = try stamp("docs/a.md")
        try manager.removeItem(atPath: folder + "/docs/a.md")
        XCTAssertEqual(change(of: "docs/a.md", since: before), .deleted)
    }

    func testAFileMovedToTheTrashIsDeleted() throws {
        let before = try stamp("docs")
        try manager.createDirectory(atPath: folder + "/.Trash", withIntermediateDirectories: true)
        try manager.moveItem(atPath: folder + "/docs", toPath: folder + "/.Trash/docs")
        XCTAssertEqual(change(of: "docs", since: before), .deleted)
    }

    func testAFileReplacedByAnotherIsModifiedNotMoved() throws {
        // Like an editor saving through a temporary file, or `git checkout`.
        let before = try stamp("docs/a.md")
        try write("new", to: "docs/tmp.md")
        _ = try manager.replaceItemAt(URL(fileURLWithPath: folder + "/docs/a.md"), withItemAt: URL(fileURLWithPath: folder + "/docs/tmp.md"))
        guard case .modified = change(of: "docs/a.md", since: before) else { return XCTFail("\(change(of: "docs/a.md", since: before))") }
    }
}
