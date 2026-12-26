import AppKit

/// A view in a window that is never on screen, used like a person would: keys go through
/// macOS's key bindings (as typed on a keyboard), clicks are mouse events, and menu commands
/// go up the responder chain the way their menu items do.
///
/// The window says it's the key window, so views draw as they do in the active window.
/// Smooth scrolling and other display-driven animations don't run: check those end to end.
@MainActor
public final class OffscreenWindow {
    public let window: NSWindow

    public init(_ view: NSView, width: CGFloat, height: CGFloat) {
        _ = NSApplication.shared
        window = KeyWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: false)
        // Fixed colors, so checks of what's drawn don't depend on the Mac's settings.
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
    }

    /// Uses a window the app made, without showing it. (It isn't the key window, so its editor
    /// draws no caret.)
    public init(using window: NSWindow) {
        _ = NSApplication.shared
        self.window = window
        window.contentView?.layoutSubtreeIfNeeded()
    }

    public var firstResponder: NSResponder? { window.firstResponder }

    public func focus(_ view: NSView) {
        window.makeFirstResponder(view)
    }

    // MARK: Keyboard

    /// Presses a shortcut like "opt+shift+left", "cmd+backspace", "ctrl+opt+fn+delete" or "a".
    public func press(_ shortcut: String) {
        var parts = shortcut.split(separator: "+").map(String.init)
        let name = parts.removeLast()
        var modifiers: NSEvent.ModifierFlags = []
        for part in parts {
            switch part {
            case "cmd": modifiers.insert(.command)
            case "opt": modifiers.insert(.option)
            case "ctrl": modifiers.insert(.control)
            case "shift": modifiers.insert(.shift)
            case "fn": modifiers.insert(.function)
            default: preconditionFailure("unknown modifier \(part)")
            }
        }
        var (code, characters, isFunctionKey) = Self.keys[name] ?? (0, name, false)
        // Shift+Tab types a back tab.
        if name == "tab", modifiers.contains(.shift) { characters = String(UnicodeScalar(UInt16(NSBackTabCharacter))!) }
        if isFunctionKey { modifiers.insert(.function) }
        if (123...126).contains(code) { modifiers.insert(.numericPad) }
        send(code: code, characters: characters, modifiers: modifiers)
    }

    /// Presses `count` times.
    public func press(_ shortcut: String, times count: Int) {
        for _ in 0..<count { press(shortcut) }
    }

    /// Types `text` one key at a time.
    public func type(_ text: String) {
        for character in text { send(code: character == " " ? 49 : 0, characters: String(character), modifiers: []) }
    }

    /// Runs a command the way its menu item does: up the responder chain from the focus.
    public func choose(_ action: Selector) {
        let handled = window.firstResponder?.tryToPerform(action, with: nil) ?? false
        precondition(handled, "nothing handles \(action)")
        endEvent()
    }

    private func send(code: UInt16, characters: String, modifiers: NSEvent.ModifierFlags) {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        )!
        // Through the event queue, so `NSApp.currentEvent` is this one, as for a real key.
        NSApp.postEvent(event, atStart: true)
        window.sendEvent(NSApp.nextEvent(matching: .keyDown, until: Date(), inMode: .default, dequeue: true) ?? event)
        endEvent()
    }

    /// Lets the run loop turn once, as it does after each real event (it ends the undo group).
    public func endEvent() {
        RunLoop.main.run(mode: .default, before: Date())
    }

    private static func key(_ code: UInt16, _ unicode: Int, function: Bool = true) -> (UInt16, String, Bool) {
        (code, String(UnicodeScalar(UInt16(unicode))!), function)
    }

    private static let keys: [String: (UInt16, String, Bool)] = [
        "left": key(123, NSLeftArrowFunctionKey), "right": key(124, NSRightArrowFunctionKey),
        "up": key(126, NSUpArrowFunctionKey), "down": key(125, NSDownArrowFunctionKey),
        "home": key(115, NSHomeFunctionKey), "end": key(119, NSEndFunctionKey),
        "pageup": key(116, NSPageUpFunctionKey), "pagedown": key(121, NSPageDownFunctionKey),
        "delete": key(117, NSDeleteFunctionKey), "backspace": key(51, 0x7F, function: false),
        "enter": key(36, 0x0D, function: false), "tab": key(48, 0x09, function: false),
        "escape": key(53, 0x1B, function: false), "space": key(49, 0x20, function: false),
    ]

    // MARK: Mouse

    /// Clicks `count` times at `point` in `view`, optionally dragging to `target` (also in
    /// `view`) before letting go. Only in a window this class made.
    public func click(_ point: NSPoint, in view: NSView, count: Int = 1, dragTo target: NSPoint? = nil, modifiers: NSEvent.ModifierFlags = []) {
        guard let window = window as? KeyWindow else { preconditionFailure("clicks at a point need the window made by init(_:width:height:)") }
        let start = view.convert(point, to: nil)
        let end = target.map { view.convert($0, to: nil) }
        func event(_ type: NSEvent.EventType, _ at: NSPoint, _ clicks: Int) -> NSEvent {
            mouseEvent(type, at: at, clicks: clicks, modifiers: modifiers)
        }
        for clicks in 1...count {
            var rest: [NSEvent] = []
            if clicks == count, let end {
                for step in 1...5 {
                    let t = CGFloat(step) / 5
                    rest.append(event(.leftMouseDragged, NSPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t), clicks))
                }
            }
            rest.append(event(.leftMouseUp, clicks == count ? end ?? start : start, clicks))
            // To the view under the mouse, as the window would send it. (Through the window,
            // the first click would only activate it, as it isn't really the active one.)
            guard let target = self.view(at: start) else { return }
            // Views that track the press themselves ask the window for the rest; the others
            // get them one by one below.
            window.mouseEvents = rest
            target.mouseDown(with: event(.leftMouseDown, start, clicks))
            while !window.mouseEvents.isEmpty {
                let next = window.mouseEvents.removeFirst()
                next.type == .leftMouseDragged ? target.mouseDragged(with: next) : target.mouseUp(with: next)
            }
            endEvent()
        }
    }

    /// Clicks a button. macOS doesn't track presses on buttons in a window that was never shown,
    /// so this checks that the mouse would reach it and runs its action.
    public func click(_ button: NSButton) {
        button.window?.layoutIfNeeded()
        let center = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
        precondition(view(at: center) === button, "the mouse can't reach \(button)")
        button.performClick(nil)
        endEvent()
    }

    /// Moves the mouse onto `view`, or off it.
    public func hover(_ view: NSView, _ isOver: Bool = true) {
        let event = NSEvent.enterExitEvent(
            with: isOver ? .mouseEntered : .mouseExited, location: view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil),
            modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil
        )!
        isOver ? view.mouseEntered(with: event) : view.mouseExited(with: event)
        endEvent()
    }

    /// The view the mouse was pressed on, until it's let go.
    private var pressed: NSView?

    /// Presses the mouse at `point` in `view` and holds it, to check things mid-drag with
    /// `drag(to:in:)` and `release(at:in:)`. Only for views that don't track the press
    /// themselves (the others wait for the release inside the press: use `click`).
    public func press(at point: NSPoint, in view: NSView) {
        let location = view.convert(point, to: nil)
        pressed = self.view(at: location)
        pressed?.mouseDown(with: mouseEvent(.leftMouseDown, at: location))
        endEvent()
    }

    public func drag(to point: NSPoint, in view: NSView) {
        pressed?.mouseDragged(with: mouseEvent(.leftMouseDragged, at: view.convert(point, to: nil)))
        endEvent()
    }

    public func release(at point: NSPoint, in view: NSView) {
        pressed?.mouseUp(with: mouseEvent(.leftMouseUp, at: view.convert(point, to: nil)))
        pressed = nil
        endEvent()
    }

    /// The view under a window point.
    private func view(at location: NSPoint) -> NSView? {
        let frame = window.contentView!.superview!
        return frame.hitTest(frame.convert(location, from: nil))
    }

    /// With the real time: views compare it with the last click's.
    private func mouseEvent(_ type: NSEvent.EventType, at location: NSPoint, clicks: Int = 1, modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(
            with: type, location: location, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: clicks, pressure: 1
        )!
    }

    // MARK: What's drawn

    /// `view` as drawn, in points from its top-left corner.
    /// - Parameter scale: pixels per point, 2 on Retina. By default, this Mac's screen's.
    public func drawing(of view: NSView, scale: CGFloat? = nil) -> Drawing {
        view.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        var rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        if let scale {
            rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * scale), pixelsHigh: Int(view.bounds.height * scale), bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            )!
            rep.size = view.bounds.size
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        return Drawing(rep: rep, size: view.bounds.size)
    }

    /// Lets the views work (background tasks, timers) until `condition` holds, for up to 2 s.
    @discardableResult
    public func wait(until condition: () -> Bool) -> Bool {
        let deadline = Date(timeIntervalSinceNow: 2)
        while !condition(), Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
        return condition()
    }
}

/// Says it's the key window, as views draw their active look (and the editor its caret) only in one.
private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }

    /// The rest of the click being made, for views that track it. Not sent through the app's
    /// event queue: on GitHub's Macs, events came back from it at another place now and then.
    var mouseEvents: [NSEvent] = []

    override func nextEvent(matching mask: NSEvent.EventTypeMask, until expiration: Date?, inMode mode: RunLoop.Mode, dequeue: Bool) -> NSEvent? {
        guard let index = mouseEvents.firstIndex(where: { mask.contains(NSEvent.EventTypeMask(type: $0.type)) }) else {
            return super.nextEvent(matching: mask, until: expiration, inMode: mode, dequeue: dequeue)
        }
        return dequeue ? mouseEvents.remove(at: index) : mouseEvents[index]
    }
}

public struct Pixel: Equatable, Sendable {
    public var red, green, blue, alpha: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8 = 255) {
        (self.red, self.green, self.blue, self.alpha) = (red, green, blue, alpha)
    }
}

/// A drawn image of a view, read in points from its top-left corner.
public struct Drawing {
    public let rep: NSBitmapImageRep
    public let size: NSSize

    private var scale: CGFloat { CGFloat(rep.pixelsWide) / size.width }

    /// Visits each pixel with its position in points.
    private func forEach(_ body: (Pixel, CGFloat, CGFloat) -> Void) {
        let rep = rep.converting(to: .sRGB, renderingIntent: .default) ?? rep
        guard let data = rep.bitmapData, rep.bitsPerSample == 8, rep.samplesPerPixel >= 3 else { return }
        let step = rep.bitsPerPixel / 8, row = rep.bytesPerRow, alpha = rep.hasAlpha
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                let p = data + y * row + x * step
                let pixel = Pixel(red: p[0], green: p[1], blue: p[2], alpha: alpha ? p[3] : 255)
                body(pixel, CGFloat(x) / scale, CGFloat(y) / scale)
            }
        }
    }

    /// The color at a point.
    public func pixel(at point: NSPoint) -> Pixel {
        let rep = rep.converting(to: .sRGB, renderingIntent: .default) ?? rep
        let color = rep.colorAt(x: Int(point.x * scale), y: Int(point.y * scale))?.usingColorSpace(.sRGB) ?? .clear
        func byte(_ value: CGFloat) -> UInt8 { UInt8((value * 255).rounded()) }
        return Pixel(red: byte(color.redComponent), green: byte(color.greenComponent), blue: byte(color.blueComponent), alpha: byte(color.alphaComponent))
    }

    /// The smallest rectangle around the pixels matching `matches`, in points.
    public func bounds(_ matches: (Pixel) -> Bool) -> NSRect? {
        var minX = CGFloat.infinity, minY = CGFloat.infinity, maxX = -CGFloat.infinity, maxY = -CGFloat.infinity
        forEach { pixel, x, y in
            guard matches(pixel) else { return }
            (minX, minY, maxX, maxY) = (min(minX, x), min(minY, y), max(maxX, x), max(maxY, y))
        }
        guard minX.isFinite else { return nil }
        return NSRect(x: minX, y: minY, width: maxX - minX + 1 / scale, height: maxY - minY + 1 / scale)
    }

    /// The share of pixels matching `matches`, from 0 to 1.
    public func share(_ matches: (Pixel) -> Bool) -> Double {
        var count = 0, total = 0
        forEach { pixel, _, _ in
            total += 1
            if matches(pixel) { count += 1 }
        }
        return total == 0 ? 0 : Double(count) / Double(total)
    }
}

extension NSView {
    /// The first view of `type` in this view's tree (itself included), depth first.
    public func firstDescendant<T: NSView>(of type: T.Type) -> T? {
        if let view = self as? T { return view }
        return subviews.lazy.compactMap { $0.firstDescendant(of: type) }.first
    }

    /// Every view of `type` in this view's tree (itself included), depth first.
    public func allDescendants<T: NSView>(of type: T.Type) -> [T] {
        ((self as? T).map { [$0] } ?? []) + subviews.flatMap { $0.allDescendants(of: type) }
    }
}
