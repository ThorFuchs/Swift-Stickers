// SPDX-License-Identifier: Apache-2.0
// Runs the four provider scenarios on a pack folder on disk, then a theme change, unknown
// identities and a save and reopen of the selection through a document file.
//
//   swift run OfflineTestClient
//       Uses the cleared sample pack, written to a temporary folder.
//   swift run OfflineTestClient --pack <folder> --selector meetings.team-sync
//       Uses a local pack against the bundled catalogue with the testing policy, for example
//       one built with `sticker-review pack` from review material. Nothing is copied anywhere.
import Foundation
import StickerCatalog
import StickerMedia
import StickerReview
import StickerSamples

func option(_ name: String) -> String? {
    let arguments = CommandLine.arguments
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

func describe(_ resolution: StickerResolution) -> String {
    switch resolution.outcome {
    case .success(let asset):
        let tag = asset.usage.isTestData ? ", test data" : ""
        return
            "available \(asset.usage.asset) from \(asset.usage.pack)@\(asset.usage.packRevision) sha256 \(asset.usage.sha256.prefix(12))…\(tag)"
    case .failure(let reason):
        return "unavailable: \(reason)"
    }
}

let fileManager = FileManager.default
let work = fileManager.temporaryDirectory.appendingPathComponent("sticker-offline-\(UUID().uuidString)")
defer { try? fileManager.removeItem(at: work) }

do {
    let catalog: StickerCatalogModel
    let admission: StickerAdmission
    let selector: StickerSelector
    let source: URL
    if let pack = option("--pack") {
        catalog = try StickerCatalogModel.bundled()
        admission = .testing
        selector = StickerSelector(motif: option("--selector") ?? "meetings.team-sync")
        source = URL(fileURLWithPath: pack)
    } else {
        catalog = try StickerSamples.catalog()
        admission = .production
        selector = StickerSamples.teamSync
        source = work.appendingPathComponent("valid")
        try StickerSamples.writePack(to: source)
    }

    // A copy with one byte changed in the selected file.
    let damaged = work.appendingPathComponent("damaged")
    try fileManager.createDirectory(at: work, withIntermediateDirectories: true)
    try fileManager.copyItem(at: source, to: damaged)
    let pack = try OfflineStickerPack(directory: source)
    guard let match = try? catalog.resolve(selector, admission: admission).get(),
        let entry = pack.manifest.entries.first(where: { $0.asset == match.variant.asset })
    else {
        print("The selector \(selector) has no entry in the pack.")
        exit(1)
    }
    let target = damaged.appendingPathComponent(entry.path)
    var bytes = try Data(contentsOf: target)
    bytes[bytes.count / 2] ^= 0x01
    try bytes.write(to: target)

    var results: [(String, StickerResolution, Bool)] = []
    let decoding: [any StickerBytesVerifier] = [StickerDecodingVerifier()]
    let valid = StickerLibrary(catalog: catalog, admission: admission, verifiers: decoding, packs: [pack])
    let validResult = valid.resolve(selector)
    results.append(("valid pack", validResult, validResult.asset != nil))

    var later = StickerLibrary(catalog: catalog, admission: admission, verifiers: decoding)
    let missing = later.resolve(selector)
    results.append(("missing pack", missing, missing.outcome == .failure(.packMissing(match.variant.asset))))

    let wrong = StickerLibrary(
        catalog: catalog, admission: admission, packs: [try OfflineStickerPack(directory: damaged)]
    )
    .resolve(selector)
    var isMismatch = false
    if case .failure(.digestMismatch) = wrong.outcome { isMismatch = true }
    results.append(("wrong digest", wrong, isMismatch))

    let keyBefore = later.cacheKey
    later.install(pack)
    let arrived = later.resolve(selector)
    results.append(("pack added later", arrived, arrived.asset == validResult.asset && later.cacheKey != keyBefore))

    var picker = StickerPicker(catalog: catalog, surface: .light, admission: admission)
    picker.choose(selector)
    picker.apply(surface: .dark)
    let themed = valid.resolve(picker.selection!)
    results.append(("theme change", themed, picker.selection == selector && themed.asset == validResult.asset))

    var failed = false
    for (name, resolution, ok) in results {
        print(
            "\(ok ? "PASS" : "FAIL")  \(name.padding(toLength: 18, withPad: " ", startingAt: 0)) \(selector)  \(describe(resolution))"
        )
        failed = failed || !ok
        if resolution.selector != selector { failed = true }
    }

    // Unknown identities are explained, never replaced.
    let motif = match.variant.asset.motif.rawValue
    let collection = match.variant.asset.collection.rawValue
    let unknown: [(String, StickerSelector)] = [
        ("unknown motif", StickerSelector(motif: "meetings.does-not-exist")),
        ("unknown collection", StickerSelector(motif: motif, collection: "neon")),
        ("no such revision", StickerSelector(motif: motif, collection: collection, revision: 99)),
    ]
    for (name, probe) in unknown {
        let resolution = valid.resolve(probe)
        var ok = false
        if case .failure(.catalog) = resolution.outcome { ok = true }
        let label = name.padding(toLength: 18, withPad: " ", startingAt: 0)
        print("\(ok ? "PASS" : "FAIL")  \(label) \(probe)  \(describe(resolution))")
        failed = failed || !ok
    }

    // Save the selection with its usage record, reopen the file and verify the same bytes.
    struct Document: Codable {
        var theme: String
        var sticker: StickerUsageRecord
    }
    let documentURL = work.appendingPathComponent("calendar.json")
    if let usage = validResult.asset?.usage {
        try JSONEncoder().encode(Document(theme: "light", sticker: usage)).write(to: documentURL)
        var reopened = try JSONDecoder().decode(Document.self, from: Data(contentsOf: documentURL))
        reopened.theme = "dark"
        let fresh = StickerLibrary(catalog: catalog, admission: admission, verifiers: decoding, packs: [pack])
        var ok = false
        if case .verified(let asset) = fresh.reopen(reopened.sticker).outcome, asset.data == validResult.asset?.data,
            reopened.sticker.selector == selector
        {
            ok = true
        }
        let label = "save and reopen".padding(toLength: 18, withPad: " ", startingAt: 0)
        print(
            "\(ok ? "PASS" : "FAIL")  \(label) \(reopened.sticker.asset)  sha256 \(reopened.sticker.sha256.prefix(12))… via \(documentURL.lastPathComponent)"
        )
        failed = failed || !ok
    } else {
        failed = true
    }
    if failed { exit(1) }
} catch {
    print("FAILED: \(error)")
    exit(1)
}
