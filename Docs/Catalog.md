# Catalogue and pack formats

## Identities

- **Motif** `prefix.name`, lowercase ASCII with single hyphens, such as `meetings.team-sync`. The
  prefix is the primary pack and never changes.
- **Collection** such as `business-studio`: the visual axis. The same subject in another collection
  is another asset, not another motif.
- **Asset** `motif@collection@revision`, revision 1 or higher. Asset revisions are independent of
  the catalogue revision.
- **Selector** `{"motif", "collection"?, "revision"?}` with no other keys, as in the GD-R4 selector
  schema. It is stored exactly as the author made it.

## `swift-stickers.catalog/1`

| Field | Meaning |
| --- | --- |
| `catalogID`, `revision` | The frozen snapshot. |
| `sources` | Repository, commit, file and Git blob of every imported source. |
| `collections`, `domains`, `packs`, `motifs` | Identities and search vocabulary. Search terms are not aliases. |
| `variants[]` | One record per artwork variant. |

Each variant records:

| Field | Meaning |
| --- | --- |
| `asset` | `motif@collection@revision` |
| `status` | `testData`, `admitted` or `withdrawn` |
| `label` | Locale, accessible text, review decision |
| `rights` | Licence (`null` while unknown), notice, review decision |
| `provenance` | Tool, date, source manifest with commit and blob, derived-from file and digest, source artwork size |
| `file` | Pack path, media type, size in pixels, byte count, SHA-256 |
| `review` | Artwork decision, `alpha`, `print` and `smallSize` checks, low-contrast surfaces |

A variant is usable only when its status is `admitted`, the artwork, rights and label decisions are
`approved`, a licence is named and all three checks `passed`. Loading refuses a catalogue that
marks a variant `admitted` with an open gate.

## `swift-stickers.pack/1`

A pack is a folder with `sticker-pack.json` and the files it lists:

```json
{
  "format": "swift-stickers.pack/1",
  "pack": "p01-executive-meetings",
  "revision": "1",
  "catalogID": "swift-stickers",
  "catalogRevision": 1,
  "entries": [
    {"asset": "meetings.team-sync@business-studio@1", "path": "business-studio/meetings/team-sync.png",
     "sha256": "…", "byteCount": 186685}
  ]
}
```

Paths are relative, without `..`, empty segments or backslashes. The catalogue is the authority:
`StickerLibrary` refuses an entry or file whose digest differs from the variant record, files over
the byte budget, anything but a static, non-interlaced 8-bit RGBA PNG of the recorded size, and
decoded sizes over the budget (default 2 MiB file, 4 MiB decoded). An embedded ICC profile is
pinned by the digest and read during review.

## Swift-Styles DocumentMedia

`StickerLibrary.mediaProviderManifest(pack:)` writes the `swift-styles.media-provider/1` manifest
that DocumentMedia's `OfflineMediaProvider` reads. Only variants that resolve with verified bytes
under the library's policy are listed, so a production export of the current catalogue is empty.

| DocumentMedia | Swift-Stickers |
| --- | --- |
| `MediaReference.provider` | `swift-stickers` (configurable) |
| `MediaReference.id` | Motif ID, such as `meetings.team-sync` |
| `MediaReference.variant` | `collection@revision`, such as `business-studio@1` |
| `MediaReference.revision` | Pack revision (`StickerPackManifest.revision`) |
| `MediaReference.catalogRevision` | `catalogID@revision`, such as `swift-stickers@1` |
| `MediaReference.sha256` | Digest of the chosen file, stored by `MediaRegistry.select` |
| `MediaVariant.file`, `sha256`, `mediaType`, `width`, `height`, `bytes` | Variant file record |
| `MediaItem.license`, `provenance` | Variant rights and provenance |
| `MediaItem.status` | `admitted`; `testOnly` as soon as one listed variant is test data |
| `MediaItem.keywords`, `accessibilityLabel` | Motif search terms, variant label |

`MediaItem.collection` and `version` stay unset. They hold one value for the whole motif, while a
motif can have several collections and revisions; the variant name carries both.

The provider revision changes with every pack release; the asset revision and digest identify the
artwork. A document therefore stores the `MediaReference` and the `StickerUsageRecord` side by side.
`Clients/DocumentMediaClient` shows the round trip: a theme change without a file read, a restart in a
second process, a missing provider, a missing or changed file, a reinstalled pack and a refused
unapproved variant.
Swift-Styles stays out of the core package.
