// cursor: prints the mouse cursor shown on screen: "arrow", "iBeam", or "other".
import AppKit

_ = NSApplication.shared  // the built-in cursors are empty without it
func same(_ a: NSCursor?, _ b: NSCursor) -> Bool { a?.hotSpot == b.hotSpot && a?.image.size == b.image.size }
let shown = NSCursor.currentSystem
print(same(shown, .arrow) ? "arrow" : same(shown, .iBeam) ? "iBeam" : "other")
