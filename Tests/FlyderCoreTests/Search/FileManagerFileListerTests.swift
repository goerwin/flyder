import XCTest
@testable import FlyderCore

final class FileManagerFileListerTests: XCTestCase {
    func testListsFilesAndFoldersExceptGitInternalsAndLinks() async throws {
        let folder = try makeFolder([
            "notes/a.md": "a", "notes/deep/b.txt": "b", ".hidden.md": "h",
            ".git/HEAD": "ref", "notes/.DS_Store": "x"
        ])
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appending(path: "empty"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: folder.appending(path: "link.md"), withDestinationURL: folder.appending(path: "notes/a.md"))

        let listing = try await FileManagerFileLister().list(folder.path, includeIgnored: false)

        XCTAssertEqual(Set(listing.files), ["notes/a.md", "notes/deep/b.txt", ".hidden.md"])
        XCTAssertEqual(Set(listing.folders), ["notes", "notes/deep", "empty"])
    }

    func testMissingFolderThrows() async {
        do {
            _ = try await FileManagerFileLister().list("/no/such/folder-\(UUID())", includeIgnored: false)
            XCTFail("expected an error")
        } catch {}
    }
}
