// swift-tools-version: 6.0
import PackageDescription

// Stands in for any other package that calls its zlib bridge `CZlib`, as Swift-ZIP did up to 2a82ad0.
let package = Package(
    name: "LegacyZlib",
    products: [.library(name: "LegacyZlib", targets: ["LegacyZlib"])],
    targets: [
        .systemLibrary(name: "CZlib", providers: [.apt(["zlib1g-dev"]), .yum(["zlib-devel"])]),
        .target(name: "LegacyZlib", dependencies: ["CZlib"]),
    ],
    swiftLanguageModes: [.v6]
)
