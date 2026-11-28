import Foundation

/// Lists the files of a folder (port). Paths are relative to the folder.
public protocol FileLister: Sendable {
    /// Lists dotfiles too, but never `.git` or `.DS_Store` (F29).
    /// - Parameter includeIgnored: also list gitignored files.
    func files(in folder: String, includeIgnored: Bool) async throws -> [String]
}

/// Lists files with `rg --files`, which applies git's ignore rules exactly (F30).
public struct RipgrepFileLister: FileLister {
    public let executable: URL

    public init(executable: URL) {
        self.executable = executable
    }

    public func files(in folder: String, includeIgnored: Bool) async throws -> [String] {
        var arguments = ["--files", "--hidden", "--no-require-git"] + FileTree.alwaysHidden.flatMap { ["--glob", "!\($0)"] }
        if includeIgnored { arguments.append("--no-ignore") }
        let output = try await ProcessRunner.run(executable, arguments: arguments, in: folder)
        return output.split(separator: "\n").map { String($0.hasPrefix("./") ? $0.dropFirst(2) : $0) }
    }
}

enum ProcessRunner {
    struct Failure: Error, Equatable {
        let status: Int32
        let message: String
    }

    /// Runs a command off the main thread and returns its standard output.
    /// Exit status 1 counts as success, since `rg` uses it for "nothing found".
    static func run(_ executable: URL, arguments: [String], in folder: String) async throws -> String {
        try await Task.detached {
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            process.currentDirectoryURL = URL(fileURLWithPath: folder)
            let output = Pipe()
            let errors = Pipe()
            process.standardOutput = output
            process.standardError = errors
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            let errorData = errors.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus <= 1 else {
                throw Failure(status: process.terminationStatus, message: String(decoding: errorData, as: UTF8.self))
            }
            return String(decoding: data, as: UTF8.self)
        }.value
    }
}
