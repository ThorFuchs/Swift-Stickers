#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Builds Sources/StickerCatalog/Resources/catalog.json from the recorded design source.

Reads the GD-R4 motif plan (Design/Stickers/R1/catalog.json) and the P01 manifest
(Design/Stickers/Production/R1/P01/manifest.json) from Tools/DesignSource, unchanged copies from
Swift-Graphics-Design at the pinned commit. Copies identities, labels, search terms and per-variant
records. No image is copied. Every P01 variant stays test data.

    python3 Tools/import_catalog.py --evidence Tools/p01-evidence.json --extra Tools/p01-r2.json
"""
import argparse
import hashlib
import json
import pathlib
import sys

REPOSITORY = "ThorFuchs/Swift-Graphics-Design"
COMMIT = "f37d13760d7980f4716add0dc89656b4e5244676"
SOURCE = pathlib.Path(__file__).resolve().parent / "DesignSource"
PLAN = "Design/Stickers/R1/catalog.json"
P01 = "Design/Stickers/Production/R1/P01/manifest.json"
P01_DIR = "Design/Stickers/Production/R1/P01/"
# The Git blob IDs of both files at COMMIT.
BLOBS = {
    PLAN: "e929a9b4a18ad3e9dcfd3ecdd3d87728a6ed0ccb",
    P01: "a9b73de9b13584e3875ff634fdede8d8af6c731e",
}

# Known small-size weak spots from the P01 README. A reviewer must look at these parts.
# The P01 README records that chairs and lanyard lose contrast on the dark surface at 24 px.
KNOWN_LOW_CONTRAST = {"meetings.one-to-one": ["dark"], "meetings.conference": ["dark"]}
FOCUS = {
    "meetings.one-to-one": "Review the chairs at 24 px on the dark surface.",
    "meetings.conference": "Review the lanyard at 24 px on the dark surface.",
    "meetings.workshop": "Workshop and retrospective boards look alike at 24 px.",
    "meetings.retrospective": "Workshop and retrospective boards look alike at 24 px.",
}


def recorded(path):
    """The file as it is at COMMIT; its Git blob ID proves it."""
    data = (SOURCE / path).read_bytes()
    blob = hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()
    if blob != BLOBS[path]:
        sys.exit(f"{SOURCE / path} is not the file of {REPOSITORY} at {COMMIT[:7]}")
    return json.loads(data)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--evidence", type=pathlib.Path)
    parser.add_argument("--extra", type=pathlib.Path, action="append", default=[],
                        help="variant records written by `sticker-review repair-alpha`, appended as test data")
    parser.add_argument(
        "--output", type=pathlib.Path,
        default=pathlib.Path(__file__).resolve().parent.parent / "Sources/StickerCatalog/Resources/catalog.json",
    )
    args = parser.parse_args()
    plan = recorded(PLAN)
    p01 = recorded(P01)
    evidence = json.loads(args.evidence.read_text()) if args.evidence else {}

    def source(path):
        return {"repository": REPOSITORY, "commit": COMMIT, "file": path, "gitBlob": BLOBS[path]}

    if p01["catalog"]["catalogGitBlob"] != source(PLAN)["gitBlob"]:
        sys.exit("P01 manifest names another motif plan than the one at this commit")

    variants = []
    for asset in p01["assets"]:
        selector = asset["selector"]
        candidate = asset["packageCandidate"]
        asset_id = f'{selector["motif"]}@{selector["collection"]}@{selector["revision"]}'
        if asset_id != asset["assetID"]:
            sys.exit(f"asset ID {asset['assetID']} does not match its selector")
        measured = evidence.get(asset_id, {})

        def check(name):
            found = measured.get(name)
            return found if found else {"result": "pending", "note": "Not checked yet."}

        small = check("smallSize")
        if selector["motif"] in FOCUS:
            small = {"result": small["result"] if small["result"] == "failed" else "needsReview",
                     "note": (small["note"] + " " if small["result"] != "pending" else "") + FOCUS[selector["motif"]]}
        variants.append({
            "asset": asset_id,
            "status": "testData",
            "label": {"locale": asset["accessibilityLabel"]["locale"], "text": asset["accessibilityLabel"]["text"],
                      "review": "pending"},
            "rights": {"license": None,
                       "notice": f'Generated with {p01["generation"]["tool"]} on {p01["generation"]["date"]} '
                                 f'(brief revision {p01["generation"]["briefRevision"]}). Rights and notice review pending.',
                       "review": "pending"},
            "provenance": {
                "tool": p01["generation"]["tool"],
                "date": p01["generation"]["date"],
                "manifest": source(P01),
                "derivedFrom": P01_DIR + p01["generation"]["source"]["file"],
                "derivedFromSHA256": p01["generation"]["source"]["sha256"],
                "sourceArtworkPx": [asset["sourceArtworkWidth"], asset["sourceArtworkHeight"]],
            },
            "file": {
                "path": candidate["file"].removeprefix("assets/"),
                "mediaType": "image/png",
                "width": candidate["width"],
                "height": candidate["height"],
                "byteCount": candidate["byteCount"],
                "sha256": candidate["sha256"],
            },
            "review": {
                "decision": "pending",
                "alpha": check("alpha"),
                "print": check("print"),
                "smallSize": small,
                "lowContrastBackgrounds": sorted(set(measured.get("lowContrastBackgrounds", []))
                                                 | set(KNOWN_LOW_CONTRAST.get(selector["motif"], []))),
            },
        })

    for path in args.extra:
        for record in json.loads(path.read_text()):
            if record["status"] != "testData":
                sys.exit(f"{path}: extra records must be test data")
            measured = evidence.get(record["asset"], {})
            motif = record["asset"].split("@")[0]
            for name in ("alpha", "print", "smallSize"):
                if measured.get(name):
                    record["review"][name] = measured[name]
            if motif in FOCUS:
                small = record["review"]["smallSize"]
                record["review"]["smallSize"] = {
                    "result": small["result"] if small["result"] == "failed" else "needsReview",
                    "note": (small["note"] + " " if small["result"] != "pending" else "") + FOCUS[motif]}
            record["review"]["lowContrastBackgrounds"] = sorted(
                set(measured.get("lowContrastBackgrounds", [])) | set(KNOWN_LOW_CONTRAST.get(motif, [])))
            variants.append(record)

    catalog = {
        "format": "swift-stickers.catalog/1",
        "catalogID": "swift-stickers",
        "revision": 1,
        "description": "GD-R4 motif plan with the nine P01 Executive Meetings variants as test data, "
                       "revision 1 from the design source and revision 2 with an opaque body. No variant is admitted.",
        "sources": [source(PLAN), source(P01)],
        "collections": [{"id": c["id"], "label": c["label"], "description": c["description"]}
                        for c in plan["collections"]],
        "domains": [{"id": d["id"], "label": d["label"], "packs": d["packIDs"]} for d in plan["domains"]],
        "packs": [{"id": p["id"], "domain": p["domain"], "label": p["label"], "scope": p["scope"],
                   "defaultCollection": p["defaultCollection"], "motifs": p["motifIDs"]} for p in plan["packs"]],
        "motifs": [{"id": m["id"], "pack": m["primaryPack"], "label": m["label"], "visualBrief": m["visualBrief"],
                    "defaultCollection": m["defaultCollection"], "searchTerms": m["searchTerms"]}
                   for m in plan["motifs"]],
        "variants": variants,
    }
    args.output.write_text(json.dumps(catalog, indent=1, ensure_ascii=False) + "\n")
    print(f"{len(catalog['motifs'])} motifs, {len(variants)} variants → {args.output}")


if __name__ == "__main__":
    main()
