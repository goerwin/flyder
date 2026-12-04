// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Flyder",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .executable(name: "Flyder", targets: ["Flyder"]),
        .executable(name: "FlyderCLI", targets: ["FlyderCLI"]),
        .library(name: "FlyderCore", targets: ["FlyderCore"])
    ],
    dependencies: [
        .package(url: "https://github.com/ordo-one/FuzzyMatch.git", from: "1.4.0"),
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.0"),
        .package(path: "Packages/FlyderEditor"),
        .package(path: "Packages/OffscreenUI")
    ],
    targets: [
        .target(name: "FlyderCore", dependencies: [.product(name: "FuzzyMatch", package: "FuzzyMatch")]),
        .executableTarget(
            name: "Flyder",
            dependencies: [
                "FlyderCore",
                .product(name: "FlyderEditor", package: "FlyderEditor"),
                .product(name: "FlyderText", package: "FlyderEditor"),
                .product(name: "Sparkle", package: "Sparkle")
            ],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .executableTarget(name: "FlyderCLI", dependencies: ["FlyderCore"]),
        .testTarget(name: "FlyderCoreTests", dependencies: ["FlyderCore"]),
        .testTarget(name: "FlyderTests", dependencies: [
            "Flyder", .product(name: "FlyderEditor", package: "FlyderEditor"), .product(name: "FlyderText", package: "FlyderEditor"), "OffscreenUI"
        ]),
        .executableTarget(name: "FlyderBench", path: "Benchmarks/FlyderBench"),
        .executableTarget(name: "BenchBaseline", path: "Benchmarks/BenchBaseline"),
        .executableTarget(name: "SearchBench", dependencies: ["FlyderCore"], path: "Benchmarks/SearchBench"),
        .executableTarget(name: "SwitchBench", path: "Benchmarks/SwitchBench")
    ],
    swiftLanguageModes: [.v6]
)
