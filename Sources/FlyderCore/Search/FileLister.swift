import Foundation
import Synchronization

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

/// Lists files with `fd` (F30), an alternative to `rg --files` with the same ignore rules.
public struct FdFileLister: FileLister {
    public let executable: URL

    public init(executable: URL) {
        self.executable = executable
    }

    public func files(in folder: String, includeIgnored: Bool) async throws -> [String] {
        var arguments = ["--type", "file", "--hidden", "--no-require-git", "--color", "never", "--strip-cwd-prefix=always"]
        arguments += FileTree.alwaysHidden.flatMap { ["--exclude", $0] }
        if includeIgnored { arguments.append("--no-ignore") }
        let output = try await ProcessRunner.run(executable, arguments: arguments, in: folder)
        return output.split(separator: "\n").map(String.init)
    }
}

/// Finds command-line tools like `fd` or `fzf`. Apps opened from Finder or Alfred
/// don't get the shell's PATH, so Homebrew's folders are checked too.
public enum ExternalTool {
    public static func find(_ name: String, path: String? = ProcessInfo.processInfo.environment["PATH"]) -> URL? {
        let folders = (path ?? "").split(separator: ":").map(String.init) + ["/opt/homebrew/bin", "/usr/local/bin"]
        return folders.lazy
            .map { URL(fileURLWithPath: $0).appending(path: name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}

enum ProcessRunner {
    struct Failure: Error, Equatable {
        let status: Int32
        let message: String
    }

    /// Runs a command off the main thread and returns its standard output.
    /// Exit status 1 counts as success, since `rg` and `fzf` use it for "nothing found".
    /// - Parameter input: written to the command's standard input (otherwise it reads nothing).
    static func run(_ executable: URL, arguments: [String], in folder: String, input: Data? = nil) async throws -> String {
        try await Task.detached {
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            process.currentDirectoryURL = URL(fileURLWithPath: folder)
            let output = Pipe()
            let errors = Pipe()
            let stdin = Pipe()
            process.standardOutput = output
            process.standardError = errors
            process.standardInput = input == nil ? FileHandle.nullDevice : stdin
            try process.run()
            let errorData = PipeDrain(errors)
            if let input {
                // Written on another thread so a large input can't block reading the output.
                DispatchQueue.global().async {
                    try? stdin.fileHandleForWriting.write(contentsOf: input)
                    try? stdin.fileHandleForWriting.close()
                }
            }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus <= 1 else {
                throw Failure(status: process.terminationStatus, message: String(decoding: errorData.wait(), as: UTF8.self))
            }
            return String(decoding: data, as: UTF8.self)
        }.value
    }
}

/// Reads a pipe to its end on another thread, so a process that writes a lot to it (like
/// `rg`, one line per folder it can't read) never stops on a full pipe while its other
/// output is being read. Start it once the process runs.
final class PipeDrain: Sendable {
    private let data = Mutex(Data())
    private let done = DispatchGroup()

    init(_ pipe: Pipe) {
        done.enter()
        DispatchQueue.global().async { [self] in
            let read = pipe.fileHandleForReading.readDataToEndOfFile()
            data.withLock { $0 = read }
            done.leave()
        }
    }

    /// Everything written to the pipe, once the process has closed it.
    func wait() -> Data {
        done.wait()
        return data.withLock { $0 }
    }
}
