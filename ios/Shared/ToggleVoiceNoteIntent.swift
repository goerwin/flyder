import AppIntents

/// Starts a voice note, or stops the one being recorded, without opening the app. iOS runs it
/// in the app's process (`LiveActivityIntent`), so the extension only needs its name.
struct ToggleVoiceNoteIntent: AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Record Voice Note"
    static let description = IntentDescription("Starts a voice note in Flyder, or stops the one being recorded.")
    static let supportedModes: IntentModes = .background
    /// Also on a locked iPhone. It's the default, but unless it's written here iOS asks for Face ID first.
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    /// Set by the app at launch. Nil in the extension, which never performs the intent.
    @MainActor static var toggle: (() async throws -> Void)?

    @MainActor
    func perform() async throws -> some IntentResult {
        try await Self.toggle?()
        return .result()
    }
}
