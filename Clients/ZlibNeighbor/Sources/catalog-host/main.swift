// SPDX-License-Identifier: Apache-2.0
import LegacyZlib
import StickerCatalog

let catalog = try StickerCatalogModel.bundled()
precondition(catalog.motifs.count == 360 && catalog.search("", onlyUsable: true).isEmpty)
precondition(LegacyZlib.crc32(Array("123456789".utf8)) == 0xCBF4_3926)
print("OK: StickerCatalog (\(catalog.motifs.count) motifs) builds and runs next to another package's CZlib.")
