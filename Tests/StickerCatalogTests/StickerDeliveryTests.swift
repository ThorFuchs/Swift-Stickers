// SPDX-License-Identifier: Apache-2.0
import Foundation
import StickerCatalog
import Testing

@Test func deliveryIndexListsOnlyAdmittedVariants() throws {
    struct Index: Decodable {
        struct File: Decodable { var sha256, role: String }
        struct Pack: Decodable { var files: [File] }
        var format, provider: String
        var packs: [Pack]
    }
    let index = try JSONDecoder().decode(Index.self, from: Data(contentsOf: StickerDelivery.index))
    #expect(index.format == "resource-index/1")
    #expect(index.provider == "swift-stickers")
    let admitted = Set(
        try StickerCatalogModel.bundled().variants.filter { $0.status == .admitted }.map(\.file.sha256))
    let images = index.packs.flatMap(\.files).filter { $0.role == "image" }.map(\.sha256)
    #expect(admitted.isSuperset(of: images))
    if admitted.isEmpty { #expect(index.packs.isEmpty) }
}
