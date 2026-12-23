import Foundation
import Testing

@testable import PhotosMCPCore

@Suite("The text filter of photos_list")
struct TextQueryTests {

    private func library() -> FakePhotoLibrary {
        let fake = FakePhotoLibrary(assets: [
            Fixtures.asset("CAP", at: Fixtures.date(2026, 8, 9)), Fixtures.asset("KEY", at: Fixtures.date(2026, 8, 8)),
            Fixtures.asset("FILE", at: Fixtures.date(2026, 8, 7)), Fixtures.asset("NONE", at: Fixtures.date(2026, 8, 6)),
        ])
        fake.state.withLock {
            $0.metadata[Fixtures.identifier("CAP")] = ("Sunset at the Playa de Ejemplo", [], nil)
            $0.metadata[Fixtures.identifier("KEY")] = (nil, ["Café", "trip"], nil)
            $0.metadata[Fixtures.identifier("FILE")] = (nil, [], "IMG_0042.HEIC")
            $0.metadata[Fixtures.identifier("NONE")] = ("Dinner", ["home"], "IMG_0001.HEIC")
        }
        return fake
    }

    private func found(_ text: String, extra: [String: Value] = [:], fake: FakePhotoLibrary? = nil) async -> (ids: [String], text: String) {
        let result = await call(ToolCatalog.listName, ["query": .string(text)].merging(extra) { $1 }, fake: fake ?? library())
        let ids = ["CAP", "KEY", "FILE", "NONE"].filter { result.text.contains(Fixtures.identifier($0)) }
        return (ids, result.text)
    }

    @Test("Each field is read: caption, keywords and original filename")
    func fields() async {
        #expect(await found("sunset").ids == ["CAP"])
        #expect(await found("trip").ids == ["KEY"])
        #expect(await found("img_0042").ids == ["FILE"])
    }

    @Test("Case and diacritics are ignored in both directions")
    func accents() async {
        #expect(await found("CAFE").ids == ["KEY"])
        #expect(await found("café").ids == ["KEY"])
        #expect(await found("PLAYA").ids == ["CAP"])
    }

    @Test("No match is an empty page that says it examined everything, and says the filter is the server's")
    func noMatch() async {
        let result = await found("zzz")
        #expect(result.ids.isEmpty)
        #expect(result.text.contains("this server's own text filter, not PhotoKit's"))
        #expect(result.text.contains("caption, keywords and originalFilename"))
    }

    @Test("Apple's predicate narrows first")
    func predicate() async {
        let narrowed = await found(
            "a", extra: ["predicate": [["key": "creationDate", "operator": "greaterThanOrEqual", "value": "2026-08-08"]]])
        #expect(narrowed.ids == ["CAP", "KEY"])
    }

    @Test("Pages count matches, chain, and say more exist without claiming a total")
    func paging() async {
        let fake = FakePhotoLibrary(assets: (0..<6).map { Fixtures.asset("M\($0)", at: Fixtures.date(2026, 8, 9).addingTimeInterval(Double(-$0 * 60))) })
        fake.state.withLock { state in
            for asset in state.assets { state.metadata[asset.localIdentifier] = ("beach", [], nil) }
        }
        let first = await call(ToolCatalog.listName, ["query": "beach", "limit": 2], fake: fake)
        #expect(first.text.contains("Showing 1–2 matching assets; more exist. Pass offset=2 for the next page."))
        #expect(first.text.components(separatedBy: "\n").first { $0.hasPrefix("Showing") }?.contains(" of ") == false)
        let last = await call(ToolCatalog.listName, ["query": "beach", "limit": 2, "offset": 4], fake: fake)
        #expect(last.text.contains("Showing 5–6 of 6 matching assets. That is all."))
        #expect(last.text.contains(Fixtures.identifier("M5")) && !last.text.contains(Fixtures.identifier("M3")))
    }

    @Test("At the ceiling the scan notice names how many were examined and the exact predicate that goes on")
    func ceiling() async {
        let count = Configuration.textSearchCeiling + 3
        let fake = FakePhotoLibrary(assets: (0..<count).map { Fixtures.asset(String(format: "%05d", $0), at: Fixtures.date(2026, 8, 9).addingTimeInterval(Double(-$0))) })
        fake.state.withLock { $0.metadata[Fixtures.identifier("00002")] = ("needle", [], nil) }
        let result = await call(ToolCatalog.listName, ["query": "needle"], fake: fake)
        #expect(result.text.contains("The scan stopped after \(Configuration.textSearchCeiling) assets; more may exist. Narrow by predicate"))
        #expect(result.text.contains("\"operator\":\"lessThanOrEqual\""))
        #expect(!result.text.contains("of 1 matching"))
        #expect(result.text.contains(Fixtures.identifier("00002")))
    }

    @Test("An over-long query is refused")
    func long() async {
        let result = await call(ToolCatalog.listName, ["query": .string(String(repeating: "a", count: Configuration.queryWidth + 1))], fake: library())
        #expect(result.isError)
    }
}

@Suite("Receipts and results stay inside the longest result")
struct ReceiptBoundsTests {

    private func wide(_ count: Int) -> [AssetRecord] {
        (0..<count).map { index in
            var asset = Fixtures.asset(String(format: "%06d", index) + String(repeating: "X", count: 40), at: Fixtures.date(2026, 8, 9))
            asset.mediaSubtypes = PhotoNames.mediaSubtypes
            asset.sourceType = PhotoNames.sourceType
            asset.location = LocationRecord(latitude: 12.3, longitude: -45.6, altitude: 12.5, horizontalAccuracy: 5, verticalAccuracy: 3, timestamp: asset.creationDate)
            asset.burstIdentifier = String(repeating: "B", count: 36)
            asset.adjustmentFormatIdentifier = "com.example.application.adjustments"
            asset.contentType = "com.apple.quicktime-movie"
            asset.modificationDate = asset.creationDate
            asset.addedDate = asset.creationDate
            return asset
        }
    }

    @Test("Updating and deleting the most assets one call takes still fits, and says what it left out")
    func assetReceipts() async {
        let assets = wide(Configuration.identifierRange.upperBound)
        let identifiers: Value = .array(assets.map { .string($0.localIdentifier) })
        let fake = FakePhotoLibrary(assets: assets)
        let updated = await call(ToolCatalog.updateAssetName, ["localIdentifiers": identifiers, "isFavorite": true], fake: fake)
        #expect(updated.text.utf16.count <= ToolStandard.longestResult)
        #expect(updated.text.hasPrefix("Showing 1–") && updated.text.contains("The others were changed too"))
        let names: Value = .array(assets.map { .string(Naming.asset($0, calendar: Fixtures.calendar)) })
        let deleted = await call(ToolCatalog.deleteAssetsName, ["localIdentifiers": identifiers, "expected_names": names, "confirm": true], fake: fake)
        #expect(deleted.text.utf16.count <= ToolStandard.longestResult)
        #expect(deleted.text.contains("The others were deleted too and cannot be read again."))
    }

    @Test("A folder deletion with the widest children still fits")
    func folderReceipt() async {
        let fake = FakePhotoLibrary()
        fake.state.withLock { $0.folders = [Fixtures.folder("FO", title: "Years")] }
        let result = await call(ToolCatalog.deleteFolderName, ["localIdentifier": .string(Fixtures.identifier("FO")), "expected_name": "Years", "confirm": true], fake: fake)
        #expect(!result.isError && result.text.utf16.count <= ToolStandard.longestResult)
        var album = Fixtures.album(String(repeating: "Z", count: 40), title: String(repeating: "T", count: Configuration.titleWidth))
        album.allowedEditOperations = Dictionary(uniqueKeysWithValues: PhotoNames.collectionEditOperations.map { ($0, true) })
        album.modificationDate = Fixtures.date(2026, 8, 9)
        let deletion = FolderDeletion(folder: album, descendants: Array(repeating: album, count: Configuration.descendantRows), descendantsTotal: Configuration.descendantRows)
        #expect(Format(calendar: Fixtures.calendar).deletion(deletion).utf16.count <= ToolStandard.longestResult)
    }

    @Test("A change history of the most changes is cut to what fits, and continueFrom names the last one shown")
    func changeHistory() async {
        let assets = (0..<3).map { Fixtures.asset("A\($0)") }
        let fake = FakePhotoLibrary(assets: assets)
        let many = Configuration.changeIdentifierLimitRange.upperBound * 3
        let change = FakeChange(inserted: Set(assets.map(\.localIdentifier)))
        fake.state.withLock { $0.changes = Array(repeating: change, count: many) }
        let result = await call(ToolCatalog.listChangesName, ["changeToken": "token-now"], fake: fake)
        #expect(result.text.utf16.count <= ToolStandard.longestResult)
        #expect(!result.text.hasPrefix("Cut at"))
        #expect(result.text.contains("More changes exist"))
        let shown = result.text.components(separatedBy: "\"insertedTotal\"").count - 1
        #expect(shown > 0 && shown < many)
        #expect(result.text.contains("\"continueFrom\":\"token-\(shown)"))
        #expect(result.text.components(separatedBy: "TTTT\"").count - 1 == 1)
    }

    @Test("One change that names the most identifiers, with the widest names, fits the longest result whole")
    func widestChange() async {
        let count = Configuration.changeIdentifierLimitRange.upperBound
        let assets = (0..<count).map { index -> AssetRecord in
            var asset = Fixtures.asset("W\(index)")
            asset.originalFilename = String(repeating: "F", count: 251) + ".png"
            asset.caption = String(repeating: "c", count: 200)
            return asset
        }
        let fake = FakePhotoLibrary(assets: assets)
        fake.state.withLock { $0.changes = [FakeChange(inserted: Set(assets.map(\.localIdentifier)))] }
        let result = await call(ToolCatalog.listChangesName, ["changeToken": "token-now", "limit": .int(count)], fake: fake)
        #expect(!result.isError)
        #expect(result.text.utf16.count <= ToolStandard.longestResult)
        #expect(!result.text.hasPrefix("Cut at"))
        #expect(result.text.components(separatedBy: "\"localIdentifier\"").count - 1 == count)
    }

    @Test("Identifier mappings with long match lists are cut with a notice, not silently")
    func mappingsAreCut() async {
        let assets = (0..<Configuration.identifierRange.upperBound).map { Fixtures.asset(String(repeating: "c", count: 300) + "\($0)") }
        let fake = FakePhotoLibrary(assets: assets)
        let identifiers: Value = .array(assets.map { .string("cloud-\($0.localIdentifier)") })
        let result = await call(ToolCatalog.mapIdentifiersName, ["cloudIdentifiers": identifiers], fake: fake)
        #expect(result.text.utf16.count <= ToolStandard.longestResult)
        #expect(!result.text.hasPrefix("Cut at") && result.text.contains(" of \(assets.count) mappings."))
    }

    @Test("A second page of albums of an asset is read with offset")
    func albumPages() async {
        let fake = FakePhotoLibrary(assets: [Fixtures.asset("A")])
        let albums = (0..<5).map { Fixtures.album("AL\($0)", title: "Album \($0)") }
        fake.state.withLock { state in
            state.albums = albums
            for album in albums { state.membership[album.localIdentifier] = [Fixtures.identifier("A")] }
        }
        let page = await call(ToolCatalog.getName, ["localIdentifier": .string(Fixtures.identifier("A")), "limit": 2, "offset": 2], fake: fake)
        #expect(page.text.contains("Showing 3–4 of 5 albums. Pass offset=4 for the next page."))
        #expect(page.text.contains("Album 2") && !page.text.contains("Album 0"))
    }

    @Test("limit and offset of albums and folders are clamped and reported")
    func clamps() async {
        let fake = FakePhotoLibrary()
        let albums = await call(ToolCatalog.listAlbumsName, ["limit": 0], fake: fake)
        #expect(albums.text.hasPrefix("limit=0 is outside 1–\(Configuration.collectionLimitRange.upperBound); 1 was used."))
        let folders = await call(ToolCatalog.listFoldersName, ["limit": 999], fake: fake)
        #expect(folders.text.hasPrefix("limit=999 is outside"))
        let changes = await call(ToolCatalog.listChangesName, ["limit": 0], fake: fake)
        #expect(changes.text.hasPrefix("limit=0 is outside"))
    }
}
