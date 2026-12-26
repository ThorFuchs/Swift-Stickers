// SPDX-License-Identifier: Apache-2.0
// Sticker packs that a host fetches while it runs. This package downloads nothing.
import Foundation

public enum StickerDelivery {
    /// The delivery index (`resource-index/1`): every released pack with its files, sizes, licence
    /// and digests. It is empty while no variant is admitted. Swift-Styles' `ResourceDelivery` reads
    /// it; the host sets the server's address. The folder of an installed pack is a pack folder, so
    /// `OfflineStickerPack` reads it as it is.
    public static var index: URL {
        Bundle.module.url(forResource: "delivery-index", withExtension: "json")
            ?? Bundle.module.bundleURL.appendingPathComponent("delivery-index.json")
    }
}
