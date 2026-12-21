// SPDX-License-Identifier: Apache-2.0
// Writes the `media-provider.json` that Swift-Styles' DocumentMedia reads, so a host can hand an
// installed pack to a document without a package dependency in either direction.
import Foundation
import StickerCatalog

/// Why a provider manifest could not be written.
public enum StickerExportFailure: Error, Equatable, Sendable {
    case unknownPack(String)
}

extension StickerLibrary {
    public static let mediaProviderFormat = "swift-styles.media-provider/1"

    /// The manifest for one installed pack: one item per motif, one variant per collection and
    /// revision (`business-studio@1`). Only variants that resolve with verified bytes under the
    /// library's policy are listed, so test data appears only in a testing library.
    public func mediaProviderManifest(pack id: String, providerID: String = "swift-stickers") throws -> Data {
        struct Variant: Encodable {
            var name, file, sha256, mediaType: String
        }
        struct Item: Encodable {
            var id, title, license, provenance: String
            var variants: [Variant]
        }
        struct Manifest: Encodable {
            var format, provider, revision: String
            var items: [Item]
        }
        guard let pack = packs.first(where: { $0.manifest.pack == id }) else {
            throw StickerExportFailure.unknownPack(id)
        }
        var items: [Item] = []
        for motif in catalog.motifs {
            var variants: [Variant] = []
            var license = ""
            var provenance = ""
            for entry in pack.manifest.entries where entry.asset.motif == motif.id {
                let selector = entry.asset.selector
                guard let resolved = resolve(selector).asset, resolved.usage.pack == id else { continue }
                let variant = resolved.variant
                variants.append(
                    Variant(
                        name: "\(variant.asset.collection.rawValue)@\(variant.asset.revision)", file: entry.path,
                        sha256: variant.file.sha256, mediaType: variant.file.mediaType
                    )
                )
                license = variant.rights.license ?? "unreviewed"
                provenance = "\(variant.provenance.tool), \(variant.provenance.date); \(variant.rights.notice)"
            }
            guard !variants.isEmpty else { continue }
            items.append(
                Item(
                    id: motif.id.rawValue, title: motif.label, license: license, provenance: provenance,
                    variants: variants))
        }
        let manifest = Manifest(
            format: Self.mediaProviderFormat, provider: providerID, revision: pack.manifest.revision, items: items
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(manifest)
    }
}
