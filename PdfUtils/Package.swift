// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PdfUtils",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "pdf-utils", targets: ["PdfUtils"])
    ],
    dependencies: [
        .package(path: "../Shared/AnalysisKit"),
        .package(path: "../Shared/CLIKit"),
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.8.2")
    ],
    targets: [
        .executableTarget(
            name: "PdfUtils",
            dependencies: [
                .product(name: "AnalysisKit", package: "AnalysisKit"),
                .product(name: "CLIKit", package: "CLIKit"),
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ]
        ),
        .testTarget(name: "PdfUtilsTests", dependencies: ["PdfUtils"]),
    ]
)
