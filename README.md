# Swift-Stickers

Sticker identities, search and optional offline media for documents and calendars.

A sticker is document content. A document stores a selector such as
`{"motif": "meetings.team-sync", "collection": "business-studio", "revision": 1}`. A theme never
names, replaces or recolors it. Calendar rules, placement and SVG/PDF output stay with the
consumer, for example [Swift-Temporal-Graphics](https://github.com/ThorFuchs/Swift-Temporal-Graphics).

| Product | Contents | Media |
| --- | --- | --- |
| `StickerCatalog` | Motifs, packs, collections, variants with rights, label, provenance and digest. Search, selector resolution and a picker model. | none |
| `StickerMedia` | Optional versioned packs (`sticker-pack.json`), digest and budget checks, static RGBA PNG structure, `StickerLibrary` resolver, export for Swift-Styles' `media-provider.json`. | reads packs |
| `StickerReview` | PNG decoding through zlib, ICC profile reading, alpha, print and small-size contrast evidence. | review only |
| `StickerSamples` | Sample artwork drawn by code, with clear rights, for tests and demos. | generated |
| `sticker-review` | Builds a local pack from review material, prints its evidence and repairs translucent bodies. | local |

## Current catalogue

The bundled catalogue (`swift-stickers` revision 1) holds the GD-R4 plan of 360 motifs in 30 packs
and four collections, and the nine P01 *Executive Meetings* variants in two asset revisions:
revision 1 from the design source and revision 2 with a fully opaque body. Identities, labels, search
terms, digests and provenance come from
[Swift-Graphics-Design at f37d137](https://github.com/ThorFuchs/Swift-Graphics-Design/blob/f37d13760d7980f4716add0dc89656b4e5244676/Design/Stickers/Production/R1/P01/manifest.json).
`Tools/import_catalog.py` rebuilds it from unchanged copies of the two source files in
`Tools/DesignSource`, and CI checks that it still matches them.

**No variant is admitted.** All P01 variants are test data: rights, notice, labels and the
artwork decision are pending, and the measured checks found open problems (see
[Docs/Review.md](Docs/Review.md)). Search lists them as `inReview` and never offers them as usable.
This repository contains no P01 image.

## Resolving a selector

```swift
import StickerCatalog
import StickerMedia

var library = StickerLibrary(catalog: try .bundled())          // production policy
let selector = StickerSelector(motif: "meetings.team-sync")
library.resolve(selector).outcome   // .failure(.catalog(.notAdmitted(…)))

library.install(try OfflineStickerPack(directory: packFolder))  // a pack can arrive later
library.cacheKey                     // changes with every installed pack
```

`resolve` fills a missing collection with the motif's default and a missing revision with the
newest admitted one in the snapshot. It distinguishes a malformed selector, an unknown motif,
collection or revision, a planned motif without artwork, a variant that is not admitted, a missing
pack, a missing file, a wrong digest and rejected bytes. It never substitutes another variant, a
placeholder or an emoji, and it remembers no failure. The result carries a `StickerUsageRecord`
with selector, asset, catalogue and pack revision and digest for exports.

`StickerLibrary.reopen(_:)` checks a saved `StickerUsageRecord`: it resolves the stored asset exactly,
so omitted defaults are never resolved a second time, and reports `verified`, `changed` (other bytes
recorded now) or `unavailable`. Pass `verifiers: [StickerDecodingVerifier()]` from `StickerReview` to
decode every PNG in the load path as well.

`StickerAdmission.testing` additionally resolves test data and marks every result `isTestData`.
Use it only in an explicit test provider.

## Clients

- `Clients/ModelClient` links `StickerCatalog` alone: search and a picker that keeps its choice
  across a theme change, with no media in the build.
- `Clients/OfflineTestClient` runs the same selector with a valid pack, without a pack, with a
  wrong digest and with a pack installed later, then a theme change. By default it uses the
  generated sample pack. With `--pack <folder> --selector <motif>` it checks a local pack against
  the bundled catalogue under the testing policy. It also checks unknown motif, collection and
  revision, and saves the selection to a document file, reopens it and verifies the same digest.
- `Clients/DocumentMediaClient` is the integration with Swift-Styles' `DocumentMedia` ([0.1.x](https://github.com/ThorFuchs/Swift-Styles/tree/0.1.0),
  Swift-Color 0.2.0). It writes `media-provider.json` for an installed pack and pins a
  `MediaReference` to the file's digest. It then changes the theme without a file read, reopens the
  document in a second process, and checks a missing provider, a missing and a changed file, a
  reinstalled pack and an unapproved variant.
- `Clients/ResourceDeliveryClient` installs a pack on request with Swift-Styles' `ResourceDelivery`,
  run by `Scripts/check-delivery.sh`. See [Docs/Delivery.md](Docs/Delivery.md).
- `Clients/ZlibNeighbor` links Swift-Stickers next to a package with its own `CZlib` target.

```sh
swift run --package-path Clients/ModelClient
swift run --package-path Clients/OfflineTestClient
swift run --package-path Clients/DocumentMediaClient
Scripts/check-delivery.sh
swift run --package-path Clients/ZlibNeighbor catalog-host
swift run --package-path Clients/ZlibNeighbor review-host
```

## Using the catalogue alone

A host that only needs identities and search links one product. The release approves the
package, not any artwork; see [Docs/Release.md](Docs/Release.md).

```swift
.package(url: "https://github.com/ThorFuchs/Swift-Stickers.git", .upToNextMinor(from: "0.1.0"))
// target: .product(name: "StickerCatalog", package: "Swift-Stickers")
```

```swift
import StickerCatalog

let catalog = try StickerCatalogModel.bundled()
let hit = catalog.search("team sync").first     // hit.availability == .inReview
catalog.search("", onlyUsable: true)             // [] : an empty offer is the correct state today
```

Media are an optional installation: without a pack every selector still resolves to a named reason,
and the stored selector or `StickerUsageRecord` stays as it is until a pack arrives.

## Review material stays local

Public tests use only `StickerSamples`. To measure real review material, build a pack outside the
repository and check it:

```sh
swift run sticker-review pack --from <Swift-Graphics-Design>/Design/Stickers/Production/R1/P01/assets \
    --to /tmp/p01-pack --id p01-executive-meetings
swift run sticker-review check --pack /tmp/p01-pack --testing --evidence /tmp/evidence.json
swift run sticker-review repair-alpha --pack /tmp/p01-pack --to /tmp/p01-r2 --records /tmp/p01-r2.json
```

## Requirements

Swift 6.0 or later. Linux needs `zlib1g-dev` for `StickerReview`. CI runs on Linux (Swift 6.4.2
and 6.0) and macOS.

## License

Apache-2.0. The licence covers code and generated sample artwork. Catalogue records name the rights
of each variant separately.
