import AppIntents

/// The Live Activity's buttons. Only there: Siri and Shortcuts don't offer them. As with
/// `ToggleVoiceNoteIntent`, the app sets what they do at launch.
struct SaveVoiceNoteIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Save Voice Note"
    static let isDiscoverable = false

    @MainActor static var save: (() async -> Void)?

    @MainActor
    func perform() async throws -> some IntentResult {
        await Self.save?()
        return .result()
    }
}

struct DiscardVoiceNoteIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Discard Voice Note"
    static let isDiscoverable = false

    @MainActor static var discard: (() async -> Void)?

    @MainActor
    func perform() async throws -> some IntentResult {
        await Self.discard?()
        return .result()
    }
}
