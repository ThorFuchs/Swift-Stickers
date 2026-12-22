// swift-tools-version: 6.0
import PackageDescription

// A host that links Swift-Stickers next to a package with a target named `CZlib`. SwiftPM refuses
// two targets of one name anywhere in the graph, so this package does not even resolve if
// Swift-Stickers takes the name again. `catalog-host` links StickerCatalog alone; `review-host`
// runs both zlib bridges in one process.
let package = Package(
    name: "ZlibNeighbor",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(name: "Swift-Stickers", path: "../.."),
        .package(path: "LegacyZlib"),
    ],
    targets: [
        .executableTarget(
            name: "catalog-host",
            dependencies: [
                .product(name: "StickerCatalog", package: "Swift-Stickers"),
                .product(name: "LegacyZlib", package: "LegacyZlib"),
            ]
        ),
        .executableTarget(
            name: "review-host",
            dependencies: [
                .product(name: "StickerMedia", package: "Swift-Stickers"),
                .product(name: "StickerReview", package: "Swift-Stickers"),
                .product(name: "StickerSamples", package: "Swift-Stickers"),
                .product(name: "LegacyZlib", package: "LegacyZlib"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
