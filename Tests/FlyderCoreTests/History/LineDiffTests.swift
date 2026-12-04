import XCTest
@testable import FlyderCore

final class LineDiffTests: XCTestCase {
    private func diff(_ old: String, _ new: String) -> [String] {
        LineDiff(from: old, to: new).lines.map { line in
            let mark = switch line.kind { case .kept: " "; case .added: "+"; case .removed: "-" }
            return mark + line.text
        }
    }

    func testAChangedLineShowsTheOldTextThenTheNew() {
        XCTAssertEqual(diff("a\nb\nc", "a\nB\nc"), [" a", "-b", "+B", " c"])
    }

    func testLinesAddedOrRemovedAtTheEdges() {
        XCTAssertEqual(diff("b", "a\nb\nc"), ["+a", " b", "+c"])
        XCTAssertEqual(diff("a\nb\nc", "b"), ["-a", " b", "-c"])
        XCTAssertEqual(diff("", "a"), ["-", "+a"], "the empty line is replaced")
    }

    func testCountsMatchLineChanges() {
        let (old, new) = ("one\ntwo\nthree\nfour\n", "zero\none\nthree\n4\nfive")
        let lines = LineDiff(from: old, to: new).lines
        let changes = LineChanges(from: old, to: new)
        XCTAssertEqual(lines.filter { $0.kind == .added }.count, changes.added)
        XCTAssertEqual(lines.filter { $0.kind == .removed }.count, changes.removed)
        XCTAssertEqual(lines.filter { $0.kind != .removed }.map(\.text), LineDiff.lines(new))
        XCTAssertEqual(lines.filter { $0.kind != .added }.map(\.text), LineDiff.lines(old))
    }
}
