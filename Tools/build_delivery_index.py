#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Maintain the delivery index, and lay out the files it names for a file server.

The index (`resource-index/1`, the format of Swift-Styles' ResourceDelivery) lists each released
sticker pack as one unit a host can fetch on its own: `sticker-pack.json`, the PNGs and the notices
with path, size and SHA-256. It names no server; a file's address is
`<base>/files/<sha256>/<file name>`. This repository holds no artwork, so the pack folders, written
by `sticker-review pack`, are passed in. Only variants the catalogue records as admitted may be listed.

    python3 Tools/build_delivery_index.py add <pack folder> [--title <text>]
    python3 Tools/build_delivery_index.py verify
    python3 Tools/build_delivery_index.py export <directory> <pack folder> ...
    python3 Tools/build_delivery_index.py review <directory> <pack folder> ...

`export` copies the unchanged files of listed packs and uploads nothing. `review` writes an index
and the files of packs with test data into a folder for a local test, never for a public server.
`--catalog` and `--index` replace the bundled files, for example in Scripts/check-delivery.sh.
"""
import argparse
import hashlib
import json
import pathlib
import shutil
import sys

RESOURCES = pathlib.Path(__file__).resolve().parents[1] / "Sources/StickerCatalog/Resources"
FORMAT = "resource-index/1"
MANIFEST = "sticker-pack.json"


def stop(message):
    raise SystemExit(f"delivery index FAIL: {message}")


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def entry(folder, path, role):
    data = (folder / path).read_bytes()
    return {"path": path, "sha256": hashlib.sha256(data).hexdigest(), "bytes": len(data), "role": role}


def check(pack, variants, review=False):
    """Every image of a listed pack must be an admitted variant with exactly these bytes."""
    images = [f for f in pack["files"] if f["role"] == "image"]
    if not images or not any(f["role"] == "notice" for f in pack["files"]):
        stop(f"{pack['id']} needs at least one image and one licence or notice file")
    for file in images:
        variant = variants.get(file["sha256"])
        if variant is None or variant["file"]["byteCount"] != file["bytes"]:
            stop(f"{pack['id']}: {file['path']} is no variant of the catalogue")
        if review:
            continue
        if variant["status"] != "admitted" or variant["rights"].get("license") != pack["license"]:
            stop(f"{pack['id']}: {variant['asset']} is {variant['status']}, licence {variant['rights'].get('license')}")


def describe(folder, catalog, variants, title=None, review=False):
    manifest = read(folder / MANIFEST)
    name = manifest["pack"]
    if manifest["catalogID"] != catalog["catalogID"] or manifest["catalogRevision"] > catalog["revision"]:
        stop(f"{name} was made for {manifest['catalogID']}@{manifest['catalogRevision']}")
    images = [e["path"] for e in manifest["entries"]]
    found = sorted(p.relative_to(folder).as_posix() for p in folder.rglob("*") if p.is_file())
    notices = [p for p in found if "/" not in p and p.upper().startswith(("LICENSE", "NOTICE"))]
    if wrong := set(found) ^ {MANIFEST, *images, *notices}:
        stop(f"{name}: missing or unlisted files {sorted(wrong)}")
    files = [entry(folder, MANIFEST, "manifest")]
    files += [entry(folder, p, "image") for p in images] + [entry(folder, p, "notice") for p in notices]
    for listed, file in zip(manifest["entries"], files[1:]):
        variant = variants.get(file["sha256"])
        if listed["sha256"] != file["sha256"] or variant is None or variant["asset"] != listed["asset"]:
            stop(f"{name}: {file['path']} is not the catalogue's {listed['asset']}")
    used = [variants[f["sha256"]] for f in files if f["role"] == "image"]
    licenses = {v["rights"].get("license") or "unreviewed" for v in used}
    if len(licenses) != 1:
        stop(f"{name} mixes the licences {sorted(licenses)}; split it")
    themes = {m["pack"] for m in catalog["motifs"]} & {v["asset"].split(".")[0] for v in used}
    labels = [p["label"] for p in catalog["packs"] if p["id"] in themes]
    pack = {
        "id": name, "title": title or ", ".join(labels) or name,
        "group": used[0]["asset"].split("@")[1], "version": manifest["revision"],
        "license": licenses.pop(), "files": files,
    }
    check(pack, variants, review)
    return pack


def text(packs):
    value = {"format": FORMAT, "provider": "swift-stickers", "packs": sorted(packs, key=lambda p: p["id"])}
    return json.dumps(value, indent=1, ensure_ascii=False) + "\n"


def lay_out(target, folder, pack):
    for file in pack["files"]:
        out = target / "files" / file["sha256"] / file["path"].rsplit("/", 1)[-1]
        out.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(folder / file["path"], out)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--catalog", type=pathlib.Path, default=RESOURCES / "catalog.json")
    parser.add_argument("--index", type=pathlib.Path, default=RESOURCES / "delivery-index.json")
    commands = parser.add_subparsers(dest="command", required=True)
    add = commands.add_parser("add")
    add.add_argument("pack", type=pathlib.Path)
    add.add_argument("--title")
    commands.add_parser("verify")
    for name in ("export", "review"):
        command = commands.add_parser(name)
        command.add_argument("directory", type=pathlib.Path)
        command.add_argument("packs", type=pathlib.Path, nargs="+")
    args = parser.parse_args()

    catalog = read(args.catalog)
    variants = {v["file"]["sha256"]: v for v in catalog["variants"]}
    listed = [] if args.command == "review" or not args.index.is_file() else read(args.index)["packs"]

    if args.command == "add":
        pack = describe(args.pack, catalog, variants, args.title)
        kept = {f["sha256"] for f in pack["files"]}
        for old in (p for p in listed if p["id"] == pack["id"]):
            # Documents store the digest, so a released picture stays unless its admission was withdrawn.
            for file in old["files"]:
                admitted = variants.get(file["sha256"], {}).get("status") == "admitted"
                if file["role"] == "image" and admitted and file["sha256"] not in kept:
                    stop(f"{pack['id']} drops the released {file['path']}")
        listed = [p for p in listed if p["id"] != pack["id"]] + [pack]
        args.index.write_text(text(listed), encoding="utf-8")
    elif args.command == "verify":
        if not args.index.is_file() or args.index.read_text(encoding="utf-8") != text(listed):
            stop("missing, or not as add writes it")
    elif args.command == "export":
        for folder in args.packs:
            known = next((p for p in listed if p["id"] == read(folder / MANIFEST)["pack"]), None)
            if known is None or describe(folder, catalog, variants, known["title"]) != known:
                stop(f"{folder} is not the listed pack; run add first")
            lay_out(args.directory, folder, known)
    else:
        for folder in args.packs:
            listed.append(describe(folder, catalog, variants, review=True))
            lay_out(args.directory, folder, listed[-1])
        (args.directory / "review-index.json").write_text(text(listed), encoding="utf-8")

    if args.command != "review":
        for pack in listed:
            check(pack, variants)
    files = [f for p in listed for f in p["files"]]
    print(f"delivery index {args.command} PASS: {len(listed)} packs, {len(files)} files, "
          f"{sum(f['bytes'] for f in files)} bytes")


if __name__ == "__main__":
    sys.exit(main())
