import XCTest
@testable import FlyderMobile

final class TextChangeTests: XCTestCase {
    func testKeepsTheCaretInItsTextWhenOtherTextChanges() {
        let added = TextChange(from: "older", to: "new\n\nolder")
        XCTAssertEqual(added.range, NSRange(location: 0, length: 0))
        XCTAssertEqual(added.moved(3), 8)
        XCTAssertEqual(added.moved(0), 0, "at the very top it stays there")
        let removed = TextChange(from: "new\n\nolder", to: "older")
        XCTAssertEqual(removed.moved(8), 3)
        XCTAssertEqual(removed.moved(2), 0, "its text is gone")
        XCTAssertEqual(TextChange(from: "one two", to: "one 2").moved(2), 2)
    }

    func testNeverSplitsAnEmoji() {
        // 😀 and 😁 share their first half; 😀 and 🨀 share their second.
        for (old, new) in [("a😀b", "a😁b"), ("a😀b", "a🨀b")] {
            let change = TextChange(from: old, to: new)
            XCTAssertEqual(change.range, NSRange(location: 1, length: 2))
            XCTAssertEqual((old as NSString).replacingCharacters(in: change.range, with: change.text), new)
        }
    }
}
