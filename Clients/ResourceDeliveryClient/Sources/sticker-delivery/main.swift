// SPDX-License-Identifier: Apache-2.0
// Usage: sticker-delivery prepare <folder>
//        sticker-delivery load <folder> <store folder>
//        sticker-delivery load-review <review folder> <store folder>
// `prepare` writes the generated sample catalogue, a pack with its admitted sticker and one that also
// holds test data. `load` installs the exported pack from a folder instead of a server and resolves a
// stored selector. `load-review` does the same with local review material and the bundled catalogue.
// Run through Scripts/check-delivery.sh.
import Foundation
import ResourceDelivery
import StickerCatalog
import StickerMedia
import StickerSamples

/// Reads the same addresses a server would answer.
struct FolderSource: ResourceSource {
    let root: URL
    func data(for file: ResourceFile) async throws -> Data {
        let name = file.path.split(separator: "/").last.map(String.init) ?? file.path
        return try Data(contentsOf: root.appendingPathComponent("files/\(file.sha256)/\(name)"))
    }
}

var failures = 0
@MainActor func check(_ ok: Bool, _ name: String) {
    print(ok ? "PASS \(name)" : "FAIL \(name)")
    if !ok { failures += 1 }
}

func isPackMissing(_ resolution: StickerResolution) -> Bool {
    if case .failure(.packMissing) = resolution.outcome { return true }
    return false
}

let arguments = CommandLine.arguments
guard arguments.count >= 3 else { fatalError("usage: sticker-delivery prepare|load|load-review <folder> [<store>]") }
let folder = URL(fileURLWithPath: arguments[2])

if arguments[1] == "prepare" {
    let catalog = try StickerSamples.catalog()
    let asset = StickerSamples.teamSyncAsset
    let admitted = folder.appendingPathComponent("admitted")
    try OfflineStickerPack.write(
        pack: StickerSamples.packID, revision: "1", catalog: catalog,
        files: [(asset, catalog.variant(asset)!.file.path, StickerSamples.teamSyncPNG())], to: admitted)
    let mixed = folder.appendingPathComponent("mixed")
    try StickerSamples.writePack(to: mixed)
    for pack in [admitted, mixed] {
        try Data("Sample artwork drawn by Swift-Stickers' own code. Apache-2.0.\n".utf8)
            .write(to: pack.appendingPathComponent("NOTICE.txt"))
    }
    try JSONEncoder().encode(catalog).write(to: folder.appendingPathComponent("catalog.json"))
} else {
    guard arguments.count == 4 else { fatalError("load needs a store folder") }
    let review = arguments[1] == "load-review"
    let catalog = try review ? StickerCatalogModel.bundled() : StickerSamples.catalog()
    let index = try ResourceIndex(
        data: Data(contentsOf: folder.appendingPathComponent(review ? "review-index.json" : "index.json")))
    let shipped = try ResourceIndex(data: Data(contentsOf: StickerDelivery.index))
    check(shipped.provider == index.provider, "the shipped index is readable (\(shipped.packs.count) packs)")

    let store = ResourceStore(root: URL(fileURLWithPath: arguments[3]))
    var library = StickerLibrary(catalog: catalog, admission: review ? .testing : .production)
    check(!index.packs.isEmpty, "the index lists \(index.packs.count) packs")
    for pack in index.packs {
        let digests = Set(pack.files.filter { $0.role == "image" }.map(\.sha256))
        let assets = catalog.variants.filter { digests.contains($0.file.sha256) }.map(\.asset)
        check(
            assets.allSatisfy { isPackMissing(library.resolve($0.selector)) },
            "\(pack.id): before loading, \(assets.count) stored selectors report a missing pack")
        let installed = try await store.install(pack, provider: index.provider, from: FolderSource(root: folder))
        library.install(try OfflineStickerPack(directory: installed.directory))
        check(
            assets.count == digests.count
                && assets.allSatisfy { asset in
                    library.resolve(asset.selector).asset.map { digests.contains($0.usage.sha256) } ?? false
                }, "\(pack.id): after loading, all of them resolve to the listed bytes")
        if review {
            let production = StickerLibrary(catalog: catalog, packs: library.packs)
            check(
                assets.allSatisfy { production.resolve($0.selector).asset == nil },
                "\(pack.id): loaded test data stays hidden in production")
        }
    }
}
if failures > 0 { fatalError("\(failures) checks failed") }
