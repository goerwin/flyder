// swift-tools-version: 6.2
import PackageDescription

/// For tests: shows a view in an offscreen window and uses it like a person, with real key
/// and mouse events, then reads what it draws. Nothing reaches the screen, the mouse or the
/// menu bar, so tests run in parallel and in the background.
let package = Package(
    name: "OffscreenUI",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "OffscreenUI", targets: ["OffscreenUI"])
    ],
    targets: [
        .target(name: "OffscreenUI")
    ],
    swiftLanguageModes: [.v6]
)
