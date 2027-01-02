// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CLIKit",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "CLIKit", targets: ["CLIKit"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.8.2")
    ],
    targets: [
        .target(
            name: "CLIKit",
            dependencies: [.product(name: "ArgumentParser", package: "swift-argument-parser")]
        ),
        .testTarget(name: "CLIKitTests", dependencies: ["CLIKit"]),
    ]
)
