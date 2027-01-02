import Foundation
import Testing

@testable import PhotosMCPCore

@Suite("Bounds")
struct BoundsTests {

    private func assets(_ count: Int) -> [AssetRecord] {
        (0..<count).map { Fixtures.asset(String(format: "%06d", $0), at: Fixtures.date(2026, 8, 9).addingTimeInterval(Double(-60 * $0))) }
    }

    private func rows(in text: String, of count: Int) -> [Int] {
        (0..<count).filter { text.contains(Fixtures.identifier(String(format: "%06d", $0))) }
    }

    @Test("A call with no optional argument returns one default page, announced before the data")
    func defaultPage() async {
        let total = Configuration.defaultAssetLimit + 5
        let result = await call(ToolCatalog.listName, fake: FakePhotoLibrary(assets: assets(total)))
        let limit = Configuration.defaultAssetLimit
        #expect(result.text.hasPrefix("Showing 1–\(limit) of \(total) assets. Pass offset=\(limit) for the next page.\n\(PhotoTools.hiddenPhotosNote)\n\n"))
        #expect(rows(in: result.text, of: total) == Array(0..<limit))
        #expect(result.text.utf16.count <= ToolStandard.usualPage)
    }

    @Test("A listing that finds nothing says so in words before the data")
    func emptyListingSaysSo() async {
        let result = await call(ToolCatalog.listAlbumsName, fake: FakePhotoLibrary(assets: []))
        #expect(result.text.hasPrefix("No albums matched these arguments in the library this process can see.\n\n"))
    }

    @Test("A result that holds everything carries no notice of a page")
    func noPageNoticeWhenComplete() async {
        let result = await call(ToolCatalog.listName, fake: FakePhotoLibrary(assets: assets(3)))
        #expect(!result.text.contains("Showing"))
    }

    @Test("limit one past either end is moved and the result says which value was used")
    func limitPastItsRange() async {
        let maximum = Configuration.assetLimitRange.upperBound
        let fake = FakePhotoLibrary(assets: assets(maximum + 10))
        let over = await call(ToolCatalog.listName, ["limit": .int(maximum + 1)], fake: fake)
        #expect(over.text.hasPrefix("limit=\(maximum + 1) is outside 1–\(maximum); \(maximum) was used.\nShowing 1–\(maximum) of "))
        let under = await call(ToolCatalog.listName, ["limit": .int(0)], fake: fake)
        #expect(under.text.hasPrefix("limit=0 is outside 1–\(maximum); 1 was used.\nShowing 1–1 of "))
    }

    @Test("Pages chain and the last says that is all")
    func pagesChain() async {
        let fake = FakePhotoLibrary(assets: assets(7))
        let first = await call(ToolCatalog.listName, ["limit": 3], fake: fake)
        #expect(first.text.hasPrefix("Showing 1–3 of 7 assets. Pass offset=3 for the next page.\n\(PhotoTools.hiddenPhotosNote)\n\n"))
        let last = await call(ToolCatalog.listName, ["limit": 3, "offset": 6], fake: fake)
        #expect(last.text.hasPrefix("Showing 7–7 of 7 assets. That is all.\n\(PhotoTools.hiddenPhotosNote)\n\n"))
        #expect(rows(in: last.text, of: 7) == [6])
        let past = await call(ToolCatalog.listName, ["offset": 7], fake: fake)
        #expect(past.text.hasPrefix("Showing 0 of 7 assets: offset=7 is past the end. That is all.\n\(PhotoTools.hiddenPhotosNote)\n\n"))
    }

    @Test("Assets created at the same instant keep one order, by identifier, across pages")
    func tiesKeepOneOrder() async {
        let moment = Fixtures.date(2026, 8, 9)
        let tied = (0..<6).reversed().map { Fixtures.asset(String(format: "%06d", $0), at: moment) }
        let fake = FakePhotoLibrary(assets: tied)
        var seen: [Int] = []
        for offset in stride(from: 0, to: 6, by: 2) {
            let page = await call(ToolCatalog.listName, ["limit": 2, "offset": .int(offset)], fake: fake)
            seen += rows(in: page.text, of: 6)
        }
        #expect(seen == [0, 1, 2, 3, 4, 5])
    }

    @Test("The widest page of assets fits the longest result")
    func widestAssetPage() async {
        let wide = (0..<Configuration.assetLimitRange.upperBound).map { index in
            var asset = Fixtures.asset(String(format: "%06d", index) + String(repeating: "X", count: 40), at: Fixtures.date(2026, 8, 9))
            asset.mediaSubtypes = PhotoNames.mediaSubtypes
            asset.burstSelectionTypes = PhotoNames.burstSelectionTypes
            asset.sourceType = PhotoNames.sourceType
            asset.location = LocationRecord(latitude: 12.3456, longitude: -45.6789, altitude: 12.5, horizontalAccuracy: 5, verticalAccuracy: 3, timestamp: asset.creationDate)
            asset.burstIdentifier = String(repeating: "B", count: 36)
            asset.adjustmentFormatIdentifier = "com.example.application.adjustments"
            asset.contentType = "com.apple.quicktime-movie"
            asset.modificationDate = asset.creationDate
            asset.addedDate = asset.creationDate
            asset.adjustmentTimestamp = asset.creationDate
            return asset
        }
        let result = await call(
            ToolCatalog.listName, ["limit": .int(Configuration.assetLimitRange.upperBound)], fake: FakePhotoLibrary(assets: wide))
        #expect(!result.text.contains("is outside"))
        #expect(result.text.utf16.count <= ToolStandard.longestResult)
        #expect(result.text.components(separatedBy: "\"localIdentifier\"").count - 1 == Configuration.assetLimitRange.upperBound, "\(result.text.utf16.count) characters: \(result.text.prefix(300))")
    }

    @Test("The widest page of collections fits the longest result")
    func widestCollectionPage() async {
        let fake = FakePhotoLibrary()
        let albums = (0..<Configuration.collectionLimitRange.upperBound).map { index in
            var album = Fixtures.album(String(index) + String(repeating: "Z", count: 40), title: String(repeating: "T", count: Configuration.titleWidth))
            album.allowedEditOperations = Dictionary(uniqueKeysWithValues: PhotoNames.collectionEditOperations.map { ($0, true) })
            album.modificationDate = Fixtures.date(2026, 8, 9)
            return album
        }
        fake.state.withLock { $0.albums = albums }
        let result = await call(ToolCatalog.listAlbumsName, ["limit": .int(Configuration.collectionLimitRange.upperBound)], fake: fake)
        #expect(result.text.utf16.count <= ToolStandard.longestResult)
        #expect(!result.text.hasPrefix("Cut at"))
    }

    @Test("A long record is read through windows that chain")
    func recordWindows() async {
        let fake = FakePhotoLibrary(assets: assets(1))
        let identifier = Value.string(Fixtures.identifier("000000"))
        let first = await call(ToolCatalog.getName, ["localIdentifier": identifier, "max_characters": 100], fake: fake)
        #expect(first.text.hasPrefix("Characters 1–100 of "))
        #expect(first.text.contains("Pass character_offset=100 for the rest."))
    }

    @Test("The second window of a record starts where the first ended, and max_characters past its range is moved")
    func secondWindow() async {
        let fake = FakePhotoLibrary(assets: assets(1))
        let identifier = Value.string(Fixtures.identifier("000000"))
        let whole = await call(ToolCatalog.getName, ["localIdentifier": identifier], fake: fake)
        let first = await call(ToolCatalog.getName, ["localIdentifier": identifier, "max_characters": 100], fake: fake)
        let second = await call(ToolCatalog.getName, ["localIdentifier": identifier, "max_characters": 100, "character_offset": 100], fake: fake)
        func data(_ text: String) -> String { String(text.split(separator: "\n\n", maxSplits: 1).last ?? "") }
        #expect(second.text.hasPrefix("Characters 101–200 of "))
        #expect(data(whole.text).hasPrefix(data(first.text) + data(second.text)))
        let over = await call(ToolCatalog.getName, ["localIdentifier": identifier, "max_characters": .int(Configuration.maxCharactersRange.upperBound + 1)], fake: fake)
        #expect(over.text.hasPrefix("max_characters=\(Configuration.maxCharactersRange.upperBound + 1) is outside"))
    }

    @Test("A call that does not finish is abandoned with an error; for a write the error says it may still land")
    func deadline() async {
        let fake = FakePhotoLibrary(assets: assets(1))
        fake.state.withLock { $0.hang = true }
        let read = await call(ToolCatalog.listName, fake: fake, timeout: .milliseconds(100))
        #expect(read.isError && read.text.contains("Nothing was changed"))
        #expect(ToolError.timedOut(seconds: 1, writes: true).message.contains("may still be applied"))
    }

    @Test("Every text the model reads stays under the limit a client cuts at")
    func textsAreShort() {
        #expect(ToolStandard.overlongDescriptions(ToolCatalog.all()).isEmpty)
        #expect(ToolCatalog.all().count == 23)
    }

    @Test("Every error text stays under the longest error")
    func errorsAreShort() {
        let long = String(repeating: "x", count: 5_000)
        for error: ToolError in [
            .assetNotFound(long), .assetsNotFound([long]), .outsideChosenFolders(refusal: ChosenFolders(paths: [], canWrite: true).refusal(path: long, prefix: "photos")), .chosenFolderUnavailable(path: long), .nameMismatch(kind: "asset", expected: long, present: long),
            .namesMismatch(kind: "asset", differing: (0..<5).map { NameDifference(position: $0, expected: long, present: long) }, total: 5), .noImage(String(repeating: "y", count: 3_000)),
            .storeFailure(long), .badArgument(name: "a", reason: long), .editNotAllowed(operation: "x", identifiers: [long]),
        ] {
            #expect(error.message.utf16.count <= ToolStandard.longestError)
        }
    }
}
