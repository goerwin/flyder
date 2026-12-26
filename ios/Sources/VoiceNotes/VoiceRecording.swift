import Foundation

enum SpeechLanguage: String, Codable, CaseIterable, Sendable {
    case english = "en_US"
    /// Apple has no Colombian Spanish; Mexican is the closest it offers.
    case spanish = "es_MX"

    var name: String {
        switch self {
        case .english: "English"
        case .spanish: "Spanish"
        }
    }
}

/// What a transcriber understood.
struct Transcript: Equatable, Sendable {
    let text: String
    /// 0...1. The transcriber of the language being spoken is much surer than the other.
    let confidence: Double

    /// The surest one that heard any words.
    static func best(of transcripts: [Transcript]) -> Transcript? {
        transcripts
            .map { Transcript(text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines), confidence: $0.confidence) }
            .filter { !$0.text.isEmpty }
            .max { $0.confidence < $1.confidence }
    }
}

/// A recording kept in the app's storage for `VoiceNotesModel.daysKept` days, or until it's done.
struct VoiceRecording: Codable, Equatable, Identifiable {
    enum Status: Codable, Equatable {
        /// Being recorded, or left without a transcript (the app was closed, or the speech model is missing).
        case pending
        case nothingHeard
        case notTranscribed
        /// Has text, but no default note to put it in.
        case needsNote
        /// Has text, but writing the note failed.
        case notSaved
        case saved(note: URL, entry: String)
        /// Taken out of the note with Undo, or discarded while recording.
        case removed
    }

    let id: UUID
    let date: Date
    var duration = 0.0
    var text: String?
    /// What wrote `text`.
    var engine: SpeechEngine?
    var status = Status.pending

    /// "0:14"
    var length: String { Duration.seconds(max(duration.rounded(), 1)).formatted(.time(pattern: .minuteSecond)) }

    /// In a note, or taken out by the user: its audio isn't needed for long.
    var isDone: Bool { problem == nil || status == .removed }

    /// Why its text isn't in a note. Nil when it is.
    var problem: String? {
        switch status {
        case .saved: nil
        case .pending: "Not transcribed yet"
        case .nothingHeard: "No words heard"
        case .notTranscribed: "Couldn't turn it into text"
        case .needsNote: "Waiting for a default note"
        case .notSaved: "Couldn't save it to the note yet"
        case .removed: "Not in your note"
        }
    }
}
