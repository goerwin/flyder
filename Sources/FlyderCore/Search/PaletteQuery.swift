import Foundation

/// What the user typed in the palette, VS Code style (F27, F31, F21):
/// "notes" searches files, "notes:12" opens the match at line 12,
/// ">save" searches commands, and ":12" goes to line 12 of the current file.
public enum PaletteQuery: Equatable, Sendable {
    case files(String, line: Int?)
    case commands(String)
    /// Nil until a valid line number is typed.
    case line(Int?)

    public init(_ text: String) {
        if text.hasPrefix(">") {
            self = .commands(String(text.dropFirst()))
        } else if text.hasPrefix(":") {
            self = .line(Self.lineNumber(text.dropFirst()))
        } else if let colon = text.lastIndex(of: ":"), colon != text.startIndex,
                  let line = Self.lineNumber(text[text.index(after: colon)...]) {
            self = .files(String(text[..<colon]), line: line)
        } else {
            self = .files(text, line: nil)
        }
    }

    private static func lineNumber(_ text: Substring) -> Int? {
        Int(text.trimmingCharacters(in: .whitespaces)).flatMap { $0 >= 1 ? $0 : nil }
    }
}
