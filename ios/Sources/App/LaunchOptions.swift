import FlyderCore
import Foundation

/// How the app was started. UI tests pass arguments so they never touch real files or state:
/// - `-FlyderTestFolder`: start on a new folder in the app's temporary directory, holding the
///   files in the `FLYDER_TEST_FILES` environment variable (JSON, relative path to text),
///   with empty state kept in the temporary directory too.
/// - `-FlyderTestRelaunch`: start from the state the previous test launch saved.
/// - `-FlyderTestReset`: start from empty test state (first launch).
///
/// Tests have no microphone: voice notes "hear" the `FLYDER_TEST_SPEECH` environment variable.
/// They go to the file in the test folder named by `FLYDER_TEST_NOTE`, if any.
struct LaunchOptions {
    let stateURL: URL
    /// Where file versions are kept (F36): the app's own storage, never the synced folder.
    let history: FileHistoryStore
    /// Voice recordings and their list.
    let recordings: RecordingFiles
    let settings: UserDefaults
    /// A folder to open as if it was just picked.
    let testFolder: URL?
    /// What voice notes hear in a UI test. Nil when it's not one.
    let testSpeech: String?
    let testNote: String?

    init(_ process: ProcessInfo) {
        let arguments = Set(process.arguments)
        let isTest = !arguments.isDisjoint(with: ["-FlyderTestFolder", "-FlyderTestRelaunch", "-FlyderTestReset"])
        guard isTest else {
            stateURL = URL.applicationSupportDirectory.appending(path: "state.json")
            history = FileHistoryStore.applicationSupport()
            recordings = RecordingFiles(root: URL.applicationSupportDirectory.appending(path: "Recordings"))
            settings = .standard
            testFolder = nil
            testSpeech = nil
            testNote = nil
            return
        }
        let root = FileManager.default.temporaryDirectory.appending(path: "FlyderUITest")
        stateURL = root.appending(path: "state.json")
        history = FileHistoryStore(root: root.appending(path: "History"))
        recordings = RecordingFiles(root: root.appending(path: "Recordings"))
        settings = UserDefaults(suiteName: "FlyderUITest")!
        testSpeech = process.environment["FLYDER_TEST_SPEECH"] ?? ""
        testNote = process.environment["FLYDER_TEST_NOTE"]
        if arguments.contains("-FlyderTestRelaunch") {
            testFolder = nil
            return
        }
        settings.removePersistentDomain(forName: "FlyderUITest")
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
