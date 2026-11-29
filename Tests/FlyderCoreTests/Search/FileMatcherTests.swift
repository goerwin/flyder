import XCTest
import FlyderCore

final class FileMatcherTests: XCTestCase {
    private let paths = ["src/app.swift", "docs/notes/meeting.md", "docs/readme.md", "notes.md"]

    private func matchers() -> [(String, FileMatcher)] {
        var matchers: [(String, FileMatcher)] = [("builtin", FileFinder())]
        if let fzf = ExternalTool.find("fzf") { matchers.append(("fzf", FzfMatcher(executable: fzf))) }
        return matchers
    }

    func testEveryBackendFindsAndHighlightsMatches() async throws {
        for (name, matcher) in matchers() {
            let matches = try await matcher.matches(for: "meet", in: paths, pinned: [], limit: 10)
            XCTAssertEqual(matches.first?.path, "docs/notes/meeting.md", name)
            XCTAssertEqual(matches.first.map { $0.highlights.reduce(0) { $0 + $1.count } }, 4, "\(name): m-e-e-t highlighted")
            let none = try await matcher.matches(for: "zzzz", in: paths, pinned: [], limit: 10)
            XCTAssertEqual(none, [], name)
        }
    }

    func testEveryBackendShowsPinnedFilesFirstForAnEmptyQuery() async throws {
        for (name, matcher) in matchers() {
            let matches = try await matcher.matches(for: "", in: paths, pinned: ["notes.md"], limit: 2)
            XCTAssertEqual(matches.map(\.path), ["notes.md", "src/app.swift"], name)
        }
    }

    /// Cmd+P shows these in the same frame as the typed letter; big folders search in the background.
    func testTheBuiltInMatcherAnswersRightAwayUnlessTheFolderIsHuge() async throws {
        let finder = FileFinder()
        let immediate = finder.immediateMatches(for: "meet", in: paths, pinned: [], limit: 10)
        let later = try await finder.matches(for: "meet", in: paths, pinned: [], limit: 10)
        XCTAssertEqual(immediate, later)
        let huge = (0..<30_000).map { "folder/file-\($0).md" }
        XCTAssertNil(finder.immediateMatches(for: "file", in: huge, pinned: [], limit: 10))
        if let fzf = ExternalTool.find("fzf") {
            XCTAssertNil(FzfMatcher(executable: fzf).immediateMatches(for: "meet", in: paths, pinned: [], limit: 10), "fzf starts a process")
        }
    }

    func testFzfIsFoundOutsideTheShellPath() throws {
        // Apps opened from Finder get a short PATH; Homebrew's folder is still checked.
        guard FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/fzf") else { throw XCTSkip("no Homebrew fzf") }
        XCTAssertEqual(ExternalTool.find("fzf", path: "/usr/bin:/bin")?.path, "/opt/homebrew/bin/fzf")
        XCTAssertNil(ExternalTool.find("no-such-tool-flyder", path: "/usr/bin"))
    }
}
