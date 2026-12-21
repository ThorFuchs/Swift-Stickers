# Artwork review

`StickerReview` decodes each PNG and measures three checks. Numbers can fail a variant or send it
to a person. Only alpha can pass on numbers alone. Print needs a printed proof, and small-size
legibility needs a reviewer, so those stop at `needsReview` at best.

| Check | Measured | Fails when |
| --- | --- | --- |
| Alpha | Alpha bounds, clear margin, corner alpha, share of interior body pixels (alpha ≥ 128, at least 2 px inside the silhouette) that are fully opaque | Margin below 4 % of the edge, opaque corners, or under 95 % of the interior body opaque |
| Print | Embedded colour profile, source artwork width at 300 dpi | Profile not sRGB, under 25 mm at 300 dpi, or a translucent body |
| Small size | Area-weighted downsampling to 24, 32 and 48 px, composited on light `#FAF8F3`, dark `#1C1E22` and print `#FFFFFF`; share of covered pixels with at least 3:1 contrast | Under 25 % at 24 px on any surface |

## P01 Executive Meetings, measured 21 December 2026

Measured locally with `sticker-review check --testing` on the nine files at Swift-Graphics-Design
`f37d137` (the plan and P01 blobs are identical to `15d27cc`, the revision Temporal #24 cites). Values are in [Tools/p01-evidence.json](../Tools/p01-evidence.json) and in the catalogue.

| Motif | Opaque body | Source width → print | 24 px legible share light / dark / print | Small size |
| --- | ---: | ---: | ---: | --- |
| board-meeting | 1.0 % | 364 px → 30.8 mm | 68 / 49 / 69 % | needs review |
| conference | 1.1 % | 311 px → 26.3 mm | 50 / 52 / 51 % | needs review, lanyard on dark |
| offsite | 0.6 % | 398 px → 33.7 mm | 79 / 43 / 79 % | needs review |
| one-to-one | 1.4 % | 365 px → 30.9 mm | 87 / **10** / 87 % | **failed** on dark, chairs |
| presentation | 0.5 % | 310 px → 26.2 mm | 41 / 76 / 41 % | needs review |
| retrospective | 0.5 % | 364 px → 30.8 mm | 30 / 84 / 32 % | needs review, similar to workshop |
| stand-up | 1.3 % | 370 px → 31.3 mm | 48 / 53 / 49 % | needs review |
| team-sync | 0.6 % | 313 px → 26.5 mm | 35 / 78 / 38 % | needs review |
| workshop | 1.4 % | 321 px → 27.2 mm | 29 / 75 / 31 % | needs review, similar to retrospective |

Findings:

- **Alpha fails for all nine revision 1 files.** Every file keeps a clear 43 px margin with
  transparent corners, but the body sits at alpha 253 instead of 255: almost every interior pixel
  is slightly translucent. Revision 2 fixes this (below).
- **Print fails for all nine revision 1 files** for the same reason: a translucent body tints with
  the paper and needs flattening. All embed an RGB "sRGB built-in" profile. The 512 px files come from source
  regions of 310 to 398 px, which reach 26 to 34 mm at 300 dpi; individual 1024 px masters remain
  open.
- **Small size.** The chairs in one-to-one fail on the dark surface (10 %). The lanyard in
  conference passes the whole-image measure but is flagged on dark from the P01 review notes and
  needs a reviewer. Workshop and retrospective look alike at 24 px. Light ivory artwork is weakest
  on light paper (29 to 41 %) but above the threshold.

Rights, notice, labels and the artwork decision are pending for all nine. They stay test data.

## Revision 2: opaque body

`sticker-review repair-alpha` derives revision 2 of each P01 variant from revision 1:

- Interior body pixels (alpha ≥ 128, at least 2 px inside the silhouette) and any pixel within 3 of
  the body's plateau alpha (253) become 255.
- Every other visible pixel, the antialiased rim, is scaled by 255 / 253, so the silhouette keeps
  its shape. Fully transparent pixels stay transparent.
- Colour channels and the embedded "sRGB built-in" profile are unchanged; size stays 512 × 512.

Measured result: alpha **passed** for all nine (100 % of the interior body opaque, 43 px margin),
print moves from failed to **needs review** (a printed proof is still required), and small-size
contrast is unchanged (one-to-one still fails on dark). The repair does not touch the chair or
lanyard contrast; that needs new artwork.

The revision 2 records are in [Tools/p01-r2.json](../Tools/p01-r2.json) with provenance back to the
revision 1 file and digest. The files themselves are not in this repository; rerun
`repair-alpha` on the design-source files to reproduce them. The PNG bytes depend on the zlib
version, so compare decoded pixels if a digest differs.


## P01 admission table

A variant is admitted only when every column reads *approved* or *passed*. The production provider
therefore stays empty. Test hosts reach these variants only with `StickerAdmission.testing`.

Revision 1 (design source):

| Asset | Status | Rights and notice | Label | Artwork decision | Alpha | Print | Small size |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `meetings.one-to-one@business-studio@1` | test data | pending | pending | pending | failed | failed | failed (chairs, dark) |
| `meetings.team-sync@business-studio@1` | test data | pending | pending | pending | failed | failed | needs review |
| `meetings.workshop@business-studio@1` | test data | pending | pending | pending | failed | failed | needs review |
| `meetings.board-meeting@business-studio@1` | test data | pending | pending | pending | failed | failed | needs review |
| `meetings.stand-up@business-studio@1` | test data | pending | pending | pending | failed | failed | needs review |
| `meetings.presentation@business-studio@1` | test data | pending | pending | pending | failed | failed | needs review |
| `meetings.conference@business-studio@1` | test data | pending | pending | pending | failed | failed | needs review (lanyard, dark) |
| `meetings.offsite@business-studio@1` | test data | pending | pending | pending | failed | failed | needs review |
| `meetings.retrospective@business-studio@1` | test data | pending | pending | pending | failed | failed | needs review |

Revision 2 (opaque body): status test data, rights, label and decision pending for all nine; alpha
passed; print needs review; small size as revision 1 (one-to-one failed on dark, conference lanyard
flagged, the rest need review). With no revision given, the testing policy resolves revision 2.

Next steps in the design source: take over the opaque bodies, individual 1024 px masters,
a printed proof, a stronger chair and lanyard on dark, and the rights and notice review. Then
update the variant records here, raise the asset revision if the bytes change, and ship an
optional `p01-executive-meetings` pack.
