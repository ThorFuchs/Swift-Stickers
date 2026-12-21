// SPDX-License-Identifier: Apache-2.0
// A media-free picker model for hosts: search, choose, and keep the choice across theme changes.

/// The surface a sticker is previewed on. A theme only changes this; it never names, replaces or
/// recolors a motif.
public enum StickerSurface: String, Codable, Hashable, Sendable, CaseIterable {
    case light
    case dark
    case print
}

/// What a host stores and shows for one sticker choice.
public struct StickerPicker: Hashable, Sendable {
    public private(set) var catalog: StickerCatalogModel
    public var admission: StickerAdmission
    public var query = ""
    public private(set) var surface: StickerSurface
    /// The stored choice, exactly as the author made it.
    public private(set) var selection: StickerSelector?

    public init(
        catalog: StickerCatalogModel, surface: StickerSurface = .light, admission: StickerAdmission = .production
    ) {
        self.catalog = catalog
        self.surface = surface
        self.admission = admission
    }

    public var hits: [StickerSearchHit] { catalog.search(query) }

    /// Chooses a motif by meaning. The collection is stored only when the author picked one.
    public mutating func choose(_ selector: StickerSelector) { selection = selector }

    public mutating func clear() { selection = nil }

    /// Switches the preview surface. The choice stays exactly as stored.
    public mutating func apply(surface: StickerSurface) { self.surface = surface }

    /// Replaces the catalogue snapshot, for example after a pack update. The choice stays.
    public mutating func update(catalog: StickerCatalogModel) { self.catalog = catalog }

    /// The current choice against the catalogue, without bytes.
    public var resolution: Result<StickerCatalogMatch, StickerCatalogIssue>? {
        selection.map { catalog.resolve($0, admission: admission) }
    }

    /// A warning for the current surface when the chosen variant's small-size contrast is low there.
    public var contrastWarning: String? {
        guard case .success(let match)? = resolution,
            match.variant.review.lowContrastBackgrounds.contains(surface.rawValue)
        else { return nil }
        return "\(match.variant.label.text) has low contrast at small sizes on the \(surface.rawValue) surface."
    }
}
