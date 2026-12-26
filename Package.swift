// swift-tools-version: 6.0
import PackageDescription

// Sticker identities, search and optional offline media for documents and calendars.
//
// StickerCatalog is the small model: motifs, packs, collections, variants with rights, labels,
// provenance and digests, plus search and selector resolution. It carries no images.
// StickerMedia adds optional, versioned offline packs whose bytes are checked against the
// catalogue. StickerReview decodes PNGs to measure alpha, print and small-size contrast.
// StickerSamples generates cleared sample artwork in code for tests and demos.
let package = Package(
    name: "Swift-Stickers",
    platforms: [.macOS(.v13), .iOS(.v16), .tvOS(.v16), .watchOS(.v9), .visionOS(.v1)],
    products: [
        .library(name: "StickerCatalog", targets: ["StickerCatalog"]),
        .library(name: "StickerMedia", targets: ["StickerMedia"]),
        .library(name: "StickerReview", targets: ["StickerReview"]),
        .library(name: "StickerSamples", targets: ["StickerSamples"]),
        .executable(name: "sticker-review", targets: ["sticker-review"]),
    ],
    targets: [
        .target(
            name: "StickerCatalog",
            resources: [.copy("Resources/catalog.json"), .copy("Resources/delivery-index.json")]
        ),
        .target(name: "StickerMedia", dependencies: ["StickerCatalog"]),
        // The system zlib, which ships with every Apple platform and Linux distribution. Target names
        // must be unique across a whole package graph, also for products a host does not use, so the
        // bridge carries this package's name. Clients/ZlibNeighbor guards it.
        .systemLibrary(name: "CStickerReviewZlib", providers: [.apt(["zlib1g-dev"]), .yum(["zlib-devel"])]),
        .target(name: "StickerReview", dependencies: ["StickerCatalog", "StickerMedia", "CStickerReviewZlib"]),
        .target(name: "StickerSamples", dependencies: ["StickerCatalog", "StickerMedia"]),
        .executableTarget(name: "sticker-review", dependencies: ["StickerCatalog", "StickerMedia", "StickerReview"]),
        .testTarget(name: "StickerCatalogTests", dependencies: ["StickerCatalog"]),
        .testTarget(name: "StickerMediaTests", dependencies: ["StickerCatalog", "StickerMedia", "StickerSamples"]),
        .testTarget(
            name: "StickerReviewTests",
            dependencies: ["StickerCatalog", "StickerMedia", "StickerReview", "StickerSamples"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
