// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Flyder",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Flyder", targets: ["Flyder"]),
        .executable(name: "FlyderCLI", targets: ["FlyderCLI"])
    ],
    targets: [
        .target(name: "FlyderCore"),
        .executableTarget(name: "Flyder", dependencies: ["FlyderCore"]),
        .executableTarget(name: "FlyderCLI", dependencies: ["FlyderCore"]),
        .testTarget(name: "FlyderCoreTests", dependencies: ["FlyderCore"]),
        .executableTarget(name: "FlyderBench", path: "Benchmarks/FlyderBench"),
        .executableTarget(name: "BenchBaseline", path: "Benchmarks/BenchBaseline")
    ],
    swiftLanguageModes: [.v6]
)
