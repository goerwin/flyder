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
}
