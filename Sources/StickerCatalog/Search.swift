// SPDX-License-Identifier: Apache-2.0
// Search over labels and search vocabulary. A hit names a motif; it offers only variants that
// passed every review gate. Test data and pending reviews never appear as usable.
import Foundation

/// Whether a hit can be placed now.
public enum StickerHitAvailability: String, Codable, Hashable, Sendable {
    /// At least one admitted variant exists. A host still needs a pack with verified bytes.
    case usable
    /// Artwork exists only as test data or under review.
    case inReview
    /// Planned motif without artwork.
    case planned
}

public struct StickerSearchHit: Hashable, Sendable {
    public var motif: StickerMotif
    public var packLabel: String
    /// Admitted variants only, newest revision first.
    public var usableVariants: [StickerAssetID]
    /// Variants that exist but are not admitted. Shown as "in review", never offered.
    public var variantsInReview: Int
    public var availability: StickerHitAvailability
    /// Higher is better: exact ID, then label, then search term, then pack.
    public var score: Int
}

extension StickerCatalogModel {
    /// Folds case, diacritics, hyphens and repeated spaces.
    static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
        let spaced = folded.map { $0 == "-" || $0 == "_" || $0 == "." ? " " : $0 }
        return String(spaced).split(separator: " ").joined(separator: " ")
    }

    /// Searches motifs by ID, label, search terms and pack label. An empty query lists every motif.
    /// With `onlyUsable`, hits without an admitted variant are left out.
    public func search(_ query: String, onlyUsable: Bool = false) -> [StickerSearchHit] {
        let needle = Self.normalize(query)
        let packLabels = Dictionary(uniqueKeysWithValues: packs.map { ($0.id, $0.label) })
        var hits: [StickerSearchHit] = []
        for motif in motifs {
            let packLabel = packLabels[motif.pack] ?? motif.pack
            let score = Self.score(needle, motif: motif, packLabel: packLabel)
            guard score > 0 else { continue }
            let own = variants.filter { $0.asset.motif == motif.id }
            let usable = own.filter(\.isUsable).map(\.asset).sorted { $0.revision > $1.revision }
            let availability: StickerHitAvailability =
                !usable.isEmpty ? .usable : (own.isEmpty ? .planned : .inReview)
            if onlyUsable, availability != .usable { continue }
            hits.append(
                StickerSearchHit(
                    motif: motif, packLabel: packLabel, usableVariants: usable,
                    variantsInReview: own.count - usable.count, availability: availability, score: score
                )
            )
        }
        return hits.sorted { ($0.score, $1.motif.id) > ($1.score, $0.motif.id) }
    }

    static func score(_ needle: String, motif: StickerMotif, packLabel: String) -> Int {
        if needle.isEmpty { return 1 }
        if normalize(motif.id.rawValue) == needle { return 100 }
        let label = normalize(motif.label)
        if label == needle { return 90 }
        if label.hasPrefix(needle) { return 70 }
        if label.contains(needle) { return 60 }
        let terms = motif.searchTerms.map(normalize)
        if terms.contains(needle) { return 50 }
        if terms.contains(where: { $0.contains(needle) }) { return 40 }
        if normalize(motif.id.rawValue).contains(needle) { return 30 }
        if normalize(packLabel).contains(needle) { return 20 }
        return 0
    }
}
