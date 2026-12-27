import XCTest

@MainActor
final class FolderUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
    }

    /// - Parameters:
    ///   - speech: what voice notes hear.
    ///   - note: the file voice notes go to.
    private func launch(files: [String: String], speech: String = "", note: String? = nil) throws {
        app.launchArguments = ["-FlyderTestFolder"]
        app.launchEnvironment["FLYDER_TEST_NOTE"] = note
        app.launchEnvironment["FLYDER_TEST_SPEECH"] = speech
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

        // A drag to the right pulls the drawer out; a tap on the dimmed editor closes it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)))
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
        app.buttons["Undo"].tap()
        XCTAssertEqual(text.value as? String, "- [ ] milk\n- [ ] ")
        app.buttons["Redo"].tap()
        XCTAssertEqual(text.value as? String, "- [ ] milk\n- [ ] eggs")
        XCTAssertTrue(app.staticTexts["Saved"].waitForExistence(timeout: 5), "saved about a second after typing stops")

        text.typeText("!")
        XCUIDevice.shared.press(.home)
        relaunch()
        XCTAssertTrue(text.waitForExistence(timeout: 5), "reopened on the file")
        XCTAssertEqual(text.value as? String, "- [ ] milk\n- [ ] eggs!")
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

    func testVoiceNotesGoToTheDefaultNote() throws {
        try launch(files: ["todo.md": "- [ ] milk", "inbox.md": "older"], speech: "Llamar a Ana mañana", note: "inbox.md")
        openFromDrawer("todo.md")

        app.buttons["Voice Note"].tap()
        XCTAssertTrue(app.staticTexts["To inbox.md"].waitForExistence(timeout: 5))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Added to inbox.md"].waitForExistence(timeout: 5))
        XCTAssertTrue(title("todo.md").exists, "stays on the open file")
        app.buttons["Open"].tap()
        XCTAssertTrue(title("inbox.md").waitForExistence(timeout: 5))
        let saved = try XCTUnwrap(text.value as? String)
        XCTAssertNotNil(saved.wholeMatch(of: /# \d{4}\/\d\d\/\d\d - \d\d:\d\d\n\nLlamar a Ana mañana\n\nolder/), saved)

        // The next one also shows in the note on screen, and Undo takes it out.
        app.buttons["Voice Note"].tap()
        XCTAssertTrue(app.staticTexts["To inbox.md"].waitForExistence(timeout: 5))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Added to inbox.md"].waitForExistence(timeout: 5))
        XCTAssertEqual((text.value as? String)?.components(separatedBy: "Llamar").count, 3)
        app.buttons["Undo"].tap()
        XCTAssertTrue(app.staticTexts["Added to inbox.md"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(text.value as? String, saved)

        // Cancel leaves no trace; the two others are in Recordings.
        app.buttons["Voice Note"].tap()
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Save"].waitForNonExistence(timeout: 5))
        app.buttons["Files"].tap()
        app.buttons["Recordings"].tap()
        XCTAssertTrue(app.navigationBars["Recordings"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(identifier: "Recording Actions").count, 2)
        app.buttons["Recording Actions"].firstMatch.tap()
        app.buttons["Transcribe Again"].tap()
        app.buttons["In English"].tap()
        XCTAssertTrue(app.staticTexts["English: Llamar a Ana mañana"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        XCTAssertTrue((text.value as? String)?.contains("English: Llamar a Ana") == true)

        app.buttons["Files"].tap()
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        app.swipeUp()
        let rows = app.collectionViews.firstMatch.descendants(matching: .any)
        for row in ["Default Note, inbox.md", "Microphone, Allowed", "Apple, Built in. English or Spanish, one per note."] {
            XCTAssertTrue(rows[row].exists, "\(row) in \(app.collectionViews.firstMatch.debugDescription)")
        }

        // Another engine, used from the next note on.
        app.buttons["Download Parakeet"].tap()
        let parakeet = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Parakeet'")).firstMatch
        XCTAssertTrue(app.buttons["Delete Parakeet"].waitForExistence(timeout: 5))
        XCTAssertTrue(parakeet.isSelected)
        app.buttons["Done"].tap()
        app.buttons["Voice Note"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Added to inbox.md"].waitForExistence(timeout: 5))
        XCTAssertTrue((text.value as? String)?.contains("\n\nParakeet: Llamar a Ana mañana\n") == true)

        app.buttons["Files"].tap()
        app.buttons["Recordings"].tap()
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Parakeet: Llamar'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["0:01 · Parakeet"].waitForExistence(timeout: 5))
        app.swipeDown(velocity: .fast)
        app.buttons["Done"].tap()

        app.buttons["Files"].tap()
        app.buttons["Settings"].tap()
        app.buttons["Delete Parakeet"].tap()
        app.buttons["Delete Download"].tap()
        XCTAssertTrue(app.buttons["Download Parakeet"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Apple'")).firstMatch.isSelected)

        // Cohere can be told the language, so transcribing again asks which.
        app.buttons["Download Cohere"].tap()
        XCTAssertTrue(app.buttons["Delete Cohere"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.buttons["Files"].tap()
        app.buttons["Recordings"].tap()
        app.buttons["Recording Actions"].firstMatch.tap()
        app.buttons["Transcribe Again"].tap()
        app.buttons["In Spanish"].tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Cohere: Llamar'")).firstMatch.waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        app.buttons["Files"].tap()
        app.buttons["Settings"].tap()
        rows["Default Note, inbox.md"].tap()
        XCTAssertTrue(app.buttons["Choose File"].waitForExistence(timeout: 5))
    }

    func testTheFirstVoiceNoteAsksForAFileAnywhereAndItsWholeTextOpens() throws {
        let speech = "Llamar a Ana. " + String(repeating: "Comprar leche, huevos y pan. ", count: 60) + "Fin."
        try launch(files: ["todo.md": "- [ ] milk"], speech: speech)
        app.buttons["Voice Note"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Choose File"].waitForExistence(timeout: 5))

        // The system's own file sheet, on a place outside the open folder.
        app.buttons["New File"].tap()
        let save = app.buttons["DOCPicker.actionButton"]
        XCTAssertTrue(save.waitForExistence(timeout: 20))
        save.tap()
        // Left by an earlier run.
        if app.buttons["Replace"].waitForExistence(timeout: 2) { app.buttons["Replace"].tap() }
        XCTAssertTrue(app.staticTexts["Added to Voice Notes.md"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Open"].exists, "Flyder only opens files of its folder")

        // The next launch still finds it after the save.
        relaunch()
        XCTAssertTrue(app.buttons["Files"].waitForExistence(timeout: 5))

        app.buttons["Files"].tap()
        app.buttons["Recordings"].tap()
        XCTAssertTrue(app.buttons["Saved to Voice Notes.md"].waitForExistence(timeout: 5))
        app.buttons.containing(NSPredicate(format: "label CONTAINS 'Llamar a Ana'")).firstMatch.tap()
        let whole = app.scrollViews.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'Fin.'")).firstMatch
        XCTAssertTrue(whole.waitForExistence(timeout: 5))
        for _ in 0..<6 where whole.frame.maxY > app.frame.maxY { app.swipeUp() }
        XCTAssertLessThan(whole.frame.maxY, app.frame.maxY, "scrolls to its end")

        // Deleting it closes its text too.
        app.buttons["Recording Actions"].firstMatch.tap()
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.staticTexts["No Recordings"].waitForExistence(timeout: 5))
        XCTAssertTrue(whole.waitForNonExistence(timeout: 5))
    }
}
