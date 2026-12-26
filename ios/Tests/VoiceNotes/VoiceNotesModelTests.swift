import FlyderCore
import Observation
import XCTest
@testable import FlyderMobile

@MainActor
final class VoiceNotesModelTests: XCTestCase {
    private let notes = URL(fileURLWithPath: "/iCloud/Notes")
    private let bookmarks = FakeBookmarks()
    /// The folders on disk, by path.
    private var disks: [String: InMemoryFolder] = [:]
    private var disk: InMemoryFolder!
    private var folder: FolderModel!
    private var memory: InMemoryStateMemory!
    private var recorder: ScriptedRecorder!
    /// Apple's.
    private var transcriber: ScriptedTranscriber!
    private var parakeet: ScriptedTranscriber!
    private var settings: InMemorySettings!
    private var store: InMemoryRecordings!
    private var indicator: FakeIndicator!
    private var historyRoot: URL!
    private var history: HistoryWriter!
    private var limit: Gate!
    private var date = Date(timeIntervalSince1970: 1_798_145_700)

    override func setUp() async throws {
        historyRoot = FileManager.default.temporaryDirectory.appending(path: "history-\(UUID())")
        history = HistoryWriter(store: FileHistoryStore(root: historyRoot))
        disk = InMemoryFolder(["inbox.md": "older", "todo.md": "- [ ] milk"])
        disks = ["/iCloud/Notes": disk, "/iCloud/Other": InMemoryFolder(["voice.md": "", "photo.png": "\u{0}"])]
        memory = InMemoryStateMemory()
        folder = makeFolder()
        await folder.choose(notes)
        await folder.openFile("todo.md")
        recorder = ScriptedRecorder()
        transcriber = ScriptedTranscriber("Hola")
        parakeet = ScriptedTranscriber("Hola de Parakeet", models: [.parakeet], state: .missing)
        settings = InMemorySettings()
        store = InMemoryRecordings()
        indicator = FakeIndicator()
        limit = Gate()
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: historyRoot)
    }

    private func makeFolder() -> FolderModel {
        FolderModel(bookmarks: bookmarks, memory: memory, connect: { [disks] in disks[$0.path]! }, history: history, autosavePause: {
            try await Task.sleep(for: .seconds(60))
        })
    }

    private func makeModel(
        note: String? = "inbox.md", folderReady: @escaping () async -> Void = {},
        stayAwake: @escaping (@escaping @MainActor () async -> Void) -> () -> Void = { _ in {} }
    ) async -> VoiceNotesModel {
        if let note { try? await folder.setVoiceNote(notes.appending(path: note)) }
        return VoiceNotesModel(
            notebook: folder, recorder: recorder, transcriber: { [transcriber, parakeet] in $0 == .apple ? transcriber! : parakeet! },
            settings: settings, store: store, indicator: indicator,
            folderReady: folderReady, now: { [unowned self] in date }, limit: { [limit] in await limit!.wait() }, stayAwake: stayAwake
        )
    }

    private func record(_ text: String, with model: VoiceNotesModel) async {
        transcriber.text = text
        await model.start()
        await model.stop()
    }

    private func entry(_ text: String) -> String { VoiceEntry.make(text, at: date) }

    // MARK: Into the note

    func testARecordingGoesAtTheTopOfTheDefaultNoteInTheLanguageSpoken() async throws {
        let model = await makeModel()
        await model.start()
        XCTAssertTrue(indicator.isShown)
        await model.stop()
        XCTAssertEqual(disk.text("inbox.md"), entry("Hola") + "\n\nolder")
        XCTAssertEqual(folder.file?.path, "todo.md", "the open file stays open")
        XCTAssertEqual(model.notice, .saved(try XCTUnwrap(model.recordings.first?.id), note: notes.appending(path: "inbox.md")))
        XCTAssertNil(indicator.result, "it just goes")
        XCTAssertFalse(indicator.isShown)
        history.flush()
        XCTAssertEqual(history.versions(of: "/iCloud/Notes/inbox.md").map(\.reason), [.saved, .original])
    }

    func testARecordingJoinsUnsavedEditsInTheOpenNote() async {
        let model = await makeModel(note: "todo.md")
        folder.file?.document?.edit("- [ ] milk\n- [ ] eggs")
        await record("Hola", with: model)
        XCTAssertEqual(folder.file?.document?.text, entry("Hola") + "\n\n- [ ] milk\n- [ ] eggs")
        XCTAssertEqual(disk.text("todo.md"), folder.file?.document?.text)
    }

    func testWithNoDefaultNoteRecordingsWaitForOne() async throws {
        let model = await makeModel(note: nil)
        await record("one", with: model)
        XCTAssertEqual(model.notice, .needsNote)
        await record("two", with: model)
        XCTAssertEqual(indicator.result?.kind, .needsTap)
        try await model.chooseNote(notes.appending(path: "inbox.md"))
        XCTAssertEqual(disk.text("inbox.md"), entry("two") + "\n\n" + entry("one") + "\n\nolder", "newest on top")
    }

    func testTheLockScreenAsksForANoteAlsoWhenTheOpenAppAlreadyTookTheMessage() async {
        let model = await makeModel(note: nil)
        trackChanges { if model.notice == .needsNote { model.dismissNotice() } }
        await record("Hola", with: model)
        await settle()
        XCTAssertNil(model.notice)
        XCTAssertEqual(indicator.result?.kind, .needsTap)
    }

    func testADefaultNoteDeletedElsewhereIsAskedForAgain() async {
        let model = await makeModel()
        disk.files["inbox.md"] = nil
        bookmarks.gone = ["/iCloud/Notes/inbox.md"]
        await record("Hola", with: model)
        XCTAssertEqual(model.notice, .needsNote)
        XCTAssertNil(disk.text("inbox.md"), "not made again")
    }

    func testANoteThatCantBeWrittenIsTriedAgainLater() async {
        for note in ["inbox.md", "todo.md"] {
            let before = disk.text(note)!
            let model = await makeModel(note: note)
            disk.failsWrites = true
            await record("Hola", with: model)
            XCTAssertEqual(model.notice, .notSaved(note: notes.appending(path: note)))
            disk.failsWrites = false
            await model.resume()
            XCTAssertEqual(disk.text(note), entry("Hola") + "\n\n" + before, "once")
        }
    }

    func testTheDefaultNoteIsFollowedWhenRenamedAndKeptWithAnotherFolderOpen() async throws {
        let model = await makeModel(note: "todo.md")
        try await folder.rename(to: "tasks.md")
        XCTAssertEqual(model.defaultNote, notes.appending(path: "tasks.md"))
        await folder.choose(URL(fileURLWithPath: "/iCloud/Other"))
        await record("Hola", with: model)
        XCTAssertEqual(disk.text("tasks.md"), entry("Hola") + "\n\n- [ ] milk")
        folder = makeFolder()
        await folder.launch()
        XCTAssertEqual(folder.voiceNote, notes.appending(path: "tasks.md"))
    }

    func testTheDefaultNoteCanBeOutsideTheOpenFolder() async throws {
        let other = URL(fileURLWithPath: "/iCloud/Other")
        try await folder.setVoiceNote(other.appending(path: "voice.md"))

        // Also after the app starts again.
        folder = makeFolder()
        await folder.launch()
        let model = await makeModel(note: nil)
        await record("Hola", with: model)
        XCTAssertEqual(disks["/iCloud/Other"]?.text("voice.md"), entry("Hola") + "\n")
        await model.undo(try XCTUnwrap(model.recordings.first?.id))
        XCTAssertEqual(disks["/iCloud/Other"]?.text("voice.md"), "")

        do {
            try await model.chooseNote(other.appending(path: "photo.png"))
            XCTFail("not text")
        } catch {}
        XCTAssertEqual(model.defaultNote, other.appending(path: "voice.md"), "the one before stays")

        // Deleting it in Files moves it to the trash, and its bookmark along.
        memory.state.voiceNoteBookmark = FakeBookmarks.bookmark("/iCloud/.Trash/voice.md")
        folder = makeFolder()
        await folder.launch()
        XCTAssertNil(folder.voiceNote)
    }

    /// With real files: a bookmark loses a file that was saved and then renamed, unless it's renewed.
    func testTheDefaultNoteIsFollowedWhenRenamedInFilesAfterASave() async throws {
        let root = historyRoot.appending(path: "Files")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        func rename(_ name: String, to newName: String) throws {
            try FileManager.default.moveItem(at: root.appending(path: name), to: root.appending(path: newName))
        }
        try Data("older".utf8).write(to: root.appending(path: "a.md"))
        folder = FolderModel(bookmarks: SecurityScopedBookmarks(), memory: memory, connect: { CoordinatedFolder(url: $0) }, history: history)
        try await folder.setVoiceNote(root.appending(path: "a.md"))
        let model = await makeModel(note: nil)

        await record("Hola", with: model)
        try rename("a.md", to: "b.md")
        await folder.refresh()
        XCTAssertEqual(folder.voiceNote?.lastPathComponent, "b.md")

        await folder.choose(root)
        await folder.openFile("b.md")
        folder.file?.document?.edit("typed")
        await folder.flush()
        try rename("b.md", to: "c.md")
        await folder.refresh()
        XCTAssertEqual(folder.voiceNote?.lastPathComponent, "c.md")

        try FileManager.default.removeItem(at: root.appending(path: "c.md"))
        await folder.refresh()
        XCTAssertNil(folder.voiceNote)
    }

    // MARK: No text

    func testWithNoWordsOrAFailureTheNoteStaysAsItIsAndTheRecordingIsKept() async throws {
        let model = await makeModel()
        await record(" \n", with: model)
        XCTAssertEqual(model.notice, .nothingHeard)
        XCTAssertEqual(indicator.result?.kind, .problem)
        transcriber.failure = CocoaError(.fileReadCorruptFile)
        await record("Hola", with: model)
        XCTAssertEqual(model.notice, .notTranscribed)
        XCTAssertEqual(model.recordings.map(\.status), [.notTranscribed, .nothingHeard])
        XCTAssertEqual(disk.text("inbox.md"), "older")

        transcriber.failure = nil
        await model.transcribeAgain(try XCTUnwrap(model.recordings.first?.id))
        XCTAssertEqual(disk.text("inbox.md"), entry("Hola") + "\n\nolder")
    }

    func testRecordingsWaitForTheSpeechDownload() async {
        transcriber.states[.language(.spanish)] = .missing
        transcriber.failure = CocoaError(.fileReadUnknown)
        let model = await makeModel()
        await model.start()
        for _ in 0..<100 where model.speech[.language(.spanish)] != .failed(transcriber.failure!.localizedDescription) { try? await Task.sleep(for: .milliseconds(10)) }
        await model.stop()
        XCTAssertEqual(model.notice, .waitingForSpeech)
        XCTAssertEqual(model.state(of: .apple), .failed(transcriber.failure!.localizedDescription))
        XCTAssertEqual(disk.text("inbox.md"), "older")

        transcriber.failure = nil
        await model.downloadSpeech()
        XCTAssertEqual(model.speech, [.language(.english): .ready, .language(.spanish): .ready, .parakeet: .missing], "only what's in use")
        XCTAssertEqual(disk.text("inbox.md"), entry("Hola") + "\n\nolder")
    }

    func testAnEnginesDownloadsShowAsOne() async {
        transcriber.states = [.language(.english): .ready, .language(.spanish): .downloading(0.5)]
        let model = await makeModel()
        await model.checkSpeech()
        XCTAssertEqual(model.state(of: .apple), .downloading(0.75))
        for state in [SpeechModelState.missing, .ready] {
            transcriber.states[.language(.spanish)] = state
            let model = await makeModel()
            await model.checkSpeech()
            XCTAssertEqual(model.state(of: .apple), state)
        }
    }

    // MARK: Engines

    func testAppleStepsInUntilTheChosenEngineIsDownloadedOrWhenItFails() async {
        var model = await makeModel()
        parakeet.failure = CocoaError(.fileReadUnknown)
        await model.choose(.parakeet)
        XCTAssertEqual(model.engineInUse, .apple)
        await record("Hola", with: model)
        XCTAssertEqual(model.recordings.first?.text, "Hola", "not downloaded")
        XCTAssertEqual(model.recordings.first?.engine, .apple)

        // Choosing it again retries. The next launch remembers it.
        parakeet.failure = nil
        await model.choose(.parakeet)
        model = await makeModel()
        await record("Hola", with: model)
        XCTAssertEqual(model.recordings.first?.text, "Hola de Parakeet")
        XCTAssertEqual(model.recordings.first?.engine, .parakeet)

        parakeet.failure = CocoaError(.fileReadCorruptFile)
        await record("Hola", with: model)
        XCTAssertEqual(model.recordings.first?.text, "Hola", "failed")
    }

    func testDeletingTheChosenEngineGoesBackToApple() async {
        var model = await makeModel()
        await model.choose(.parakeet)
        XCTAssertEqual(model.engineInUse, .parakeet)
        await model.deleteModels(of: .parakeet)
        XCTAssertEqual(model.speech[.parakeet], .missing)
        XCTAssertEqual(model.engineInUse, .apple)

        // The next launch doesn't download it again.
        model = await makeModel()
        await model.downloadSpeech()
        XCTAssertEqual(model.speech[.parakeet], .missing)
    }

    // MARK: Changing one's mind

    func testUndoTakesTheTextOutAndKeepsTheRecording() async throws {
        let model = await makeModel()
        await record("Hola", with: model)
        await model.undo(try XCTUnwrap(model.recordings.first?.id))
        XCTAssertEqual(disk.text("inbox.md"), "older")
        XCTAssertEqual(model.recordings.map(\.status), [.removed])
    }

    func testTranscribingAgainReplacesTheEntryUnlessItWasEdited() async throws {
        let model = await makeModel()
        await record("Hola", with: model)
        let id = try XCTUnwrap(model.recordings.first?.id)
        await model.transcribeAgain(id, in: .english)
        XCTAssertEqual(disk.text("inbox.md"), entry("English: Hola") + "\n\nolder")

        let edited = entry("English: Hola, Ana") + "\n\nolder"
        disk.files["inbox.md"] = Data(edited.utf8)
        await model.transcribeAgain(id)
        XCTAssertEqual(disk.text("inbox.md"), entry("Hola") + "\n\n" + edited)

        transcriber.failure = CocoaError(.fileReadCorruptFile)
        await model.transcribeAgain(id)
        XCTAssertEqual(model.recordings.first?.text, "Hola", "a failed try changes nothing")
        guard case .saved = model.recordings.first?.status else { return XCTFail("still in the note") }
    }

    func testCancelLeavesNothing() async {
        let model = await makeModel()
        await model.start()
        let id = model.live?.id
        await model.cancel()
        XCTAssertNil(model.live)
        XCTAssertEqual(store.recordings, [])
        XCTAssertEqual(store.deletedAudio, [id])
        XCTAssertEqual(disk.text("inbox.md"), "older")
        XCTAssertFalse(indicator.isShown)
    }

    func testDiscardingOutsideTheAppKeepsTheAudioOfAllButTheShortest() async throws {
        let model = await makeModel()
        await model.start()
        date += 5
        await model.discard()
        XCTAssertNil(model.live)
        XCTAssertEqual(model.recordings, [])
        XCTAssertEqual(store.deletedAudio.count, 1)
        XCTAssertFalse(indicator.isShown)

        await model.start()
        let id = try XCTUnwrap(model.live?.id)
        date += 60
        await model.discard()
        XCTAssertNil(model.live)
        XCTAssertEqual(store.deletedAudio.count, 1)
        XCTAssertFalse(indicator.isShown)
        await model.resume()
        XCTAssertEqual(disk.text("inbox.md"), "older", "not later either")

        await model.transcribeAgain(id)
        XCTAssertEqual(disk.text("inbox.md")?.hasSuffix("Hola\n\nolder"), true, "on second thought")
    }

    func testShowsHowLoudItIsWhileRecording() async {
        let model = await makeModel()
        await model.start()
        for level in 1...20 { recorder.send(.level(Float(level) / 20)) }
        XCTAssertEqual(model.live?.levels.count, VoiceNoteActivity.silence.count)
        XCTAssertEqual(model.live?.levels.last, 1)
        await model.cancel()
    }

    // MARK: Stopping by itself

    func testAPhoneCallOrTheTimeLimitStopsAndSaves() async {
        let model = await makeModel()
        await model.start()
        recorder.send(.interrupted)
        await settle()
        XCTAssertNil(model.live)
        XCTAssertEqual(disk.text("inbox.md"), entry("Hola") + "\n\nolder")

        transcriber.text = "long"
        await model.start()
        limit.open()
        await settle()
        XCTAssertNil(model.live)
        XCTAssertEqual(disk.text("inbox.md"), entry("long") + "\n\n" + entry("Hola") + "\n\nolder")
    }

    func testTheNextLaunchFinishesARecordingCutShortAndDeletesOldOnes() async {
        let killed = await makeModel()
        await killed.start()
        let old = VoiceRecording(id: UUID(), date: date.addingTimeInterval(-31 * 86_400), text: "old", status: .removed)
        let recent = VoiceRecording(id: UUID(), date: date.addingTimeInterval(-29 * 86_400), text: "recent", status: .removed)
        let neverSaved = VoiceRecording(id: UUID(), date: old.date, status: .notTranscribed)
        store.recordings += [recent, old, neverSaved]

        let model = await makeModel()
        await model.resume()
        XCTAssertEqual(disk.text("inbox.md"), entry("Hola") + "\n\nolder")
        XCTAssertEqual(model.recordings.map(\.text), ["Hola", "recent", nil], "the one that never got its text stays")
        XCTAssertEqual(store.deletedAudio, [old.id])
        await model.resume()
        XCTAssertEqual(disk.text("inbox.md"), entry("Hola") + "\n\nolder", "only once")
    }

    func testWhenTheBackgroundTimeIsUpItAsksToOpenTheAppAndThenGoesOn() async throws {
        let opened = Gate()
        var timeIsUp: (@MainActor () async -> Void)?
        let model = await makeModel(folderReady: { await opened.wait() }, stayAwake: {
            timeIsUp = $0
            return {}
        })
        await model.start()
        let saving = Task { await model.stop() }
        await settle()
        await timeIsUp?()
        XCTAssertEqual(indicator.result?.text, "Audio saved, tap to finish")
        XCTAssertTrue(indicator.isShown)
        opened.open()
        await saving.value
        XCTAssertEqual(disk.text("inbox.md"), entry("Hola") + "\n\nolder")
        XCTAssertNil(indicator.result)
        XCTAssertFalse(indicator.isShown)
    }

    func testALongRecordingMadeWithTheAppClosedWaitsUntilItOpens() async {
        var model = await makeModel()
        store.duration = 301
        await record("Hola", with: model)
        XCTAssertEqual(indicator.result?.text, "Audio saved, tap to finish")
        XCTAssertTrue(indicator.isShown)
        XCTAssertEqual(disk.text("inbox.md"), "older")

        await model.enteredForeground()
        XCTAssertEqual(disk.text("inbox.md"), entry("Hola") + "\n\nolder")
        XCTAssertNil(indicator.result)
        XCTAssertFalse(indicator.isShown)

        await record("Con Flyder abierto", with: model)
        XCTAssertEqual(model.recordings.first?.text, "Con Flyder abierto")

        model.enteredBackground()
        await record("Cerrado otra vez", with: model)
        XCTAssertNil(model.recordings.first?.text)
        model.backgroundMinutes = 10
        await record("Más corta", with: model)
        XCTAssertEqual(model.recordings.first?.text, "Más corta")

        // The next launch remembers the limit.
        model = await makeModel()
        store.duration = 600
        await record("Diez minutos", with: model)
        XCTAssertEqual(model.recordings.first?.text, "Diez minutos")
        store.duration = 601
        await record("Más larga", with: model)
        XCTAssertNil(model.recordings.first?.text)
    }

    func testARecordingMadeWhileAnotherIsBeingSavedWaitsItsTurnAndKeepsItsCard() async throws {
        let gates = [Gate(), Gate()]
        var turn = 0
        let model = await makeModel(folderReady: {
            turn += 1
            await gates[turn - 1].wait()
        })
        await model.start()
        let first = Task { await model.stop() }
        await settle()
        let firstEntry = entry("Hola")
        date += 60
        await model.start()
        XCTAssertNotNil(model.live, "doesn't wait to record")
        let second = Task { await model.stop() }
        await settle()

        gates[0].open()
        await first.value
        XCTAssertEqual(disk.text("inbox.md"), firstEntry + "\n\nolder")
        XCTAssertTrue(indicator.isShown, "still saving the second one")
        XCTAssertNil(indicator.result)

        gates[1].open()
        await second.value
        XCTAssertEqual(disk.text("inbox.md"), entry("Hola") + "\n\n" + firstEntry + "\n\nolder")
        XCTAssertFalse(indicator.isShown)
    }

    // MARK: Not recording

    func testARecordingThatCantStartLeavesNothing() async {
        recorder.permission = .off
        let model = await makeModel()
        await model.start()
        XCTAssertEqual(model.notice, .microphoneOff)

        recorder.permission = .allowed
        recorder.failure = CocoaError(.featureUnsupported)
        await model.start()
        guard case .couldNotRecord = model.notice else { return XCTFail("\(String(describing: model.notice))") }
        XCTAssertNil(model.live)
        XCTAssertEqual(store.recordings, [])
        XCTAssertFalse(indicator.isShown)
    }
}
