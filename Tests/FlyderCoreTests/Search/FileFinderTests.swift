import XCTest
@testable import FlyderCore

final class FileFinderTests: XCTestCase {
    let paths = [
        "docs/notes/meeting.md",
        "src/app/main.swift",
        "README.md",
        "archive/2024/old-meeting-notes.txt",
        "notes.md"
    ]

    func testEmptyQueryShowsPinnedFilesFirstWithoutDuplicates() {
        let results = FileFinder().search("", in: paths, pinned: ["notes.md", "README.md"], limit: 4)
        XCTAssertEqual(results.map(\.path), ["notes.md", "README.md", "docs/notes/meeting.md", "src/app/main.swift"])
    }

    func testPinnedFilesThatMatchComeFirstInTheirOrder() {
        let results = FileFinder().search("notes", in: paths, pinned: ["archive/2024/old-meeting-notes.txt", "src/app/main.swift", "docs/notes/meeting.md"])
        XCTAssertEqual(results.prefix(3).map(\.path), ["archive/2024/old-meeting-notes.txt", "docs/notes/meeting.md", "notes.md"])
        XCTAssertEqual(results.count, Set(results.map(\.path)).count)
        XCTAssertFalse(results.contains { $0.path == "src/app/main.swift" })
        XCTAssertFalse(results[0].highlights.isEmpty)
    }

    func testFileNameMatchRanksAboveDeepPathMatch() {
        let results = FileFinder().search("notes", in: paths)
        XCTAssertEqual(results.first?.path, "notes.md")
    }

    func testABetterMatchRanksAboveAShorterPath() {
        let results = FileFinder().search("meeting", in: ["m-e-e-t-i-n-g.md", "a/long/folder/path/meeting.md"])
        XCTAssertEqual(results.map(\.path), ["a/long/folder/path/meeting.md", "m-e-e-t-i-n-g.md"])
    }

    func testAbbreviationsMatch() {
        XCTAssertEqual(FileFinder().search("srcmain", in: paths).first?.path, "src/app/main.swift")
    }

    func testNonMatchingQueryReturnsNothing() {
        XCTAssertEqual(FileFinder().search("zzzqqq", in: paths), [])
    }

    func testHighlightsPointAtMatchedCharacters() throws {
        let match = try XCTUnwrap(FileFinder().search("readme", in: paths).first)
        XCTAssertEqual(match.path, "README.md")
        let highlighted = match.highlights.map { range in
            String(Array(match.path)[range])
        }.joined()
        XCTAssertEqual(highlighted.lowercased(), "readme")
    }

    func testFiftyThousandPathsSearchWithinAFrame() throws {
        // Shared CI machines are too slow and noisy for timings; `make test-release` and `make bench` check them locally.
        try XCTSkipIf(ProcessInfo.processInfo.environment["CI"] != nil, "Timing isn't reliable on CI")
        let many = (0..<50_000).map { "folder\($0 % 97)/sub\($0 % 13)/file-\($0).md" }
        let start = Date()
        _ = FileFinder().search("sub7 file-4242", in: many)
        let elapsed = Date().timeIntervalSince(start)
        // F1: Cmd+P keeps up with typing: one frame (16ms) in release builds.
        #if DEBUG
        let budget = 1.0 // Debug builds are ~20x slower; `make test-release` checks the real budget.
        #else
        let budget = 0.016
        #endif
        XCTAssertLessThan(elapsed, budget, "took \(elapsed)s")
    }
}
