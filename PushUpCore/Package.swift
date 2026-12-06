// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PushUpCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "PushUpCore", targets: ["PushUpCore"]),
        .executable(name: "pushup-bench", targets: ["PushUpBench"]),
    ],
    targets: [
        .target(name: "PushUpCore"),
        .executableTarget(name: "PushUpBench", dependencies: ["PushUpCore"]),
        .testTarget(name: "PushUpCoreTests", dependencies: ["PushUpCore"]),
    ]
)
