import XCTest

final class FolderUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testFirstLaunchAsksForAFolder() {
        let app = XCUIApplication()
        app.launchArguments = ["-FlyderTestReset"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Open a folder from Files or iCloud Drive.\nFlyder remembers it, and the last file you had open."].exists)
        // The system folder picker runs in another process, out of the test's reach.
        XCTAssertTrue(app.buttons["Open Folder"].isHittable)
    }

    func testTheFolderOpensItsFilesAndComesBackAfterRelaunch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-FlyderTestFolder"]
        let files = ["todo.md": "- [ ] milk", "work/plan.md": "# Plan", "photo.png": "\u{0}\u{1}"]
        app.launchEnvironment["FLYDER_TEST_FILES"] = String(decoding: try JSONEncoder().encode(files), as: UTF8.self)
        app.launch()

        XCTAssertTrue(app.navigationBars["Notes"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["work"].exists)
        app.buttons["todo.md"].tap()
        XCTAssertTrue(app.textViews["Text"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textViews["Text"].value as? String, "- [ ] milk")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["photo.png"].tap()
        XCTAssertTrue(app.staticTexts["Not a Text File"].waitForExistence(timeout: 5))

        app.terminate()
        app.launchArguments = ["-FlyderTestRelaunch"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Notes"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["todo.md"].exists)
    }

    func testEditingSavesAndSurvivesAKillRightAfterLeavingTheApp() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-FlyderTestFolder"]
        app.launchEnvironment["FLYDER_TEST_FILES"] = String(decoding: try JSONEncoder().encode(["todo.md": "- [ ] milk"]), as: UTF8.self)
        app.launch()
        app.buttons["todo.md"].tap()
        let text = app.textViews["Text"]
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Saved"].exists)

        // A real touch below the text (an element tap() doesn't place the caret like a finger).
        text.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap()
        text.typeText("\neggs")
        XCTAssertEqual(text.value as? String, "- [ ] milk\n- [ ] eggs", "Return continues the checklist")
        XCTAssertTrue(app.staticTexts["Editing"].exists)
        app.buttons["Checkbox"].tap()
        XCTAssertEqual(text.value as? String, "- [ ] milk\n- [x] eggs")
        app.buttons["Undo"].tap()
        XCTAssertEqual(text.value as? String, "- [ ] milk\n- [ ] eggs")
        app.buttons["Redo"].tap()
        XCTAssertEqual(text.value as? String, "- [ ] milk\n- [x] eggs")
        XCTAssertTrue(app.staticTexts["Saved"].waitForExistence(timeout: 5), "saved about a second after typing stops")

        text.typeText("!")
        XCUIDevice.shared.press(.home)
        app.terminate()
        app.launchArguments = ["-FlyderTestRelaunch"]
        app.launch()
        app.buttons["todo.md"].tap()
        XCTAssertEqual(app.textViews["Text"].value as? String, "- [ ] milk\n- [x] eggs!")
    }
}
