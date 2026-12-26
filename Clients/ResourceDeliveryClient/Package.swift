// swift-tools-version: 6.2
import PackageDescription

// Loads a sticker pack with Swift-Styles' ResourceDelivery. The core Swift-Stickers package never
// depends on Swift-Styles; only the clients do. Before 1.0 a minor version may break its API, so the
// range ends at the next one; Package.resolved records the tested version.
let package = Package(
    name: "ResourceDeliveryClient",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(name: "Swift-Stickers", path: "../.."),
        .package(url: "https://github.com/ThorFuchs/Swift-Styles.git", .upToNextMinor(from: "0.12.0")),
    ],
    targets: [
        .executableTarget(
            name: "sticker-delivery",
            dependencies: [
                .product(name: "StickerCatalog", package: "Swift-Stickers"),
                .product(name: "StickerMedia", package: "Swift-Stickers"),
                .product(name: "StickerSamples", package: "Swift-Stickers"),
                .product(name: "ResourceDelivery", package: "Swift-Styles"),
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
