import XCTest
import OffscreenUI
@testable import Flyder

/// The look every button and button group shares.
@MainActor
final class ButtonGroupTests: XCTestCase {
    private func show(_ view: NSView) -> OffscreenWindow {
        let content = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(view)
        view.topAnchor.constraint(equalTo: content.topAnchor).isActive = true
        view.leadingAnchor.constraint(equalTo: content.leadingAnchor).isActive = true
        return OffscreenWindow(content, width: 600, height: 100)
    }

    func testAHoveredButtonFillsItsPartOfTheBox() {
        for (hovered, other) in [(0, 1), (1, 0)] {
            let buttons = [FlatButton(symbol: "arrow.up", label: "Up"), FlatButton(symbol: "arrow.down", label: "Down")]
            let group = ButtonGroup(buttons)
            let host = show(group)
            let before = host.drawing(of: group)
            host.hover(buttons[hovered])
            let after = host.drawing(of: group)
            func changes(_ button: NSView, _ x: CGFloat, _ y: CGFloat) -> Bool {
                let point = NSPoint(x: button.frame.minX + x, y: y)
                return before.pixel(at: point) != after.pixel(at: point)
            }
            for (x, y) in [(14, 1.5), (14, 26), (1.5, 14), (26, 14)] {
                XCTAssertTrue(changes(buttons[hovered], x, y), "no gap at \(x), \(y)")
            }
            XCTAssertFalse(changes(buttons[other], 14, 1.5))
            let corner = NSPoint(x: hovered == 0 ? 0 : group.bounds.width - 0.5, y: 0)
            XCTAssertEqual(before.pixel(at: corner), after.pixel(at: corner), "cut by the box's rounded corner")
        }
    }

    func testIconsWordsAndBothAreEquallyTall() {
        for size in [UISize.small, .medium] {
            let buttons = [
                FlatButton(symbol: "arrow.up", label: "Up", size: size), FlatButton(title: "Reload", size: size),
                FlatButton(title: "Reload", symbol: "arrow.clockwise", size: size)
            ]
            let group = ButtonGroup(buttons, size: size)
            _ = show(group)
            XCTAssertEqual(group.frame.height, size.height)
            for button in buttons { XCTAssertEqual(button.frame.height, size.height) }
            XCTAssertEqual(buttons[0].frame.width, size.height, "an icon is a square")
            XCTAssertGreaterThan(buttons[2].frame.width, buttons[1].frame.width + size.text, "room for the icon and the words")
        }
    }

    func testALoneIconIsInTheMiddle() throws {
        for symbol in ["arrow.up", "chevron.right", "chevron.down", "xmark"] {
            let button = FlatButton(symbol: symbol, label: symbol)
            let host = show(button)
            for scale in [1, 2] as [CGFloat] {
                let icon = try XCTUnwrap(host.drawing(of: button, scale: scale).bounds { $0.alpha > 60 })
                // Half a pixel off is as close as an odd number of pixels gets to the middle of 28.
                let accuracy = 0.5 / scale + 0.05
                XCTAssertEqual(icon.midX, button.bounds.midX, accuracy: accuracy, "\(symbol) at \(scale)x")
                XCTAssertEqual(icon.midY, button.bounds.midY, accuracy: accuracy, "\(symbol) at \(scale)x")
            }
        }
    }
}
