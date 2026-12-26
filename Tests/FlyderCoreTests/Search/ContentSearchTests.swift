import XCTest
@testable import FlyderCore

final class ContentSearchTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = try makeFolder([
            "notes/todo.md": "Buy milk\nbuy MILKSHAKE\n",
            "notes/año.md": "El niño come pan\n",
            "readme.md": "No dairy here\n",
            "build/out.md": "milk\n",
            ".gitignore": "build/\n"
        ])
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func search(_ options: SearchOptions, unsaved: [String: String] = [:], limit: Int = 100) async throws -> SearchResults {
        try await RipgrepContentSearcher(executable: try vendoredRipgrep()).search(options, in: folder.path, unsaved: unsaved, limit: limit)
    }

    /// Typing in the search box cancels the previous search, often before rg has started.
    /// Stopping a process that hasn't started raised an exception and crashed the app.
    func testCancellingASearchRightAwayDoesNotCrash() async throws {
        let searcher = RipgrepContentSearcher(executable: try vendoredRipgrep())
        let path: String = folder.path
        for _ in 0..<200 {
            let task = Task { try await searcher.search(SearchOptions(text: "milk"), in: path, unsaved: [:], limit: 100) }
            task.cancel()
            _ = try? await task.value
        }
    }

    /// rg quits before reading all of a big unsaved file, which closed the app.
    func testStoppingASearchOfABigUnsavedFileDoesNotCrash() async throws {
        let text = String(repeating: "milk\n", count: 400_000)
        for _ in 0..<5 {
            let results = try await search(SearchOptions(text: "milk"), unsaved: ["big.md": text])
            XCTAssertEqual(results.matchCount, 100)
            XCTAssertTrue(results.isLimited)
        }
    }

    func testASearchFinishesInAFolderWithManyFoldersItCantRead() async throws {
        try addUnreadableFolders(to: folder, in: self)
        let searcher = RipgrepContentSearcher(executable: try vendoredRipgrep())
        let path: String = folder.path
        let results = try await finishing(within: 10) {
            try await searcher.search(SearchOptions(text: "milk"), in: path, unsaved: [:], limit: 100)
        }
        XCTAssertEqual(results.files.map(\.path), ["notes/todo.md"])
    }

    func testSymbolicLinksAreSearchedAndBrokenOnesAreNoError() async throws {
        try FileManager.default.createSymbolicLink(atPath: folder.appending(path: "link.md").path, withDestinationPath: "notes/todo.md")
        try FileManager.default.createSymbolicLink(atPath: folder.appending(path: "broken.md").path, withDestinationPath: "nowhere.md")
        let found = try await search(SearchOptions(text: "milk"))
        XCTAssertEqual(Set(found.files.map(\.path)), ["notes/todo.md", "link.md"])
        let nothing = try await search(SearchOptions(text: "no such text"))
        XCTAssertEqual(nothing.matchCount, 0)
    }

    func testUnsavedTextIsSearchedInsteadOfTheFileOnDisk() async throws {
        let results = try await search(SearchOptions(text: "milk"), unsaved: ["readme.md": "draft\nmore milk\n", "notes/todo.md": "no match now\n"])
        XCTAssertEqual(results.files.map(\.path), ["readme.md"], "todo.md's unsaved text has no match, so its disk copy isn't used")
        XCTAssertEqual(results.files[0].matches, [LineMatch(line: 2, text: "more milk", ranges: [5..<9])])
    }

    func testUnsavedFilesWithGlobCharactersInTheirNameAreSkippedOnDisk() async throws {
        try "milk\n".write(to: folder.appending(path: "we[ird].md"), atomically: true, encoding: .utf8)
        let results = try await search(SearchOptions(text: "milk"), unsaved: ["we[ird].md": "no\n"])
        XCTAssertFalse(results.files.map(\.path).contains("we[ird].md"))
    }

    func testTheLimitCountsUnsavedMatchesToo() async throws {
        let results = try await search(SearchOptions(text: "milk"), unsaved: ["readme.md": "milk\nmilk\n"], limit: 2)
        XCTAssertEqual(results.matchCount, 2)
        XCTAssertTrue(results.isLimited)
        XCTAssertEqual(results.files.map(\.path), ["readme.md"])
    }

    func testPlainSearchIgnoresCaseAndGroupsByFileSkippingIgnoredFiles() async throws {
        let results = try await search(SearchOptions(text: "milk"))
        XCTAssertEqual(results.files.map(\.path), ["notes/todo.md"])
        XCTAssertEqual(results.files[0].matches.map(\.line), [1, 2])
        XCTAssertEqual(results.files[0].matches[1], LineMatch(line: 2, text: "buy MILKSHAKE", ranges: [4..<8]))
    }

    func testMatchCaseAndWholeWord() async throws {
        let caseSensitive = try await search(SearchOptions(text: "MILK", caseSensitive: true))
        XCTAssertEqual(caseSensitive.matchCount, 1)
        let wholeWord = try await search(SearchOptions(text: "milk", wholeWord: true))
        XCTAssertEqual(wholeWord.files.first?.matches.map(\.line), [1])
    }

    func testRegexIsOffUnlessAsked() async throws {
        let literal = try await search(SearchOptions(text: "m.lk"))
        XCTAssertEqual(literal.matchCount, 0)
        let regex = try await search(SearchOptions(text: "m.lk", regex: true))
        XCTAssertEqual(regex.matchCount, 2)
    }

    func testHighlightsCountCharactersNotBytes() async throws {
        let results = try await search(SearchOptions(text: "come"))
        XCTAssertEqual(results.files.first?.matches.first?.ranges, [8..<12])
    }

    func testAQueryStartingWithADashIsText() async throws {
        let results = try await search(SearchOptions(text: "-x"))
        XCTAssertEqual(results.matchCount, 0)
    }

    func testInvalidRegexReportsTheError() async throws {
        do {
            _ = try await search(SearchOptions(text: "(", regex: true))
            XCTFail("expected an error")
        } catch let failure as SearchFailure {
            XCTAssertEqual(failure.message, "Invalid regular expression: unclosed group")
        }
    }

    func testSearchStopsAtTheLimit() async throws {
        let results = try await search(SearchOptions(text: "milk"), limit: 1)
        XCTAssertEqual(results.matchCount, 1)
        XCTAssertTrue(results.isLimited)
    }

    func testIncludeIgnoredSearchesGitignoredFiles() async throws {
        let results = try await search(SearchOptions(text: "milk", includeIgnored: true))
        XCTAssertEqual(Set(results.files.map(\.path)), ["notes/todo.md", "build/out.md"])
    }

}

final class LineMatchPreviewTests: XCTestCase {
    func testPreviewDropsIndentationAndKeepsHighlightsAligned() {
        let preview = LineMatch(line: 1, text: "    let milk = 1", ranges: [8..<12]).preview()
        XCTAssertEqual(preview.text, "let milk = 1")
        XCTAssertEqual(preview.ranges.map { String(Array(preview.text)[$0]) }, ["milk"])
    }

    func testPreviewCutsLongLinesBeforeAFarMatch() {
        let text = String(repeating: "x", count: 100) + " milk"
        let preview = LineMatch(line: 1, text: text, ranges: [101..<105]).preview(context: 10)
        XCTAssertTrue(preview.text.hasPrefix("…"))
        XCTAssertEqual(preview.ranges.map { String(Array(preview.text)[$0]) }, ["milk"])
    }
}
