import XCTest
@testable import FlyderEditor
import FlyderText

/// Random keys, typing, clicks, undo and whole-text replaces, to find crashes no single case
/// thought of (like line numbers narrowing mid-edit). Seeded, so a failure repeats; it lists the
/// last actions before it.
@MainActor
final class RandomEditingTests: XCTestCase {
    private static let keys = [
        "backspace", "fn+delete", "opt+backspace", "cmd+backspace", "cmd+fn+delete", "ctrl+opt+backspace",
        "return", "tab", "shift+tab", "left", "right", "up", "down", "shift+up", "shift+down", "shift+left", "shift+right",
        "cmd+up", "cmd+down", "cmd+left", "cmd+right", "opt+left", "opt+right", "opt+shift+right", "cmd+shift+down",
        "opt+up", "opt+down", "cmd+shift+k", "cmd+a", "cmd+x", "cmd+c", "cmd+v", "cmd+l", "pageup", "pagedown",
        "cmd+u", "cmd+shift+u", "cmd+/", "cmd+]", "cmd+[", "fn+up", "fn+down"
    ]
    private static let snippets = ["a", "x\n", "# h", "```\n", "- ", "> q", "**b**", "é", "👍🏽", "漢字", "\t", "  ", "\n\n", "word ", "`c`", "[l](u)"]
    private var actions: [String] = []

    func testAroundTenLines() { edit(seed: 1, lines: 10, highlighting: .plain, wrapColumns: 30) }
    func testAroundAHundredLines() { edit(seed: 2, lines: 100, highlighting: .markdown, wrapColumns: 30) }
    func testAHundredLinesUnwrapped() { edit(seed: 3, lines: 99, highlighting: .plain, wrapColumns: nil) }
    func testMarkdownPastAHundredLines() { edit(seed: 4, lines: 101, highlighting: .markdown, wrapColumns: nil) }

    private func edit(seed: UInt64, lines: Int, highlighting: Highlighting, wrapColumns: Int?, steps: Int = 300) {
        var random = SeededRandom(state: seed)
        let text = (1...lines).map { $0 % 7 == 0 ? "long line \($0) " + String(repeating: "word ", count: 30) : "line \($0)" }
            .joined(separator: "\n")
        let editor = EditorDriver(
            text: text, head: (text as NSString).length, height: 300, wrapColumns: wrapColumns, highlighting: highlighting, lineNumbers: true
        )
        for step in 0..<steps {
            let roll = Int.random(in: 0..<100, using: &random)
            switch roll {
            case ..<55:
                let key = Self.keys.randomElement(using: &random)!
                actions.append(key)
                editor.press(key)
            case ..<85:
                let snippet = Self.snippets.randomElement(using: &random)!
                actions.append("type \(snippet.debugDescription)")
                editor.type(snippet)
            case ..<92:
                let isUndo = Bool.random(using: &random)
                actions.append(isUndo ? "undo" : "redo")
                isUndo ? editor.undo() : editor.redo()
            case ..<96:
                let offset = Int.random(in: 0...editor.text.utf16.count, using: &random)
                actions.append("click at \(offset)")
                editor.click(at: offset)
            default:
                let count = Int.random(in: 1...(lines + 5), using: &random)
                actions.append("replace all with \(count) lines")
                editor.engine.replaceAll(with: (1...count).map { "new \($0)" }.joined(separator: "\n"))
            }
            if step % 50 == 0 { _ = editor.drawing() }
        }
        _ = editor.drawing()
    }

    override func record(_ issue: XCTIssue) {
        var issue = issue
        issue.compactDescription += " (after: \(actions.suffix(8).joined(separator: ", ")))"
        super.record(issue)
    }
}

/// The same numbers on every run.
private struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state ^ (state >> 29)
    }
}
