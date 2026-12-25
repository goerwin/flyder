import Foundation

/// A voice note as text in the default note: a heading with its date, then what was said.
/// New entries go at the top.
enum VoiceEntry {
    static func make(_ text: String, at date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let heading = String(format: "# %04d/%02d/%02d - %02d:%02d", parts.year!, parts.month!, parts.day!, parts.hour!, parts.minute!)
        return heading + "\n\n" + text
    }

    static func adding(_ entry: String, to note: String) -> String {
        note.isEmpty ? entry + "\n" : entry + "\n\n" + note
    }

    /// Nil when the entry is no longer in the note as it was written.
    static func replacing(_ entry: String, with newEntry: String, in note: String) -> String? {
        range(of: entry, in: note).map { note.replacingCharacters(in: $0, with: newEntry) }
    }

    /// The note as it was before `adding`. Nil when the entry is no longer in it as it was written.
    static func removing(_ entry: String, from note: String) -> String? {
        guard var range = range(of: entry, in: note) else { return nil }
        for _ in 0..<2 where range.upperBound < note.endIndex && note[range.upperBound] == "\n" {
            range = range.lowerBound..<note.index(after: range.upperBound)
        }
        return note.replacingCharacters(in: range, with: "")
    }

    /// Whole lines only: text typed right after an entry makes it a different one.
    private static func range(of entry: String, in note: String) -> Range<String.Index>? {
        var from = note.startIndex
        while let found = note.range(of: entry, options: .literal, range: from..<note.endIndex) {
            let startsLine = found.lowerBound == note.startIndex || note[note.index(before: found.lowerBound)] == "\n"
            let endsLine = found.upperBound == note.endIndex || note[found.upperBound] == "\n"
            if startsLine, endsLine { return found }
            from = found.upperBound
        }
        return nil
    }
}
