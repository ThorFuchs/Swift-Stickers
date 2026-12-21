// SPDX-License-Identifier: Apache-2.0
// Measured evidence for the three artwork checks. Measurements can fail a variant or send it to
// a person; only alpha can pass on numbers alone. Print needs a physical proof and small-size
// legibility needs a reviewer's eyes, so those two stop at `needsReview` at best.
import Foundation
import StickerCatalog

/// A surface colour for contrast measurements, as sRGB bytes.
public struct StickerBackground: Hashable, Sendable {
    public var surface: StickerSurface
    public var rgb: [UInt8]

    public init(surface: StickerSurface, rgb: [UInt8]) {
        self.surface = surface
        self.rgb = rgb
    }

    /// Warm light calendar paper, dark calendar surface, white print paper.
    public static let standard: [StickerBackground] = [
        StickerBackground(surface: .light, rgb: [250, 248, 243]),
        StickerBackground(surface: .dark, rgb: [28, 30, 34]),
        StickerBackground(surface: .print, rgb: [255, 255, 255]),
    ]
}

/// Thresholds for the measurements. Documented in Docs/Review.md.
public struct StickerReviewThresholds: Hashable, Sendable {
    /// Minimum clear margin on every side, as a share of the shorter edge.
    public var minimumMarginShare = 0.04
    /// Share of interior body pixels (alpha ≥ 128, at least 2 px inside the silhouette) that must
    /// be fully opaque. The antialiased rim is excluded.
    public var minimumOpaqueBodyShare = 0.95
    /// Calendar sizes to measure; the first is the decisive one.
    public var sizes = [24, 32, 48]
    /// Contrast ratio a downsampled pixel needs against the surface to count as legible.
    public var legibleContrast = 3.0
    /// Share of covered pixels that must be legible at the decisive size on every surface.
    public var minimumLegibleShare = 0.25
    /// Physical width a print proof must reach at `printDPI`.
    public var printWidthMillimetres = 25.0
    public var printDPI = 300.0

    public init() {}
}

public struct StickerSizeMeasurement: Codable, Hashable, Sendable {
    public var sizePx: Int
    public var surface: StickerSurface
    /// Covered pixels with at least the legible contrast against the surface, as a share.
    public var legibleShare: Double
    public var coveredPixels: Int
}

/// What was measured for one PNG.
public struct StickerImageEvidence: Codable, Hashable, Sendable {
    public var width: Int
    public var height: Int
    /// Left, top, right, bottom of all pixels with alpha > 0; `nil` for an empty image.
    public var alphaBounds: [Int]?
    public var minimumMarginPx: Int
    public var cornersTransparent: Bool
    public var highestAlpha: Int
    public var opaqueBodyShare: Double
    /// Pixels of artwork the file was derived from, across its width.
    /// `sRGB (no profile)` or the embedded profile's colour space and description.
    public var colorProfile: String
    public var effectiveWidthPx: Int
    public var printWidthMillimetresAtDPI: Double
    public var sizes: [StickerSizeMeasurement]

    public var alpha: StickerCheck
    public var print: StickerCheck
    public var smallSize: StickerCheck
    public var lowContrastBackgrounds: [String]
}

public enum StickerImageReview {
    /// Decodes a PNG, reads its colour profile and measures it.
    public static func evaluate(
        png data: Data, sourceArtworkPx: [Int]? = nil, backgrounds: [StickerBackground] = StickerBackground.standard,
        thresholds: StickerReviewThresholds = StickerReviewThresholds()
    ) throws -> StickerImageEvidence {
        let bitmap = try StickerPNGDecoder.decode(data)
        let profile = try StickerColorProfile.embedded(in: data)
        return evaluate(
            bitmap, colorProfile: profile, sourceArtworkPx: sourceArtworkPx, backgrounds: backgrounds,
            thresholds: thresholds
        )
    }

    /// Measures a decoded bitmap. `sourceArtworkPx` is the size of the region the file was
    /// derived from when that is smaller than the file, as the P01 manifest records it.
    public static func evaluate(
        _ bitmap: StickerBitmap, colorProfile: (colorSpace: String, description: String)? = nil,
        sourceArtworkPx: [Int]? = nil, backgrounds: [StickerBackground] = StickerBackground.standard,
        thresholds: StickerReviewThresholds = StickerReviewThresholds()
    ) -> StickerImageEvidence {
        let w = bitmap.width
        let h = bitmap.height
        var minX = w
        var minY = h
        var maxX = -1
        var maxY = -1
        var highest = 0
        let interior = StickerAlphaRepair.interiorMask(bitmap)
        var body = 0
        var opaque = 0
        for y in 0..<h {
            for x in 0..<w {
                let a = Int(bitmap.alpha(x, y))
                guard a > 0 else { continue }
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
                highest = max(highest, a)
                if interior[y * w + x] {
                    body += 1
                    if a == 255 { opaque += 1 }
                }
            }
        }
        let bounds: [Int]? = maxX < 0 ? nil : [minX, minY, maxX + 1, maxY + 1]
        let margin = bounds.map { min($0[0], $0[1], w - $0[2], h - $0[3]) } ?? 0
        let corners = [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)].allSatisfy { bitmap.alpha($0.0, $0.1) == 0 }
        let opaqueShare = body == 0 ? 0 : Double(opaque) / Double(body)

        var alphaProblems: [String] = []
        if bounds == nil { alphaProblems.append("image is fully transparent") }
        if !corners { alphaProblems.append("corners are not transparent") }
        let requiredMargin = Int((Double(min(w, h)) * thresholds.minimumMarginShare).rounded(.up))
        if margin < requiredMargin { alphaProblems.append("clear margin \(margin) px is below \(requiredMargin) px") }
        if opaqueShare < thresholds.minimumOpaqueBodyShare {
            alphaProblems.append(
                "clear margin \(margin) px, but the body is not opaque: \(percent(opaqueShare)) of interior body pixels have alpha 255, highest alpha \(highest)"
            )
        }
        let alpha = StickerCheck(
            result: alphaProblems.isEmpty ? .passed : .failed,
            note: alphaProblems.isEmpty
                ? "Clear margin \(margin) px, transparent corners, \(percent(opaqueShare)) of the interior body opaque."
                : alphaProblems.joined(separator: "; ") + "."
        )

        let effective = min(sourceArtworkPx?.first ?? w, bounds.map { $0[2] - $0[0] } ?? w)
        let printWidth = Double(effective) / thresholds.printDPI * 25.4
        var printProblems: [String] = []
        let profileText = colorProfile.map { "\($0.colorSpace) \"\($0.description)\"" } ?? "sRGB (no profile)"
        if let colorProfile, colorProfile.colorSpace != "RGB" || !colorProfile.description.contains("sRGB") {
            printProblems.append("embedded profile \(profileText) is not sRGB")
        }
        if printWidth < thresholds.printWidthMillimetres {
            printProblems.append(
                "\(effective) px of source artwork reach \(format(printWidth)) mm at \(Int(thresholds.printDPI)) dpi, below \(format(thresholds.printWidthMillimetres)) mm"
            )
        }
        if opaqueShare < thresholds.minimumOpaqueBodyShare {
            printProblems.append("translucent body would tint with the paper and needs flattening")
        }
        let measured =
            "Profile \(profileText). \(effective) px of source artwork reach \(format(printWidth)) mm at \(Int(thresholds.printDPI)) dpi."
        let print = StickerCheck(
            result: printProblems.isEmpty ? .needsReview : .failed,
            note: measured + " "
                + (printProblems.isEmpty
                    ? "A printed proof is still required."
                    : printProblems.joined(separator: "; ").capitalizedFirst + ".")
        )

        var sizes: [StickerSizeMeasurement] = []
        for size in thresholds.sizes {
            let small = downsample(bitmap, to: size)
            for background in backgrounds {
                sizes.append(measure(small, size: size, on: background, contrast: thresholds.legibleContrast))
            }
        }
        let decisive = sizes.filter { $0.sizePx == thresholds.sizes.first }
        let low = decisive.filter { $0.legibleShare < thresholds.minimumLegibleShare }
        let summary = decisive.map { "\($0.surface.rawValue) \(percent($0.legibleShare))" }.joined(separator: ", ")
        let smallSize = StickerCheck(
            result: low.isEmpty ? .needsReview : .failed,
            note: low.isEmpty
                ? "Legible share at \(thresholds.sizes[0]) px: \(summary). A reviewer must still confirm the details."
                : "Low contrast at \(thresholds.sizes[0]) px on \(low.map(\.surface.rawValue).joined(separator: ", ")) (legible share \(summary), need \(percent(thresholds.minimumLegibleShare)))."
        )

        return StickerImageEvidence(
            width: w, height: h, alphaBounds: bounds, minimumMarginPx: margin, cornersTransparent: corners,
            highestAlpha: highest, opaqueBodyShare: opaqueShare, colorProfile: profileText, effectiveWidthPx: effective,
            printWidthMillimetresAtDPI: printWidth, sizes: sizes, alpha: alpha, print: print, smallSize: smallSize,
            lowContrastBackgrounds: low.map(\.surface.rawValue)
        )
    }

    /// Area-weighted downsampling in premultiplied linear-free sRGB space, the way a renderer
    /// scales a bitmap. Returns premultiplied RGBA as doubles in 0…1.
    static func downsample(_ bitmap: StickerBitmap, to size: Int) -> [[Double]] {
        let w = bitmap.width
        let h = bitmap.height
        func weights(_ source: Int, _ target: Int) -> [[(Int, Double)]] {
            let scale = Double(source) / Double(target)
            return (0..<target).map { t in
                let start = Double(t) * scale
                let end = start + scale
                var list: [(Int, Double)] = []
                var s = Int(start)
                while Double(s) < end, s < source {
                    let overlap = min(end, Double(s + 1)) - max(start, Double(s))
                    if overlap > 0 { list.append((s, overlap / scale)) }
                    s += 1
                }
                return list
            }
        }
        let wx = weights(w, size)
        let wy = weights(h, size)
        // Horizontal pass: h rows × size columns.
        var horizontal = [[Double]](repeating: [0, 0, 0, 0], count: h * size)
        for y in 0..<h {
            for (t, list) in wx.enumerated() {
                var acc: [Double] = [0, 0, 0, 0]
                for (s, weight) in list {
                    let i = (y * w + s) * 4
                    let a = Double(bitmap.rgba[i + 3]) / 255
                    acc[0] += Double(bitmap.rgba[i]) / 255 * a * weight
                    acc[1] += Double(bitmap.rgba[i + 1]) / 255 * a * weight
                    acc[2] += Double(bitmap.rgba[i + 2]) / 255 * a * weight
                    acc[3] += a * weight
                }
                horizontal[y * size + t] = acc
            }
        }
        var out = [[Double]](repeating: [0, 0, 0, 0], count: size * size)
        for (t, list) in wy.enumerated() {
            for x in 0..<size {
                var acc: [Double] = [0, 0, 0, 0]
                for (s, weight) in list {
                    let p = horizontal[s * size + x]
                    for c in 0..<4 { acc[c] += p[c] * weight }
                }
                out[t * size + x] = acc
            }
        }
        return out
    }

    static func measure(_ pixels: [[Double]], size: Int, on background: StickerBackground, contrast: Double)
        -> StickerSizeMeasurement
    {
        let bg = background.rgb.map { Double($0) / 255 }
        let bgLuminance = luminance(bg)
        var covered = 0
        var legible = 0
        for p in pixels where p[3] >= 0.5 {
            covered += 1
            let composite = (0..<3).map { p[$0] + bg[$0] * (1 - p[3]) }
            let l = luminance(composite)
            let ratio = (max(l, bgLuminance) + 0.05) / (min(l, bgLuminance) + 0.05)
            if ratio >= contrast { legible += 1 }
        }
        return StickerSizeMeasurement(
            sizePx: size, surface: background.surface,
            legibleShare: covered == 0 ? 0 : Double(legible) / Double(covered),
            coveredPixels: covered
        )
    }

    /// WCAG relative luminance of sRGB components in 0…1.
    public static func luminance(_ rgb: [Double]) -> Double {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(rgb[0]) + 0.7152 * linear(rgb[1]) + 0.0722 * linear(rgb[2])
    }

    static func percent(_ share: Double) -> String { "\(Int((share * 100).rounded())) %" }

    static func format(_ value: Double) -> String { String(format: "%.1f", value) }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
