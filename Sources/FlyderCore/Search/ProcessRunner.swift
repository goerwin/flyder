#if os(macOS)
import Foundation
import Synchronization

/// Runs command-line tools (`fd`, `rg`, `fzf`) off the main thread.
enum ProcessRunner {
    struct Failure: Error, Equatable {
        let status: Int32
        let message: String
    }

    /// How the process ended.
    struct Exit: Sendable {
        let status: Int32
        /// Stopped before it finished: `read` returned early, or the task was cancelled.
        let wasStopped: Bool
        let errorOutput: String
    }

    /// Runs `executable` and returns its standard output's non-empty lines. Exit status 1 counts as
    /// success, since `rg` and `fzf` use it for "nothing found", and so does a silent status 2:
    /// `rg --no-messages` uses it for files it couldn't read.
    /// - Parameter input: written to the command's standard input (otherwise it reads nothing).
    static func lines(_ executable: URL, arguments: [String], in folder: String, input: Data? = nil) async throws -> [String] {
        let (lines, exit) = try await run(executable, arguments: arguments, in: folder, input: input) { lines in
            lines.compactMap { $0.isEmpty ? nil : String(decoding: $0, as: UTF8.self) }
        }
        guard exit.status <= 1 || (exit.status == 2 && exit.errorOutput.isEmpty) else { throw Failure(status: exit.status, message: exit.errorOutput) }
        return lines
    }

    /// Runs `executable` and hands its standard output to `read` as it arrives, one line at a
    /// time. The process is stopped if `read` returns before the output ends, or when the
    /// task is cancelled.
    static func run<Value: Sendable>(
        _ executable: URL, arguments: [String], in folder: String, input: Data? = nil,
        read: @escaping @Sendable (OutputLines) throws -> Value
    ) async throws -> (Value, Exit) {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: folder)
        let output = Pipe()
        let errors = Pipe()
        let inputPipe = input.map { _ in Pipe() }
        process.standardInput = inputPipe ?? FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors
        let box = ProcessBox(process)
        return try await withTaskCancellationHandler {
            try await onOwnThread {
                try box.start()
                let errorOutput = PipeDrain(errors)
                if let input, let writer = inputPipe?.fileHandleForWriting {
                    // Or macOS ends the app when the command quits before reading everything.
                    _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
                    // Written on another thread, so a big input can't block reading the output.
                    Thread.detachNewThread {
                        try? writer.write(contentsOf: input)
                        try? writer.close()
                    }
                }
                let lines = OutputLines(output.fileHandleForReading)
                let value = try read(lines)
                if !lines.isAtEnd { box.stop() }
                let error = String(decoding: errorOutput.wait(), as: UTF8.self)
                process.waitUntilExit()
                let exit = Exit(status: process.terminationStatus, wasStopped: process.terminationReason == .uncaughtSignal, errorOutput: error)
                return (value, exit)
            }
        } onCancel: {
            box.stop()
        }
    }

    /// Runs `work`, which blocks while it waits for a process, on a thread of its own. Tasks share
    /// one thread per core, so a few blocked ones would stop every other task in the app.
    private static func onOwnThread<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            Thread.detachNewThread { continuation.resume(with: Result(catching: work)) }
        }
    }
}

/// A process's standard output, line by line (without the newline), read as it arrives.
final class OutputLines: Sequence, IteratorProtocol {
    private let handle: FileHandle
    private var buffer = Data()
    /// All of the output was read.
    private(set) var isAtEnd = false

    init(_ handle: FileHandle) {
        self.handle = handle
    }

    func next() -> Data? {
        while true {
            if let newline = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<newline]
                buffer.removeSubrange(buffer.startIndex...newline)
                return Data(line)
            }
            if isAtEnd {
                // The last line, when the output doesn't end with a newline.
                guard !buffer.isEmpty else { return nil }
                defer { buffer = Data() }
                return buffer
            }
            let chunk = handle.availableData
            if chunk.isEmpty { isAtEnd = true } else { buffer.append(chunk) }
        }
    }
}

/// `Process` isn't Sendable; it's only touched to run, read, and stop it. Starting and
/// stopping are locked: stopping a process that hasn't started raises an exception (a
/// crash), and a run cancelled before it starts must not start.
private final class ProcessBox: @unchecked Sendable {
    let process: Process
    private let lock = NSLock()
    private var isStopped = false

    init(_ process: Process) { self.process = process }

    func start() throws {
        try lock.withLock {
            guard !isStopped else { throw CancellationError() }
            try process.run()
        }
    }

    func stop() {
        lock.withLock {
            isStopped = true
            if process.isRunning { process.terminate() }
        }
    }
}

/// Reads a pipe to its end on another thread, so a process that writes a lot to it (like
/// `rg`, one line per folder it can't read) never stops on a full pipe while its other
/// output is being read. Start it once the process runs.
private final class PipeDrain: Sendable {
    private let data = Mutex(Data())
    private let done = DispatchGroup()

    init(_ pipe: Pipe) {
        done.enter()
        Thread.detachNewThread { [self] in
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
#endif
