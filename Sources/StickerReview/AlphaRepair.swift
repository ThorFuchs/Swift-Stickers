// SPDX-License-Identifier: Apache-2.0
// Makes a translucent sticker body fully opaque without touching colours or the antialiased
// silhouette, and writes the result as a PNG through zlib.
import CStickerReviewZlib
import Foundation
import StickerMedia

public enum StickerAlphaRepair {
    /// Body pixels (alpha ≥ 128) at least `erosion` pixels inside the silhouette. The rim outside
    /// it is the antialiased edge.
    public static func interiorMask(_ bitmap: StickerBitmap, erosion: Int = 2) -> [Bool] {
        let w = bitmap.width
        let h = bitmap.height
        let body = (0..<(w * h)).map { bitmap.rgba[$0 * 4 + 3] >= 128 }
        // Separable erosion with a square window: rows, then columns.
        func erode(_ mask: [Bool], horizontal: Bool) -> [Bool] {
            var out = [Bool](repeating: false, count: w * h)
            for y in 0..<h {
                for x in 0..<w where mask[y * w + x] {
                    var keep = true
                    for d in -erosion...erosion {
                        let xx = horizontal ? x + d : x
                        let yy = horizontal ? y : y + d
                        if xx < 0 || yy < 0 || xx >= w || yy >= h || !mask[yy * w + xx] {
                            keep = false
                            break
                        }
                    }
                    out[y * w + x] = keep
                }
            }
            return out
        }
        return erode(erode(body, horizontal: true), horizontal: false)
    }

    public struct Report: Codable, Hashable, Sendable {
        /// The most common alpha inside the body before the repair, such as 253.
        public var plateau: Int
        /// Body pixels at least `erosion` pixels inside the silhouette, set to 255.
        public var interiorPixels: Int
        /// Edge pixels within `tolerance` of the plateau, which are body noise, set to 255.
        public var nearPlateauPixels: Int
        public var tolerance: Int
        /// Edge pixels whose alpha was scaled by 255 / plateau.
        public var edgePixels: Int
        public var erosion: Int
    }

    /// The body is every pixel with alpha ≥ 128. Its interior, eroded by `erosion` pixels, becomes
    /// fully opaque, and so does any pixel within `tolerance` of the body's plateau alpha. Every
    /// other visible pixel is scaled by 255 / plateau, so the antialiased edge keeps its shape and
    /// reaches 255 where the body does. Colour channels stay as they are.
    public static func opaqueBody(_ bitmap: StickerBitmap, erosion: Int = 2, tolerance: Int = 3) -> (
        StickerBitmap, Report
    ) {
        let w = bitmap.width
        let h = bitmap.height
        let interior = interiorMask(bitmap, erosion: erosion)
        var histogram = [Int](repeating: 0, count: 256)
        for index in 0..<(w * h) where interior[index] { histogram[Int(bitmap.rgba[index * 4 + 3])] += 1 }
        let plateau = max(1, histogram.indices.max { histogram[$0] < histogram[$1] } ?? 255)
        var out = bitmap
        var inner = 0
        var edge = 0
        var near = 0
        for index in 0..<(w * h) {
            let a = Int(bitmap.rgba[index * 4 + 3])
            guard a > 0 else { continue }
            if interior[index] {
                out.rgba[index * 4 + 3] = 255
                inner += 1
            } else if a >= plateau - tolerance {
                out.rgba[index * 4 + 3] = 255
                near += 1
            } else {
                let scaled = (a * 255 + plateau / 2) / plateau
                out.rgba[index * 4 + 3] = UInt8(min(255, scaled))
                edge += 1
            }
        }
        return (
            out,
            Report(
                plateau: plateau, interiorPixels: inner, nearPlateauPixels: near, tolerance: tolerance,
                edgePixels: edge,
                erosion: erosion
            )
        )
    }
}

/// Writes 8-bit RGBA PNGs with zlib level 9 and per-row adaptive filtering. An embedded ICC
/// profile chunk from the source can be carried over unchanged.
public enum StickerPNGEncoder {
    public static func encode(_ bitmap: StickerBitmap, iccpChunkBody: [UInt8]? = nil) throws -> Data {
        let stride = bitmap.width * 4
        var raw: [UInt8] = []
        raw.reserveCapacity((stride + 1) * bitmap.height)
        var previous = [UInt8](repeating: 0, count: stride)
        for y in 0..<bitmap.height {
            let row = Array(bitmap.rgba[(y * stride)..<((y + 1) * stride)])
            var best: (UInt8, [UInt8], Int)?
            for filter: UInt8 in 0...4 {
                var encoded = [UInt8](repeating: 0, count: stride)
                var cost = 0
                for x in 0..<stride {
                    let left = x >= 4 ? Int(row[x - 4]) : 0
                    let up = Int(previous[x])
                    let upLeft = x >= 4 ? Int(previous[x - 4]) : 0
                    let predictor: Int
                    switch filter {
                    case 1: predictor = left
                    case 2: predictor = up
                    case 3: predictor = (left + up) / 2
                    case 4: predictor = StickerPNGDecoder.paeth(left, up, upLeft)
                    default: predictor = 0
                    }
                    let value = UInt8(truncatingIfNeeded: Int(row[x]) - predictor)
                    encoded[x] = value
                    cost += value < 128 ? Int(value) : 256 - Int(value)
                }
                if best == nil || cost < best!.2 { best = (filter, encoded, cost) }
            }
            raw.append(best!.0)
            raw.append(contentsOf: best!.1)
            previous = row
        }
        var bound = compressBound(uLong(raw.count))
        var compressed = [UInt8](repeating: 0, count: Int(bound))
        let status = compress2(&compressed, &bound, raw, uLong(raw.count), 9)
        guard status == Z_OK else { throw StickerPNGDecoder.Failure.inflate(status) }
        compressed.removeSubrange(Int(bound)...)

        func be32(_ value: Int) -> [UInt8] {
            [
                UInt8(truncatingIfNeeded: value >> 24), UInt8(truncatingIfNeeded: value >> 16),
                UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value),
            ]
        }
        func chunk(_ type: String, _ body: [UInt8]) -> [UInt8] {
            let typeBytes = Array(type.utf8)
            return be32(body.count) + typeBytes + body + be32(Int(StickerDigest.crc32(typeBytes + body)))
        }
        var out: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        out += chunk("IHDR", be32(bitmap.width) + be32(bitmap.height) + [8, 6, 0, 0, 0])
        if let iccpChunkBody { out += chunk("iCCP", iccpChunkBody) } else { out += chunk("sRGB", [0]) }
        out += chunk("IDAT", compressed)
        out += chunk("IEND", [])
        return Data(out)
    }

    /// The raw body of the `iCCP` chunk, to carry a profile over unchanged.
    public static func iccpChunkBody(in data: Data) -> [UInt8]? {
        let bytes = [UInt8](data)
        var offset = 8
        while offset + 12 <= bytes.count {
            let length =
                Int(bytes[offset]) << 24 | Int(bytes[offset + 1]) << 16 | Int(bytes[offset + 2]) << 8
                | Int(bytes[offset + 3])
            guard length <= bytes.count - offset - 12 else { return nil }
            if bytes[(offset + 4)..<(offset + 8)].elementsEqual(Array("iCCP".utf8)) {
                return Array(bytes[(offset + 8)..<(offset + 8 + length)])
            }
            offset += 12 + length
        }
        return nil
    }
}
