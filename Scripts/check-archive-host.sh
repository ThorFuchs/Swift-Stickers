#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Builds and runs a fresh host outside this checkout that links StickerCatalog, ZIPDeflate (Swift-ZIP)
# and, when a Swift-DocumentKit commit is given, ProjectArchive. Both packages are used as published,
# so Swift-DocumentKit's own Swift-ZIP requirement has to accept the given Swift-ZIP.
# Usage: Scripts/check-archive-host.sh <Swift-ZIP version or commit> [<Swift-DocumentKit commit>]
set -eu
zip=${1:?Swift-ZIP version or commit}
kit=${2:-}
stickers=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/Sources/Host"
# SwiftPM names a path dependency after its folder, whatever the checkout is called.
ln -s "$stickers" "$work/Swift-Stickers"
case $zip in
    *.*.*) zip_requirement="exact: \"$zip\"" ;;
    *) zip_requirement="revision: \"$zip\"" ;;
esac
kit_package=""
kit_product=""
if [ -n "$kit" ]; then
    kit_package=".package(url: \"https://github.com/ThorFuchs/Swift-DocumentKit.git\", revision: \"$kit\"),"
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
        .package(url: "https://github.com/ThorFuchs/Swift-ZIP.git", $zip_requirement),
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
