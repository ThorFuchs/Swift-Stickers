// swift-tools-version: 6.1
import PackageDescription

// Isolated integration with Swift-Styles' DocumentMedia. The core Swift-Stickers package never depends
// on Swift-Styles; only this client does. Before 1.0 a minor version may break its API, so the range
// ends at the next one; Package.resolved records the tested version.
let package = Package(
    name: "DocumentMediaClient",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(name: "Swift-Stickers", path: "../.."),
        .package(
            url: "https://github.com/ThorFuchs/Swift-Styles.git", .upToNextMinor(from: "0.1.0")),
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
