import XCTest
@testable import FlyderMobile

final class DrawerSettleTests: XCTestCase {
    func testAFlickDecidesWhereverTheDrawerIs() {
        XCTAssertTrue(DrawerSettle.opens(position: 40, width: 300, velocity: 500, stillFor: 0))
        XCTAssertFalse(DrawerSettle.opens(position: 260, width: 300, velocity: -500, stillFor: 0))
    }

    func testWithoutAFlickHalfwayDecides() {
        XCTAssertTrue(DrawerSettle.opens(position: 160, width: 300, velocity: 100, stillFor: 0))
        XCTAssertFalse(DrawerSettle.opens(position: 140, width: 300, velocity: -100, stillFor: 0))
    }

    func testAPauseBeforeLettingGoCancelsTheFlick() {
        XCTAssertFalse(DrawerSettle.opens(position: 100, width: 300, velocity: 800, stillFor: 0.3))
        XCTAssertTrue(DrawerSettle.opens(position: 200, width: 300, velocity: -800, stillFor: 0.3))
    }
}
