// SPDX-License-Identifier: Apache-2.0
// The four provider scenarios from the calendar pilot, with the same selector throughout:
// valid pack, missing pack, wrong digest and a pack that arrives later. Sample data only.
import Foundation
import StickerCatalog
import StickerMedia
import StickerSamples
import Testing

@Suite struct ProviderScenarioTests {
    let catalog: StickerCatalogModel
    let selector = StickerSamples.teamSync

    init() throws { catalog = try StickerSamples.catalog() }

    @Test func validPackResolvesVerifiedBytes() throws {
        let library = StickerLibrary(catalog: catalog, packs: [try StickerSamples.pack()])
        let resolution = library.resolve(selector)
        let asset = try #require(resolution.asset)
        #expect(resolution.selector == selector)
        #expect(asset.data == StickerSamples.teamSyncPNG())
        #expect(asset.usage.asset == StickerSamples.teamSyncAsset)
        #expect(asset.usage.sha256 == StickerDigest.sha256Hex(StickerSamples.teamSyncPNG()))
        #expect(asset.usage.pack == "samples")
        #expect(asset.usage.catalogRevision == 1)
        #expect(!asset.usage.isTestData)
        #expect(asset.png.width == StickerSamples.size)
    }

    @Test func missingPackIsKnownButUnavailable() {
        let library = StickerLibrary(catalog: catalog)
        #expect(library.resolve(selector).outcome == .failure(.packMissing(StickerSamples.teamSyncAsset)))
    }

    @Test func wrongDigestIsRefused() throws {
        var tampered = StickerSamples.teamSyncPNG()
        tampered[tampered.count - 20] ^= 0xFF
        let pack = try StickerSamples.pack(replacing: [StickerSamples.teamSyncAsset: tampered])
        let library = StickerLibrary(catalog: catalog, packs: [pack])
        guard
            case .failure(.digestMismatch(let asset, let packID, let expected, let actual)) = library.resolve(selector)
                .outcome
        else {
            Issue.record("expected digestMismatch")
            return
        }
        #expect(asset == StickerSamples.teamSyncAsset)
        #expect(packID == "samples")
        #expect(expected == StickerDigest.sha256Hex(StickerSamples.teamSyncPNG()))
        #expect(actual == StickerDigest.sha256Hex(tampered))
    }

    @Test func manifestThatLiesAboutItsBytesIsRefused() throws {
        let honest = try StickerSamples.pack()
        var files = honest.files
        let path = try #require(catalog.variant(StickerSamples.teamSyncAsset)).file.path
        files[path] = StickerSamples.oneToOnePNG()
        let library = StickerLibrary(
            catalog: catalog, packs: [InMemoryStickerPack(manifest: honest.manifest, files: files)])
        guard case .failure(.digestMismatch(_, _, _, let actual)) = library.resolve(selector).outcome else {
            Issue.record("expected digestMismatch")
            return
        }
        #expect(actual == StickerDigest.sha256Hex(StickerSamples.oneToOnePNG()))
    }

    @Test func laterPackResolvesWithoutStaleFailure() throws {
        var library = StickerLibrary(catalog: catalog)
        let before = library.resolve(selector)
        let keyBefore = library.cacheKey
        #expect(before.asset == nil)
        library.install(try StickerSamples.pack())
        #expect(library.cacheKey != keyBefore)
        let after = library.resolve(selector)
        #expect(after.selector == before.selector)
        #expect(after.asset?.data == StickerSamples.teamSyncPNG())
        library.install(try StickerSamples.pack(revision: "2"))
        #expect(library.packs.count == 1)
        #expect(library.resolve(selector).asset?.usage.packRevision == "2")
        library.remove(pack: "samples")
        #expect(library.resolve(selector).outcome == .failure(.packMissing(StickerSamples.teamSyncAsset)))
    }

    @Test func goodPackWinsOverABrokenOne() throws {
        var tampered = StickerSamples.teamSyncPNG()
        tampered[40] ^= 0x01
        let broken = try StickerSamples.pack(replacing: [StickerSamples.teamSyncAsset: tampered])
        let renamed = InMemoryStickerPack(
            manifest: StickerPackManifest(
                pack: "broken", revision: "1", catalogID: catalog.catalogID, catalogRevision: 1,
                entries: broken.manifest.entries
            ), files: broken.files
        )
        let library = StickerLibrary(catalog: catalog, packs: [renamed, try StickerSamples.pack()])
        #expect(library.resolve(selector).asset?.usage.pack == "samples")
    }

    @Test func themeChangeKeepsTheMotifAndItsBytes() throws {
        let library = StickerLibrary(catalog: catalog, packs: [try StickerSamples.pack()])
        var picker = StickerPicker(catalog: catalog, surface: .light)
        picker.choose(selector)
        let lightSelection = try #require(picker.selection)
        let light = try #require(library.resolve(lightSelection).asset)
        picker.apply(surface: .dark)
        let darkSelection = try #require(picker.selection)
        let dark = try #require(library.resolve(darkSelection).asset)
        #expect(picker.selection == selector)
        #expect(light.usage == dark.usage)
        #expect(light.data == dark.data)
    }

    @Test func unreviewedSampleOnlyResolvesForAnExplicitTestProvider() throws {
        let oneToOne = StickerSamples.oneToOneAsset.selector
        let production = StickerLibrary(catalog: catalog, packs: [try StickerSamples.pack()])
        guard case .failure(.catalog(.notAdmitted)) = production.resolve(oneToOne).outcome else {
            Issue.record("expected notAdmitted")
            return
        }
        let testing = StickerLibrary(catalog: catalog, admission: .testing, packs: [try StickerSamples.pack()])
        #expect(testing.resolve(oneToOne).asset?.usage.isTestData == true)
        #expect(production.cacheKey != testing.cacheKey)
    }

    @Test func bundledCatalogueRefusesSampleBytesForP01() throws {
        let bundled = try StickerCatalogModel.bundled()
        let library = StickerLibrary(catalog: bundled, admission: .testing, packs: [try StickerSamples.pack()])
        guard case .failure(.digestMismatch) = library.resolve(selector).outcome else {
            Issue.record("expected digestMismatch against the P01 digest")
            return
        }
        let production = StickerLibrary(catalog: bundled, packs: [try StickerSamples.pack()])
        guard case .failure(.catalog(.notAdmitted)) = production.resolve(selector).outcome else {
            Issue.record("expected notAdmitted")
            return
        }
    }

    @Test func budgetIsEnforcedBeforeDecoding() throws {
        let tight = StickerBudget(maximumFileBytes: 1_000)
        let library = StickerLibrary(catalog: catalog, budget: tight, packs: [try StickerSamples.pack()])
        guard case .failure(.rejectedBytes(_, _, .overBudget)) = library.resolve(selector).outcome else {
            Issue.record("expected overBudget")
            return
        }
        let decoded = StickerBudget(maximumDecodedBytes: 100)
        let small = StickerLibrary(catalog: catalog, budget: decoded, packs: [try StickerSamples.pack()])
        guard case .failure(.rejectedBytes(_, _, .overBudget)) = small.resolve(selector).outcome else {
            Issue.record("expected decoded overBudget")
            return
        }
    }
}

@Suite struct AdmissionTests {
    /// Installed files never stand in for a review: every P01 record is given matching bytes, and
    /// production still refuses all 18.
    @Test func productionRefusesEveryUnapprovedVariantWithItsFileInstalled() throws {
        var catalog = try StickerCatalogModel.bundled()
        let data = StickerSamples.teamSyncPNG()
        var files: [String: Data] = [:]
        var entries: [StickerPackEntry] = []
        for index in catalog.variants.indices {
            catalog.variants[index].file.sha256 = StickerDigest.sha256Hex(data)
            catalog.variants[index].file.byteCount = data.count
            catalog.variants[index].file.width = StickerSamples.size
            catalog.variants[index].file.height = StickerSamples.size
            let variant = catalog.variants[index]
            files[variant.file.path] = data
            entries.append(
                StickerPackEntry(
                    asset: variant.asset, path: variant.file.path, sha256: variant.file.sha256, byteCount: data.count))
        }
        let pack = InMemoryStickerPack(
            manifest: StickerPackManifest(
                pack: "p01", revision: "1", catalogID: catalog.catalogID, catalogRevision: catalog.revision,
                entries: entries), files: files)
        let production = StickerLibrary(catalog: catalog, packs: [pack])
        let testing = StickerLibrary(catalog: catalog, admission: .testing, packs: [pack])
        #expect(catalog.variants.count == 18)
        for variant in catalog.variants {
            guard case .failure(.catalog(.notAdmitted)) = production.resolve(variant.asset.selector).outcome else {
                Issue.record("\(variant.asset) resolved in production")
                continue
            }
            #expect(testing.resolve(variant.asset.selector).asset?.usage.isTestData == true)
        }
        let manifest = String(decoding: try production.mediaProviderManifest(pack: "p01"), as: UTF8.self)
        #expect(!manifest.contains("meetings."))
    }
}

@Suite struct OfflinePackTests {
    func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("stickers-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func readsAPackFromDisk() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try StickerSamples.writePack(to: directory)
        let pack = try OfflineStickerPack(directory: directory)
        #expect(pack.manifest.entries.count == 2)
        let library = StickerLibrary(catalog: try StickerSamples.catalog(), packs: [pack])
        #expect(library.resolve(StickerSamples.teamSync).asset?.data == StickerSamples.teamSyncPNG())
    }

    @Test func reportsAMissingFile() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try StickerSamples.writePack(to: directory)
        let catalog = try StickerSamples.catalog()
        let path = try #require(catalog.variant(StickerSamples.teamSyncAsset)).file.path
        try FileManager.default.removeItem(at: directory.appendingPathComponent(path))
        let library = StickerLibrary(catalog: catalog, packs: [try OfflineStickerPack(directory: directory)])
        #expect(
            library.resolve(StickerSamples.teamSync).outcome
                == .failure(.fileMissing(StickerSamples.teamSyncAsset, pack: "samples"))
        )
    }

    @Test func refusesUnsafeManifests() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let entry = StickerPackEntry(asset: StickerSamples.teamSyncAsset, path: "../x.png", sha256: "00", byteCount: 1)
        let manifest = StickerPackManifest(
            pack: "bad", revision: "1", catalogID: "x", catalogRevision: 1, entries: [entry])
        try JSONEncoder().encode(manifest).write(to: directory.appendingPathComponent(StickerPackManifest.fileName))
        #expect(throws: OfflineStickerPack.Failure.self) { try OfflineStickerPack(directory: directory) }
        #expect(throws: OfflineStickerPack.Failure.self) {
            try OfflineStickerPack(directory: directory.appendingPathComponent("none"))
        }
    }
}

@Suite struct PNGStructureTests {
    func canvas() -> Canvas {
        var canvas = Canvas(size: 16)
        canvas.rect(x: 4, y: 4, w: 8, h: 8, rgb: [10, 20, 30])
        return canvas
    }

    @Test func acceptsStaticRGBA() throws {
        let info = try StickerPNGStructure.inspect(PNGWriter.encode(canvas()))
        #expect(info.width == 16 && info.height == 16)
        #expect(info.colorProfile == "sRGB")
    }

    @Test func refusesAnimation() {
        let animated = PNGWriter.encode(canvas(), extraChunks: [("acTL", [0, 0, 0, 2, 0, 0, 0, 0])])
        #expect(throws: StickerByteIssue.animated) { try StickerPNGStructure.inspect(animated) }
    }

    @Test func refusesDamage() {
        var damaged = PNGWriter.encode(canvas())
        damaged[20] ^= 0xFF
        #expect(throws: StickerByteIssue.self) { try StickerPNGStructure.inspect(damaged) }
        let truncated = PNGWriter.encode(canvas()).prefix(60)
        #expect(throws: StickerByteIssue.self) { try StickerPNGStructure.inspect(Data(truncated)) }
        #expect(throws: StickerByteIssue.self) { try StickerPNGStructure.inspect(Data("GIF89a".utf8)) }
        var trailing = PNGWriter.encode(canvas())
        trailing.append(0)
        #expect(throws: StickerByteIssue.self) { try StickerPNGStructure.inspect(trailing) }
    }

    @Test func refusesNonRGBAAndGammaOverrides() {
        var gray = [UInt8](PNGWriter.encode(canvas()))
        // Rewrite IHDR colour type 6 → 0 and fix its CRC.
        gray[25] = 0
        let crc = StickerDigest.crc32(gray[12..<29])
        gray[29] = UInt8(crc >> 24)
        gray[30] = UInt8((crc >> 16) & 0xFF)
        gray[31] = UInt8((crc >> 8) & 0xFF)
        gray[32] = UInt8(crc & 0xFF)
        #expect(throws: StickerByteIssue.self) { try StickerPNGStructure.inspect(Data(gray)) }
    }

    @Test func digestMatchesKnownVectors() {
        #expect(StickerDigest.sha256Hex(Data()) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        #expect(
            StickerDigest.sha256Hex(Data("abc".utf8))
                == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
        #expect(StickerDigest.crc32(Array("123456789".utf8)) == 0xCBF4_3926)
    }
}

@Suite struct MediaProviderExportTests {
    @Test func listsOnlyResolvableVariants() throws {
        let catalog = try StickerSamples.catalog()
        let production = StickerLibrary(catalog: catalog, packs: [try StickerSamples.pack()])
        let data = try production.mediaProviderManifest(pack: "samples")
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["format"] as? String == "swift-styles.media-provider/1")
        #expect(json["provider"] as? String == "swift-stickers")
        let items = try #require(json["items"] as? [[String: Any]])
        #expect(items.map { $0["id"] as? String } == ["meetings.team-sync"])
        let variants = try #require(items.first?["variants"] as? [[String: Any]])
        #expect(variants.first?["name"] as? String == "business-studio@1")
        #expect(items.first?["license"] as? String == "Apache-2.0")

        let testing = StickerLibrary(catalog: catalog, admission: .testing, packs: [try StickerSamples.pack()])
        let all = try #require(
            try JSONSerialization.jsonObject(with: testing.mediaProviderManifest(pack: "samples")) as? [String: Any])
        #expect((all["items"] as? [[String: Any]])?.count == 2)
        // A reader takes a missing status for `admitted`, so test data must name its own.
        let statuses = try #require(all["items"] as? [[String: Any]]).map { $0["status"] as? String }
        #expect(statuses == ["testOnly", "admitted"])
        #expect(items.first?["status"] as? String == "admitted")
        #expect(json["catalogRevision"] as? String == "swift-stickers-samples@1")
        #expect(variants.first?["bytes"] as? Int == StickerSamples.teamSyncPNG().count)
        #expect(variants.first?["width"] as? Int == StickerSamples.size)
        #expect(throws: StickerExportFailure.unknownPack("none")) { try production.mediaProviderManifest(pack: "none") }
    }
}

/// The sample catalogue and pack with other bytes recorded and shipped for team sync.
func samples(withTeamSync data: Data) throws -> (StickerCatalogModel, InMemoryStickerPack) {
    var catalog = try StickerSamples.catalog()
    let index = try #require(catalog.variants.firstIndex { $0.asset == StickerSamples.teamSyncAsset })
    catalog.variants[index].file.sha256 = StickerDigest.sha256Hex(data)
    catalog.variants[index].file.byteCount = data.count
    let pack = try StickerSamples.pack(replacing: [StickerSamples.teamSyncAsset: data])
    return (catalog, pack)
}

@Suite struct DistinguishableOutcomeTests {
    @Test func everyCauseHasItsOwnOutcome() throws {
        let library = StickerLibrary(catalog: try StickerSamples.catalog(), packs: [try StickerSamples.pack()])
        func outcome(_ selector: StickerSelector) -> StickerUnavailable? {
            if case .failure(let reason) = library.resolve(selector).outcome { return reason }
            return nil
        }
        let teamSync = StickerMotifID(rawValue: "meetings.team-sync")!
        let business = StickerCollectionID(rawValue: "business-studio")!
        #expect(outcome(StickerSelector(motif: "meetings.nope")) == .catalog(.unknownMotif("meetings.nope")))
        #expect(
            outcome(StickerSelector(motif: "meetings.team-sync", collection: "neon"))
                == .catalog(.unknownCollection("neon"))
        )
        #expect(
            outcome(StickerSelector(motif: "meetings.team-sync", collection: "playful-3d"))
                == .catalog(.noArtwork(teamSync, StickerCollectionID(rawValue: "playful-3d")!))
        )
        #expect(
            outcome(StickerSelector(motif: "meetings.team-sync", revision: 3))
                == .catalog(.unknownRevision(teamSync, business, 3))
        )
        guard case .catalog(.invalidSelector)? = outcome(StickerSelector(motif: "Team sync")) else {
            Issue.record("expected invalidSelector")
            return
        }
    }

    @Test func invalidPNGIsRejectedBytes() throws {
        let (catalog, pack) = try samples(withTeamSync: Data("definitely not a PNG".utf8))
        let library = StickerLibrary(catalog: catalog, packs: [pack])
        guard case .failure(.rejectedBytes(_, _, .notPNG)) = library.resolve(StickerSamples.teamSync).outcome else {
            Issue.record("expected notPNG")
            return
        }
    }

    @Test func animatedPNGIsRejectedBytes() throws {
        var canvas = Canvas(size: StickerSamples.size)
        canvas.rect(x: 20, y: 20, w: 40, h: 40, rgb: [1, 2, 3])
        let animated = PNGWriter.encode(canvas, extraChunks: [("acTL", [0, 0, 0, 2, 0, 0, 0, 0])])
        let (catalog, pack) = try samples(withTeamSync: animated)
        let library = StickerLibrary(catalog: catalog, packs: [pack])
        #expect(
            library.resolve(StickerSamples.teamSync).outcome
                == .failure(.rejectedBytes(StickerSamples.teamSyncAsset, pack: "samples", .animated))
        )
    }

    @Test func wrongDimensionsAreRejectedBytes() throws {
        var canvas = Canvas(size: 64)
        canvas.rect(x: 10, y: 10, w: 40, h: 40, rgb: [1, 2, 3])
        let (catalog, pack) = try samples(withTeamSync: PNGWriter.encode(canvas))
        let library = StickerLibrary(catalog: catalog, packs: [pack])
        guard case .failure(.rejectedBytes(_, _, .dimensions)) = library.resolve(StickerSamples.teamSync).outcome else {
            Issue.record("expected dimensions")
            return
        }
    }
}

@Suite struct SaveAndReopenTests {
    @Test func savedSelectionReopensOfflineWithTheSameBytes() throws {
        let library = StickerLibrary(catalog: try StickerSamples.catalog(), packs: [try StickerSamples.pack()])
        let short = StickerSelector(motif: "meetings.team-sync")
        let record = try #require(library.resolve(short).asset).usage
        #expect(record.selector == short)
        #expect(record.asset == StickerSamples.teamSyncAsset)
        let saved = try JSONEncoder().encode(record)
        let reopened = try JSONDecoder().decode(StickerUsageRecord.self, from: saved)
        #expect(reopened == record)
        guard case .verified(let asset) = library.reopen(reopened).outcome else {
            Issue.record("expected verified")
            return
        }
        #expect(asset.data == StickerSamples.teamSyncPNG())
        #expect(asset.usage.selector == short)
    }

    @Test func testOnlyOneToOneRoundTripsUnderTheTestPolicy() throws {
        let testing = StickerLibrary(
            catalog: try StickerSamples.catalog(), admission: .testing, packs: [try StickerSamples.pack()]
        )
        let selector = StickerSelector(motif: "meetings.one-to-one", collection: "business-studio", revision: 1)
        let record = try #require(testing.resolve(selector).asset).usage
        #expect(record.isTestData)
        let reopened = try JSONDecoder().decode(StickerUsageRecord.self, from: JSONEncoder().encode(record))
        guard case .verified = testing.reopen(reopened).outcome else {
            Issue.record("expected verified")
            return
        }
        let production = StickerLibrary(catalog: try StickerSamples.catalog(), packs: [try StickerSamples.pack()])
        guard case .unavailable(.catalog(.notAdmitted)) = production.reopen(reopened).outcome else {
            Issue.record("expected notAdmitted in production")
            return
        }
    }

    @Test func reopenReportsMissingPacksAndChangedBytes() throws {
        let catalog = try StickerSamples.catalog()
        let record = try #require(
            StickerLibrary(catalog: catalog, packs: [try StickerSamples.pack()]).resolve(StickerSamples.teamSync).asset
        ).usage
        guard case .unavailable(.packMissing) = StickerLibrary(catalog: catalog).reopen(record).outcome else {
            Issue.record("expected packMissing")
            return
        }
        var redrawn = Canvas(size: StickerSamples.size)
        redrawn.disc(cx: 64, cy: 64, radius: 40, rgb: [9, 9, 9])
        let (changedCatalog, changedPack) = try samples(withTeamSync: PNGWriter.encode(redrawn))
        guard
            case .changed(let found) = StickerLibrary(catalog: changedCatalog, packs: [changedPack]).reopen(record)
                .outcome
        else {
            Issue.record("expected changed")
            return
        }
        #expect(found.sha256 != record.sha256)
    }
}

@Suite struct DuplicateKeyTests {
    @Test func findsDuplicateKeysWithTheirPointer() {
        #expect(StickerJSON.duplicateKey(in: Data(#"{"a":1,"b":{"c":2,"c":3}}"#.utf8)) == "/b/c")
        #expect(StickerJSON.duplicateKey(in: Data(#"{"a":[{"x":1},{"x":1,"\u0078":2}]}"#.utf8)) == "/a/1/x")
        #expect(StickerJSON.duplicateKey(in: Data(#"{"a":"}\"{","b":[1,2]}"#.utf8)) == nil)
    }

    @Test func catalogueAndPackRefuseDuplicateKeys() throws {
        let catalog = #"{"format":"swift-stickers.catalog/1","format":"x"}"#
        #expect(throws: StickerCatalogModel.Failure.duplicateKey("/format")) {
            try StickerCatalogModel.load(Data(catalog.utf8))
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("dup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let manifest = #"{"format":"swift-stickers.pack/1","pack":"a","pack":"b"}"#
        try Data(manifest.utf8).write(to: directory.appendingPathComponent(StickerPackManifest.fileName))
        #expect(throws: OfflineStickerPack.Failure.duplicateKey("/pack")) {
            try OfflineStickerPack(directory: directory)
        }
    }

    @Test func bundledCatalogueHasNoDuplicateKeys() throws {
        #expect(StickerJSON.duplicateKey(in: try Data(contentsOf: catalogURL())) == nil)
    }

    func catalogURL() -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/StickerCatalog/Resources/catalog.json")
    }
}
