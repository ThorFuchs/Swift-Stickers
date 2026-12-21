// SPDX-License-Identifier: Apache-2.0
// Hands an installed sticker pack to Swift-Styles' DocumentMedia without either core package
// depending on the other:
//
// 1. Swift-Stickers writes `media-provider.json` next to the pack's files.
// 2. DocumentMedia's OfflineMediaProvider reads that folder and resolves a MediaReference.
// 3. The document stores the MediaReference (provider revision) and Swift-Stickers' usage record
//    (asset revision and digest) side by side, so neither revision overwrites the other.
// 4. Switching the document theme changes neither the reference nor the bytes.
//
//   swift run --package-path Clients/DocumentMediaClient
import DocumentMedia
import DocumentStyles
import Foundation
import StickerCatalog
import StickerMedia
import StickerSamples

struct CalendarDocument: Codable {
    var themeID: UUID
    var media: MediaReference
    var sticker: StickerUsageRecord
}

var failures: [String] = []
@MainActor func check(_ condition: Bool, _ what: String) {
    print("\(condition ? "PASS" : "FAIL")  \(what)")
    if !condition { failures.append(what) }
}

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sticker-media-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: folder) }

do {
    try StickerSamples.writePack(to: folder, revision: "2026-12-21")
    let library = StickerLibrary(
        catalog: try StickerSamples.catalog(), packs: [try OfflineStickerPack(directory: folder)]
    )
    let manifest = try library.mediaProviderManifest(pack: StickerSamples.packID)
    try manifest.write(to: folder.appendingPathComponent(OfflineMediaProvider.manifestName))

    let provider = try OfflineMediaProvider(directory: folder)
    let registry = MediaRegistry([provider])
    check(provider.id == "swift-stickers", "DocumentMedia reads provider swift-stickers r\(provider.revision)")
    check(registry.catalog.map(\.item.id) == ["meetings.team-sync"], "only the admitted sample is listed")

    let sticker = try library.resolve(StickerSamples.teamSync).outcome.get()
    let variantName = "\(sticker.usage.asset.collection.rawValue)@\(sticker.usage.asset.revision)"
    guard
        let reference = registry.reference(provider: "swift-stickers", item: "meetings.team-sync", variant: variantName)
    else {
        print("FAIL  no MediaReference for meetings.team-sync")
        exit(1)
    }
    let resolved = registry.resolve(reference)
    check(resolved.availability == .available, "MediaReference \(reference.id) variant \(variantName) is available")
    check(resolved.data == sticker.data, "DocumentMedia returns the bytes Swift-Stickers verified")
    check(resolved.variant?.sha256 == sticker.usage.sha256, "digest \(sticker.usage.sha256.prefix(12))… matches")

    // Save, switch the theme, reopen.
    let themes = BuiltinThemes.all
    var document = CalendarDocument(themeID: themes[0].id, media: reference, sticker: sticker.usage)
    let url = folder.appendingPathComponent("calendar.json")
    try JSONEncoder().encode(document).write(to: url)
    document = try JSONDecoder().decode(CalendarDocument.self, from: Data(contentsOf: url))
    document.themeID = themes[min(1, themes.count - 1)].id
    let again = registry.resolve(document.media)
    check(document.media == reference, "theme change keeps the MediaReference")
    check(document.sticker.selector == StickerSamples.teamSync, "theme change keeps the sticker selection")
    check(again.data == sticker.data, "theme change keeps the bytes")
    guard case .verified = library.reopen(document.sticker).outcome else {
        check(false, "usage record reopens")
        exit(1)
    }
    check(true, "usage record reopens with asset revision \(document.sticker.asset.revision) and the same digest")
    check(
        document.media.revision == document.sticker.packRevision && document.sticker.asset.revision == 1,
        "provider revision (\(document.media.revision)) and asset revision (\(document.sticker.asset.revision)) are kept apart"
    )

    // Without the provider the stored reference survives unchanged.
    let missing = MediaRegistry().resolve(document.media)
    check(
        missing.availability == .providerMissing && missing.reference == reference,
        "missing provider keeps the reference")
} catch {
    print("FAIL  \(error)")
    exit(1)
}
if !failures.isEmpty { exit(1) }
