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
        let files = try await lister.files(in: folder.path, includeIgnored: false)
        XCTAssertEqual(Set(files), ["notes/a.md", "notes/b.txt", ".hidden.md", ".gitignore"])
    }

    func testFdListsTheSameFilesAsRipgrep() async throws {
        guard let fd = ExternalTool.find("fd") else { throw XCTSkip("fd isn't installed") }
        let fdLister = FdFileLister(executable: fd)
        for includeIgnored in [false, true] {
            let expected = try await lister.files(in: folder.path, includeIgnored: includeIgnored)
            let listed = try await fdLister.files(in: folder.path, includeIgnored: includeIgnored)
            XCTAssertEqual(Set(listed), Set(expected), "includeIgnored: \(includeIgnored)")
        }
    }

    func testIncludeIgnoredListsEverythingExceptGitInternals() async throws {
        let files = try await lister.files(in: folder.path, includeIgnored: true)
        XCTAssertEqual(Set(files), ["notes/a.md", "notes/b.txt", "build/out.log", ".hidden.md", ".gitignore"])
    }
}
