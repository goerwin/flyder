// click <x> <y> [right]: a real mouse click at screen point x,y (top-left origin).
// System Events' `click at` presses the accessibility element instead, which
// doesn't trigger click actions like a table's single-click action.
import CoreGraphics
import Foundation

let arguments = CommandLine.arguments
let point = CGPoint(x: Double(arguments[1])!, y: Double(arguments[2])!)
let isRight = arguments.count > 3 && arguments[3] == "right"
let types: [CGEventType] = isRight ? [.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp]
for type in types {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: isRight ? .right : .left)!.post(tap: .cghidEventTap)
    usleep(50_000)
}
