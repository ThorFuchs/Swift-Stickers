# Release scope

A package release and an artwork approval are separate decisions. A tag says that the code, the
catalogue format and the identities are ready to depend on. It approves no picture.

| | Package | Media |
| --- | --- | --- |
| Decides | Maintainer, by tagging a commit | Maintainer, per variant, in the catalogue record |
| Gate | CI on Linux and macOS, clients, compatible dependencies | All gates in [Review.md](Review.md): rights, label, artwork, alpha, print, small size |
| State | 0.1.0 (`98a8b18`) | **0 of 18** P01 variants admitted; 360 motifs are a plan, not artwork |

`StickerCatalog` can be released while no variant is approved: search lists the plan, nothing is
offered as usable, and hosts keep their stored selectors. The repository ships no P01 image. The
only admitted artwork anywhere is one generated picture in the separate `swift-stickers-samples`
catalogue of `StickerSamples`, for tests.

The delivery index follows the same decision: it lists admitted variants only, see
[Delivery.md](Delivery.md).

## Tested combinations

| With | Version or commit | Checked by |
| --- | --- | --- |
| Swift-Styles DocumentMedia | 0.1.0 (`0943f07`), Swift-Color 0.2.0 | `Clients/DocumentMediaClient` |
| Another package with a `CZlib` target | fixture in `Clients/ZlibNeighbor` | the same client |
| Swift-ZIP before its own rename | `2a82ad0` | `Scripts/check-archive-host.sh` |
| Swift-ZIP ZIPDeflate | 0.1.0 | `Scripts/check-archive-host.sh` |
| Swift-DocumentKit ProjectArchive, which requires Swift-ZIP 0.1.x | 0.1.0 (`a09ae27`) with Swift-ZIP 0.1.0 | `Scripts/check-archive-host.sh` |

## Before the next tag

No dependency is open: the products depend on nothing, and the clients and checks use released
versions of Swift-Styles, Swift-ZIP and Swift-DocumentKit. Tagging is the maintainer's
decision, and it approves no artwork.
