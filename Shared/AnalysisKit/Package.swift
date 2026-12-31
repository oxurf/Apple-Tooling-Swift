// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AnalysisKit",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "AnalysisKit", targets: ["AnalysisKit"])
    ],
    targets: [
        .target(name: "AnalysisKit"),
        .testTarget(name: "AnalysisKitTests", dependencies: ["AnalysisKit"]),
    ]
)
