import XCTest

@MainActor
final class FolderUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(files: [String: String]) throws {
        app.launchArguments = ["-FlyderTestFolder"]
        app.launchEnvironment["FLYDER_TEST_FILES"] = String(decoding: try JSONEncoder().encode(files), as: UTF8.self)
        app.launch()
    }

    private func relaunch() {
        app.terminate()
        app.launchArguments = ["-FlyderTestRelaunch"]
        app.launch()
    }

    private var text: XCUIElement { app.textViews["Text"] }
    private var drawer: XCUIElement { app.otherElements["Drawer"] }

    private func title(_ name: String) -> XCUIElement { app.navigationBars.staticTexts[name] }

    /// Taps a row in the drawer (opened with the Files button).
    private func openFromDrawer(_ name: String) {
        app.buttons["Files"].tap()
        app.buttons[name].firstMatch.tap()
    }

    /// Taps once the keyboard is up and `element` stops moving: rows at the bottom of the
    /// drawer move up with the keyboard, which the Simulator shows after the typed text arrives.
    private func tapWhenStill(_ element: XCUIElement) {
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        var frame = element.frame
        var stillFor = 0
        for _ in 0..<30 where stillFor < 3 {
            Thread.sleep(forTimeInterval: 0.1)
            stillFor = element.frame == frame ? stillFor + 1 : 0
            frame = element.frame
        }
        element.tap()
    }

    func testFirstLaunchAsksForAFolder() {
        app.launchArguments = ["-FlyderTestReset"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Open a folder from Files or iCloud Drive.\nFlyder remembers it, and the last file you had open."].exists)
        // The system folder picker runs in another process, out of the test's reach.
        XCTAssertTrue(app.buttons["Open Folder"].isHittable)
    }

    func testTheDrawerOpensFilesAndTheAppComesBackToTheLastOne() throws {
        try launch(files: ["todo.md": "- [ ] milk", "work/plan.md": "# Plan", "photo.png": "\u{0}\u{1}"])
        XCTAssertTrue(app.staticTexts["No File Open"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["More"].isEnabled, "no file, no file actions")

        openFromDrawer("todo.md")
        XCTAssertTrue(title("todo.md").waitForExistence(timeout: 5))
        XCTAssertEqual(text.value as? String, "- [ ] milk")

        // Folders open in place.
        app.buttons["Files"].tap()
        app.buttons["work"].tap()
        app.buttons["plan.md"].tap()
        XCTAssertTrue(title("plan.md").waitForExistence(timeout: 5))
        XCTAssertEqual(text.value as? String, "# Plan")

        // A drag from the left edge pulls the drawer out; a tap on the dimmed editor closes it.
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        XCTAssertTrue(app.buttons["New Note"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["New Note"].isHittable)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertFalse(app.buttons["New Note"].isHittable)

        // The filter finds files by a few of their letters; Recent holds the file before.
        app.buttons["Files"].tap()
        XCTAssertTrue(app.buttons["recent:todo.md"].exists)
        app.textFields["Filter"].tap()
        app.textFields["Filter"].typeText("pho")
        tapWhenStill(app.buttons["photo.png"])
        XCTAssertTrue(app.staticTexts["Not a Text File"].waitForExistence(timeout: 5))

        openFromDrawer("plan.md")
        XCTAssertTrue(title("plan.md").waitForExistence(timeout: 5))
        relaunch()
        XCTAssertTrue(title("plan.md").waitForExistence(timeout: 5), "back on the last file")
        XCTAssertEqual(text.value as? String, "# Plan")
    }

    func testNewNotesAndRenaming() throws {
        try launch(files: ["work/plan.md": "# Plan"])
        openFromDrawer("work")
        app.buttons["plan.md"].tap()

        app.buttons["Files"].tap()
        app.buttons["New Note"].tap()
        XCTAssertTrue(title("Untitled.md").waitForExistence(timeout: 5))
        text.typeText("Call Ana") // it has the keyboard already

        app.buttons["Hide Keyboard"].tap()
        app.buttons["More"].tap()
        app.buttons["Rename"].tap()
        app.textFields["Name"].typeText("calls") // replaces the selected "Untitled"
        app.alerts.buttons["Rename"].tap()
        XCTAssertTrue(title("calls.md").waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["work · Saved"].exists, "in plan.md's folder, saved before renaming")

        relaunch()
        XCTAssertTrue(title("calls.md").waitForExistence(timeout: 5))
        XCTAssertEqual(text.value as? String, "Call Ana")
    }

    func testEditingSavesAndSurvivesAKillRightAfterLeavingTheApp() throws {
        try launch(files: ["todo.md": "- [ ] milk"])
        openFromDrawer("todo.md")
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Saved"].exists)

        // A real touch below the text (an element tap() doesn't place the caret like a finger).
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap()
        text.typeText("\neggs")
        XCTAssertEqual(text.value as? String, "- [ ] milk\n- [ ] eggs", "Return continues the checklist")
        XCTAssertTrue(app.staticTexts["Editing"].exists)
        XCTAssertFalse(app.buttons["Files"].isHittable, "the bottom buttons step aside while typing")
        app.buttons["Checkbox"].tap()
        XCTAssertEqual(text.value as? String, "- [ ] milk\n- [x] eggs")
        app.buttons["Undo"].tap()
        XCTAssertEqual(text.value as? String, "- [ ] milk\n- [ ] eggs")
        app.buttons["Redo"].tap()
        XCTAssertEqual(text.value as? String, "- [ ] milk\n- [x] eggs")
        XCTAssertTrue(app.staticTexts["Saved"].waitForExistence(timeout: 5), "saved about a second after typing stops")

        text.typeText("!")
        XCUIDevice.shared.press(.home)
        relaunch()
        XCTAssertTrue(text.waitForExistence(timeout: 5), "reopened on the file")
        XCTAssertEqual(text.value as? String, "- [ ] milk\n- [x] eggs!")
    }

    func testHistoryRevertAndRecentlyDeleted() throws {
        try launch(files: ["todo.md": "- [ ] milk", "ideas.md": "x"])
        openFromDrawer("ideas.md")
        openFromDrawer("todo.md")
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap()
        text.typeText("\neggs")
        XCTAssertTrue(app.staticTexts["Saved"].waitForExistence(timeout: 5))
        app.buttons["Hide Keyboard"].tap()

        // History shows the file as it was before the first save; restoring brings it back.
        app.buttons["More"].tap()
        app.buttons["History"].tap()
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: 5))
        app.staticTexts["Before Flyder saved over it"].tap()
        XCTAssertTrue(app.staticTexts["- [ ] eggs"].exists, "the line restoring takes away")
        app.buttons["Restore This Version"].tap()
        XCTAssertTrue(app.staticTexts["Saved"].waitForExistence(timeout: 5))
        XCTAssertEqual(text.value as? String, "- [ ] milk")

        // Revert goes back to the text from when the file was opened: the same here, so it's off.
        app.buttons["More"].tap()
        XCTAssertFalse(app.buttons["Revert to Opened Version"].isEnabled)
        app.buttons["Delete"].tap()
        let confirm = app.staticTexts["You can restore it from Recently Deleted for 7 days."]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        app.buttons["Delete"].tap()
        XCTAssertTrue(title("ideas.md").waitForExistence(timeout: 5), "the most recent other file opens")

        app.buttons["Files"].tap()
        app.buttons["Recently Deleted"].tap()
        app.staticTexts["todo.md"].tap()
        app.buttons["Restore"].tap()
        XCTAssertTrue(title("todo.md").waitForExistence(timeout: 5))
        XCTAssertEqual(text.value as? String, "- [ ] milk")
    }
}
