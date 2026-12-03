import XCTest
@testable import FlyderCore

final class LineChangesTests: XCTestCase {
    private func counts(_ old: String, _ new: String) -> [Int] {
        let changes = LineChanges(from: old, to: new)
        return [changes.added, changes.removed]
    }

    func testCountsAddedAndRemovedLines() {
        XCTAssertEqual(counts("a\nb\nc", "a\nB\nc\nd"), [2, 1])
        XCTAssertEqual(counts("a\n", "a\n"), [0, 0])
        XCTAssertEqual(counts("", "a\nb"), [2, 1], "the empty line is replaced")
    }
}
