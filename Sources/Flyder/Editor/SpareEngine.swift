import AppKit

/// An editor made ahead of time, while the app is idle, so opening a file doesn't pay for
/// creating its text view (about 1ms of the click).
@MainActor
enum SpareEngine {
    private static var spare: TextViewEngine?

    /// The spare editor (or a new one), and makes the next spare once this frame is on screen.
    static func take() -> EditorEngine {
        defer { prepareSoon() }
        if let spare {
            self.spare = nil
            return spare
        }
        return TextViewEngine()
    }

    private static func prepareSoon() {
        // Later than this run loop pass, so it never delays the frame showing the file.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            if spare == nil { spare = TextViewEngine() }
        }
    }
}
