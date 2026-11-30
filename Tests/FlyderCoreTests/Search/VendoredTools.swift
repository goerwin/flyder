import XCTest

/// The `rg` downloaded by `Scripts/fetch-tool.sh` (run by every app build). Skips the test if missing.
func vendoredRipgrep() throws -> URL {
    try vendoredTool("ripgrep-16.0.0-aarch64-apple-darwin/rg")
}

/// The `fd` downloaded by `Scripts/fetch-tool.sh`. Skips the test if missing.
func vendoredFd() throws -> URL {
    try vendoredTool("fd-v10.5.2-aarch64-apple-darwin/fd")
}

private func vendoredTool(_ path: String) throws -> URL {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let tool = root.appending(path: ".build/vendor/\(path)")
    try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: tool.path), "run Scripts/fetch-tool.sh first")
    return tool
}

/// Writes `files` (relative path -> contents) into a new temporary folder.
func makeFolder(_ files: [String: String]) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "flyder-test-\(UUID().uuidString)")
    for (path, text) in files {
        let url = folder.appending(path: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
    return folder
}

/// Adds folders that can't be read to `folder`: `rg` reports each one on standard error,
/// together more than a pipe holds. They're made readable again when the test ends.
func addUnreadableFolders(to folder: URL, count: Int = 1500, in test: XCTestCase) throws {
    for index in 0..<count {
        let locked = folder.appending(path: "locked/folder-that-cannot-be-read-\(index)")
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked.path)
    }
    test.addTeardownBlock {
        for index in 0..<count {
            let locked = folder.appending(path: "locked/folder-that-cannot-be-read-\(index)").path
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked)
        }
    }
}

/// `work`'s result, or an error if it takes over `seconds` (instead of a test that never ends).
func finishing<T: Sendable>(within seconds: Double, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
    let done = XCTestExpectation(description: "finished")
    let task = Task {
        defer { done.fulfill() }
        return try await work()
    }
    guard await XCTWaiter().fulfillment(of: [done], timeout: seconds) == .completed else {
        task.cancel()
        throw TimedOut(seconds: seconds)
    }
    return try await task.value
}

struct TimedOut: Error {
    let seconds: Double
}
