# Delivering sticker packs

A host can ship a pack folder with the app, or fetch the pack while it runs. Both end in the same
`OfflineStickerPack`, checked against the same catalogue.

## Index

`StickerDelivery.index` is a JSON file in `StickerCatalog` (`resource-index/1`, the format of
`ResourceDelivery` in Swift-Styles). It lists **only packs whose variants are all admitted**, with
`sticker-pack.json`, the PNGs and the licence files: path, size, SHA-256 and role. No variant is
admitted yet, so the list is empty and a host has nothing to offer. That is a valid state.

A file's address is `<base>/files/<sha256>/<file name>`. The base is the host's setting and is
written neither here nor in a document. This package downloads nothing.

```swift
let index = try ResourceIndex(data: Data(contentsOf: StickerDelivery.index))
let pack = index.packs[0]                              // show title, size and licence first

// Only after the person asked for it:
let installed = try await store.install(pack, provider: index.provider, from: source)
library.install(try OfflineStickerPack(directory: installed.directory))
```

A stored selector doesn't change when a pack is loaded or removed; without the pack it reports
`packMissing`.

## Releasing a pack

This repository holds no artwork, so the maintainer passes in the pack folder. After the variants
are admitted in the catalogue ([Review.md](Review.md)):

```sh
swift run sticker-review pack --from <artwork> --to <pack folder> --id <pack> --revision <r>
# put the licence text and the notice into the folder as LICENSE… or NOTICE…
python3 Tools/build_delivery_index.py add <pack folder>
python3 Tools/build_delivery_index.py verify            # in CI
python3 Tools/build_delivery_index.py export <directory> <pack folder> ...
```

`add` stops if a file is unlisted, differs from the catalogue, isn't admitted or has no licence file.
A new revision keeps every picture released before it, because documents store the digest; only one
whose admission was withdrawn may leave. `export` lays out the unchanged files and uploads nothing.
The upload and the check of the public address are shared with Swift-Fonts (`Tools/upload_delivery.sh`,
`Tools/check_delivery.py --index …`, described in its `Docs/Delivery.md`).

## Check

`Scripts/check-delivery.sh` lists, exports and installs the generated sample pack with Swift-Styles'
`ResourceDelivery`, and checks that a pack with test data is refused. For review material there is
`build_delivery_index.py review <directory> <pack folder>` with `sticker-delivery load-review`. Never
put a `review` folder on a public server.
