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
