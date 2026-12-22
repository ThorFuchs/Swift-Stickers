// swift-tools-version: 6.1
import PackageDescription

// Isolated integration with Swift-Styles' DocumentMedia. The core Swift-Stickers package never depends
// on Swift-Styles; only this client does. Swift-Styles has no tag yet, so the client pins the merged
// main commit 0943f07 (Swift-Color 0.2.0). Replace it with a version range once a tag exists.
let package = Package(
    name: "DocumentMediaClient",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(name: "Swift-Stickers", path: "../.."),
        .package(
            url: "https://github.com/ThorFuchs/Swift-Styles.git", revision: "0943f077de7a445ade621cc8d240355e854bcd0a"),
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
