import AppIntents

/// Offers voice notes to Siri, the Shortcuts app and the Action button without any setup.
struct VoiceNoteShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ToggleVoiceNoteIntent(),
            phrases: ["Record a voice note in \(.applicationName)", "New voice note in \(.applicationName)", "\(.applicationName) voice note"],
            shortTitle: "Voice Note", systemImageName: "mic.fill"
        )
    }
}
