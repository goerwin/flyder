import XCTest
@testable import FlyderCore

final class NewFileTargetsTests: XCTestCase {
    private let files = ["README.md", "notes/b.md", "notes/deep/c.md", "Archive/a.md"]

    private func targets(active: String? = nil, lastUsed: String? = nil) -> [NewFileTargets.Target] {
        NewFileTargets.targets(files: files, activeFile: active, lastUsed: lastUsed)
    }

    func testActiveFolderThenLastUsedThenRootThenAllFoldersAlphabetically() {
        XCTAssertEqual(targets(active: "notes/deep/c.md", lastUsed: "Archive"), [
            .init(folder: "notes/deep", kind: .activeFileFolder),
            .init(folder: "Archive", kind: .lastUsed),
            .init(folder: "", kind: .root),
            .init(folder: "Archive", kind: .folder),
            .init(folder: "notes", kind: .folder),
            .init(folder: "notes/deep", kind: .folder)
        ])
    }

    func testShortcutsPointingAtTheSameFolderAppearOnce() {
        let shortcuts = targets(active: "README.md", lastUsed: "").filter { $0.kind != .folder }
        XCTAssertEqual(shortcuts, [.init(folder: "", kind: .activeFileFolder)])
    }

    func testFoldersThatAreGoneOrUnknownAreSkipped() {
        let shortcuts = targets(active: nil, lastUsed: "deleted").filter { $0.kind != .folder }
        XCTAssertEqual(shortcuts, [.init(folder: "", kind: .root)])
    }

    func testWithoutFoldersOnlyTheRootIsOffered() {
        XCTAssertEqual(NewFileTargets.targets(files: ["a.md"], activeFile: nil, lastUsed: nil), [.init(folder: "", kind: .root)])
    }
}
