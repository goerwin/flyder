import XCTest
@testable import Flyder

/// docs/COMMANDS.md matches the app's menus, so a forgotten `make docs` fails the tests.
@MainActor
final class CommandsDocTests: XCTestCase {
    func testTheCommandsDocMatchesTheMenus() throws {
        let doc = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../docs/COMMANDS.md")
        _ = NSApplication.shared // the menus set its Window menu
        let menu = MainMenu.make(delegate: AppDelegate())
        XCTAssertEqual(try String(contentsOf: doc, encoding: .utf8), CommandsDoc.markdown(MenuCommands.all(in: menu)),
                       "docs/COMMANDS.md is out of date: run make docs")
    }
}
