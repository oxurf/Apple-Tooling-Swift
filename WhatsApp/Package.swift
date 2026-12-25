// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WhatsAppUtils",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "whatsapp-utils", targets: ["WhatsAppUtils"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.8.2")
    ],
    targets: [
        .systemLibrary(name: "CSQLite"),
        .executableTarget(
            name: "WhatsAppUtils",
            dependencies: ["CSQLite", .product(name: "ArgumentParser", package: "swift-argument-parser")]
        ),
        .testTarget(name: "WhatsAppUtilsTests", dependencies: ["WhatsAppUtils", "CSQLite"]),
    ]
)
