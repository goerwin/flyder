import XCTest
@testable import FlyderCore

final class RipgrepFileListerTests: XCTestCase {
    private var folder: URL!

    private var lister: RipgrepFileLister {
        get throws { RipgrepFileLister(executable: try vendoredRipgrep()) }
    }

    override func setUpWithError() throws {
        folder = try makeFolder([
            "notes/a.md": "a", "notes/b.txt": "b", "build/out.log": "x",
            ".hidden.md": "h", ".gitignore": "build/\n", ".git/HEAD": "ref", "notes/.DS_Store": "x"
        ])
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testIgnoredFilesAreSkippedByDefaultButDotfilesAreListed() async throws {
        let files = try await lister.list(folder.path, includeIgnored: false).files
        XCTAssertEqual(Set(files), ["notes/a.md", "notes/b.txt", ".hidden.md", ".gitignore"])
    }

    func testFdListsTheSameFilesAsRipgrep() async throws {
        let fdLister = FdFileLister(executable: try vendoredFd())
        for includeIgnored in [false, true] {
            let expected = try await lister.list(folder.path, includeIgnored: includeIgnored).files
            let listed = try await fdLister.list(folder.path, includeIgnored: includeIgnored).files
            XCTAssertEqual(Set(listed), Set(expected), "includeIgnored: \(includeIgnored)")
        }
    }

    func testIncludeIgnoredListsEverythingExceptGitInternals() async throws {
        let files = try await lister.list(folder.path, includeIgnored: true).files
        XCTAssertEqual(Set(files), ["notes/a.md", "notes/b.txt", "build/out.log", ".hidden.md", ".gitignore"])
    }

    func testFdListsEmptyFoldersButNotIgnoredOnes() async throws {
        try FileManager.default.createDirectory(at: folder.appending(path: "empty/inner"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folder.appending(path: "logs"), withIntermediateDirectories: true)
        try "x".write(to: folder.appending(path: "logs/a.log"), atomically: true, encoding: .utf8) // holds only ignored files
        try "build/\n*.log\n".write(to: folder.appending(path: ".gitignore"), atomically: true, encoding: .utf8)
        let listing = try await FdFileLister(executable: try vendoredFd()).list(folder.path, includeIgnored: false)
        XCTAssertEqual(Set(listing.folders), ["notes", "empty", "empty/inner", "logs"])
    }
}
