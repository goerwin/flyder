import XCTest
@testable import FlyderCore

final class RipgrepFileListerTests: XCTestCase {
    private var folder: URL!

    /// Uses the vendored rg from `Scripts/fetch-rg.sh` (run by `make build`).
    private var lister: RipgrepFileLister {
        get throws {
            let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent()
            let rg = root.appending(path: ".build/vendor/ripgrep-16.0.0-aarch64-apple-darwin/rg")
            try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: rg.path), "run Scripts/fetch-rg.sh first")
            return RipgrepFileLister(executable: rg)
        }
    }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "flyder-lister-\(UUID().uuidString)")
        for (path, text) in [
            ("notes/a.md", "a"), ("notes/b.txt", "b"), ("build/out.log", "x"),
            (".hidden.md", "h"), (".gitignore", "build/\n"), (".git/HEAD", "ref")
        ] {
            let url = folder.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testIgnoredAndHiddenFilesAreSkippedByDefault() async throws {
        let files = try await lister.files(in: folder.path, includeIgnored: false)
        XCTAssertEqual(Set(files), ["notes/a.md", "notes/b.txt"])
    }

    func testIncludeIgnoredListsEverythingExceptGitInternals() async throws {
        let files = try await lister.files(in: folder.path, includeIgnored: true)
        XCTAssertEqual(Set(files), ["notes/a.md", "notes/b.txt", "build/out.log", ".hidden.md", ".gitignore"])
    }
}
