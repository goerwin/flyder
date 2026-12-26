import XCTest
import FlyderCore
@testable import Flyder

/// The config file read again as it changes on disk (F32).
@MainActor
final class SettingsControllerTests: XCTestCase {
    private var path: String!
    private var settings: SettingsController!
    private var errors: [String] = []

    override func setUp() async throws {
        _ = NSApplication.shared  // The config is checked against its menu.
        path = try Fixture(self).path("config.json")
        settings = SettingsController(path: path)
        settings.showError = { [unowned self] in errors.append($0.message) }
        try write(#"{"fontSize": 20}"#)
        settings.load()
    }

    /// Changes the file in place, and Flyder notices.
    private func write(_ text: String) throws {
        try Data(text.utf8).write(to: URL(fileURLWithPath: path))
        settings.reloadIfChanged()
    }

    private var fontSize: Double { Double(settings.config.editor.fontSize) }

    private func waitForTheEmptyCheck() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.7)) }

    func testAMistakeKeepsTheLastSettingsEvenIfTheFileWasEmptyForAMoment() throws {
        try write("")
        try write(#"{"fontSize": 22,"#)
        XCTAssertEqual(errors.count, 1)
        waitForTheEmptyCheck()
        XCTAssertEqual(fontSize, 20)
        XCTAssertEqual(errors.count, 1, "explained once")
    }

    func testAFileLeftEmptyOrDeletedGoesBackToTheDefaults() throws {
        try write("")
        waitForTheEmptyCheck()
        XCTAssertEqual(fontSize, 15)

        try write(#"{"fontSize": 20}"#)
        XCTAssertEqual(fontSize, 20, "right away")
        try FileManager.default.removeItem(atPath: path)
        settings.reloadIfChanged()
        waitForTheEmptyCheck()
        XCTAssertEqual(fontSize, 15)
    }
}
