// swift-tools-version: 6.0
import PackageDescription

// Exercises the optional pack path offline: the same selector with a valid pack, without a pack,
// with a wrong digest and with a pack installed later, a theme change, unknown identities and a
// save and reopen of the selection. Bytes are fully decoded through StickerReview.
let package = Package(
    name: "OfflineTestClient",
    platforms: [.macOS(.v13)],
    dependencies: [.package(name: "Swift-Stickers", path: "../..")],
    targets: [
        .executableTarget(
            name: "OfflineTestClient",
            dependencies: [
                .product(name: "StickerCatalog", package: "Swift-Stickers"),
                .product(name: "StickerMedia", package: "Swift-Stickers"),
                .product(name: "StickerReview", package: "Swift-Stickers"),
                .product(name: "StickerSamples", package: "Swift-Stickers"),
            ]
        )
    ],
    swiftLanguageModes: [.v6]
)
