import XCTest
@testable import FlyderMobile

final class VoiceEntryTests: XCTestCase {
    private let entry = VoiceEntry.make("Call Ana", at: Date(timeIntervalSince1970: 1_798_145_700), timeZone: TimeZone(identifier: "America/Bogota")!)

    func testAnEntryIsADatedHeadingAndTheText() {
        XCTAssertEqual(entry, "# 2026/12/24 - 15:55\n\nCall Ana")
    }

    func testAddingGoesOnTopAndRemovingPutsTheNoteBack() {
        for note in ["", "older", "\nstarts blank", entry + "\n"] {
            let added = VoiceEntry.adding(entry, to: note)
            XCTAssertTrue(added.hasPrefix(entry + "\n"))
            XCTAssertEqual(VoiceEntry.removing(entry, from: added), note)
        }
    }

    func testAnEditedEntryIsLeftAlone() {
        for note in ["# 2026/12/24 - 15:55\n\nCall Ana Maria", "#" + entry, "# 2026/12/24 - 15:55\n\nCall"] {
            XCTAssertNil(VoiceEntry.removing(entry, from: note), note)
            XCTAssertNil(VoiceEntry.replacing(entry, with: "x", in: note), note)
        }
    }
}
