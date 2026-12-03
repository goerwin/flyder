// mouse move|down|drag|up <x> <y> [clicks]: one step of a real mouse drag at screen point x,y (top-left
// origin), so a test can check the screen between steps. `move` only moves there (hover). `drag` moves there gradually. `clicks`
// (default 1) is the click count: 2 for the second press of a double-click.
import CoreGraphics
import Foundation

let arguments = CommandLine.arguments
let point = CGPoint(x: Double(arguments[2])!, y: Double(arguments[3])!)
let clicks = arguments.count > 4 ? Int64(arguments[4])! : 1

func post(_ type: CGEventType, _ point: CGPoint) {
    let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)!
    event.setIntegerValueField(.mouseEventClickState, value: clicks)
    event.post(tap: .cghidEventTap)
    usleep(50_000)
}

switch arguments[1] {
case "move":
    post(.mouseMoved, point)
case "down":
    post(.mouseMoved, point)
    post(.leftMouseDown, point)
case "drag":
    let start = CGEvent(source: nil)!.location
    for step in 1...15 {
        let t = Double(step) / 15
        post(.leftMouseDragged, CGPoint(x: start.x + (point.x - start.x) * t, y: start.y + (point.y - start.y) * t))
    }
case "up":
    post(.leftMouseUp, point)
default:
    exit(1)
}
