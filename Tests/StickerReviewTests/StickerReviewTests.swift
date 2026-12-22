// SPDX-License-Identifier: Apache-2.0
import Foundation
import StickerCatalog
import StickerMedia
import StickerSamples
import Testing

@testable import StickerReview

@Suite struct DecoderTests {
    @Test func decodesWhatTheSampleWriterEncodes() throws {
        var canvas = Canvas(size: 20)
        canvas.rect(x: 3, y: 5, w: 10, h: 6, rgb: [200, 10, 90], alpha: 180)
        let bitmap = try StickerPNGDecoder.decode(PNGWriter.encode(canvas))
        #expect(bitmap.width == 20 && bitmap.height == 20)
        #expect(bitmap.rgba == canvas.rgba)
    }

    @Test func undoesEveryFilter() throws {
        let row: [UInt8] = [10, 20, 30, 40, 50, 60, 70, 80]
        let previous: [UInt8] = [1, 2, 3, 4, 5, 6, 7, 8]
        for filter: UInt8 in 0...4 {
            var raw: [UInt8] = [0] + previous
            var encoded = [UInt8](repeating: 0, count: 8)
            for x in 0..<8 {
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
                encoded[x] = UInt8(truncatingIfNeeded: Int(row[x]) - predictor)
            }
            raw += [filter] + encoded
            let out = try StickerPNGDecoder.unfilter(raw, width: 2, height: 2)
            #expect(Array(out[8...]) == row, "filter \(filter)")
        }
    }

    @Test func refusesDamagedStreams() {
        var canvas = Canvas(size: 8)
        canvas.rect(x: 1, y: 1, w: 4, h: 4, rgb: [0, 0, 0])
        let good = PNGWriter.encode(canvas)
        #expect(throws: StickerPNGDecoder.Failure.self) {
            try StickerPNGDecoder.decode(good, maximumDecodedBytes: 16)
        }
    }

    /// Every truncation and every flipped byte is an error, never a trap or a picture.
    @Test func everyDamagedFileIsRefused() throws {
        var canvas = Canvas(size: 8)
        canvas.rect(x: 1, y: 1, w: 4, h: 4, rgb: [200, 0, 40], alpha: 90)
        let good = try StickerPNGEncoder.encode(StickerBitmap(width: 8, height: 8, rgba: canvas.rgba))
        #expect(try StickerPNGDecoder.decode(good).rgba == canvas.rgba)
        for count in 0..<good.count {
            #expect(throws: StickerPNGDecoder.Failure.self, "first \(count) bytes") {
                try StickerPNGDecoder.decode(Data(good.prefix(count)))
            }
        }
        for index in good.indices {
            var damaged = good
            damaged[index] ^= 0x55
            #expect(throws: StickerPNGDecoder.Failure.self, "byte \(index)") {
                try StickerPNGDecoder.decode(damaged)
            }
        }
    }

    /// A valid chunk can still claim 2^32 − 1 pixels per side; the budget check must not overflow.
    @Test func hugeDimensionsAreOverBudget() {
        var header = [UInt8](repeating: 0xFF, count: 8)
        header += [8, 6, 0, 0, 0]
        var bytes: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        bytes += PNGWriter.chunk("IHDR", header) + PNGWriter.chunk("IDAT", [0]) + PNGWriter.chunk("IEND", [])
        do {
            _ = try StickerPNGDecoder.decode(Data(bytes))
            Issue.record("expected overBudget")
        } catch StickerPNGDecoder.Failure.structure(.overBudget) {
        } catch {
            Issue.record("unexpected \(error)")
        }
    }

    @Test func damagedProfilesAreReportedWithoutReadingPastTheEnd() throws {
        // The chunk claims more bytes than the file has.
        var bytes: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        bytes += [0x00, 0x00, 0xFF, 0xFF] + Array("iCCP".utf8) + [1, 2, 3, 4, 5, 6]
        #expect(try StickerColorProfile.embedded(in: Data(bytes))?.description == "malformed")
        #expect(StickerPNGEncoder.iccpChunkBody(in: Data(bytes)) == nil)
        // A profile that claims 2^32 − 1 tags but holds none.
        var profile = [UInt8](repeating: 0, count: 132)
        profile.replaceSubrange(16..<20, with: Array("RGB ".utf8))
        profile.replaceSubrange(128..<132, with: [0xFF, 0xFF, 0xFF, 0xFF])
        #expect(StickerColorProfile.describe(profile).colorSpace == "RGB")
        #expect(StickerColorProfile.describe(profile).description.isEmpty)
    }

    @Test func samplesHaveNoEmbeddedProfile() throws {
        #expect(try StickerColorProfile.embedded(in: StickerSamples.teamSyncPNG()) == nil)
    }
}

@Suite struct EvidenceTests {
    @Test func opaqueSamplePassesAlphaAndWaitsForAPerson() throws {
        let evidence = try StickerImageReview.evaluate(png: StickerSamples.teamSyncPNG())
        #expect(evidence.alpha.result == .passed)
        #expect(evidence.cornersTransparent)
        #expect(evidence.opaqueBodyShare == 1)
        #expect(evidence.smallSize.result == .needsReview)
        #expect(evidence.lowContrastBackgrounds.isEmpty)
        #expect(evidence.sizes.count == 9)
        #expect(evidence.colorProfile == "sRGB (no profile)")
    }

    @Test func smallSourceArtworkFailsPrint() throws {
        let evidence = try StickerImageReview.evaluate(png: StickerSamples.teamSyncPNG())
        #expect(evidence.print.result == .failed)
        #expect(evidence.print.note.contains("below 25.0 mm"))
        let large = try StickerImageReview.evaluate(png: StickerSamples.teamSyncPNG(), sourceArtworkPx: [400, 400])
        // The bounds of the 128 px sample still limit the effective width.
        #expect(large.effectiveWidthPx <= 128)
    }

    @Test func darkArtworkFailsOnTheDarkSurfaceOnly() throws {
        let evidence = try StickerImageReview.evaluate(png: StickerSamples.oneToOnePNG())
        #expect(evidence.smallSize.result == .failed)
        #expect(evidence.lowContrastBackgrounds == ["dark"])
        let light = try #require(evidence.sizes.first { $0.sizePx == 24 && $0.surface == .light })
        #expect(light.legibleShare > 0.9)
    }

    @Test func nearlyOpaqueBodyFailsAlphaAndPrint() throws {
        var canvas = Canvas(size: 64)
        canvas.rect(x: 10, y: 10, w: 44, h: 44, rgb: [20, 40, 80], alpha: 253)
        let evidence = try StickerImageReview.evaluate(png: PNGWriter.encode(canvas), sourceArtworkPx: [400, 400])
        #expect(evidence.highestAlpha == 253)
        #expect(evidence.alpha.result == .failed)
        #expect(evidence.alpha.note.contains("not opaque"))
        #expect(evidence.print.result == .failed)
    }

    @Test func tightMarginAndOpaqueCornersFail() throws {
        var canvas = Canvas(size: 64)
        canvas.rect(x: 0, y: 0, w: 64, h: 64, rgb: [255, 255, 255])
        let evidence = try StickerImageReview.evaluate(png: PNGWriter.encode(canvas))
        #expect(!evidence.cornersTransparent)
        #expect(evidence.minimumMarginPx == 0)
        #expect(evidence.alpha.result == .failed)
    }

    @Test func downsamplingKeepsFlatColour() {
        var canvas = Canvas(size: 50)
        canvas.rect(x: 0, y: 0, w: 50, h: 50, rgb: [255, 0, 0])
        let pixels = StickerImageReview.downsample(StickerBitmap(width: 50, height: 50, rgba: canvas.rgba), to: 24)
        #expect(pixels.count == 576)
        for p in pixels {
            #expect(abs(p[0] - 1) < 1e-9 && abs(p[3] - 1) < 1e-9 && p[1] == 0)
        }
        #expect(abs(StickerImageReview.luminance([1, 1, 1]) - 1) < 1e-9)
    }
}

@Suite struct DecodingVerifierTests {
    @Test func samplePassesFullDecoding() throws {
        let library = StickerLibrary(
            catalog: try StickerSamples.catalog(), verifiers: [StickerDecodingVerifier()],
            packs: [try StickerSamples.pack()]
        )
        #expect(library.resolve(StickerSamples.teamSync).asset != nil)
    }

    @Test func opaqueCornersAreRejected() throws {
        var canvas = Canvas(size: StickerSamples.size)
        canvas.rect(x: 0, y: 0, w: StickerSamples.size, h: StickerSamples.size, rgb: [200, 200, 200])
        let data = PNGWriter.encode(canvas)
        var catalog = try StickerSamples.catalog()
        let index = try #require(catalog.variants.firstIndex { $0.asset == StickerSamples.teamSyncAsset })
        catalog.variants[index].file.sha256 = StickerDigest.sha256Hex(data)
        catalog.variants[index].file.byteCount = data.count
        let pack = try StickerSamples.pack(replacing: [StickerSamples.teamSyncAsset: data])
        let plain = StickerLibrary(catalog: catalog, packs: [pack])
        #expect(plain.resolve(StickerSamples.teamSync).asset != nil, "structure alone accepts it")
        let decoding = StickerLibrary(catalog: catalog, verifiers: [StickerDecodingVerifier()], packs: [pack])
        #expect(
            decoding.resolve(StickerSamples.teamSync).outcome
                == .failure(
                    .rejectedBytes(StickerSamples.teamSyncAsset, pack: "samples", .alpha("corners are not transparent"))
                )
        )
    }

    @Test func brokenDeflateIsUndecodable() throws {
        var canvas = Canvas(size: StickerSamples.size)
        canvas.rect(x: 10, y: 10, w: 20, h: 20, rgb: [1, 1, 1])
        var bytes = [UInt8](PNGWriter.encode(canvas))
        // Corrupt the stored-block length inside IDAT and repair the chunk CRC so only zlib notices.
        let idat = try #require(findChunk("IDAT", in: bytes))
        bytes[idat.body + 3] ^= 0xFF
        let crc = StickerDigest.crc32(bytes[(idat.body - 4)..<(idat.body + idat.length)])
        let at = idat.body + idat.length
        bytes[at] = UInt8(crc >> 24)
        bytes[at + 1] = UInt8((crc >> 16) & 0xFF)
        bytes[at + 2] = UInt8((crc >> 8) & 0xFF)
        bytes[at + 3] = UInt8(crc & 0xFF)
        let data = Data(bytes)
        let issue = StickerDecodingVerifier().verify(
            data, png: try StickerPNGStructure.inspect(data), variant: try StickerSamples.catalog().variants[0]
        )
        guard case .undecodable? = issue else {
            Issue.record("expected undecodable, got \(String(describing: issue))")
            return
        }
    }

    func findChunk(_ type: String, in bytes: [UInt8]) -> (body: Int, length: Int)? {
        var offset = 8
        while offset + 12 <= bytes.count {
            let length =
                Int(bytes[offset]) << 24 | Int(bytes[offset + 1]) << 16 | Int(bytes[offset + 2]) << 8
                | Int(bytes[offset + 3])
            if String(decoding: bytes[(offset + 4)..<(offset + 8)], as: UTF8.self) == type {
                return (offset + 8, length)
            }
            offset += 12 + length
        }
        return nil
    }
}

@Suite struct AlphaRepairTests {
    /// A body at alpha 253 with a soft rim, like the P01 exports.
    func translucent() -> StickerBitmap {
        var canvas = Canvas(size: 64)
        canvas.rect(x: 11, y: 11, w: 42, h: 42, rgb: [120, 90, 60], alpha: 120)
        canvas.rect(x: 12, y: 12, w: 40, h: 40, rgb: [20, 40, 80], alpha: 251)
        canvas.rect(x: 14, y: 14, w: 36, h: 36, rgb: [20, 40, 80], alpha: 253)
        return StickerBitmap(width: 64, height: 64, rgba: canvas.rgba)
    }

    @Test func makesTheBodyOpaqueAndKeepsColoursAndRim() throws {
        let source = translucent()
        let (repaired, report) = StickerAlphaRepair.opaqueBody(source)
        #expect(report.plateau == 253)
        for index in 0..<(64 * 64) {
            let before = source.rgba[index * 4 + 3]
            let after = repaired.rgba[index * 4 + 3]
            #expect(
                Array(source.rgba[(index * 4)..<(index * 4 + 3)]) == Array(repaired.rgba[(index * 4)..<(index * 4 + 3)])
            )
            if before == 0 { #expect(after == 0) }
            if before >= 250 { #expect(after == 255) }
        }
        // The rim at alpha 120 scales to 121 and stays translucent.
        #expect(repaired.alpha(11, 30) == 121)
        let evidence = StickerImageReview.evaluate(repaired, sourceArtworkPx: [400, 400])
        #expect(evidence.alpha.result == .passed)
        #expect(StickerImageReview.evaluate(source, sourceArtworkPx: [400, 400]).alpha.result == .failed)
    }

    @Test func encoderRoundTripsAndCarriesTheProfile() throws {
        let (repaired, _) = StickerAlphaRepair.opaqueBody(translucent())
        let plain = try StickerPNGEncoder.encode(repaired)
        #expect(try StickerPNGDecoder.decode(plain) == repaired)
        #expect(try StickerPNGStructure.inspect(plain).colorProfile == "sRGB")
        // A synthetic iCCP chunk body is copied byte for byte.
        let body: [UInt8] = Array("Test sRGB".utf8) + [0, 0] + [0x78, 0x9C, 0x03, 0x00, 0x00, 0x00, 0x00, 0x01]
        let withProfile = try StickerPNGEncoder.encode(repaired, iccpChunkBody: body)
        #expect(StickerPNGEncoder.iccpChunkBody(in: withProfile) == body)
        #expect(try StickerPNGDecoder.decode(withProfile) == repaired)
    }
}
