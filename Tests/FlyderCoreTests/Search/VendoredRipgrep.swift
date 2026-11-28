import XCTest

/// The `rg` downloaded by `Scripts/fetch-rg.sh` (run by every app build). Skips the test if missing.
func vendoredRipgrep() throws -> URL {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let rg = root.appending(path: ".build/vendor/ripgrep-16.0.0-aarch64-apple-darwin/rg")
    try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: rg.path), "run Scripts/fetch-rg.sh first")
    return rg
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
