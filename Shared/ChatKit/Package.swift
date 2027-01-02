// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ChatKit",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "ChatKit", targets: ["ChatKit"])
    ],
    dependencies: [
        .package(path: "../CLIKit"),
        .package(path: "../AnalysisKit"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.8.2"),
    ],
    targets: [
        .target(
            name: "ChatKit",
            dependencies: [
                .product(name: "CLIKit", package: "CLIKit"),
                .product(name: "AnalysisKit", package: "AnalysisKit"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]
        ),
        .testTarget(name: "ChatKitTests", dependencies: ["ChatKit"]),
    ]
)
