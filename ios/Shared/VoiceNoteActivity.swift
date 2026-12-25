import ActivityKit
import Foundation

/// The recording as shown on the Lock Screen and in the Dynamic Island.
struct VoiceNoteActivity: ActivityAttributes {
    /// What came of it, in a few words.
    struct Result: Codable, Hashable {
        enum Kind: Codable {
            case saving, saved, discarded, problem
            /// It goes on once Flyder opens.
            case needsTap
        }

        let text: String
        let kind: Kind
    }

    struct ContentState: Codable, Hashable {
        enum Phase: Codable, Hashable {
            /// With the latest levels, 0...1.
            case recording([Float])
            /// Being turned into text.
            case saving
            case done(Result)
        }

        var phase: Phase
    }

    static let silence = [Float](repeating: 0, count: 11)

    let startedAt: Date
}
