// SPDX-License-Identifier: Apache-2.0
// Stable sticker identities. A motif and a collection name an identity; they prove nothing
// about admitted artwork. Labels, translations and search terms are never identities.

/// A stable, namespaced motif ID such as `meetings.team-sync`. The pack prefix is part of the
/// ID and never changes when motifs are regrouped.
public struct StickerMotifID: RawRepresentable, Codable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public let rawValue: String

    /// `nil` unless the value has the form `prefix.name` in lowercase ASCII, with single hyphens
    /// inside each part.
    public init?(rawValue: String) {
        let parts = rawValue.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy(Self.isPart) else { return nil }
        self.rawValue = rawValue
    }

    /// The pack prefix, such as `meetings`.
    public var prefix: String { String(rawValue.split(separator: ".")[0]) }

    public var description: String { rawValue }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        guard let id = Self(rawValue: value) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Invalid motif ID \(value)")
            )
        }
        self = id
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    static func isPart(_ part: Substring) -> Bool {
        guard let first = part.first, first.isASCII, first.isLowercase else { return false }
        var previousHyphen = false
        for character in part {
            if character == "-" {
                if previousHyphen { return false }
                previousHyphen = true
                continue
            }
            previousHyphen = false
            guard character.isASCII, character.isLowercase || character.isNumber else { return false }
        }
        return !previousHyphen
    }
}

/// A visual collection such as `business-studio`. Same subject in another collection is another
/// asset, not another motif. The catalogue lists the known collections.
public struct StickerCollectionID: RawRepresentable, Codable, Hashable, Comparable, Sendable,
    CustomStringConvertible
{
    public let rawValue: String

    public init?(rawValue: String) {
        guard StickerMotifID.isPart(Substring(rawValue)) else { return nil }
        self.rawValue = rawValue
    }

    public var description: String { rawValue }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        guard let id = Self(rawValue: value) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Invalid collection ID \(value)")
            )
        }
        self = id
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// The asset identity `motif@collection@revision`. Asset revisions are separate from catalogue
/// revisions and start at 1.
public struct StickerAssetID: Codable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public static let maximumRevision = 2_147_483_647

    public var motif: StickerMotifID
    public var collection: StickerCollectionID
    public var revision: Int

    public init?(motif: StickerMotifID, collection: StickerCollectionID, revision: Int) {
        guard (1...Self.maximumRevision).contains(revision) else { return nil }
        self.motif = motif
        self.collection = collection
        self.revision = revision
    }

    public init?(_ text: String) {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 3, let motif = StickerMotifID(rawValue: String(parts[0])),
            let collection = StickerCollectionID(rawValue: String(parts[1])),
            parts[2].first != "0", parts[2].allSatisfy({ $0.isASCII && $0.isNumber }),
            let revision = Int(parts[2])
        else { return nil }
        self.init(motif: motif, collection: collection, revision: revision)
    }

    public var description: String { "\(motif.rawValue)@\(collection.rawValue)@\(revision)" }

    /// The full selector that names exactly this asset.
    public var selector: StickerSelector {
        StickerSelector(motif: motif.rawValue, collection: collection.rawValue, revision: revision)
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.description < rhs.description }

    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        guard let id = Self(value) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Invalid asset ID \(value)")
            )
        }
        self = id
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// What a document or calendar stores: an author's request by meaning. Only `motif` is required.
/// A missing collection means the motif's default; a missing revision means the newest one the
/// catalogue snapshot admits. The stored value is never rewritten by resolution or by a theme.
///
/// The JSON form matches the GD-R4 selector: `{"motif": …, "collection": …, "revision": …}`,
/// with no other keys.
public struct StickerSelector: Codable, Hashable, Sendable, CustomStringConvertible {
    public var motif: String
    public var collection: String?
    public var revision: Int?

    public init(motif: String, collection: String? = nil, revision: Int? = nil) {
        self.motif = motif
        self.collection = collection
        self.revision = revision
    }

    public var description: String {
        var text = motif
        if let collection { text += "@\(collection)" }
        if let revision { text += collection == nil ? "@?@\(revision)" : "@\(revision)" }
        return text
    }

    /// Why the selector is malformed, or `nil` when its shape is valid. Whether the catalogue
    /// knows the motif is a separate question.
    public var malformation: String? {
        if StickerMotifID(rawValue: motif) == nil { return "motif \"\(motif)\" is not a namespaced motif ID" }
        if let collection, StickerCollectionID(rawValue: collection) == nil {
            return "collection \"\(collection)\" is not a collection ID"
        }
        if let revision, !(1...StickerAssetID.maximumRevision).contains(revision) {
            return "revision \(revision) is outside 1…\(StickerAssetID.maximumRevision)"
        }
        return nil
    }

    private enum CodingKeys: String, CodingKey, CaseIterable { case motif, collection, revision }

    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: any Decoder) throws {
        let all = try decoder.container(keyedBy: AnyKey.self)
        let known = Set(CodingKeys.allCases.map(\.rawValue))
        if let extra = all.allKeys.first(where: { !known.contains($0.stringValue) }) {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath + [extra], debugDescription: "Unknown selector key")
            )
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        motif = try container.decode(String.self, forKey: .motif)
        collection = try container.decodeIfPresent(String.self, forKey: .collection)
        revision = try container.decodeIfPresent(Int.self, forKey: .revision)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(motif, forKey: .motif)
        try container.encodeIfPresent(collection, forKey: .collection)
        try container.encodeIfPresent(revision, forKey: .revision)
    }
}
