import CoreGraphics
import Foundation

/// Holds a key like a person: key down, the pause before it repeats, autorepeat key downs
/// about 30 times a second, then key up.
/// Usage: hold <key code> <repeats> [shift]
let arguments = CommandLine.arguments
guard arguments.count >= 3, let code = CGKeyCode(arguments[1]), let repeats = Int(arguments[2]) else {
    print("usage: hold <key code> <repeats> [shift]")
    exit(1)
}
let flags: CGEventFlags = arguments.count > 3 && arguments[3] == "shift" ? .maskShift : []
let source = CGEventSource(stateID: .hidSystemState)

func post(down: Bool, repeating: Bool) {
    guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
    event.flags = flags
    if repeating { event.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
    event.post(tap: .cghidEventTap)
}

post(down: true, repeating: false)
Thread.sleep(forTimeInterval: 0.35)
for _ in 0..<repeats {
    post(down: true, repeating: true)
    Thread.sleep(forTimeInterval: 0.033)
}
post(down: false, repeating: false)
