// Prints where the caret at a text offset sits in Flyder's focused text view: "<above>\t<below>\t<height>\t<left>",
// the points between the caret's line and the editor's visible top and bottom edges, the
// line's height, and the points between the caret and the editor's left edge. Usage: caret_place <offset>.
import AppKit
import ApplicationServices

let arguments = CommandLine.arguments
guard arguments.count == 2, let offset = Int(arguments[1]),
      let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.goerwin.Flyder").first else { exit(1) }
func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
    var result: CFTypeRef?
    AXUIElementCopyAttributeValue(element, attribute as CFString, &result)
    return result
}
let text = value(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedUIElementAttribute) as! AXUIElement
let area = value(text, kAXParentAttribute) as! AXUIElement
var origin = CGPoint.zero, size = CGSize.zero
AXValueGetValue(value(area, kAXPositionAttribute) as! AXValue, .cgPoint, &origin)
AXValueGetValue(value(area, kAXSizeAttribute) as! AXValue, .cgSize, &size)
var range = CFRange(location: offset, length: 0)
var bounds: CFTypeRef?
guard AXUIElementCopyParameterizedAttributeValue(text, kAXBoundsForRangeParameterizedAttribute as CFString, AXValueCreate(.cfRange, &range)!, &bounds) == .success else { exit(2) }
var caret = CGRect.zero
AXValueGetValue(bounds as! AXValue, .cgRect, &caret)
print("\(Int(caret.minY - origin.y))\t\(Int(origin.y + size.height - caret.maxY))\t\(Int(caret.height))\t\(Int(caret.minX - origin.x))")
