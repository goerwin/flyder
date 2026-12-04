// swift-tools-version: 6.2
import PackageDescription

/// Flyder's text editor: a TextKit 2 text view with Markdown highlighting and code
/// editing commands. It knows nothing about files, tabs or settings files; the host app
/// talks to it only through `EditorEngine`, `EditorSettings`, `EditorTheme` and `EditorActions`.
/// `FlyderText` holds the parts that don't depend on AppKit (highlighting, colors, line
/// edits), shared with the iPhone app.
let package = Package(
    name: "FlyderEditor",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "FlyderEditor", targets: ["FlyderEditor"]),
        .library(name: "FlyderText", targets: ["FlyderText"])
    ],
    dependencies: [
        .package(path: "../OffscreenUI")
    ],
    targets: [
        .target(name: "FlyderText"),
        .target(name: "FlyderEditor", dependencies: ["FlyderText"]),
        .testTarget(name: "FlyderTextTests", dependencies: ["FlyderText"]),
        .testTarget(name: "FlyderEditorTests", dependencies: ["FlyderEditor", "FlyderText", "OffscreenUI"])
    ],
    swiftLanguageModes: [.v6]
)
