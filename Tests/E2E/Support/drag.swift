// drag <toX> <toY> <path>...: drags files from a tiny helper window and drops them at
// screen point toX,toY (top-left origin), with real mouse events, like dragging from Finder.
import AppKit

let arguments = CommandLine.arguments
let target = CGPoint(x: Double(arguments[1])!, y: Double(arguments[2])!)
let urls = arguments.dropFirst(3).map { URL(fileURLWithPath: $0) as NSURL }

final class Source: NSView, NSDraggingSource {
    private var isDragging = false

    override func draw(_ dirtyRect: NSRect) {
        NSColor.systemBlue.setFill()
        bounds.fill()
    }

    override func mouseDragged(with event: NSEvent) {
        guard !isDragging else { return }
        isDragging = true
        let items = urls.map { url in
            let item = NSDraggingItem(pasteboardWriter: url)
            item.setDraggingFrame(NSRect(x: 0, y: 0, width: 32, height: 32), contents: nil)
            return item
        }
        beginDraggingSession(with: items, event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        exit(operation.isEmpty ? 1 : 0)
    }
}

func post(_ type: CGEventType, _ point: CGPoint) {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)!.post(tap: .cghidEventTap)
    usleep(30_000)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let screenHeight = NSScreen.screens[0].frame.height
let window = NSWindow(contentRect: NSRect(x: 40, y: screenHeight - 200, width: 80, height: 80), styleMask: [.borderless], backing: .buffered, defer: false)
window.level = .floating
window.contentView = Source()
window.orderFrontRegardless()

DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) {
    let start = CGPoint(x: 80, y: 160) // the window's center, top-left origin
    post(.mouseMoved, start)
    post(.leftMouseDown, start)
    for step in 1...20 {
        let t = Double(step) / 20
        post(.leftMouseDragged, CGPoint(x: start.x + (target.x - start.x) * t, y: start.y + (target.y - start.y) * t))
    }
    usleep(300_000)
    post(.leftMouseUp, target)
}
DispatchQueue.main.asyncAfter(deadline: .now() + 6) { exit(2) }
app.run()
