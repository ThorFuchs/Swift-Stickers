#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Builds and runs a fresh host outside this checkout that links StickerCatalog, ZIPDeflate (Swift-ZIP)
# and, when a Swift-DocumentKit commit is given, ProjectArchive. One graph holds one Swift-ZIP
# revision, so if Swift-DocumentKit pins another one, a disposable copy of it is pointed at the given
# commit and the output says so. That shows the sources fit, not that Swift-DocumentKit ships it.
# Usage: Scripts/check-archive-host.sh <Swift-ZIP commit> [<Swift-DocumentKit commit>]
set -eu
zip=${1:?Swift-ZIP commit}
kit=${2:-}
stickers=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/Sources/Host"
# SwiftPM names a path dependency after its folder, whatever the checkout is called.
ln -s "$stickers" "$work/Swift-Stickers"
kit_package=""
kit_product=""
if [ -n "$kit" ]; then
    git init -q "$work/Swift-DocumentKit"
    git -C "$work/Swift-DocumentKit" fetch -q --depth 1 https://github.com/ThorFuchs/Swift-DocumentKit.git "$kit"
    git -C "$work/Swift-DocumentKit" checkout -q FETCH_HEAD
    if ! grep -q "$zip" "$work/Swift-DocumentKit/Package.swift"; then
        sed -E "s/revision: \"[0-9a-f]{40}\"/revision: \"$zip\"/" "$work/Swift-DocumentKit/Package.swift" \
            > "$work/manifest"
        mv "$work/manifest" "$work/Swift-DocumentKit/Package.swift"
        rm -f "$work/Swift-DocumentKit/Package.resolved"
        grep -q "$zip" "$work/Swift-DocumentKit/Package.swift" || { echo "no Swift-ZIP commit to replace" >&2; exit 1; }
        echo "Swift-DocumentKit pins another Swift-ZIP commit: using a copy that points at $zip"
    fi
    kit_package='.package(path: "Swift-DocumentKit"),'
    kit_product='.product(name: "ProjectArchive", package: "Swift-DocumentKit"),'
fi
cat > "$work/Package.swift" <<EOF
// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "ArchiveHost",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(path: "Swift-Stickers"),
        .package(url: "https://github.com/ThorFuchs/Swift-ZIP.git", revision: "$zip"),
        $kit_package
    ],
    targets: [
        .executableTarget(
            name: "Host",
            dependencies: [
                .product(name: "StickerCatalog", package: "Swift-Stickers"),
                .product(name: "ZIPDeflate", package: "Swift-ZIP"),
                $kit_product
            ])
    ])
EOF
cat > "$work/Sources/Host/main.swift" <<'EOF'
import Foundation
import StickerCatalog
import ZIPDeflate
#if canImport(ProjectArchive)
import ProjectArchive
#endif

// A document's sticker selection goes through a compressed archive and comes back unchanged.
let catalog = try StickerCatalogModel.bundled()
let selector = StickerSelector(motif: "meetings.team-sync", collection: "business-studio", revision: 1)
let saved = try JSONEncoder().encode(selector)
let archive = try ZipArchive.write([.file("project/sticker.json", saved)])
let entries = try ZipArchive.read(archive)
precondition(entries.first { $0.path == "project/sticker.json" }?.data == saved)
#if canImport(ProjectArchive)
let contents = try ProjectArchive.contents(of: archive)
let stored = contents.entries.first { !$0.isDirectory }?.data ?? Data()
let reopened = try JSONDecoder().decode(StickerSelector.self, from: stored)
precondition(reopened == selector)
print("OK: StickerCatalog, ZIPDeflate and ProjectArchive in one host, \(catalog.motifs.count) motifs.")
#else
print("OK: StickerCatalog and ZIPDeflate in one host, \(catalog.motifs.count) motifs.")
#endif
EOF
echo "Swift-ZIP $zip${kit:+, Swift-DocumentKit $kit}"
swift run --package-path "$work" Host
