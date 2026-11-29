import Foundation
import FlyderCore

/// Lists what's on disk like the real lister, with gitignore rules replaced by a list of
/// ignored paths (the rules themselves are tested with ripgrep in FlyderCoreTests).
struct FakeLister: FileLister {
    /// Relative paths of ignored files and folders.
    var ignored: [String] = []

    func files(in folder: String, includeIgnored: Bool) async throws -> [String] {
        var files: [String] = []
        let enumerator = FileManager.default.enumerator(atPath: folder)
        while let path = enumerator?.nextObject() as? String {
            let name = (path as NSString).lastPathComponent
            if name == ".git" { enumerator?.skipDescendants() }
            guard name != ".git", name != ".DS_Store", enumerator?.fileAttributes?[.type] as? FileAttributeType == .typeRegular else { continue }
            if !includeIgnored, ignored.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { continue }
            files.append(path)
        }
        return files
    }
}
