import FlyderCore

/// For windows whose tests don't search the folder.
struct NoSearcher: ContentSearcher {
    func search(_ options: SearchOptions, in folder: String, unsaved: [String: String], limit: Int) async throws -> SearchResults {
        SearchResults()
    }
}
