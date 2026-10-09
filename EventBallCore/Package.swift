// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EventBallCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "EventBallCore", targets: ["EventBallCore"]),
    ],
    targets: [
        .target(name: "EventBallCore"),
        .testTarget(name: "EventBallCoreTests", dependencies: ["EventBallCore"]),
    ]
)
