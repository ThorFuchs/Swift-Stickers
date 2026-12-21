// SPDX-License-Identifier: Apache-2.0
// sticker-review: builds local packs from review material and measures their artwork.
//
//   sticker-review pack --from <folder> --to <folder> [--id <pack>] [--revision <r>] [--catalog <file>]
//   sticker-review check --pack <folder> [--testing] [--catalog <file>] [--evidence <file>]
//   sticker-review repair-alpha --pack <folder> --to <folder> --records <file> [--date <yyyy-mm-dd>]
//
// `pack` copies the catalogue's variant files found below --from into a new pack folder and
// refuses any file whose digest differs. `check` resolves every entry through StickerLibrary and
// prints the alpha, print and small-size evidence. `repair-alpha` makes each body fully opaque,
// writes the files as the next asset revision and records them as test data for the catalogue
// import. Nothing here admits a variant.
import Foundation
import StickerCatalog
import StickerMedia
import StickerReview

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("sticker-review: \(message)\n".utf8))
    exit(2)
}

guard CommandLine.arguments.count > 1 else { fail("usage: sticker-review pack|check …") }
let command = CommandLine.arguments[1]
let arguments = Array(CommandLine.arguments.dropFirst(2))

func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}

let catalog: StickerCatalogModel
do {
    if let path = option("--catalog") {
        catalog = try StickerCatalogModel.load(Data(contentsOf: URL(fileURLWithPath: path)))
    } else {
        catalog = try StickerCatalogModel.bundled()
    }
} catch { fail("catalogue: \(error)") }

switch command {
case "pack":
    guard let from = option("--from"), let to = option("--to") else { fail("pack needs --from and --to") }
    var files: [(StickerAssetID, String, Data)] = []
    for variant in catalog.variants {
        let url = URL(fileURLWithPath: from).appendingPathComponent(variant.file.path)
        guard let data = try? Data(contentsOf: url) else { continue }
        let digest = StickerDigest.sha256Hex(data)
        guard digest == variant.file.sha256 else {
            fail("\(variant.file.path): digest \(digest) differs from catalogue")
        }
        files.append((variant.asset, variant.file.path, data))
    }
    guard !files.isEmpty else { fail("no catalogue files below \(from)") }
    do {
        try OfflineStickerPack.write(
            pack: option("--id") ?? "local", revision: option("--revision") ?? "1", catalog: catalog, files: files,
            to: URL(fileURLWithPath: to)
        )
    } catch { fail("write: \(error)") }
    print("Wrote \(files.count) files to \(to)")

case "check":
    guard let packPath = option("--pack") else { fail("check needs --pack") }
    let pack: OfflineStickerPack
    do { pack = try OfflineStickerPack(directory: URL(fileURLWithPath: packPath)) } catch { fail("pack: \(error)") }
    let admission: StickerAdmission = arguments.contains("--testing") ? .testing : .production
    let library = StickerLibrary(catalog: catalog, admission: admission, packs: [pack])
    struct Entry: Encodable {
        var alpha, print, smallSize: StickerCheck
        var lowContrastBackgrounds: [String]
        var measured: StickerImageEvidence
    }
    var report: [String: Entry] = [:]
    for entry in pack.manifest.entries.sorted(by: { $0.asset < $1.asset }) {
        let resolution = library.resolve(entry.asset.selector)
        guard let asset = resolution.asset else {
            print("\(entry.asset)  unavailable: \(resolution.outcome)")
            continue
        }
        do {
            let evidence = try StickerImageReview.evaluate(
                png: asset.data, sourceArtworkPx: asset.variant.provenance.sourceArtworkPx
            )
            let tag = asset.usage.isTestData ? " [test data]" : ""
            print("\(entry.asset)\(tag)")
            print("  alpha      \(evidence.alpha.result.rawValue): \(evidence.alpha.note)")
            print("  print      \(evidence.print.result.rawValue): \(evidence.print.note)")
            print("  small size \(evidence.smallSize.result.rawValue): \(evidence.smallSize.note)")
            report[entry.asset.description] = Entry(
                alpha: evidence.alpha, print: evidence.print, smallSize: evidence.smallSize,
                lowContrastBackgrounds: evidence.lowContrastBackgrounds, measured: evidence
            )
        } catch { print("\(entry.asset)  decode failed: \(error)") }
    }
    if let path = option("--evidence") {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do { try encoder.encode(report).write(to: URL(fileURLWithPath: path)) } catch { fail("evidence: \(error)") }
    }

case "repair-alpha":
    guard let packPath = option("--pack"), let to = option("--to"), let recordsPath = option("--records") else {
        fail("repair-alpha needs --pack, --to and --records")
    }
    let pack: OfflineStickerPack
    do { pack = try OfflineStickerPack(directory: URL(fileURLWithPath: packPath)) } catch { fail("pack: \(error)") }
    let library = StickerLibrary(catalog: catalog, admission: .testing, packs: [pack])
    let date = option("--date") ?? ISO8601DateFormatter().string(from: Date()).prefix(10).description
    var records: [StickerVariant] = []
    for entry in pack.manifest.entries.sorted(by: { $0.asset < $1.asset }) {
        guard let asset = library.resolve(entry.asset.selector).asset else { fail("\(entry.asset) does not resolve") }
        let source = asset.variant
        guard
            let next = StickerAssetID(
                motif: source.asset.motif, collection: source.asset.collection, revision: source.asset.revision + 1),
            catalog.variant(next) == nil
        else { fail("\(source.asset): next revision exists already") }
        do {
            let bitmap = try StickerPNGDecoder.decode(asset.data)
            let (repaired, report) = StickerAlphaRepair.opaqueBody(bitmap)
            let data = try StickerPNGEncoder.encode(
                repaired, iccpChunkBody: StickerPNGEncoder.iccpChunkBody(in: asset.data))
            let base = (source.file.path as NSString).deletingPathExtension
            let path = "\(base)@\(next.revision).png"
            let url = URL(fileURLWithPath: to).appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
            var record = source
            record.asset = next
            record.status = .testData
            record.provenance = StickerProvenance(
                tool:
                    "sticker-review repair-alpha (alpha ≥ \(report.plateau - report.tolerance) and \(report.erosion) px interior → 255, other edge × 255/\(report.plateau))",
                date: date, manifest: source.provenance.manifest, derivedFrom: source.file.path,
                derivedFromSHA256: source.file.sha256, sourceArtworkPx: source.provenance.sourceArtworkPx
            )
            record.file = StickerFileRecord(
                path: path, mediaType: "image/png", width: repaired.width, height: repaired.height,
                byteCount: data.count,
                sha256: StickerDigest.sha256Hex(data)
            )
            record.review = .pending
            records.append(record)
            print(
                "\(next)  \(path)  plateau \(report.plateau), \(report.interiorPixels) interior, \(report.nearPlateauPixels) near plateau, \(report.edgePixels) scaled"
            )
        } catch { fail("\(entry.asset): \(error)") }
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    do { try encoder.encode(records).write(to: URL(fileURLWithPath: recordsPath)) } catch { fail("records: \(error)") }

default:
    fail("unknown command \(command)")
}
