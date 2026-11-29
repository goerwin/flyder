import Foundation

/// VS Code's test notation for places in a text: a "|" before each one, as in
/// "|foo.|bar" for the places 0 and 4 of "foo.bar".
enum Pipes {
    static func parse(_ marked: String) -> (text: String, places: [Int]) {
        var text = "", places: [Int] = []
        for character in marked {
            if character == "|" { places.append((text as NSString).length) } else { text.append(character) }
        }
        return (text, places)
    }

    static func mark(_ text: String, _ places: [Int]) -> String {
        var result = text as NSString
        for place in Set(places).sorted(by: >) { result = result.replacingCharacters(in: NSRange(location: place, length: 0), with: "|") as NSString }
        return result as String
    }
}

/// The offset of VS Code's 1-based (line, column) position in `text`.
func position(_ text: String, _ line: Int, _ column: Int) -> Int {
    let lines = text.components(separatedBy: "\n").prefix(line - 1)
    return lines.reduce(0) { $0 + ($1 as NSString).length + 1 } + column - 1
}

extension EditorDriver {
    /// VS Code's `testRepeatedActionAndExtractPositions`: presses `key` from `start` until
    /// `done` (the caret at `end` by default), and marks every place `place` read after a press.
    static func stops(
        in text: String, from start: Int, to end: Int? = nil, pressing key: String, wrapColumns: Int? = nil,
        place: @escaping (EditorDriver) -> Int = { $0.caret }, done: ((EditorDriver) -> Bool)? = nil
    ) -> String {
        let editor = EditorDriver(text: text, head: start, wrapColumns: wrapColumns)
        let isDone = done ?? { place($0) == end }
        var places: [Int] = []
        for _ in 0...(text as NSString).length * 2 + 2 where !isDone(editor) {
            editor.press(key)
            places.append(place(editor))
        }
        return Pipes.mark(text, places)
    }
}
