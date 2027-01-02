// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SafariUtils",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "safari-utils", targets: ["SafariUtils"]),
        // The former name. Runs `safari-utils backup`, for schedulers that still use it.
        .executable(name: "safari-tabs-backup", targets: ["SafariUtils"]),
    ],
    dependencies: [
        .package(path: "../Shared/CLIKit"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.8.2"),
    ],
    targets: [
        .systemLibrary(name: "CSQLite"),
        .executableTarget(
            name: "SafariUtils",
            dependencies: [
                "CSQLite",
                .product(name: "CLIKit", package: "CLIKit"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]
        ),
        .testTarget(name: "SafariUtilsTests", dependencies: ["SafariUtils", "CSQLite"]),
    ]
)
