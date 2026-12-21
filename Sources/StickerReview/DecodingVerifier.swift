// SPDX-License-Identifier: Apache-2.0
// Full decoding in the load path: a pack's PNG must inflate and unfilter cleanly, isolate its
// artwork with transparent corners and carry no colour profile other than sRGB.
import Foundation
import StickerCatalog
import StickerMedia

public struct StickerDecodingVerifier: StickerBytesVerifier {
    public var budget: StickerBudget

    public init(budget: StickerBudget = .standard) { self.budget = budget }

    public func verify(_ data: Data, png: StickerPNGInfo, variant: StickerVariant) -> StickerByteIssue? {
        let bitmap: StickerBitmap
        do { bitmap = try StickerPNGDecoder.decode(data, maximumDecodedBytes: budget.maximumDecodedBytes) } catch {
            return .undecodable("\(error)")
        }
        let w = bitmap.width
        let h = bitmap.height
        let corners = [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)]
        guard corners.allSatisfy({ bitmap.alpha($0.0, $0.1) == 0 }) else {
            return .alpha("corners are not transparent")
        }
        guard stride(from: 3, to: bitmap.rgba.count, by: 4).contains(where: { bitmap.rgba[$0] > 0 }) else {
            return .alpha("image is fully transparent")
        }
        do {
            if let profile = try StickerColorProfile.embedded(in: data),
                profile.colorSpace != "RGB" || !profile.description.contains("sRGB")
            {
                return .colorProfile("\(profile.colorSpace) \(profile.description)")
            }
        } catch { return .colorProfile("unreadable ICC profile") }
        return nil
    }
}
