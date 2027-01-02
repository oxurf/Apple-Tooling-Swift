// swift-tools-version:5.9

import PackageDescription

let package = Package(
    name: "MailUtils",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "mail-utils", targets: ["MailUtils"])
    ],
    dependencies: [
        .package(path: "../Shared/AnalysisKit"),
        .package(path: "../Shared/CLIKit"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.8.2")
    ],
    targets: [
        .executableTarget(
            name: "MailUtils",
            dependencies: [
                .product(name: "AnalysisKit", package: "AnalysisKit"),
                .product(name: "CLIKit", package: "CLIKit"),
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ]
        ),
        .testTarget(
            name: "MailUtilsTests",
            dependencies: ["MailUtils"]
        ),
    ]
)
