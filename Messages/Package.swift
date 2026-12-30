// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MessagesUtils",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "messages-utils", targets: ["MessagesUtils"])
    ],
    dependencies: [
        .package(path: "../Shared/AnalysisKit"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.8.2")
    ],
    targets: [
        .systemLibrary(name: "CSQLite"),
        .executableTarget(
            name: "MessagesUtils",
            dependencies: [
                "CSQLite",
                .product(name: "AnalysisKit", package: "AnalysisKit"),
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ]
        ),
        .testTarget(name: "MessagesUtilsTests", dependencies: ["MessagesUtils", "CSQLite"]),
    ]
)
