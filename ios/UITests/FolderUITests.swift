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
        XCTAssertTrue(app.staticTexts["- [ ] milk"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.buttons["photo.png"].tap()
        XCTAssertTrue(app.staticTexts["Not a Text File"].waitForExistence(timeout: 5))

        app.terminate()
        app.launchArguments = ["-FlyderTestRelaunch"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Notes"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["todo.md"].exists)
    }
}
