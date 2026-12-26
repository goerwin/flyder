@testable import Flyder
import AppKit
import XCTest

@MainActor
final class SheetDialogsTests: XCTestCase {
    func testTheNameIsSelectedWhenTheSheetWaitsForAnotherOneToClose() async throws {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 500, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        defer { window.close() }
        let dialogs = SheetDialogs()
        dialogs.window = window

        let closing = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        closing.isReleasedWhenClosed = false
        window.beginSheet(closing, completionHandler: nil)
        let answer = Task.immediate {
            await dialogs.ask("New File", message: "", initial: "Untitled.md", selection: NSRange(location: 0, length: 8), button: "Create", label: "Name", width: 260)
        }
        window.endSheet(closing)

        let deadline = Date.now.addingTimeInterval(5)
        while !(window.attachedSheet?.firstResponder is NSTextView), Date.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        let sheet = try XCTUnwrap(window.attachedSheet)
        let editor = try XCTUnwrap(sheet.firstResponder as? NSTextView)
        editor.insertText("new", replacementRange: editor.selectedRange())
        window.endSheet(sheet, returnCode: .alertFirstButtonReturn)
        let name = await answer.value
        XCTAssertEqual(name, "new.md")
    }
}
