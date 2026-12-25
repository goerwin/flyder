import ActivityKit
import UIKit

/// The recording as a Live Activity.
@MainActor
final class RecordingActivity: RecordingIndicator {
    private var id: String?
    private var levels = VoiceNoteActivity.silence
    private var nextLevels: Task<Void, Never>?

    init() {
        // Left by an app that was killed while recording.
        Self.endAll()
    }

    func start(at date: Date) throws {
        // The last result may still show.
        Self.endAll()
        do {
            id = try Activity.request(attributes: VoiceNoteActivity(startedAt: date), content: Self.content(.recording(VoiceNoteActivity.silence))).id
        } catch {
            // Turned off in Settings: recording still works from inside the app.
            if UIApplication.shared.applicationState == .background { throw error }
        }
    }

    /// Once a second: iOS drops updates that come much faster.
    func hearing(_ levels: [Float]) {
        self.levels = levels
        guard let id, nextLevels == nil else { return }
        nextLevels = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            await Self.find(id)?.update(Self.content(.recording(self.levels)))
            if !Task.isCancelled { nextLevels = nil }
        }
    }

    private func stopHearing() {
        nextLevels?.cancel()
        nextLevels = nil
    }

    func saving() {
        stopHearing()
        guard let id else { return }
        Task { await Self.find(id)?.update(Self.content(.saving)) }
    }

    func waiting(_ result: VoiceNoteActivity.Result) async {
        stopHearing()
        guard let id else { return }
        await Self.find(id)?.update(Self.content(.done(result)), alertConfiguration: Self.alert(result))
    }

    func end(result: VoiceNoteActivity.Result?) {
        stopHearing()
        guard let id else { return }
        self.id = nil
        guard let result, UIApplication.shared.applicationState != .active else { return Self.end(id) }
        let awake = UIApplication.shared.beginBackgroundTask(withName: "Show voice note result")
        Task {
            await Self.find(id)?.update(Self.content(.done(result)), alertConfiguration: Self.alert(result))
            // The Dynamic Island drops the activity the moment it ends.
            try? await Task.sleep(for: .seconds(4))
            await Self.find(id)?.end(Self.content(.done(result)), dismissalPolicy: .after(.now + 10))
            UIApplication.shared.endBackgroundTask(awake)
        }
    }

    private static func endAll() {
        for activity in Activity<VoiceNoteActivity>.activities { end(activity.id) }
    }

    private static func end(_ id: String) {
        Task { await find(id)?.end(nil, dismissalPolicy: .immediate) }
    }

    private nonisolated static func alert(_ result: VoiceNoteActivity.Result) -> AlertConfiguration {
        AlertConfiguration(title: "Voice Note", body: "\(result.text)", sound: .default)
    }

    private nonisolated static func content(_ phase: VoiceNoteActivity.ContentState.Phase) -> ActivityContent<VoiceNoteActivity.ContentState> {
        ActivityContent(state: .init(phase: phase), staleDate: nil)
    }

    private nonisolated static func find(_ id: String) -> Activity<VoiceNoteActivity>? {
        Activity<VoiceNoteActivity>.activities.first { $0.id == id }
    }
}
