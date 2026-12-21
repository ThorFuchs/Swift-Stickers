// swift-tools-version: 6.0
import PackageDescription

// A host that only needs identities and search. It links StickerCatalog alone, so no image,
// pack reader or decoder is part of its build.
let package = Package(
    name: "ModelClient",
    platforms: [.macOS(.v13)],
    dependencies: [.package(name: "Swift-Stickers", path: "../..")],
    targets: [
        .executableTarget(
            name: "ModelClient",
            dependencies: [.product(name: "StickerCatalog", package: "Swift-Stickers")]
        )
    ],
    swiftLanguageModes: [.v6]
)
