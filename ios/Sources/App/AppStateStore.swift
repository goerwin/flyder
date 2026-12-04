import Foundation

/// Keeps the app's `SavedState` in a JSON file.
struct AppStateStore: StateMemory {
    let url: URL

    func load() -> SavedState {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(SavedState.self, from: $0) } ?? SavedState()
    }

    func save(_ state: SavedState) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(state).write(to: url, options: .atomic)
        } catch {
            assertionFailure("Couldn't save the app state: \(error)")
        }
    }
}
