// SPDX-License-Identifier: Apache-2.0
// Hands an installed sticker pack to Swift-Styles' DocumentMedia without either core package
// depending on the other:
//
// 1. Swift-Stickers writes `media-provider.json` next to the pack's files.
// 2. DocumentMedia's OfflineMediaProvider reads that folder; `select` pins a MediaReference to the
//    file's digest.
// 3. The document stores the MediaReference (provider revision) and Swift-Stickers' usage record
//    (asset revision and digest) side by side, so neither revision overwrites the other.
// 4. A theme change alters neither the selection nor the bytes, and reads no file.
// 5. A second process reopens the saved document offline.
// 6. Without the provider, without the file, with other bytes and after a reinstall the stored
//    reference stays as it is, and each state has its own answer.
//
//   swift run --package-path Clients/DocumentMediaClient
import DocumentMedia
import DocumentStyles
import Foundation
import StickerCatalog
import StickerMedia
import StickerSamples

struct CalendarDocument: Codable, Equatable {
    var themeID: UUID
    var media: MediaReference
    var sticker: StickerUsageRecord
}

/// Counts file reads, to prove that a theme change causes none.
final class CountingProvider: MediaProvider, @unchecked Sendable {
    let base: OfflineMediaProvider
    private let lock = NSLock()
    private var count = 0
    init(_ base: OfflineMediaProvider) { self.base = base }
    var reads: Int { lock.withLock { count } }
    var id: String { base.id }
    var revision: String { base.revision }
    var catalogRevision: String? { base.catalogRevision }
    var items: [MediaItem] { base.items }
    func data(_ item: MediaItem, _ variant: MediaVariant) -> Data? {
        lock.withLock { count += 1 }
        return base.data(item, variant)
    }
    func problem(_ item: MediaItem, _ variant: MediaVariant) -> MediaAvailability? { base.problem(item, variant) }
}

/// A host view: it resolves media when the reference changes, and never because the theme did.
struct CalendarView {
    let registry: MediaRegistry
    private(set) var shown: MediaResolution?
    private(set) var themeID: UUID?

    init(registry: MediaRegistry) { self.registry = registry }

    mutating func render(_ document: CalendarDocument) {
        themeID = document.themeID
        if shown?.reference != document.media { shown = registry.resolve(document.media) }
    }
}

var failures: [String] = []
@MainActor func check(_ condition: Bool, _ what: String) {
    print("\(condition ? "PASS" : "FAIL")  \(what)")
    if !condition { failures.append(what) }
}

let documentName = "calendar.json"

func library(in folder: URL, admission: StickerAdmission = .production) throws -> StickerLibrary {
    StickerLibrary(
        catalog: try StickerSamples.catalog(), admission: admission, packs: [try OfflineStickerPack(directory: folder)])
}

/// Installs the generated sample pack the way a host unpacks an optional download.
func install(in folder: URL, revision: String, admission: StickerAdmission = .production) throws {
    try StickerSamples.writePack(to: folder, revision: revision)
    try library(in: folder, admission: admission).mediaProviderManifest(pack: StickerSamples.packID)
        .write(to: folder.appendingPathComponent(OfflineMediaProvider.manifestName))
}

func loadDocument(_ folder: URL) throws -> CalendarDocument {
    try JSONDecoder().decode(
        CalendarDocument.self, from: Data(contentsOf: folder.appendingPathComponent(documentName)))
}

/// The second process: knows nothing but the folder.
@MainActor func reopen(_ folder: URL) throws {
    let document = try loadDocument(folder)
    let resolved = MediaRegistry([try OfflineMediaProvider(directory: folder)]).resolve(document.media)
    check(resolved.availability == .available, "a new process resolves the saved MediaReference offline")
    check(
        resolved.data.map(StickerDigest.sha256Hex) == document.sticker.sha256
            && document.media.sha256 == document.sticker.sha256, "a new process gets the same digest")
    if case .verified(let asset) = try library(in: folder).reopen(document.sticker).outcome {
        check(asset.data == resolved.data, "a new process reopens the usage record with the same bytes")
    } else {
        check(false, "a new process reopens the usage record with the same bytes")
    }
}

@MainActor func run(in folder: URL) throws {
    try install(in: folder, revision: "2026-12-21")
    let provider = CountingProvider(try OfflineMediaProvider(directory: folder))
    let registry = MediaRegistry([provider])
    check(provider.id == "swift-stickers", "DocumentMedia reads provider swift-stickers r\(provider.revision)")
    check(registry.catalog.map(\.item.id) == ["meetings.team-sync"], "only the admitted sample is listed")

    let sticker = try library(in: folder).resolve(StickerSamples.teamSync).outcome.get()
    let variantName = "\(sticker.usage.asset.collection.rawValue)@\(sticker.usage.asset.revision)"
    guard let reference = registry.select(provider: provider.id, item: "meetings.team-sync", variant: variantName)
    else { return check(false, "meetings.team-sync can be selected") }
    check(reference.sha256 == sticker.usage.sha256, "the selection pins digest \(sticker.usage.sha256.prefix(12))…")
    check(
        reference.catalogRevision == "\(sticker.usage.catalogID)@\(sticker.usage.catalogRevision)",
        "the selection records catalogue \(reference.catalogRevision ?? "-")")
    check(
        reference.revision == sticker.usage.packRevision && variantName == "business-studio@1",
        "provider revision (\(reference.revision)) and asset revision (\(variantName)) are kept apart")

    // Save, then change the theme of the open document.
    let themes = BuiltinThemes.all
    var document = CalendarDocument(themeID: themes[0].id, media: reference, sticker: sticker.usage)
    let saved = document
    try JSONEncoder().encode(document).write(to: folder.appendingPathComponent(documentName))
    var view = CalendarView(registry: registry)
    view.render(document)
    check(view.shown?.data == sticker.data, "DocumentMedia returns the bytes Swift-Stickers verified")
    let readsBefore = provider.reads
    for theme in themes {
        document.themeID = theme.id
        view.render(document)
    }
    check(themes.count > 1 && view.themeID == themes.last?.id, "the document went through \(themes.count) themes")
    check(provider.reads == readsBefore, "a theme change reads no media file")
    check(document.media == saved.media && document.sticker == saved.sticker, "a theme change keeps the selection")
    check(view.shown?.data == sticker.data, "a theme change keeps the bytes")

    // A real restart: the same executable in a new process.
    let restart = Process()
    restart.executableURL = Bundle.main.executableURL
    restart.arguments = ["--reopen", folder.path]
    try restart.run()
    restart.waitUntilExit()
    check(restart.terminationStatus == 0, "the document reopens after a restart")

    // A host that ships no sticker provider.
    let bare = MediaRegistry().resolve(reference)
    check(
        bare.availability == .providerMissing && bare.reference == reference && bare.data == nil,
        "without a provider the reference is kept and nothing is shown")

    let file = sticker.variant.file.path
    let url = folder.appendingPathComponent(file)
    try FileManager.default.removeItem(at: url)
    check(registry.resolve(reference).availability == .fileMissing(file), "a missing file is reported as missing")
    var bytes = sticker.data
    bytes[bytes.count / 2] ^= 0x01
    try bytes.write(to: url)
    let changed = registry.resolve(reference)
    check(
        changed.availability == .digestMismatch(file) && changed.data == nil, "changed bytes are refused by digest")

    // A later pack release with the same artwork.
    try install(in: folder, revision: "2026-12-22")
    let again = MediaRegistry([try OfflineMediaProvider(directory: folder)]).resolve(reference)
    check(
        again.availability == .available && again.data == sticker.data, "reinstalling restores the same selection")
    check(
        again.installedRevision == "2026-12-22" && again.reference == reference,
        "the newer provider revision is reported, the stored one kept")
    check(try loadDocument(folder) == saved, "the saved document never changed")

    // The unapproved sample: its file is installed and its bytes are right.
    let oneToOne = "meetings.one-to-one"
    if case .failure(.catalog(.notAdmitted)) = try library(in: folder).resolve(StickerSamples.oneToOneAsset.selector)
        .outcome
    {
        check(true, "Swift-Stickers refuses the unapproved variant although its file is installed")
    } else {
        check(false, "Swift-Stickers refuses the unapproved variant although its file is installed")
    }
    try install(in: folder, revision: "2026-12-22", admission: .testing)
    let testing = try OfflineMediaProvider(directory: folder)
    let production = MediaRegistry([testing])
    let unapproved = MediaReference(provider: testing.id, id: oneToOne, revision: testing.revision)
    check(
        production.select(provider: testing.id, item: oneToOne) == nil
            && production.resolve(unapproved).availability == .notAdmitted(.testOnly),
        "a production registry refuses test data even from a test provider")
    check(
        MediaRegistry([testing], admitting: [.admitted, .testOnly]).resolve(unapproved).availability == .available,
        "test data resolves only for a host that admits testOnly")
}

do {
    if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--reopen" {
        try reopen(URL(fileURLWithPath: CommandLine.arguments[2]))
    } else {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("sticker-media-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try run(in: folder)
    }
} catch {
    print("FAIL  \(error)")
    exit(1)
}
if !failures.isEmpty { exit(1) }
