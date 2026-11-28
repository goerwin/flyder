// click <x> <y>: a real left mouse click at screen point x,y (top-left origin).
// System Events' `click at` presses the accessibility element instead, which
// doesn't trigger click actions like a table's single-click action.
import CoreGraphics
import Foundation

let arguments = CommandLine.arguments
let point = CGPoint(x: Double(arguments[1])!, y: Double(arguments[2])!)
for type in [CGEventType.leftMouseDown, .leftMouseUp] {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)!.post(tap: .cghidEventTap)
    usleep(50_000)
}
