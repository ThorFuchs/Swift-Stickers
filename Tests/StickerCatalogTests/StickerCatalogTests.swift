// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing

@testable import StickerCatalog

@Suite struct BundledCatalogTests {
    let catalog: StickerCatalogModel

    init() throws { catalog = try StickerCatalogModel.bundled() }

    @Test func keepsThePlanAndTheP01Identities() throws {
        #expect(catalog.motifs.count == 360)
        #expect(catalog.packs.count == 30)
        #expect(
            catalog.collections.map(\.id.rawValue) == ["business-studio", "editorial", "illustrated", "playful-3d"])
        let expected = [
            "meetings.board-meeting", "meetings.conference", "meetings.offsite", "meetings.one-to-one",
            "meetings.presentation", "meetings.retrospective", "meetings.stand-up", "meetings.team-sync",
            "meetings.workshop",
        ]
        let revisionOne = expected.map { "\($0)@business-studio@1" }
        let revisionTwo = expected.map { "\($0)@business-studio@2" }
        #expect(catalog.variants.filter { $0.asset.revision == 1 }.map(\.asset.description).sorted() == revisionOne)
        #expect(catalog.variants.filter { $0.asset.revision == 2 }.map(\.asset.description).sorted() == revisionTwo)
        #expect(catalog.variants.count == 18)
        let teamSync = try #require(catalog.variant(StickerAssetID("meetings.team-sync@business-studio@1")!))
        #expect(teamSync.file.sha256 == "0c435f9d84847746248ae93fe55bb1297de15a5ee4b4a9b9fdccdf82b7d0c86f")
        #expect(teamSync.file.byteCount == 186_685)
        #expect(teamSync.label.text == "Team sync")
        #expect(teamSync.provenance.tool == "ChatGPT ImageGen")
        #expect(teamSync.provenance.manifest.commit == "f37d13760d7980f4716add0dc89656b4e5244676")
        #expect(catalog.sources.allSatisfy { $0.gitBlob?.count == 40 })
    }

    /// Motif, pack and collection IDs are stored in documents. This list may grow, but an ID never
    /// disappears or moves to another pack.
    @Test func thePlanKeepsEveryMotifInItsPack() {
        #expect(Set(catalog.motifs.map(\.id)).count == 360)
        #expect(catalog.packs.allSatisfy { $0.motifs.count == 12 })
        #expect(catalog.packs.flatMap(\.motifs).sorted() == catalog.motifs.map(\.id).sorted())
        #expect(catalog.domains.flatMap(\.packs).sorted() == catalog.packs.map(\.id).sorted())
        let known = Set(catalog.collections.map(\.id))
        #expect(catalog.motifs.allSatisfy { known.contains($0.defaultCollection) })
        #expect(Set(catalog.variants.map(\.asset.motif)).count == 9)
    }

    @Test func everyP01VariantIsTestDataAndNeverUsable() {
        for variant in catalog.variants {
            #expect(variant.status == .testData)
            #expect(!variant.isUsable)
            #expect(variant.rights.license == nil)
            #expect(variant.rights.review == .pending)
            #expect(variant.label.review == .pending)
            #expect(variant.review.decision == .pending)
        }
    }

    @Test func revisionTwoHasAnOpaqueBodyAndTracesRevisionOne() throws {
        for original in catalog.variants where original.asset.revision == 1 {
            let next = StickerAssetID(motif: original.asset.motif, collection: original.asset.collection, revision: 2)!
            let repaired = try #require(catalog.variant(next))
            #expect(original.review.alpha.result == .failed)
            #expect(original.review.print.result == .failed)
            #expect(repaired.review.alpha.result == .passed)
            #expect(repaired.review.print.result == .needsReview)
            #expect(repaired.status == .testData && !repaired.isUsable)
            #expect(repaired.provenance.derivedFrom == original.file.path)
            #expect(repaired.provenance.derivedFromSHA256 == original.file.sha256)
            #expect(repaired.provenance.tool.hasPrefix("sticker-review repair-alpha"))
            #expect(repaired.label == original.label && repaired.rights == original.rights)
            #expect(repaired.file.sha256 != original.file.sha256)
            #expect(repaired.review.lowContrastBackgrounds == original.review.lowContrastBackgrounds)
        }
    }

    @Test func chairsAndLanyardAreFlaggedOnDark() throws {
        let oneToOne = try #require(catalog.variant(StickerAssetID("meetings.one-to-one@business-studio@1")!))
        let conference = try #require(catalog.variant(StickerAssetID("meetings.conference@business-studio@1")!))
        #expect(oneToOne.review.smallSize.result == .failed)
        #expect(oneToOne.review.lowContrastBackgrounds == ["dark"])
        #expect(oneToOne.review.smallSize.note.contains("chairs"))
        #expect(conference.review.lowContrastBackgrounds == ["dark"])
        #expect(conference.review.smallSize.note.contains("lanyard"))
    }

    @Test func searchNeverOffersUnreviewedVariants() throws {
        let hits = catalog.search("meeting")
        #expect(!hits.isEmpty)
        #expect(hits.allSatisfy { $0.usableVariants.isEmpty })
        let teamSync = try #require(catalog.search("team sync").first)
        #expect(teamSync.motif.id.rawValue == "meetings.team-sync")
        #expect(teamSync.availability == .inReview)
        #expect(teamSync.variantsInReview == 2)
        let panel = try #require(catalog.search("meetings.panel").first)
        #expect(panel.availability == .planned)
        #expect(catalog.search("", onlyUsable: true).isEmpty)
    }

    @Test func searchFoldsCaseDiacriticsAndHyphens() {
        #expect(catalog.search("Téam-Sync").first?.motif.id.rawValue == "meetings.team-sync")
        #expect(catalog.search("ONE TO ONE").first?.motif.id.rawValue == "meetings.one-to-one")
        #expect(catalog.search("zzzz-nothing").isEmpty)
    }

    @Test func productionRefusesTestDataButTestingAdmitsIt() throws {
        let selector = StickerSelector(motif: "meetings.team-sync", collection: "business-studio", revision: 1)
        guard case .failure(.notAdmitted(let asset, let gates)) = catalog.resolve(selector) else {
            Issue.record("expected notAdmitted")
            return
        }
        #expect(asset.description == "meetings.team-sync@business-studio@1")
        #expect(gates.contains("status testData"))
        let match = try catalog.resolve(selector, admission: .testing).get()
        #expect(match.isTestData)
    }

    @Test func fillsCollectionAndRevisionFromTheSnapshot() throws {
        let short = StickerSelector(motif: "meetings.team-sync")
        let match = try catalog.resolve(short, admission: .testing).get()
        #expect(match.variant.asset.description == "meetings.team-sync@business-studio@2")
        let pinned = StickerSelector(motif: "meetings.team-sync", revision: 1)
        #expect(try catalog.resolve(pinned, admission: .testing).get().variant.asset.revision == 1)
    }

    @Test func distinguishesEveryRefusal() {
        func issue(_ selector: StickerSelector) -> StickerCatalogIssue? {
            if case .failure(let issue) = catalog.resolve(selector, admission: .testing) { return issue }
            return nil
        }
        guard case .invalidSelector? = issue(StickerSelector(motif: "Team Sync")) else {
            Issue.record("malformed motif")
            return
        }
        guard case .invalidSelector? = issue(StickerSelector(motif: "meetings.team-sync", revision: 0)) else {
            Issue.record("revision 0")
            return
        }
        #expect(issue(StickerSelector(motif: "meetings.nope")) == .unknownMotif("meetings.nope"))
        #expect(issue(StickerSelector(motif: "meetings.team-sync", collection: "neon")) == .unknownCollection("neon"))
        let teamSync = StickerMotifID(rawValue: "meetings.team-sync")!
        let editorial = StickerCollectionID(rawValue: "editorial")!
        let business = StickerCollectionID(rawValue: "business-studio")!
        #expect(
            issue(StickerSelector(motif: "meetings.team-sync", collection: "editorial"))
                == .noArtwork(teamSync, editorial))
        #expect(
            issue(StickerSelector(motif: "meetings.team-sync", revision: 3)) == .unknownRevision(teamSync, business, 3)
        )
    }
}

@Suite struct SelectorTests {
    @Test func roundTripsWithoutAddingKeys() throws {
        let short = try JSONDecoder().decode(
            StickerSelector.self, from: Data(#"{"motif":"celebrations.birthday"}"#.utf8))
        #expect(short.collection == nil && short.revision == nil)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(String(decoding: try encoder.encode(short), as: UTF8.self) == #"{"motif":"celebrations.birthday"}"#)
    }

    @Test func rejectsUnknownKeys() {
        let json = Data(#"{"motif":"meetings.team-sync","emoji":"📅"}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(StickerSelector.self, from: json) }
    }

    @Test func parsesAssetIdentities() {
        #expect(StickerAssetID("meetings.team-sync@business-studio@1") != nil)
        #expect(StickerAssetID("meetings.team-sync@business-studio@01") == nil)
        #expect(StickerAssetID("meetings.team-sync@business-studio@0") == nil)
        #expect(StickerAssetID("meetings.team-sync@business-studio") == nil)
        #expect(StickerMotifID(rawValue: "meetings.team--sync") == nil)
        #expect(StickerMotifID(rawValue: "meetings.team-sync-") == nil)
        #expect(StickerMotifID(rawValue: "a.b.c") == nil)
    }
}

@Suite struct ValidationTests {
    @Test func refusesAdmittedVariantsWithOpenGates() throws {
        var catalog = try StickerCatalogModel.bundled()
        catalog.variants[0].status = .admitted
        #expect(throws: StickerCatalogModel.Failure.self) { try catalog.validate() }
    }

    @Test func refusesDuplicatesAndUnsafePaths() throws {
        var duplicate = try StickerCatalogModel.bundled()
        duplicate.motifs.append(duplicate.motifs[0])
        #expect(throws: StickerCatalogModel.Failure.self) { try duplicate.validate() }
        var unsafe = try StickerCatalogModel.bundled()
        unsafe.variants[0].file.path = "../outside.png"
        #expect(throws: StickerCatalogModel.Failure.self) { try unsafe.validate() }
        var digest = try StickerCatalogModel.bundled()
        digest.variants[0].file.sha256 = "ABC"
        #expect(throws: StickerCatalogModel.Failure.self) { try digest.validate() }
    }

    @Test func refusesAnotherFormat() throws {
        var catalog = try StickerCatalogModel.bundled()
        catalog.format = "swift-stickers.catalog/2"
        let data = try JSONEncoder().encode(catalog)
        #expect(throws: StickerCatalogModel.Failure.invalidFormat("swift-stickers.catalog/2")) {
            try StickerCatalogModel.load(data)
        }
    }
}

@Suite struct PickerTests {
    @Test func surfaceChangeKeepsTheChoice() throws {
        var picker = StickerPicker(catalog: try StickerCatalogModel.bundled(), admission: .testing)
        picker.query = "one to one"
        let hit = try #require(picker.hits.first)
        picker.choose(StickerSelector(motif: hit.motif.id.rawValue))
        let stored = picker.selection
        #expect(picker.contrastWarning == nil)
        picker.apply(surface: .dark)
        #expect(picker.selection == stored)
        #expect(picker.selection == StickerSelector(motif: "meetings.one-to-one"))
        #expect(picker.contrastWarning?.contains("dark") == true)
        picker.apply(surface: .light)
        #expect(picker.selection == stored)
    }

    @Test func productionPickerResolvesNothingFromP01() throws {
        var picker = StickerPicker(catalog: try StickerCatalogModel.bundled())
        picker.choose(StickerSelector(motif: "meetings.team-sync"))
        guard case .failure(.notAdmitted)? = picker.resolution else {
            Issue.record("expected notAdmitted")
            return
        }
        #expect(picker.contrastWarning == nil)
    }
}
