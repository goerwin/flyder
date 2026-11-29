import Foundation
@testable import Flyder

/// Answers the save questions like a user would, and records what was asked.
@MainActor
final class FakeDialogs: Dialogs {
    var choice = SaveChoice.save
    var acceptsSaveAs = false
    var location: URL?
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

    func show(_ error: Error) { asked.append("error") }
}
