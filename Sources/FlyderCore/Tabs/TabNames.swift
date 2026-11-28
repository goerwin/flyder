import Foundation

/// Tells apart tabs whose files share a name, like VS Code: "notes.md  work" and "notes.md  home".
public enum TabNames {
    /// For each path, the shortest end of its parent folder path that no other path with the
    /// same file name shares, or nil when the name is unique (or there's no path).
    public static func hints(for paths: [String?]) -> [String?] {
        let folders = paths.map { $0.map { ($0 as NSString).deletingLastPathComponent.split(separator: "/").map(String.init) } }
        let names = paths.map { $0.map { ($0 as NSString).lastPathComponent } }
        return paths.indices.map { index in
            guard let name = names[index], let mine = folders[index] else { return nil }
            let others = paths.indices.filter { $0 != index && names[$0] == name }.compactMap { folders[$0] }
            guard !others.isEmpty else { return nil }
            // Add parent folders until no other same-name file's folder ends the same way.
            for depth in 1...max(mine.count, 1) {
                let suffix = mine.suffix(depth)
                if !others.contains(where: { $0.suffix(depth) == suffix }) { return suffix.joined(separator: "/") }
            }
            return mine.joined(separator: "/")
        }
    }
}
