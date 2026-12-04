import FlyderCore
import Foundation
import Observation

/// The open folder: choosing it, getting it back on launch, its files, and the open file.
@MainActor
@Observable
final class FolderModel {
    enum Screen: Equatable {
        /// Getting the saved folder back.
        case launching
        /// No folder yet, or the saved one is gone (`message` says so).
        case onboarding(message: String?)
        case folder(name: String)
    }

    struct OpenFile: Equatable {
        enum Content: Equatable {
            static func == (a: Content, b: Content) -> Bool {
                switch (a, b) {
                case (.loading, .loading), (.downloading, .downloading), (.unsupported, .unsupported): true
                case let (.document(a), .document(b)): a === b
                case let (.failed(a), .failed(b)): a == b
                default: false
                }
            }

            case loading
            /// Only in iCloud, being downloaded.
            case downloading
            case document(DocumentSession)
            /// Binary, or not UTF-8.
            case unsupported
            case failed(String)
        }

        let path: String
        var content: Content

        var document: DocumentSession? {
            if case .document(let document) = content { document } else { nil }
        }
    }

    private(set) var screen = Screen.launching
    private(set) var tree: [FileNode] = []
    private(set) var file: OpenFile?

    private let bookmarks: FolderBookmarks
    private let memory: FolderMemory
    private let connect: (URL) -> FolderAccess
    private let autosavePause: () async throws -> Void
    private var folder: URL?
    private var access: FolderAccess?

    /// - Parameter autosavePause: how long an edited file waits after the last edit to save.
    init(
        bookmarks: FolderBookmarks, memory: FolderMemory, connect: @escaping (URL) -> FolderAccess,
        autosavePause: @escaping () async throws -> Void = { try await Task.sleep(for: .seconds(1)) }
    ) {
        self.bookmarks = bookmarks
        self.memory = memory
        self.connect = connect
        self.autosavePause = autosavePause
    }

    /// Opens the folder from the last launch, or shows onboarding.
    func launch() async {
        guard let saved = memory.savedBookmark() else {
            screen = .onboarding(message: nil)
            return
        }
        guard let (folder, isStale) = try? bookmarks.resolve(saved) else {
            screen = .onboarding(message: "The folder Flyder had open can't be found. Open it again.")
            return
        }
        bookmarks.startAccess(to: folder)
        if isStale, let fresh = try? bookmarks.bookmark(for: folder) { memory.saveBookmark(fresh) }
        await open(folder)
    }

    /// A folder picked by the user.
    func choose(_ folder: URL) async {
        bookmarks.startAccess(to: folder)
        do {
            memory.saveBookmark(try bookmarks.bookmark(for: folder))
        } catch {
            bookmarks.stopAccess(to: folder)
            screen = .onboarding(message: "Flyder can't open “\(folder.lastPathComponent)”. Try another folder.")
            return
        }
        await open(folder)
    }

    func openFile(_ path: String) async {
        guard let access else { return }
        await flush()
        file = OpenFile(path: path, content: access.needsDownload(path) ? .downloading : .loading)
        let content: OpenFile.Content
        do {
            let read = try await access.read(path)
            content = .document(DocumentSession(path: path, file: read, save: { try await access.write($0, to: path) }, pause: autosavePause))
        } catch is TextFileError {
            content = .unsupported
        } catch {
            content = .failed(error.localizedDescription)
        }
        // Another file may have been opened meanwhile.
        if file?.path == path { file?.content = content }
    }

    func closeFile() async {
        await flush()
        file = nil
    }

    /// Saves the open file's edits now (the app is leaving the screen).
    func flush() async {
        await file?.document?.flush()
    }

    private func open(_ newFolder: URL) async {
        let newAccess = connect(newFolder)
        let listing: FolderListing
        do {
            listing = try await newAccess.list()
        } catch {
            // The bookmark stays: the folder may come back (an iCloud folder still syncing).
            bookmarks.stopAccess(to: newFolder)
            screen = .onboarding(message: "“\(newFolder.lastPathComponent)” can't be found. Open it again.")
            return
        }
        await flush()
        if let folder, folder != newFolder { bookmarks.stopAccess(to: folder) }
        folder = newFolder
        access = newAccess
        file = nil
        tree = FileTree.build(files: listing.files, folders: listing.folders)
        screen = .folder(name: newFolder.lastPathComponent)
    }
}
