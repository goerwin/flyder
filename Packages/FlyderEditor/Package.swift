// swift-tools-version: 6.2
import PackageDescription

/// Flyder's text editor: a TextKit 2 text view with Markdown highlighting and code
/// editing commands. It knows nothing about files, tabs or settings files; the host app
/// talks to it only through `EditorEngine`, `EditorSettings`, `EditorTheme` and `EditorActions`.
let package = Package(
    name: "FlyderEditor",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "FlyderEditor", targets: ["FlyderEditor"])
    ],
    dependencies: [
        .package(path: "../OffscreenUI")
    ],
    targets: [
        .target(name: "FlyderEditor"),
        .testTarget(name: "FlyderEditorTests", dependencies: ["FlyderEditor", "OffscreenUI"])
    ],
    swiftLanguageModes: [.v6]
)
