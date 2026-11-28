// Prints the focused text view's styled runs in Flyder, one per line:
// "<start>\t<length>\t<color as rrggbbaa>\t<font name>\t<font size>". System Events can't read text styles.
import AppKit
import ApplicationServices

guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.goerwin.Flyder").first else { exit(1) }
let element = AXUIElementCreateApplication(app.processIdentifier)
var focused: CFTypeRef?
AXUIElementCopyAttributeValue(element, kAXFocusedUIElementAttribute as CFString, &focused)
let text = focused as! AXUIElement
var count: CFTypeRef?
AXUIElementCopyAttributeValue(text, kAXNumberOfCharactersAttribute as CFString, &count)
var range = CFRange(location: 0, length: (count as? Int) ?? 0)
let rangeValue = AXValueCreate(.cfRange, &range)!
var value: CFTypeRef?
guard AXUIElementCopyParameterizedAttributeValue(text, kAXAttributedStringForRangeParameterizedAttribute as CFString, rangeValue, &value) == .success,
      let styled = value as? NSAttributedString else { exit(2) }
styled.enumerateAttributes(in: NSRange(location: 0, length: styled.length)) { attributes, range, _ in
    var hex = "-"
    if let color = attributes[NSAttributedString.Key("AXForegroundColor")],
       let rgb = NSColor(cgColor: color as! CGColor)?.usingColorSpace(.sRGB) {
        hex = String(format: "%02x%02x%02x%02x", Int(rgb.redComponent * 255), Int(rgb.greenComponent * 255), Int(rgb.blueComponent * 255), Int(rgb.alphaComponent * 255))
    }
    let font = attributes[NSAttributedString.Key("AXFont")] as? [String: Any]
    let size = (font?["AXFontSize"] as? NSNumber).map { "\($0.intValue)" } ?? "-"
    print("\(range.location)\t\(range.length)\t\(hex)\t\(font?["AXFontName"] as? String ?? "-")\t\(size)")
}
