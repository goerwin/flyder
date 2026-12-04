import XCTest
@testable import FlyderCore

final class FileSystemTests: XCTestCase {
    private var folder: String!
    private let fileSystem = LocalFileSystem()

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "flyder-fs-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: folder)
    }

    private func read(_ name: String) -> String? { try? String(contentsOfFile: "\(folder!)/\(name)", encoding: .utf8) }

    func testCreateFileMakesAnEmptyFileButNeverOverwrites() throws {
        try fileSystem.createFile(at: "\(folder!)/new.md")
        XCTAssertEqual(read("new.md"), "")
        try "keep".write(toFile: "\(folder!)/new.md", atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try fileSystem.createFile(at: "\(folder!)/new.md"))
        XCTAssertEqual(read("new.md"), "keep")
    }

    func testMoveRenamesButNeverReplacesAnExistingFile() throws {
        try "a".write(toFile: "\(folder!)/a.md", atomically: true, encoding: .utf8)
        try "b".write(toFile: "\(folder!)/b.md", atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try fileSystem.move("\(folder!)/a.md", to: "\(folder!)/b.md"))
        XCTAssertEqual(read("b.md"), "b")
        try fileSystem.move("\(folder!)/a.md", to: "\(folder!)/c.md")
        XCTAssertEqual(read("c.md"), "a")
        XCTAssertNil(read("a.md"))
    }

    func testCreateFolderAndCopyNeverOverwrite() throws {
        try fileSystem.createFolder(at: "\(folder!)/docs")
        XCTAssertThrowsError(try fileSystem.createFolder(at: "\(folder!)/docs"))
        try "a".write(toFile: "\(folder!)/docs/a.md", atomically: true, encoding: .utf8)
        try fileSystem.copy("\(folder!)/docs", to: "\(folder!)/docs copy")
        XCTAssertEqual(read("docs copy/a.md"), "a")
        try "b".write(toFile: "\(folder!)/b.md", atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try fileSystem.copy("\(folder!)/docs/a.md", to: "\(folder!)/b.md"))
        XCTAssertEqual(read("b.md"), "b")
    }

    func testCopyNamesLikeFinder() {
        XCTAssertEqual(FileNaming.copyName(of: "notes.md") { _ in false }, "notes copy.md")
        XCTAssertEqual(FileNaming.copyName(of: "notes.md") { ["notes copy.md", "notes copy 2.md"].contains($0) }, "notes copy 3.md")
        XCTAssertEqual(FileNaming.copyName(of: "docs") { _ in false }, "docs copy")
        XCTAssertEqual(FileNaming.copyName(of: ".env") { _ in false }, ".env copy")
    }

    func testFreeNamesAreNumbered() {
        XCTAssertEqual(FileNaming.freeName("Untitled.md") { _ in false }, "Untitled.md")
        XCTAssertEqual(FileNaming.freeName("Untitled.md") { ["Untitled.md", "Untitled 2.md"].contains($0) }, "Untitled 3.md")
        XCTAssertEqual(FileNaming.freeName(".env") { $0 == ".env" }, ".env 2")
    }

    func testRenamingOnlyTheCaseWorks() throws {
        try "a".write(toFile: "\(folder!)/note.md", atomically: true, encoding: .utf8)
        try fileSystem.move("\(folder!)/note.md", to: "\(folder!)/Note.md")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder), ["Note.md"])
    }

    func testNamesAreTrimmedAndChecked() {
        XCTAssertEqual(try FileNaming.validate("  todo.md "), "todo.md")
        XCTAssertThrowsError(try FileNaming.validate("  ")) { XCTAssertEqual($0 as? FileNaming.Invalid, .empty) }
        XCTAssertThrowsError(try FileNaming.validate("..")) { XCTAssertEqual($0 as? FileNaming.Invalid, .reserved) }
        XCTAssertThrowsError(try FileNaming.validate("a/b.md")) { XCTAssertEqual($0 as? FileNaming.Invalid, .containsSlash) }
    }

    func testMoveDestinationsAreFullPaths() throws {
        func destination(_ typed: String) throws -> String { try PathMove.destination(typed: typed, from: "/u/proj/docs/a.md", home: "/u") }
        XCTAssertEqual(try destination("/u/proj/notes/a.md"), "/u/proj/notes/a.md")
        XCTAssertEqual(try destination("~/Desktop/a.md"), "/u/Desktop/a.md")
        XCTAssertEqual(try destination("b.md"), "/u/proj/docs/b.md", "relative to the item's folder")
        XCTAssertEqual(try destination("../a.md"), "/u/proj/a.md")
        XCTAssertEqual(try destination(" /u//proj/./x/ "), "/u/proj/x", "trimmed, with \"//\", \".\" and the trailing slash resolved")
        XCTAssertThrowsError(try destination("  "))
        XCTAssertThrowsError(try destination("/"))
    }

    func testMovedPathsFollowARenamedFileOrFolder() {
        XCTAssertEqual(PathMove.moved("/n/a.md", from: "/n/a.md", to: "/n/b.md"), "/n/b.md")
        XCTAssertEqual(PathMove.moved("/n/docs/x/a.md", from: "/n/docs", to: "/n/notes"), "/n/notes/x/a.md")
        XCTAssertNil(PathMove.moved("/n/docs2/a.md", from: "/n/docs", to: "/n/notes"))
        XCTAssertNil(PathMove.moved("/n/other.md", from: "/n/a.md", to: "/n/b.md"))
    }
}
