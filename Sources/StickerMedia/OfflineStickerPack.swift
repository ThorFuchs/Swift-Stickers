// SPDX-License-Identifier: Apache-2.0
// An optional, versioned media pack read from a folder: `sticker-pack.json` plus the PNGs it
// names. The pack only delivers bytes; the catalogue decides what may resolve and which digest
// the bytes must have.
import Foundation
import StickerCatalog

/// Why bytes for a variant were refused.
public enum StickerByteIssue: Error, Hashable, Sendable {
    case notPNG(String)
    case animated
    case unsupportedPixels(String)
    case colorProfile(String)
    case dimensions(expected: [Int], actual: [Int])
    case overBudget(String)
    /// A decoder refused the pixel data.
    case undecodable(String)
    /// The alpha channel does not isolate the artwork, for example opaque corners.
    case alpha(String)
}

/// An extra check on verified bytes, such as full decoding. `StickerReview` provides one; hosts
/// without zlib keep the structural checks alone.
public protocol StickerBytesVerifier: Sendable {
    func verify(_ data: Data, png: StickerPNGInfo, variant: StickerVariant) -> StickerByteIssue?
}

/// Limits a host enforces before decoding anything.
public struct StickerBudget: Hashable, Sendable {
    public var maximumFileBytes: Int
    public var maximumDecodedBytes: Int
    public var maximumManifestBytes: Int

    public init(
        maximumFileBytes: Int = 2 << 20, maximumDecodedBytes: Int = 4 << 20, maximumManifestBytes: Int = 1 << 20
    ) {
        self.maximumFileBytes = maximumFileBytes
        self.maximumDecodedBytes = maximumDecodedBytes
        self.maximumManifestBytes = maximumManifestBytes
    }

    public static let standard = StickerBudget()
}

/// One file a pack offers.
public struct StickerPackEntry: Codable, Hashable, Sendable {
    public var asset: StickerAssetID
    public var path: String
    public var sha256: String
    public var byteCount: Int

    public init(asset: StickerAssetID, path: String, sha256: String, byteCount: Int) {
        self.asset = asset
        self.path = path
        self.sha256 = sha256
        self.byteCount = byteCount
    }
}

/// The manifest of a pack.
public struct StickerPackManifest: Codable, Hashable, Sendable {
    public static let fileName = "sticker-pack.json"
    public static let format = "swift-stickers.pack/1"

    public var format: String
    /// Stable pack ID, such as `p01-executive-meetings`.
    public var pack: String
    public var revision: String
    public var catalogID: String
    public var catalogRevision: Int
    public var entries: [StickerPackEntry]

    public init(pack: String, revision: String, catalogID: String, catalogRevision: Int, entries: [StickerPackEntry]) {
        format = Self.format
        self.pack = pack
        self.revision = revision
        self.catalogID = catalogID
        self.catalogRevision = catalogRevision
        self.entries = entries
    }
}

/// A source of pack bytes. ``StickerLibrary`` verifies everything a source returns.
public protocol StickerPackSource: Sendable {
    var manifest: StickerPackManifest { get }
    /// The raw bytes at a manifest path, or `nil` when absent. At most `limit` bytes are read.
    func read(_ path: String, limit: Int) -> Data?
}

/// A pack in a folder on disk.
public struct OfflineStickerPack: StickerPackSource {
    public enum Failure: Error, Equatable, Sendable {
        case unreadable(String)
        case invalidFormat(String)
        case invalidEntry(String)
        case duplicateKey(String)
    }

    public let directory: URL
    public let manifest: StickerPackManifest

    public init(directory: URL, budget: StickerBudget = .standard) throws {
        let url = directory.appendingPathComponent(StickerPackManifest.fileName)
        guard let data = Self.readCapped(url, limit: budget.maximumManifestBytes) else {
            throw Failure.unreadable(StickerPackManifest.fileName)
        }
        if let pointer = StickerJSON.duplicateKey(in: data) { throw Failure.duplicateKey(pointer) }
        let manifest: StickerPackManifest
        do { manifest = try JSONDecoder().decode(StickerPackManifest.self, from: data) } catch {
            throw Failure.unreadable("\(error)")
        }
        guard manifest.format == StickerPackManifest.format else { throw Failure.invalidFormat(manifest.format) }
        try Self.validate(manifest)
        self.directory = directory
        self.manifest = manifest
    }

    static func validate(_ manifest: StickerPackManifest) throws {
        guard !manifest.pack.isEmpty, !manifest.revision.isEmpty else { throw Failure.invalidEntry("pack identity") }
        var seen = Set<StickerAssetID>()
        for entry in manifest.entries {
            guard seen.insert(entry.asset).inserted else { throw Failure.invalidEntry("duplicate \(entry.asset)") }
            let parts = entry.path.split(separator: "/", omittingEmptySubsequences: false)
            guard !entry.path.isEmpty, !entry.path.hasPrefix("/"), !parts.contains(".."), !parts.contains(""),
                !entry.path.contains("\\")
            else { throw Failure.invalidEntry("unsafe path \(entry.path)") }
        }
    }

    public func read(_ path: String, limit: Int) -> Data? {
        guard manifest.entries.contains(where: { $0.path == path }) else { return nil }
        return Self.readCapped(directory.appendingPathComponent(path), limit: limit)
    }

    /// Reads at most `limit + 1` bytes so an oversized file is detected without loading it whole.
    static func readCapped(_ url: URL, limit: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return try? handle.read(upToCount: limit + 1) ?? Data()
    }

    /// Writes a pack folder for the given files and returns its manifest. Digests are computed here.
    @discardableResult
    public static func write(
        pack: String, revision: String, catalog: StickerCatalogModel, files: [(StickerAssetID, String, Data)],
        to directory: URL
    ) throws -> StickerPackManifest {
        let fileManager = FileManager.default
        var entries: [StickerPackEntry] = []
        for (asset, path, data) in files {
            let url = directory.appendingPathComponent(path)
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
            entries.append(
                StickerPackEntry(asset: asset, path: path, sha256: StickerDigest.sha256Hex(data), byteCount: data.count)
            )
        }
        let manifest = StickerPackManifest(
            pack: pack, revision: revision, catalogID: catalog.catalogID, catalogRevision: catalog.revision,
            entries: entries
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(manifest).write(to: directory.appendingPathComponent(StickerPackManifest.fileName))
        return manifest
    }
}

/// A pack held in memory, for hosts that receive bytes from elsewhere and for tests.
public struct InMemoryStickerPack: StickerPackSource {
    public let manifest: StickerPackManifest
    public let files: [String: Data]

    public init(manifest: StickerPackManifest, files: [String: Data]) {
        self.manifest = manifest
        self.files = files
    }

    public func read(_ path: String, limit: Int) -> Data? { files[path].map { $0.prefix(limit + 1) } }
}
