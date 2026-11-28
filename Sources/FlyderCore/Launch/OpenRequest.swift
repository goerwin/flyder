import Foundation

/// Paths passed to the `flyder` CLI, resolved to absolute paths in the given order.
public struct OpenRequest: Equatable, Sendable {
    public enum Failure: Error, Equatable {
        case missingPaths([String])
    }

    public let paths: [String]

    /// - Parameter exists: checks whether an absolute path exists on disk.
    public static func resolve(
        arguments: [String],
        currentDirectory: String,
        exists: (String) -> Bool
    ) throws(Failure) -> OpenRequest {
        let paths = arguments.map { argument in
            let expanded = NSString(string: argument).expandingTildeInPath
            let absolute = expanded.hasPrefix("/")
                ? expanded
                : NSString(string: currentDirectory).appendingPathComponent(expanded)
            return NSString(string: absolute).standardizingPath
        }
        let missing = paths.filter { !exists($0) }
        guard missing.isEmpty else { throw .missingPaths(missing) }
        return OpenRequest(paths: paths)
    }
}
