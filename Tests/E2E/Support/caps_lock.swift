import CoreGraphics

/// Prints "on" or "off": whether Caps Lock is on. Typed text then comes out in capitals, so the
/// suites can't run with it on.
print(CGEventSource.flagsState(.combinedSessionState).contains(.maskAlphaShift) ? "on" : "off")
