import Foundation

/// What turns speech into text. All of them run on the iPhone.
enum SpeechEngine: String, Codable, CaseIterable, Sendable {
    /// Always there: it writes the words shown while recording, and steps in for the others.
    case apple
    case parakeet

    var name: String {
        switch self {
        case .apple: "Apple"
        case .parakeet: "Parakeet"
        }
    }

    /// Whether it can be told which language it hears. If not, it finds out by itself.
    var takesLanguage: Bool { self == .apple }
}

/// Something an engine has to download once.
enum SpeechModel: Hashable, Sendable {
    case language(SpeechLanguage)
    case parakeet
}

/// The user's choices about voice notes (port).
protocol VoiceSettings: AnyObject {
    var speechEngine: SpeechEngine { get set }
    /// The longest voice note that gets its text with Flyder closed, in minutes.
    var backgroundMinutes: Int { get set }
}

extension UserDefaults: VoiceSettings {
    var speechEngine: SpeechEngine {
        get { string(forKey: "speechEngine").flatMap(SpeechEngine.init) ?? .apple }
        set { set(newValue.rawValue, forKey: "speechEngine") }
    }

    var backgroundMinutes: Int {
        get { object(forKey: "backgroundMinutes") as? Int ?? VoiceNotesModel.backgroundMinutesChoices[0] }
        set { set(newValue, forKey: "backgroundMinutes") }
    }
}
