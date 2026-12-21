// swift-tools-version: 6.1
import PackageDescription

// Isolated integration with Swift-Styles' DocumentMedia candidate (Swift-Styles PR #1). The core
// Swift-Stickers package never depends on Swift-Styles; only this client does, at a fixed revision.
let package = Package(
    name: "DocumentMediaClient",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(name: "Swift-Stickers", path: "../.."),
        .package(
            url: "https://github.com/ThorFuchs/Swift-Styles.git", revision: "44bff36ce5a94d65b93cd2ccc84f9ced8907da44"),
    ],
    targets: [
        .executableTarget(
            name: "DocumentMediaClient",
            dependencies: [
                .product(name: "StickerCatalog", package: "Swift-Stickers"),
                .product(name: "StickerMedia", package: "Swift-Stickers"),
                .product(name: "StickerSamples", package: "Swift-Stickers"),
                .product(name: "DocumentMedia", package: "Swift-Styles"),
                .product(name: "DocumentStyles", package: "Swift-Styles"),
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
