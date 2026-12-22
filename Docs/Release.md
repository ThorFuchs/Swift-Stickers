# Release scope

A package release and an artwork approval are separate decisions. A tag says that the code, the
catalogue format and the identities are ready to depend on. It approves no picture.

| | Package | Media |
| --- | --- | --- |
| Decides | Maintainer, by tagging a commit | Maintainer, per variant, in the catalogue record |
| Gate | CI on Linux and macOS, clients, compatible dependencies | All gates in [Review.md](Review.md): rights, label, artwork, alpha, print, small size |
| State | Candidate, no tag | **0 of 18** P01 variants admitted; 360 motifs are a plan, not artwork |

`StickerCatalog` can be released while no variant is approved: search lists the plan, nothing is
offered as usable, and hosts keep their stored selectors. The repository ships no P01 image. The
only admitted artwork anywhere is one generated picture in the separate `swift-stickers-samples`
catalogue of `StickerSamples`, for tests.

## Tested combinations

| With | Commit | Result |
| --- | --- | --- |
| Swift-Styles DocumentMedia | `0943f07` (main, successor of `1607c11`), Swift-Color 0.2.0 | `Clients/DocumentMediaClient` |
| Another package with a `CZlib` target | fixture in `Clients/ZlibNeighbor` | builds and runs |
| Swift-ZIP before its own rename | `2a82ad0` | `Scripts/check-archive-host.sh` |
| Swift-ZIP candidate with `CZIPDeflateZlib` (Swift-ZIP #6) | `eb2a298` | `Scripts/check-archive-host.sh` |
| Swift-DocumentKit ProjectArchive with its pinned Swift-ZIP | `91af967` with `453ea39` | `Scripts/check-archive-host.sh` |
| Both candidates (Swift-DocumentKit #4, Swift-ZIP #6) | `1926c7e` with `eb2a298` | `Scripts/check-archive-host.sh`, on a copy: Swift-DocumentKit still pins `453ea39` |

## Before a tag

- Swift-Styles has no tag. When it has one, `Clients/DocumentMediaClient` moves from the commit to a
  version range and its `Package.resolved` is refreshed. The products do not depend on Swift-Styles,
  so this blocks the adapter's qualification, not `StickerCatalog`.
- Repeat `Scripts/check-archive-host.sh` once Swift-DocumentKit itself requires the repaired Swift-ZIP.
