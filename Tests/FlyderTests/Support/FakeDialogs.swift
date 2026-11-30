import AppKit
@testable import Flyder

/// Answers the window's questions like a user would, and records what was asked.
@MainActor
final class FakeDialogs: Dialogs {
    var choice = SaveChoice.save
    var acceptsSaveAs = false
    var location: URL?
    var confirms = false
    /// Typed in `ask`; nil cancels.
    var answer: String?
    private(set) var asked: [String] = []

    func confirmSave(of titles: [String]) async -> SaveChoice {
        asked.append("save \(titles.joined(separator: ", "))?")
        return choice
    }

    func offerSaveAs(title: String) async -> Bool {
        asked.append("\(title)'s folder is gone")
        return acceptsSaveAs
    }

    func saveLocation(name: String, directory: String?) async -> URL? {
        asked.append("where to save \(name)?")
        return location
    }

    func confirm(_ title: String, message: String, button: String, key: String) async -> Bool {
        asked.append(title)
        return confirms
    }

    func ask(_ title: String, message: String, initial: String, selection: NSRange, button: String, label: String, width: CGFloat) async -> String? {
        asked.append("\(title): \(initial)")
        return answer
    }

    func show(_ error: Error) { asked.append("error") }
}
