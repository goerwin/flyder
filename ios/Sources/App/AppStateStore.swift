import Foundation

/// What the app remembers between launches.
struct AppState: Codable, Equatable {
    var folderBookmark: Data?
}

/// Keeps `AppState` in a JSON file.
struct AppStateStore {
    let url: URL

    func load() -> AppState {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(AppState.self, from: $0) } ?? AppState()
    }

    func save(_ state: AppState) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(state).write(to: url, options: .atomic)
        } catch {
            assertionFailure("Couldn't save the app state: \(error)")
        }
    }
}

extension AppStateStore: FolderMemory {
    func savedBookmark() -> Data? { load().folderBookmark }

    func saveBookmark(_ bookmark: Data?) {
        var state = load()
        state.folderBookmark = bookmark
        save(state)
    }
}
