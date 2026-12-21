// SPDX-License-Identifier: Apache-2.0
// Resolving an author's selector against a frozen catalogue snapshot, without any media.

/// Which variants may resolve.
public enum StickerAdmission: String, Codable, Hashable, Sendable {
    /// Only fully admitted variants. The default for every host.
    case production
    /// Admitted variants and test data, for an explicit test provider. Results say they are test data.
    case testing

    func admits(_ variant: StickerVariant) -> Bool {
        switch self {
        case .production: return variant.isUsable
        case .testing: return variant.isUsable || variant.status == .testData
        }
    }
}

/// Why a selector does not lead to an artwork variant in the catalogue.
public enum StickerCatalogIssue: Error, Hashable, Sendable {
    /// The selector itself is malformed.
    case invalidSelector(String)
    case unknownMotif(String)
    case unknownCollection(String)
    /// The motif is known but planned only: no artwork variant exists in this collection.
    case noArtwork(StickerMotifID, StickerCollectionID)
    /// The requested revision does not exist for this motif and collection.
    case unknownRevision(StickerMotifID, StickerCollectionID, Int)
    /// The variant exists but is not admitted under the policy, with its open gates.
    case notAdmitted(StickerAssetID, [String])
}

/// A selector resolved to one variant record. Bytes are a separate step.
public struct StickerCatalogMatch: Hashable, Sendable {
    public var variant: StickerVariant
    /// True when the variant resolved only because the policy admits test data.
    public var isTestData: Bool
}

extension StickerCatalogModel {
    /// Resolves a selector: the motif's default collection when none is given, the newest admitted
    /// revision when none is given. A requested variant is never replaced by another collection,
    /// revision, placeholder or emoji.
    public func resolve(
        _ selector: StickerSelector, admission: StickerAdmission = .production
    ) -> Result<StickerCatalogMatch, StickerCatalogIssue> {
        if let malformation = selector.malformation { return .failure(.invalidSelector(malformation)) }
        guard let motifID = StickerMotifID(rawValue: selector.motif), let motif = motif(motifID) else {
            return .failure(.unknownMotif(selector.motif))
        }
        let collection: StickerCollectionID
        if let requested = selector.collection {
            guard let id = StickerCollectionID(rawValue: requested), collections.contains(where: { $0.id == id }) else {
                return .failure(.unknownCollection(requested))
            }
            collection = id
        } else {
            collection = motif.defaultCollection
        }
        let candidates = variants.filter { $0.asset.motif == motifID && $0.asset.collection == collection }
            .sorted { $0.asset.revision > $1.asset.revision }
        guard !candidates.isEmpty else { return .failure(.noArtwork(motifID, collection)) }
        let chosen: StickerVariant
        if let revision = selector.revision {
            guard let exact = candidates.first(where: { $0.asset.revision == revision }) else {
                return .failure(.unknownRevision(motifID, collection, revision))
            }
            chosen = exact
        } else if let newest = candidates.first(where: admission.admits) {
            chosen = newest
        } else {
            chosen = candidates[0]
        }
        guard admission.admits(chosen) else { return .failure(.notAdmitted(chosen.asset, chosen.openGates)) }
        return .success(StickerCatalogMatch(variant: chosen, isTestData: !chosen.isUsable))
    }
}
