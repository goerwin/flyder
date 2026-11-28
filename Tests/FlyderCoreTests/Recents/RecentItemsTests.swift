import XCTest
@testable import FlyderCore

final class RecentItemsTests: XCTestCase {
    func testNewestFirstWithoutDuplicatesUpToTen() {
        var recents = RecentItems()
        (1...12).forEach { recents.add("/\($0)") }
        recents.add("/5")
        XCTAssertEqual(recents.paths, ["/5", "/12", "/11", "/10", "/9", "/8", "/7", "/6", "/4", "/3"])
    }
}
