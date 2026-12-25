import XCTest
@testable import FlyderMobile

@MainActor
final class DrawerSwipeTests: XCTestCase {
    private let container = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 800))

    func testItOpensFromAnywhereInTheLeftHalf() {
        XCTAssertTrue(DrawerSwipe.canStart(at: CGPoint(x: 190, y: 400), on: container, in: container))
        XCTAssertFalse(DrawerSwipe.canStart(at: CGPoint(x: 210, y: 400), on: container, in: container))
    }

    func testSomethingThatCanStillScrollLeftKeepsTheDrag() {
        let scroll = UIScrollView(frame: container.bounds)
        scroll.contentSize = CGSize(width: 1000, height: 800)
        let cell = UIView(frame: scroll.bounds)
        scroll.addSubview(cell)
        container.addSubview(scroll)
        XCTAssertTrue(DrawerSwipe.canStart(at: CGPoint(x: 50, y: 400), on: cell, in: container))
        scroll.contentOffset.x = 30
        XCTAssertFalse(DrawerSwipe.canStart(at: CGPoint(x: 50, y: 400), on: cell, in: container))
    }

    func testDraggingTheCaretMovesTheCaret() throws {
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.frame = container.bounds
        window.addSubview(container)
        window.isHidden = false
        let text = UITextView(frame: container.bounds)
        text.text = "some words"
        container.addSubview(text)
        text.selectedRange = NSRange(location: 4, length: 0)
        let caret = text.convert(text.caretRect(for: text.selectedTextRange!.start), to: container)
        let point = CGPoint(x: caret.midX + 5, y: caret.midY)
        XCTAssertTrue(DrawerSwipe.canStart(at: point, on: text, in: container), "not typing")
        text.becomeFirstResponder()
        XCTAssertFalse(DrawerSwipe.canStart(at: point, on: text, in: container))
        XCTAssertTrue(DrawerSwipe.canStart(at: CGPoint(x: point.x, y: 400), on: text, in: container))
    }

    func testOnlyASidewaysDragToTheRightOpensIt() {
        XCTAssertTrue(DrawerSwipe.isOpening(CGPoint(x: 300, y: -200)))
        XCTAssertFalse(DrawerSwipe.isOpening(CGPoint(x: 200, y: 300)))
        XCTAssertFalse(DrawerSwipe.isOpening(CGPoint(x: -300, y: 0)))
    }
}
