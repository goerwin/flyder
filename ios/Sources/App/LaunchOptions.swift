import FlyderCore
import Foundation

/// How the app was started. UI tests pass arguments so they never touch real files or state:
/// - `-FlyderTestFolder`: start on a new folder in the app's temporary directory, holding the
///   files in the `FLYDER_TEST_FILES` environment variable (JSON, relative path to text),
///   with empty state kept in the temporary directory too.
/// - `-FlyderTestRelaunch`: start from the state the previous test launch saved.
/// - `-FlyderTestReset`: start from empty test state (first launch).
struct LaunchOptions {
    let stateURL: URL
    /// Where file versions are kept (F36): the app's own storage, never the synced folder.
    let history: FileHistoryStore
    /// A folder to open as if it was just picked.
    let testFolder: URL?

    init(_ process: ProcessInfo) {
        let arguments = Set(process.arguments)
        let isTest = !arguments.isDisjoint(with: ["-FlyderTestFolder", "-FlyderTestRelaunch", "-FlyderTestReset"])
        guard isTest else {
            stateURL = URL.applicationSupportDirectory.appending(path: "state.json")
            history = FileHistoryStore.applicationSupport()
            testFolder = nil
            return
        }
        let root = FileManager.default.temporaryDirectory.appending(path: "FlyderUITest")
        stateURL = root.appending(path: "state.json")
        history = FileHistoryStore(root: root.appending(path: "History"))
        if arguments.contains("-FlyderTestRelaunch") {
            testFolder = nil
            return
        }
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        guard arguments.contains("-FlyderTestFolder") else {
            testFolder = nil
            return
        }
        let folder = root.appending(path: "Notes")
        let files = process.environment["FLYDER_TEST_FILES"]
            .flatMap { try? JSONDecoder().decode([String: String].self, from: Data($0.utf8)) } ?? [:]
        for (path, text) in files {
            let url = folder.appending(path: path)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(text.utf8).write(to: url)
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        testFolder = folder
    }
}
