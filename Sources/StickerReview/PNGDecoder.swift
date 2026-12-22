// SPDX-License-Identifier: Apache-2.0
// Decodes static, non-interlaced 8-bit RGBA PNGs: the only kind a sticker pack may carry.
import CStickerReviewZlib
import Foundation
import StickerMedia

/// Straight (not premultiplied) 8-bit RGBA pixels, row by row.
public struct StickerBitmap: Hashable, Sendable {
    public var width: Int
    public var height: Int
    public var rgba: [UInt8]

    public init(width: Int, height: Int, rgba: [UInt8]) {
        precondition(rgba.count == width * height * 4)
        self.width = width
        self.height = height
        self.rgba = rgba
    }

    public func alpha(_ x: Int, _ y: Int) -> UInt8 { rgba[(y * width + x) * 4 + 3] }
}

public enum StickerPNGDecoder {
    public enum Failure: Error, Equatable, Sendable {
        case structure(StickerByteIssue)
        case inflate(Int32)
        case filter(String)
    }

    public static func decode(_ data: Data, maximumDecodedBytes: Int = StickerBudget.standard.maximumDecodedBytes)
        throws
        -> StickerBitmap
    {
        let info: StickerPNGInfo
        do { info = try StickerPNGStructure.inspect(data) } catch { throw Failure.structure(error) }
        // Divide instead of multiplying: a header may claim 2^32 × 2^32 pixels, which overflows Int.
        guard info.width > 0, info.height > 0, info.width <= maximumDecodedBytes / 4 / info.height else {
            throw Failure.structure(.overBudget("decoded \(info.width)×\(info.height)"))
        }
        let compressed = idat(data)
        let stride = info.width * 4
        let expected = (stride + 1) * info.height
        let raw = try inflate(compressed, expected: expected)
        guard raw.count == expected else { throw Failure.filter("decoded \(raw.count) bytes, expected \(expected)") }
        return StickerBitmap(
            width: info.width, height: info.height, rgba: try unfilter(raw, width: info.width, height: info.height))
    }

    static func idat(_ data: Data) -> [UInt8] {
        let bytes = [UInt8](data)
        var offset = 8
        var out: [UInt8] = []
        while offset + 12 <= bytes.count {
            let length =
                Int(bytes[offset]) << 24 | Int(bytes[offset + 1]) << 16 | Int(bytes[offset + 2]) << 8
                | Int(bytes[offset + 3])
            if bytes[(offset + 4)..<(offset + 8)].elementsEqual(Array("IDAT".utf8)) {
                out.append(contentsOf: bytes[(offset + 8)..<(offset + 8 + length)])
            }
            offset += 12 + length
        }
        return out
    }

    static func inflate(_ input: [UInt8], expected: Int) throws -> [UInt8] {
        var output = [UInt8](repeating: 0, count: expected + 1)
        var stream = z_stream()
        var status = inflateInit_(&stream, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard status == Z_OK else { throw Failure.inflate(status) }
        defer { inflateEnd(&stream) }
        var input = input
        let produced: Int = input.withUnsafeMutableBufferPointer { inBuffer in
            output.withUnsafeMutableBufferPointer { outBuffer in
                stream.next_in = inBuffer.baseAddress
                stream.avail_in = uInt(inBuffer.count)
                stream.next_out = outBuffer.baseAddress
                stream.avail_out = uInt(outBuffer.count)
                status = CStickerReviewZlib.inflate(&stream, Z_FINISH)
                return outBuffer.count - Int(stream.avail_out)
            }
        }
        guard status == Z_STREAM_END else { throw Failure.inflate(status) }
        return Array(output.prefix(produced))
    }

    static func unfilter(_ raw: [UInt8], width: Int, height: Int) throws -> [UInt8] {
        let stride = width * 4
        var out = [UInt8](repeating: 0, count: stride * height)
        for y in 0..<height {
            let filter = raw[y * (stride + 1)]
            let source = y * (stride + 1) + 1
            let row = y * stride
            for x in 0..<stride {
                let value = raw[source + x]
                let left = x >= 4 ? Int(out[row + x - 4]) : 0
                let up = y > 0 ? Int(out[row - stride + x]) : 0
                let upLeft = x >= 4 && y > 0 ? Int(out[row - stride + x - 4]) : 0
                let predictor: Int
                switch filter {
                case 0: predictor = 0
                case 1: predictor = left
                case 2: predictor = up
                case 3: predictor = (left + up) / 2
                case 4: predictor = paeth(left, up, upLeft)
                default: throw Failure.filter("unknown filter \(filter) in row \(y)")
                }
                out[row + x] = UInt8(truncatingIfNeeded: Int(value) + predictor)
            }
        }
        return out
    }

    static func paeth(_ a: Int, _ b: Int, _ c: Int) -> Int {
        let p = a + b - c
        let pa = abs(p - a)
        let pb = abs(p - b)
        let pc = abs(p - c)
        if pa <= pb, pa <= pc { return a }
        return pb <= pc ? b : c
    }
}

/// Reads the embedded ICC profile during review.
public enum StickerColorProfile {
    /// `nil` when the PNG has no `iCCP` chunk; otherwise the profile's colour space and description.
    public static func embedded(in data: Data) throws -> (colorSpace: String, description: String)? {
        let bytes = [UInt8](data)
        var offset = 8
        while offset + 12 <= bytes.count {
            let length =
                Int(bytes[offset]) << 24 | Int(bytes[offset + 1]) << 16 | Int(bytes[offset + 2]) << 8
                | Int(bytes[offset + 3])
            guard length <= bytes.count - offset - 12 else { return ("?", "malformed") }
            if bytes[(offset + 4)..<(offset + 8)].elementsEqual(Array("iCCP".utf8)) {
                let body = Array(bytes[(offset + 8)..<(offset + 8 + length)])
                guard let zero = body.firstIndex(of: 0), zero + 2 <= body.count else { return ("?", "malformed") }
                let profile = try inflateAll(Array(body[(zero + 2)...]))
                return describe(profile)
            }
            offset += 12 + length
        }
        return nil
    }

    static func inflateAll(_ input: [UInt8]) throws -> [UInt8] {
        var size = 1 << 16
        while size <= 1 << 24 {
            if let out = try? StickerPNGDecoder.inflate(input, expected: size - 1), out.count < size { return out }
            size <<= 2
        }
        throw StickerPNGDecoder.Failure.inflate(Z_BUF_ERROR)
    }

    static func describe(_ profile: [UInt8]) -> (colorSpace: String, description: String) {
        guard profile.count >= 132 else { return ("?", "truncated") }
        func be32(_ at: Int) -> Int {
            Int(profile[at]) << 24 | Int(profile[at + 1]) << 16 | Int(profile[at + 2]) << 8 | Int(profile[at + 3])
        }
        let space = String(decoding: profile[16..<20], as: UTF8.self).trimmingCharacters(in: .whitespaces)
        // The tag count is untrusted: never look past the bytes that are there.
        let count = min(be32(128), (profile.count - 132) / 12)
        for index in 0..<count {
            let entry = 132 + index * 12
            guard profile[entry..<(entry + 4)].elementsEqual(Array("desc".utf8)) else { continue }
            let start = be32(entry + 4)
            let size = be32(entry + 8)
            guard start + size <= profile.count, size >= 12 else { break }
            let tag = Array(profile[start..<(start + size)])
            let type = String(decoding: tag[0..<4], as: UTF8.self)
            if type == "desc" {
                let length = Int(tag[8]) << 24 | Int(tag[9]) << 16 | Int(tag[10]) << 8 | Int(tag[11])
                let text = tag[12..<min(tag.count, 12 + length)].prefix(while: { $0 != 0 })
                return (space, String(decoding: text, as: UTF8.self))
            }
            if type == "mluc", tag.count >= 28 {
                let length = Int(tag[20]) << 24 | Int(tag[21]) << 16 | Int(tag[22]) << 8 | Int(tag[23])
                let offset = Int(tag[24]) << 24 | Int(tag[25]) << 16 | Int(tag[26]) << 8 | Int(tag[27])
                guard offset + length <= tag.count else { break }
                var units: [UInt16] = []
                var i = offset
                while i + 1 < offset + length {
                    units.append(UInt16(tag[i]) << 8 | UInt16(tag[i + 1]))
                    i += 2
                }
                return (space, String(decoding: units, as: UTF16.self))
            }
        }
        return (space, "")
    }
}
