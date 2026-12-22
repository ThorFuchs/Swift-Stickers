// SPDX-License-Identifier: Apache-2.0
import LegacyZlib
import StickerMedia
import StickerReview
import StickerSamples

let bitmap = try StickerPNGDecoder.decode(StickerSamples.teamSyncPNG())
let encoded = try StickerPNGEncoder.encode(bitmap)
let decoded = try StickerPNGDecoder.decode(encoded)
precondition(decoded == bitmap)
precondition(LegacyZlib.crc32([UInt8](encoded)) == StickerDigest.crc32([UInt8](encoded)))
print("OK: StickerReview decodes and encodes next to another package's CZlib.")
