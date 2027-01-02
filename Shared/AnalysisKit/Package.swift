// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AnalysisKit",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "AnalysisKit", targets: ["AnalysisKit"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.8.2")
    ],
    targets: [
        .target(
            name: "AnalysisKit",
            dependencies: [.product(name: "ArgumentParser", package: "swift-argument-parser")]
        ),
        .testTarget(name: "AnalysisKitTests", dependencies: ["AnalysisKit"]),
    ]
)
