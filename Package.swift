// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Flyder",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Flyder", targets: ["Flyder"]),
        .executable(name: "FlyderCLI", targets: ["FlyderCLI"])
    ],
    dependencies: [
        .package(url: "https://github.com/ordo-one/FuzzyMatch.git", from: "1.4.0"),
        .package(path: "Packages/FlyderEditor"),
        .package(path: "Packages/OffscreenUI")
    ],
    targets: [
        .target(name: "FlyderCore", dependencies: [.product(name: "FuzzyMatch", package: "FuzzyMatch")]),
        .executableTarget(name: "Flyder", dependencies: ["FlyderCore", .product(name: "FlyderEditor", package: "FlyderEditor")]),
        .executableTarget(name: "FlyderCLI", dependencies: ["FlyderCore"]),
        .testTarget(name: "FlyderCoreTests", dependencies: ["FlyderCore"]),
        .testTarget(name: "FlyderTests", dependencies: ["Flyder", .product(name: "FlyderEditor", package: "FlyderEditor"), "OffscreenUI"]),
        .executableTarget(name: "FlyderBench", path: "Benchmarks/FlyderBench"),
        .executableTarget(name: "BenchBaseline", path: "Benchmarks/BenchBaseline"),
        .executableTarget(name: "SearchBench", dependencies: ["FlyderCore"], path: "Benchmarks/SearchBench"),
        .executableTarget(name: "SwitchBench", path: "Benchmarks/SwitchBench")
    ],
    swiftLanguageModes: [.v6]
)
