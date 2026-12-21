// SPDX-License-Identifier: Apache-2.0
// Structural PNG checks that need no decoder: signature, chunk CRCs, header, animation and
// colour profile. Pixel checks live in StickerReview.
import Foundation

/// What the chunk walk found.
public struct StickerPNGInfo: Hashable, Sendable {
    public var width: Int
    public var height: Int
    public var bitDepth: Int
    public var colorType: Int
    /// `sRGB`, `iCCP:<name>`, or `none` (treated as sRGB). An embedded profile is pinned by the
    /// file digest; StickerReview reads it during review.
    public var colorProfile: String
}

public enum StickerPNGStructure {
    static let signature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    /// Walks every chunk. Accepts only static, non-interlaced 8-bit RGBA without a gamma or
    /// chromaticity override.
    public static func inspect(_ data: Data) throws(StickerByteIssue) -> StickerPNGInfo {
        let bytes = [UInt8](data)
        guard bytes.count > 8, Array(bytes[0..<8]) == signature else { throw .notPNG("missing PNG signature") }
        var offset = 8
        var header: StickerPNGInfo?
        var sawData = false
        var profile = "none"
        var override: String?
        func be32(_ at: Int) -> Int {
            Int(bytes[at]) << 24 | Int(bytes[at + 1]) << 16 | Int(bytes[at + 2]) << 8 | Int(bytes[at + 3])
        }
        while true {
            guard offset + 12 <= bytes.count else { throw .notPNG("truncated chunk at byte \(offset)") }
            let length = be32(offset)
            guard length <= bytes.count - offset - 12 else { throw .notPNG("chunk at byte \(offset) overruns file") }
            let type = String(decoding: bytes[(offset + 4)..<(offset + 8)], as: UTF8.self)
            let body = bytes[(offset + 8)..<(offset + 8 + length)]
            let stored = UInt32(be32(offset + 8 + length))
            guard StickerDigest.crc32(bytes[(offset + 4)..<(offset + 8 + length)]) == stored else {
                throw .notPNG("CRC mismatch in \(type)")
            }
            if header == nil, type != "IHDR" { throw .notPNG("first chunk is \(type), not IHDR") }
            switch type {
            case "IHDR":
                guard header == nil, length == 13 else { throw .notPNG("malformed IHDR") }
                let b = body.startIndex
                let info = StickerPNGInfo(
                    width: be32(b), height: be32(b + 4), bitDepth: Int(bytes[b + 8]), colorType: Int(bytes[b + 9]),
                    colorProfile: "none"
                )
                guard info.bitDepth == 8, info.colorType == 6 else {
                    throw .unsupportedPixels(
                        "bit depth \(info.bitDepth), colour type \(info.colorType); need 8-bit RGBA")
                }
                guard bytes[b + 12] == 0 else { throw .unsupportedPixels("interlaced") }
                header = info
            case "acTL", "fcTL", "fdAT":
                throw .animated
            case "IDAT":
                sawData = true
            case "sRGB":
                profile = "sRGB"
            case "iCCP":
                profile = "iCCP:" + String(decoding: body.prefix(while: { $0 != 0 }), as: UTF8.self)
            case "gAMA", "cHRM", "cICP":
                override = type
            case "IEND":
                guard sawData, var info = header else { throw .notPNG("no image data") }
                guard offset + 12 == bytes.count else { throw .notPNG("bytes after IEND") }
                if let override, profile == "none" { throw .colorProfile("\(override) without sRGB or ICC profile") }
                info.colorProfile = profile
                return info
            default:
                // Unknown critical chunks (uppercase first letter) cannot be skipped safely.
                if let first = type.unicodeScalars.first, first.properties.isUppercase {
                    throw .notPNG("unknown critical chunk \(type)")
                }
            }
            offset += 12 + length
        }
    }
}
