import XCTest
@testable import FlyderEditor

final class CaretScrollTests: XCTestCase {
    /// Lines 20pt tall, a 200pt view (10 lines), a 2000pt document, 2 lines of room.
    private func target(line: Int, top: CGFloat, height: CGFloat = 200, margin: CGFloat = 40) -> CGFloat {
        let y = CGFloat(line) * 20
        return CaretScroll.target(caret: y...(y + 20), top: top, height: height, contentHeight: 2000, margin: margin)
    }

    func testACaretWithRoomAroundItDoesNotScroll() {
        XCTAssertEqual(target(line: 14, top: 200), 200)
    }

    func testMovingDownKeepsLinesVisibleBelowTheCaret() {
        // Line 18 ends at 380; with 2 lines below, the view ends at 420.
        XCTAssertEqual(target(line: 18, top: 200), 220)
    }

    func testMovingUpKeepsLinesVisibleAboveTheCaret() {
        XCTAssertEqual(target(line: 11, top: 200), 180)
    }

    func testTheDocumentEdgesStopTheScroll() {
        XCTAssertEqual(target(line: 0, top: 200), 0)
        XCTAssertEqual(target(line: 99, top: 0), 1800)
    }

    func testAShortViewShrinksTheRoomSoTheCaretStaysVisible() {
        // 60pt tall: only 20pt is left on each side of the caret.
        XCTAssertEqual(target(line: 10, top: 0, height: 60), 180)
    }

    func testAScrollStartsAndEndsWhereAsked() {
        XCTAssertEqual(CaretScroll.position(from: 100, to: 300, viewport: 200, progress: 0), 100)
        XCTAssertEqual(CaretScroll.position(from: 100, to: 300, viewport: 200, progress: 1), 300)
        XCTAssertEqual(CaretScroll.position(from: 100, to: 300, viewport: 200, progress: 1.5), 300)
    }

    func testAScrollSlowsDownIntoItsTarget() {
        let half = CaretScroll.position(from: 0, to: 100, viewport: 200, progress: 0.5)
        XCTAssertGreaterThan(half, 80)
        XCTAssertLessThan(half, 100)
    }

    func testALongJumpSkipsTheMiddle() {
        let positions = stride(from: 0.0, through: 1, by: 0.01).map { CaretScroll.position(from: 0, to: 10_000, viewport: 200, progress: $0) }
        XCTAssertFalse(positions.contains { $0 > 150 && $0 < 9_850 })
        XCTAssertEqual(positions, positions.sorted())
        let up = CaretScroll.position(from: 10_000, to: 0, viewport: 200, progress: 0.2)
        XCTAssertGreaterThan(up, 9_850)
    }
}
