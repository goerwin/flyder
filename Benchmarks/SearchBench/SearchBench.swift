import FlyderCore
import Foundation

/// Compares the swappable search backends (F30) on a generated folder: file listing
/// (`rg --files` vs `fd`) and Cmd+P matching (built-in vs `fzf --filter`).
/// Usage: SearchBench <rg executable>
@main
@MainActor
struct SearchBench {
    static let files = 20_000
    static let runs = 7
    static let queries = ["notes", "srcmod42", "docs/readme", "zzzz"]

    static func main() async throws {
        let rg = URL(fileURLWithPath: CommandLine.arguments[1])
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        print("Search backends, \(files) files (median of \(runs) runs):")
        var listers: [(String, FileLister)] = [("rg --files", RipgrepFileLister(executable: rg))]
        if let fd = ExternalTool.find("fd") { listers.append(("fd", FdFileLister(executable: fd))) } else { print("  fd isn't installed, skipped") }
        var paths: [String] = []
        for (name, lister) in listers {
            let (time, listed) = try await median { try await lister.files(in: folder.path, includeIgnored: false) }
            paths = listed
            print("  list   \(name.padding(toLength: 12, withPad: " ", startingAt: 0)) \(format(time))  (\(paths.count) files)")
        }

        var matchers: [(String, FileMatcher)] = [("built-in", FileFinder())]
        if let fzf = ExternalTool.find("fzf") { matchers.append(("fzf", FzfMatcher(executable: fzf))) } else { print("  fzf isn't installed, skipped") }
        for (name, matcher) in matchers {
            let candidates = paths
            let (total, _) = try await median {
                for query in queries { _ = try await matcher.matches(for: query, in: candidates, pinned: [], limit: 50) }
            }
            let time = total / Double(queries.count)
            print("  match  \(name.padding(toLength: 12, withPad: " ", startingAt: 0)) \(format(time))  per query")
        }
    }

    /// Nested folders of notes and code, plus an ignored build folder.
    static func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "flyder-search-bench-\(UUID().uuidString)")
        let manager = FileManager.default
        for index in 0..<files {
            let directory = folder.appending(path: "src/mod\(index % 200)/part\(index % 7)")
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            manager.createFile(atPath: directory.appending(path: "notes-\(index).md").path, contents: nil)
        }
        try manager.createDirectory(at: folder.appending(path: "build"), withIntermediateDirectories: true)
        for index in 0..<2000 { manager.createFile(atPath: folder.appending(path: "build/out-\(index).md").path, contents: nil) }
        try "build/\n".write(to: folder.appending(path: ".gitignore"), atomically: true, encoding: .utf8)
        return folder
    }

    /// The median time of `runs` runs, and the last result.
    static func median<Result>(_ work: () async throws -> Result) async throws -> (Double, Result) {
        var times: [Double] = []
        var result: Result?
        for _ in 0..<runs {
            let start = ContinuousClock.now
            result = try await work()
            let elapsed = ContinuousClock.now - start
            times.append(Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15)
        }
        return (times.sorted()[runs / 2], result!)
    }

    static func format(_ ms: Double) -> String { String(format: "%7.1fms", ms) }
}
