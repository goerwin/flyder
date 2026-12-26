import Foundation
import Observation

/// Records voice notes, turns them into text and puts them in the default note. Works with no
/// window too: Control Center, the Action button and Siri start and stop it with the app closed.
@MainActor
@Observable
final class VoiceNotesModel {
    static let daysKept = 30
    /// A slip of the thumb shouldn't lose more than these seconds.
    static let slip = 10.0
    nonisolated static let backgroundMinutesChoices = [5, 10, 20]
    private static let unfinished = VoiceNoteActivity.Result(text: "Audio saved, tap to finish", kind: .needsTap)

    struct Live: Equatable {
        let id: UUID
        let startedAt: Date
        /// The latest levels, newest last.
        var levels = VoiceNoteActivity.silence
    }

    /// What just happened, to tell the user.
    enum Notice: Equatable {
        case transcribing
        case saved(UUID, note: URL)
        case needsNote
        case nothingHeard
        case notTranscribed
        case waitingForSpeech
        case notSaved(note: URL)
        case microphoneOff
        case couldNotRecord(String)
    }

    /// The recording being made.
    private(set) var live: Live?
    /// Newest first.
    private(set) var recordings: [VoiceRecording]
    private(set) var notice: Notice?
    /// Being transcribed again.
    private(set) var busy: Set<UUID> = []
    private(set) var speech: [SpeechModel: SpeechModelState] = [:]
    /// The one the user wants. Apple's steps in while it isn't downloaded, or when it fails.
    private(set) var engine: SpeechEngine
    /// The one that writes the next note, as far as its download goes.
    var engineInUse: SpeechEngine { [.checking, .ready].contains(state(of: engine)) ? engine : .apple }
    /// The longest recording that gets its text with the app closed. iOS gives the app about 30 s
    /// there, so for longer ones it's more predictable to wait until the app opens.
    var backgroundMinutes: Int { didSet { settings.backgroundMinutes = backgroundMinutes } }
    private(set) var microphone: MicrophonePermission
    var defaultNote: URL? { notebook.voiceNote }
    /// Too short to ask, or to keep, before throwing it away.
    var isBrief: Bool { live.map { now().timeIntervalSince($0.startedAt) <= Self.slip } ?? true }

    private let notebook: Notebook
    private let recorder: VoiceRecorder
    private let transcriber: (SpeechEngine) -> Transcriber
    private let settings: VoiceSettings
    private let store: RecordingStore
    private let indicator: RecordingIndicator
    private let folderReady: () async -> Void
    private let now: () -> Date
    private let limit: () async throws -> Void
    /// Asks iOS to keep the app running until the returned closure is called. In the background
    /// that's about 30 s; the closure passed in runs when they are over.
    private let stayAwake: (@escaping @MainActor () async -> Void) -> () -> Void

    /// Starting or stopping takes a moment; taps meanwhile are ignored.
    private var isSwitching = false
    private var isOnScreen = false
    /// The recording the indicator shows, which is the latest one. Earlier ones may still be saving.
    private var indicated: UUID?
    private var limitTask: Task<Void, Never>?
    /// Transcribing and writing, one at a time.
    private var work: Task<Void, Never>?
    private var hasAskedForNote = false

    /// - Parameters:
    ///   - folderReady: waits until the folder is open (the app may have just been started to record).
    ///   - limit: how long a recording can be.
    init(
        notebook: Notebook, recorder: VoiceRecorder, transcriber: @escaping (SpeechEngine) -> Transcriber, settings: VoiceSettings,
        store: RecordingStore, indicator: RecordingIndicator,
        folderReady: @escaping () async -> Void = {}, now: @escaping () -> Date = { .now },
        limit: @escaping () async throws -> Void = { try await Task.sleep(for: .seconds(3600)) },
        stayAwake: @escaping (@escaping @MainActor () async -> Void) -> () -> Void = { _ in {} }
    ) {
        self.notebook = notebook
        self.recorder = recorder
        self.transcriber = transcriber
        self.settings = settings
        self.store = store
        self.indicator = indicator
        self.folderReady = folderReady
        self.now = now
        self.limit = limit
        self.stayAwake = stayAwake
        engine = settings.speechEngine
        backgroundMinutes = settings.backgroundMinutes
        recordings = store.load()
        microphone = recorder.permission
    }

    // MARK: Recording

    /// Starts a recording, or stops the one being made.
    func toggle() async {
        if live == nil { await start() } else { await stop() }
    }

    func start() async {
        guard live == nil, !isSwitching else { return }
        isSwitching = true
        defer { isSwitching = false }
        notice = nil
        let allowed = await recorder.requestPermission()
        microphone = recorder.permission
        guard allowed else {
            notice = .microphoneOff
            return
        }
        let recording = VoiceRecording(id: UUID(), date: now())
        indicated = recording.id
        do {
            try indicator.start(at: recording.date)
            try await recorder.start(writingTo: store.audio(of: recording.id)) { [weak self] in self?.handle($0, of: recording.id) }
        } catch {
            indicator.end(result: nil)
            store.deleteAudio(of: recording.id)
            notice = .couldNotRecord(error.localizedDescription)
            return
        }
        live = Live(id: recording.id, startedAt: recording.date)
        recordings.insert(recording, at: 0)
        store.save(recordings)
        limitTask = Task { [weak self, limit] in
            guard (try? await limit()) != nil, !Task.isCancelled else { return }
            await self?.stop()
        }
        Task { await downloadSpeech() }
    }

    func stop() async {
        guard let id = live?.id, !isSwitching else { return }
        // A long recording can take longer. It goes on when the app opens.
        let sleep = stayAwake { [weak self] in
            guard let self, indicated == id else { return }
            await indicator.waiting(Self.unfinished)
        }
        defer { sleep() }
        await stopRecorder()
        update(id) { $0.duration = store.duration(of: id) }
        guard canFinish(id) else { return await indicator.waiting(Self.unfinished) }
        indicator.saving()
        await serially { [self] in await finishIfPending(id) }
    }

    private func canFinish(_ id: UUID) -> Bool {
        isOnScreen || recording(id).map { $0.duration <= Double(backgroundMinutes) * 60 } ?? false
    }

    /// Stops and throws the recording away.
    func cancel() async {
        guard let id = live?.id, !isSwitching else { return }
        await stopRecorder()
        indicator.end(result: nil)
        delete(id)
    }

    /// Stops and leaves the note alone, from the Live Activity. It can't ask to be sure, so
    /// the audio stays in Recordings unless there's little to lose.
    func discard() async {
        guard let id = live?.id, !isSwitching else { return }
        let sleep = stayAwake {}
        defer { sleep() }
        let isBrief = isBrief
        await stopRecorder()
        if isBrief {
            delete(id)
        } else {
            update(id) {
                $0.duration = store.duration(of: id)
                $0.status = .removed
            }
        }
        indicator.end(result: nil)
    }

    private func stopRecorder() async {
        isSwitching = true
        limitTask?.cancel()
        await recorder.stop()
        live = nil
        isSwitching = false
    }

    private func handle(_ event: RecorderEvent, of id: UUID) {
        guard var recording = live, recording.id == id else { return }
        switch event {
        case .level(let level): 
            recording.levels = recording.levels.dropFirst() + [level]
            indicator.hearing(recording.levels)
        case .interrupted: Task { await stop() }
        }
        live = recording
    }

    // MARK: Into the note

    /// Deletes old recordings, unless their text still isn't in a note, and finishes the ones left
    /// halfway: the app was closed, the speech model was missing, or the note couldn't be written.
    func resume() async {
        let oldest = now().addingTimeInterval(-Double(Self.daysKept) * 86_400)
        for recording in recordings where recording.date < oldest && recording.isDone { delete(recording.id) }
        microphone = recorder.permission
        await serially { [self] in
            for recording in recordings.reversed() where recording.id != live?.id {
                switch recording.status {
                case .pending:
                    update(recording.id) { $0.duration = store.duration(of: recording.id) }
                    await finishIfPending(recording.id)
                case .notSaved: notice = await place(recording.id)
                // Asked once: whoever says "not now" isn't asked again each time.
                case .needsNote where defaultNote != nil || !hasAskedForNote: notice = await place(recording.id)
                default: break
                }
            }
        }
    }

    /// The app is on screen: a good moment to get the speech models, for whoever uses voice notes.
    func enteredForeground() async {
        isOnScreen = true
        await folderReady()
        await resume()
        if defaultNote != nil || !recordings.isEmpty { await downloadSpeech() }
    }

    func enteredBackground() { isOnScreen = false }

    private func finishIfPending(_ id: UUID) async {
        guard recording(id)?.status == .pending, canFinish(id) else { return }
        busy.insert(id)
        defer { busy.remove(id) }
        notice = .transcribing
        let outcome = await transcribe(id, in: SpeechLanguage.allCases)
        notice = outcome
        guard indicated == id else { return }
        // Once it's in the note there's nothing left to do, so nothing stays on the Lock Screen.
        if case .saved = outcome { indicator.end(result: nil) } else { indicator.end(result: outcome?.result) }
    }

    /// Transcribes a recording again. The new text takes the place of the old entry, or goes
    /// at the top if the entry was edited or removed.
    /// - Parameter language: nil picks it automatically.
    func transcribeAgain(_ id: UUID, in language: SpeechLanguage? = nil) async {
        guard busy.insert(id).inserted else { return }
        defer { busy.remove(id) }
        await serially { [self] in notice = await transcribe(id, in: language.map { [$0] } ?? SpeechLanguage.allCases) }
    }

    private func transcribe(_ id: UUID, in languages: [SpeechLanguage]) async -> Notice? {
        // A failed second try leaves the first text alone.
        let isFirst = recording(id)?.text == nil
        do {
            let (heard, engine) = try await hear(store.audio(of: id), in: languages)
            guard let best = Transcript.best(of: heard) else {
                if isFirst { update(id) { $0.status = .nothingHeard } }
                return .nothingHeard
            }
            update(id) {
                $0.text = best.text
                $0.engine = engine
            }
        } catch is SpeechModelMissing {
            if isFirst { update(id) { $0.status = .pending } }
            return .waitingForSpeech
        } catch {
            if isFirst { update(id) { $0.status = .notTranscribed } }
            return .notTranscribed
        }
        return await place(id)
    }

    private func hear(_ audio: URL, in languages: [SpeechLanguage]) async throws -> ([Transcript], SpeechEngine) {
        let engine = engine
        if engine != .apple {
            do {
                return (try await transcriber(engine).transcribe(audio, in: languages), engine)
            } catch {
                NSLog("Flyder: \(engine.name) didn't transcribe, using Apple's: \(error)")
            }
        }
        return (try await transcriber(.apple).transcribe(audio, in: languages), .apple)
    }

    /// Writes a transcribed recording in the default note, or in place of its earlier entry.
    private func place(_ id: UUID) async -> Notice? {
        await folderReady()
        guard let recording = recording(id), let text = recording.text else { return nil }
        let entry = VoiceEntry.make(text, at: recording.date)
        if case .saved(let note, let old) = recording.status,
           (try? await notebook.edit(note, { VoiceEntry.replacing(old, with: entry, in: $0) })) == true {
            update(id) { $0.status = .saved(note: note, entry: entry) }
            return .saved(id, note: note)
        }
        guard let note = defaultNote else { return needsNote(id) }
        do {
            _ = try await notebook.edit(note) { VoiceEntry.adding(entry, to: $0) }
        } catch {
            // Deleted or moved on another device since the last look?
            await notebook.refresh()
            guard defaultNote != nil else { return needsNote(id) }
            update(id) { $0.status = .notSaved }
            return .notSaved(note: note)
        }
        update(id) { $0.status = .saved(note: note, entry: entry) }
        return .saved(id, note: note)
    }

    private func needsNote(_ id: UUID) -> Notice {
        hasAskedForNote = true
        update(id) { $0.status = .needsNote }
        return .needsNote
    }

    /// Sets the default note, and puts the recordings waiting for one in it.
    func chooseNote(_ note: URL) async throws {
        try await notebook.setVoiceNote(note)
        if notice == .needsNote { notice = nil }
        await resume()
    }

    /// Puts a transcribed recording in the default note (again).
    func addToNote(_ id: UUID) async {
        await serially { [self] in notice = await place(id) }
    }

    /// Takes the text back out of the note. The recording stays.
    func undo(_ id: UUID) async {
        notice = nil
        await serially { [self] in
            guard case .saved(let note, let entry) = recording(id)?.status,
                  (try? await notebook.edit(note, { VoiceEntry.removing(entry, from: $0) })) == true else { return }
            update(id) { $0.status = .removed }
        }
    }

    func dismissNotice() { notice = nil }

    // MARK: Recordings

    func audio(of id: UUID) -> URL { store.audio(of: id) }

    /// Deletes the audio. Its text stays in the note.
    func delete(_ id: UUID) {
        store.deleteAudio(of: id)
        recordings.removeAll { $0.id == id }
        store.save(recordings)
    }

    private func recording(_ id: UUID) -> VoiceRecording? { recordings.first { $0.id == id } }

    private func update(_ id: UUID, _ change: (inout VoiceRecording) -> Void) {
        guard let index = recordings.firstIndex(where: { $0.id == id }) else { return }
        change(&recordings[index])
        store.save(recordings)
    }

    private func serially(_ operation: @escaping @MainActor () async -> Void) async {
        let previous = work
        let task = Task {
            await previous?.value
            await operation()
        }
        work = task
        await task.value
    }

    // MARK: Permission and speech models

    func requestMicrophone() async {
        _ = await recorder.requestPermission()
        microphone = recorder.permission
    }

    func checkSpeech() async {
        microphone = recorder.permission
        for transcriber in SpeechEngine.allCases.map(transcriber) {
            for model in transcriber.models {
                if case .downloading = speech[model] { continue }
                speech[model] = await transcriber.modelState(model)
            }
        }
    }

    /// Gets the missing models of Apple's and of the chosen engine, then finishes the recordings
    /// waiting for them.
    func downloadSpeech() async {
        await checkSpeech()
        for transcriber in SpeechEngine.allCases.filter({ $0 == .apple || $0 == engine }).map(transcriber) {
            var isNew = false
            for model in transcriber.models where speech[model] == .missing {
                speech[model] = .downloading(0)
                do {
                    try await transcriber.downloadModel(model) { [weak self] in self?.downloaded($0, of: model) }
                    speech[model] = .ready
                    isNew = true
                } catch {
                    speech[model] = .failed(error.localizedDescription)
                }
            }
            if isNew { await resume() }
        }
    }

    /// How all the downloads of an engine are going together.
    func state(of engine: SpeechEngine) -> SpeechModelState {
        let states = transcriber(engine).models.map { speech[$0] ?? .checking }
        let progress = states.compactMap { if case .downloading(let fraction) = $0 { fraction } else { nil } }
        if !progress.isEmpty {
            let done = Double(states.count { $0 == .ready })
            return .downloading((done + progress.reduce(0, +)) / Double(states.count))
        }
        return states.first { $0 != .ready } ?? .ready
    }

    private func downloaded(_ fraction: Double, of model: SpeechModel) {
        // Progress may still arrive after the end.
        if case .downloading = speech[model] { speech[model] = .downloading(fraction) }
    }

    /// Uses another engine from now on, and downloads what it needs.
    func choose(_ engine: SpeechEngine) async {
        self.engine = engine
        settings.speechEngine = engine
        await downloadSpeech()
    }

    /// Frees the space of an engine. If it's the chosen one, Apple's takes its place.
    func deleteModels(of engine: SpeechEngine) async {
        if engine == self.engine { await choose(.apple) }
        await transcriber(engine).deleteModels()
        await checkSpeech()
    }
}

extension VoiceNotesModel.Notice {
    /// For the message in the app, the Lock Screen and the Dynamic Island.
    var result: VoiceNoteActivity.Result {
        let kind: VoiceNoteActivity.Result.Kind = switch self {
        case .saved: .saved
        case .transcribing: .saving
        case .needsNote: .needsTap
        default: .problem
        }
        return .init(text: summary, kind: kind)
    }

    var summary: String {
        switch self {
        case .transcribing: "Turning it into text..."
        case .saved(_, let note): "Added to \(note.lastPathComponent)"
        case .needsNote: "Tap to choose where it goes"
        case .nothingHeard: "No words heard"
        case .notTranscribed: "Couldn't turn it into text"
        case .waitingForSpeech: "Waiting for the speech download"
        case .notSaved(let note): "Couldn't save to \(note.lastPathComponent)"
        case .microphoneOff: "Flyder can't use the microphone"
        case .couldNotRecord: "Couldn't record"
        }
    }
}
