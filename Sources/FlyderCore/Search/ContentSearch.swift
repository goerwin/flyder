import Foundation

/// A folder search (F28).
public struct SearchOptions: Equatable, Sendable {
    public var text: String
    public var caseSensitive = false
    public var wholeWord = false
    public var regex = false
    /// Also search hidden and gitignored files (F29).
    public var includeIgnored = false

    public init(text: String, caseSensitive: Bool = false, wholeWord: Bool = false, regex: Bool = false, includeIgnored: Bool = false) {
        self.text = text
        self.caseSensitive = caseSensitive
        self.wholeWord = wholeWord
        self.regex = regex
        self.includeIgnored = includeIgnored
    }
}

public struct LineMatch: Equatable, Sendable {
    /// 1-based line number.
    public let line: Int
    /// The line's text, without its line break.
    public let text: String
    /// Matched character offsets in `text`.
    public let ranges: [Range<Int>]

    public init(line: Int, text: String, ranges: [Range<Int>]) {
        self.line = line
        self.text = text
        self.ranges = ranges
    }
}

public struct FileMatches: Equatable, Sendable {
    /// Path relative to the searched folder.
    public let path: String
    public var matches: [LineMatch]

    public init(path: String, matches: [LineMatch]) {
        self.path = path
        self.matches = matches
    }
}

public struct SearchResults: Equatable, Sendable {
    public var files: [FileMatches] = []
    /// True when the search stopped at the limit, so there may be more matches.
    public var isLimited = false

    public init(files: [FileMatches] = [], isLimited: Bool = false) {
        self.files = files
        self.isLimited = isLimited
    }

    public var matchCount: Int { files.reduce(0) { $0 + $1.matches.count } }

    /// Adds a match, grouping it with earlier matches in the same file.
    mutating func append(_ match: LineMatch, path: String) {
        if files.last?.path == path {
            files[files.count - 1].matches.append(match)
        } else {
            files.append(FileMatches(path: path, matches: [match]))
        }
    }
}

/// Searches file contents (port).
public protocol ContentSearcher: Sendable {
    /// Stops after `limit` matching lines. Cancelling the task stops the search.
    /// - Parameter unsaved: open files with unsaved changes (path relative to `folder` -> text).
    ///   Their text is searched instead of the file on disk, like VS Code. Pass only files the
    ///   search would include (e.g. not gitignored ones).
    func search(_ options: SearchOptions, in folder: String, unsaved: [String: String], limit: Int) async throws -> SearchResults
}

public struct SearchFailure: Error, Equatable, LocalizedError {
    public let message: String
    public var errorDescription: String? { message }

    /// A one-line message from rg's error output. Regex errors span several lines
    /// (showing rg's rewritten pattern), so only their last line, the reason, is kept.
    init(ripgrepError output: String) {
        let lines = output.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        if output.contains("regex parse error"), let reason = lines.last(where: { $0.hasPrefix("error:") }) {
            message = "Invalid regular expression: " + reason.dropFirst("error:".count).trimmingCharacters(in: .whitespaces)
        } else {
            message = lines.first.map { $0.hasPrefix("rg: ") ? String($0.dropFirst(4)) : $0 } ?? "Search failed."
        }
    }
}

/// Searches with `rg --json`, which respects gitignore like the sidebar and Cmd+P.
public struct RipgrepContentSearcher: ContentSearcher {
    public let executable: URL

    public init(executable: URL) {
        self.executable = executable
    }

    /// - Parameters:
    ///   - excluding: paths relative to the folder to skip.
    ///   - path: "." for the folder, "-" for standard input.
    static func arguments(for options: SearchOptions, excluding: [String] = [], path: String = ".") -> [String] {
        var arguments = ["--json", "--no-require-git", "--glob", "!.git", "--max-columns", "400", "--max-columns-preview"]
        arguments.append(options.caseSensitive ? "--case-sensitive" : "--ignore-case")
        if options.wholeWord { arguments.append("--word-regexp") }
        if !options.regex { arguments.append("--fixed-strings") }
        arguments += ["--hidden"] + FileTree.alwaysHidden.flatMap { ["--glob", "!\($0)"] }
        if options.includeIgnored { arguments.append("--no-ignore") }
        // "/" anchors a glob to the folder; a backslash makes glob characters in names literal.
        for excluded in excluding { arguments += ["--glob", "!/" + escapedGlob(excluded)] }
        // "--" so a search for "-x" isn't read as an option. The explicit "." matters: without
        // a path, rg searches standard input when it isn't a terminal (as in the app).
        return arguments + ["--", options.text, path]
    }

    private static func escapedGlob(_ path: String) -> String {
        path.reduce(into: "") { result, character in
            if "*?[]{}\\!".contains(character) { result.append("\\") }
            result.append(character)
        }
    }

    public func search(_ options: SearchOptions, in folder: String, unsaved: [String: String], limit: Int) async throws -> SearchResults {
        guard !options.text.isEmpty else { return SearchResults() }
        // Unsaved files first (they're what's being edited), then the rest from disk.
        var results = SearchResults()
        for (path, text) in unsaved.sorted(by: { $0.key < $1.key }) {
            let found = try await run(Self.arguments(for: options, path: "-"), in: folder, input: Data(text.utf8), path: path, limit: limit - results.matchCount)
            results.files += found.files
            if found.isLimited || results.matchCount >= limit { results.isLimited = true; return results }
        }
        let disk = try await run(Self.arguments(for: options, excluding: Array(unsaved.keys)), in: folder, input: nil, path: nil, limit: limit - results.matchCount)
        results.files += disk.files
        results.isLimited = disk.isLimited
        return results
    }

    /// Runs rg and collects its matches. With `input`, rg searches it (standard input), and its
    /// matches get `path`.
    private func run(_ arguments: [String], in folder: String, input: Data?, path inputPath: String?, limit: Int) async throws -> SearchResults {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: folder)
        let output = Pipe()
        let errors = Pipe()
        let inputPipe = input.map { _ in Pipe() }
        if let inputPipe { process.standardInput = inputPipe } else { process.standardInput = FileHandle.nullDevice }
        process.standardOutput = output
        process.standardError = errors
        let box = ProcessBox(process)
        return try await withTaskCancellationHandler {
            try await Task.detached {
                try box.start()
                let errorData = PipeDrain(errors)
                if let input, let writer = inputPipe?.fileHandleForWriting {
                    // Written on another thread, so a big input can't block reading the output.
                    Thread.detachNewThread {
                        try? writer.write(contentsOf: input)
                        try? writer.close()
                    }
                }
                var results = SearchResults()
                var buffer = Data()
                let reader = output.fileHandleForReading
                reading: while true {
                    let chunk = reader.availableData
                    if chunk.isEmpty { break }
                    buffer.append(chunk)
                    while let newline = buffer.firstIndex(of: 0x0A) {
                        let line = buffer[buffer.startIndex..<newline]
                        buffer = Data(buffer[(newline + 1)...])
                        guard let (path, match) = RipgrepJSON.match(from: line) else { continue }
                        results.append(match, path: inputPath ?? path)
                        if results.matchCount >= limit {
                            results.isLimited = true
                            box.stop()
                            break reading
                        }
                    }
                }
                let errorText = String(decoding: errorData.wait(), as: UTF8.self)
                box.process.waitUntilExit()
                try Task.checkCancellation()
                // Status 2 with no matches means a real error, like an invalid regex.
                // (rg also returns 2 when some files can't be read, alongside real matches.)
                if box.process.terminationReason == .exit, box.process.terminationStatus == 2, results.files.isEmpty {
                    throw SearchFailure(ripgrepError: errorText)
                }
                return results
            }.value
        } onCancel: {
            box.stop()
        }
    }
}

/// `Process` isn't Sendable; it's only touched to run, read, and stop it. Starting and
/// stopping are locked: stopping a process that hasn't started raises an exception (a
/// crash), and a search cancelled before it starts must not start.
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

/// Reads `rg --json` output lines.
enum RipgrepJSON {
    private struct Message: Decodable {
        let type: String
        let data: MatchData?
    }

    private struct MatchData: Decodable {
        let path: Text
        let lines: Text
        let line_number: Int?
        let submatches: [Submatch]
    }

    private struct Text: Decodable {
        /// Missing when the content isn't valid UTF-8 (rg sends base64 `bytes` instead).
        let text: String?
    }

    private struct Submatch: Decodable {
        let start: Int
        let end: Int
    }

    /// The match in one output line, or nil for other message types (begin, end, summary).
    static func match(from line: some DataProtocol) -> (path: String, match: LineMatch)? {
        guard let message = try? JSONDecoder().decode(Message.self, from: Data(line)), message.type == "match",
              let data = message.data, var path = data.path.text, let raw = data.lines.text,
              let number = data.line_number else { return nil }
        if path.hasPrefix("./") { path.removeFirst(2) }
        let text = raw.hasSuffix("\r\n") ? String(raw.dropLast(2)) : raw.hasSuffix("\n") ? String(raw.dropLast()) : raw
        let utf8 = Array(raw.utf8)
        // rg reports byte offsets; highlights need character offsets.
        func characters(upTo byte: Int) -> Int { String(decoding: utf8[..<min(byte, utf8.count)], as: UTF8.self).count }
        let length = text.count
        let ranges = data.submatches.compactMap { submatch -> Range<Int>? in
            let start = characters(upTo: submatch.start)
            let end = min(characters(upTo: submatch.end), length)
            return start < end ? start..<end : nil
        }
        return (path, LineMatch(line: number, text: text, ranges: ranges))
    }
}

extension LineMatch {
    /// The line for a one-line preview: leading indentation removed and, when the first
    /// match is far from the start, cut to show it with up to `context` characters before
    /// it (marked with "…"). Highlight ranges are shifted to match.
    public func preview(context: Int = 24) -> (text: String, ranges: [Range<Int>]) {
        let characters = Array(text)
        var start = characters.prefix { $0 == " " || $0 == "\t" }.count
        var prefix = ""
        if let first = ranges.map(\.lowerBound).min(), first - start > context {
            start = first - context
            prefix = "…"
        }
        let shifted = ranges.compactMap { range -> Range<Int>? in
            let lower = max(range.lowerBound - start, 0) + prefix.count
            let upper = range.upperBound - start + prefix.count
            return lower < upper ? lower..<upper : nil
        }
        return (prefix + String(characters[min(start, characters.count)...]), shifted)
    }
}
