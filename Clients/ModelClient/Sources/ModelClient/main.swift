// SPDX-License-Identifier: Apache-2.0
// Searches the bundled catalogue and keeps a choice across a theme change, without any media.
//
//   swift run ModelClient [query]
import Foundation
import StickerCatalog

let catalog: StickerCatalogModel
do { catalog = try StickerCatalogModel.bundled() } catch {
    print("catalogue failed: \(error)")
    exit(1)
}
let query = CommandLine.arguments.dropFirst().joined(separator: " ")
let term = query.isEmpty ? "meeting" : query
print(
    "Catalogue \(catalog.catalogID) r\(catalog.revision): \(catalog.motifs.count) motifs, \(catalog.variants.count) variants"
)
print("Search \"\(term)\":")
let hits = catalog.search(term)
for hit in hits.prefix(12) {
    let offered = hit.usableVariants.isEmpty ? "-" : hit.usableVariants.map(\.description).joined(separator: ", ")
    print("  \(hit.motif.id)  \(hit.motif.label)  [\(hit.availability.rawValue)]  usable: \(offered)")
}

var failures: [String] = []
if hits.contains(where: { !$0.usableVariants.isEmpty }) { failures.append("an unreviewed variant was offered") }
if !catalog.search("", onlyUsable: true).isEmpty { failures.append("onlyUsable returned test data") }

var picker = StickerPicker(catalog: catalog, surface: .light)
picker.choose(StickerSelector(motif: "meetings.team-sync"))
let stored = picker.selection
picker.apply(surface: .dark)
if picker.selection != stored { failures.append("theme change altered the choice") }
switch picker.resolution {
case .failure(.notAdmitted(let asset, let gates))?:
    print("Choice \(stored!) is kept; \(asset) is not admitted: \(gates.joined(separator: ", "))")
default:
    failures.append("test data resolved in production")
}

if failures.isEmpty {
    print("OK: no media linked, no unreviewed variant offered, choice kept across themes.")
} else {
    print("FAILED: \(failures.joined(separator: "; "))")
    exit(1)
}
