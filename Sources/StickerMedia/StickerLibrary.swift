// SPDX-License-Identifier: Apache-2.0
// The host's scoped provider: one catalogue snapshot, one admission policy and the packs that
// are installed right now. Every resolution consults the current packs, so a pack that arrives
// later resolves at once; no failure is remembered.
import Foundation
import StickerCatalog

/// Why a selector has no verified bytes right now.
public enum StickerUnavailable: Error, Hashable, Sendable {
    /// The catalogue already refuses the selector.
    case catalog(StickerCatalogIssue)
    /// The variant is admitted but no installed pack offers it.
    case packMissing(StickerAssetID)
    /// A pack lists the variant, but the file is absent.
    case fileMissing(StickerAssetID, pack: String)
    /// A pack's entry or file has another digest than the catalogue records.
    case digestMismatch(StickerAssetID, pack: String, expected: String, actual: String)
    /// The bytes match no safe, static RGBA PNG of the recorded size, or break the budget.
    case rejectedBytes(StickerAssetID, pack: String, StickerByteIssue)
}

/// What an export records next to the stored selector, so the same bytes can be proven later.
public struct StickerUsageRecord: Codable, Hashable, Sendable {
    /// The selector exactly as the document stores it.
    public var selector: StickerSelector
    public var asset: StickerAssetID
    public var catalogID: String
    public var catalogRevision: Int
    public var pack: String
    public var packRevision: String
    public var sha256: String
    public var isTestData: Bool
}

/// Verified bytes for a selector.
public struct StickerResolvedAsset: Hashable, Sendable {
    public var variant: StickerVariant
    public var usage: StickerUsageRecord
    /// The PNG exactly as the pack ships it. Never recolored by a theme.
    public var data: Data
    public var png: StickerPNGInfo
}

public struct StickerResolution: Hashable, Sendable {
    /// Exactly as stored, whatever the outcome.
    public var selector: StickerSelector
    public var outcome: Result<StickerResolvedAsset, StickerUnavailable>

    public var asset: StickerResolvedAsset? { try? outcome.get() }
}

/// A saved selection checked on reopen.
public struct StickerReopen: Hashable, Sendable {
    public enum Outcome: Hashable, Sendable {
        /// Same asset, same digest. The pack or catalogue revision may differ.
        case verified(StickerResolvedAsset)
        /// The catalogue now records other bytes for the stored asset.
        case changed(StickerUsageRecord)
        case unavailable(StickerUnavailable)
    }

    /// Exactly as saved.
    public var record: StickerUsageRecord
    public var outcome: Outcome
}

public struct StickerLibrary: Sendable {
    public let catalog: StickerCatalogModel
    public let admission: StickerAdmission
    public let budget: StickerBudget
    public let verifiers: [any StickerBytesVerifier]
    public private(set) var packs: [any StickerPackSource]

    public init(
        catalog: StickerCatalogModel, admission: StickerAdmission = .production, budget: StickerBudget = .standard,
        verifiers: [any StickerBytesVerifier] = [], packs: [any StickerPackSource] = []
    ) {
        self.catalog = catalog
        self.admission = admission
        self.budget = budget
        self.verifiers = verifiers
        self.packs = packs
    }

    /// Installs a pack. A pack with the same ID is replaced.
    public mutating func install(_ pack: any StickerPackSource) {
        packs.removeAll { $0.manifest.pack == pack.manifest.pack }
        packs.append(pack)
    }

    public mutating func remove(pack id: String) { packs.removeAll { $0.manifest.pack == id } }

    /// Changes whenever the catalogue, the policy or any installed pack identity changes. Hosts key
    /// render caches on it, so a render without a pack is never reused once the pack arrives.
    public var cacheKey: String {
        let installed = packs.map { "\($0.manifest.pack)@\($0.manifest.revision)" }.sorted().joined(separator: ",")
        return "\(catalog.catalogID)@\(catalog.revision)|\(admission.rawValue)|\(installed)"
    }

    /// Checks a saved selection when a document is reopened. The stored asset is resolved exactly,
    /// so omitted defaults are never resolved a second time, and the bytes must still have the
    /// recorded digest.
    public func reopen(_ record: StickerUsageRecord) -> StickerReopen {
        let resolution = resolve(record.asset.selector)
        switch resolution.outcome {
        case .failure(let reason):
            return StickerReopen(record: record, outcome: .unavailable(reason))
        case .success(var asset):
            asset.usage.selector = record.selector
            guard asset.usage.sha256 == record.sha256 else {
                return StickerReopen(record: record, outcome: .changed(asset.usage))
            }
            return StickerReopen(record: record, outcome: .verified(asset))
        }
    }

    public func resolve(_ selector: StickerSelector) -> StickerResolution {
        StickerResolution(selector: selector, outcome: outcome(selector))
    }

    private func outcome(_ selector: StickerSelector) -> Result<StickerResolvedAsset, StickerUnavailable> {
        let match: StickerCatalogMatch
        switch catalog.resolve(selector, admission: admission) {
        case .failure(let issue): return .failure(.catalog(issue))
        case .success(let found): match = found
        }
        let variant = match.variant
        var firstFailure: StickerUnavailable?
        for pack in packs {
            guard let entry = pack.manifest.entries.first(where: { $0.asset == variant.asset }) else { continue }
            switch verify(variant, entry: entry, in: pack) {
            case .success(let (data, png)):
                let usage = StickerUsageRecord(
                    selector: selector, asset: variant.asset, catalogID: catalog.catalogID,
                    catalogRevision: catalog.revision, pack: pack.manifest.pack, packRevision: pack.manifest.revision,
                    sha256: variant.file.sha256, isTestData: match.isTestData
                )
                return .success(StickerResolvedAsset(variant: variant, usage: usage, data: data, png: png))
            case .failure(let failure):
                if firstFailure == nil { firstFailure = failure }
            }
        }
        return .failure(firstFailure ?? .packMissing(variant.asset))
    }

    private func verify(
        _ variant: StickerVariant, entry: StickerPackEntry, in pack: any StickerPackSource
    ) -> Result<(Data, StickerPNGInfo), StickerUnavailable> {
        let name = pack.manifest.pack
        let expected = variant.file.sha256
        guard entry.sha256.lowercased() == expected else {
            return .failure(.digestMismatch(variant.asset, pack: name, expected: expected, actual: entry.sha256))
        }
        guard entry.byteCount <= budget.maximumFileBytes, variant.file.byteCount <= budget.maximumFileBytes else {
            return .failure(.rejectedBytes(variant.asset, pack: name, .overBudget("\(entry.byteCount) bytes")))
        }
        guard let data = pack.read(entry.path, limit: budget.maximumFileBytes) else {
            return .failure(.fileMissing(variant.asset, pack: name))
        }
        guard data.count <= budget.maximumFileBytes else {
            return .failure(
                .rejectedBytes(variant.asset, pack: name, .overBudget("file exceeds \(budget.maximumFileBytes) bytes")))
        }
        let actual = StickerDigest.sha256Hex(data)
        guard actual == expected else {
            return .failure(.digestMismatch(variant.asset, pack: name, expected: expected, actual: actual))
        }
        let png: StickerPNGInfo
        do { png = try StickerPNGStructure.inspect(data) } catch {
            return .failure(.rejectedBytes(variant.asset, pack: name, error))
        }
        guard png.width == variant.file.width, png.height == variant.file.height else {
            let issue = StickerByteIssue.dimensions(
                expected: [variant.file.width, variant.file.height], actual: [png.width, png.height]
            )
            return .failure(.rejectedBytes(variant.asset, pack: name, issue))
        }
        guard png.height > 0, png.width <= budget.maximumDecodedBytes / 4 / png.height else {
            return .failure(
                .rejectedBytes(variant.asset, pack: name, .overBudget("decoded \(png.width)×\(png.height)")))
        }
        for verifier in verifiers {
            if let issue = verifier.verify(data, png: png, variant: variant) {
                return .failure(.rejectedBytes(variant.asset, pack: name, issue))
            }
        }
        return .success((data, png))
    }
}
