import XCTest
@testable import FlyderCore

final class OpenMessageTests: XCTestCase {
    func testMessagesRoundTrip() {
        for message in [OpenMessage.open(["/notes", "/notes/a b.md"]), .open([]), .quit] {
            XCTAssertEqual(OpenMessage(data: message.data), message)
        }
    }

    func testUnknownOrMalformedDataIsRejected() {
        XCTAssertNil(OpenMessage(data: Data("nope".utf8)))
        XCTAssertNil(OpenMessage(data: Data(#"["delete", "/x"]"#.utf8)))
        XCTAssertNil(OpenMessage(data: Data(#"["quit", "/x"]"#.utf8)))
        XCTAssertNil(OpenMessage(data: Data("[]".utf8)))
    }
}
