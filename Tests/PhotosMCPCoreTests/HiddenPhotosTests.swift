import Foundation
import Photos
import Testing

@testable import PhotosMCPCore

@Suite("Hidden photos are left to PhotoKit's own exclusion")
struct HiddenPhotosTests {

    private let shown = Fixtures.identifier("A")
    private let withheld = Fixtures.identifier("WITHHELD")
    private let album = Fixtures.identifier("AL")

    private func library(changes: [FakeChange] = []) -> FakePhotoLibrary {
        let fake = FakePhotoLibrary(assets: [Fixtures.asset("A"), Fixtures.asset("B")])
        fake.state.withLock {
            $0.albums = [Fixtures.album("AL", title: "Trip")]
            $0.changes = changes
        }
        return fake
    }

    @Test("Every set of options for fetching assets excludes hidden ones, by option and by predicate")
    func fetchOptions() throws {
        let sources: [AssetSource] = [
            .library, .collection("x", keyAssetsOnly: false), .collection("x", keyAssetsOnly: true), .burst("x"),
        ]
        let queries = sources.map { source in
            var query = AssetQuery()
            query.source = source
            query.terms = [Term(key: .isFavorite, predicateOperator: .equal, operand: .flag(true))]
            query.includeAllBurstAssets = true
            return query
        }
        for options in queries.map(LibraryFetch.assetOptions) + [LibraryFetch.assetOptions()] {
            #expect(!options.includeHiddenAssets && options.includeAllBurstAssets)
            let predicate = try #require(options.predicate)
            #expect(predicate.evaluate(with: ["isHidden": false, "isFavorite": true]))
            #expect(!predicate.evaluate(with: ["isHidden": true, "isFavorite": true]))
        }
    }

    @Test("The change history lists only the photos a fetch returns, and says so")
    func history() async {
        let fake = library(changes: [
            FakeChange(updated: [withheld], deleted: [withheld]), FakeChange(inserted: [shown, withheld]),
        ])
        let result = await call(ToolCatalog.listChangesName, ["changeToken": "token"], fake: fake)
        #expect(!result.text.contains(withheld) && result.objects.map(\.identifier) == [shown])
        #expect(result.text.components(separatedBy: "\"insertedTotal\":1").count == 2 && !result.text.contains("deletedTotal"))
        #expect(result.text.contains(PhotoTools.hiddenPhotosNote) && result.text.contains(PhotoTools.deletedPhotosNote))
    }

    @Test("Deleted albums are listed, because an album is never hidden")
    func deletedAlbums() async {
        let fake = library(changes: [FakeChange(updated: [album], deleted: ["GONE"])])
        let result = await call(ToolCatalog.listChangesName, ["changeToken": "token", "objectType": "assetCollection"], fake: fake)
        #expect(result.text.contains("\"deleted\":[\"GONE\"]") && result.text.contains("\"name\":\"Trip\""))
    }

    @Test("Identifiers are mapped only for what a fetch returns, in both directions")
    func mapping() async {
        let fake = library()
        fake.state.withLock { $0.cloudMatches = ["one": [withheld, shown], "none": [withheld]] }
        let local = await call(
            ToolCatalog.mapIdentifiersName, ["localIdentifiers": [.string(shown), .string(withheld)]], fake: fake)
        #expect(local.objects.map(\.identifier) == [shown] && !local.text.contains("cloud-\(withheld)"))
        #expect(local.text.contains(PhotoTools.notVisibleNote) && local.text.contains(PhotoTools.hiddenPhotosNote))
        let cloud = await call(ToolCatalog.mapIdentifiersName, ["cloudIdentifiers": ["one", "none"]], fake: fake)
        #expect(cloud.objects.map(\.identifier) == [shown] && !cloud.text.contains(withheld))
        #expect(cloud.text.contains(PhotoTools.notVisibleNote) && cloud.text.contains(PhotoTools.hiddenPhotosNote))
    }

    @Test("An error of Photos about a cloud identifier is passed on, and only one that finds nothing reads as not visible")
    func mappingErrors() {
        func answer(_ code: Int, _ matches: [String]? = nil) -> IdentifierMapping {
            let error = NSError(
                domain: "PHPhotosErrorDomain", code: code, userInfo: matches.map { [PHLocalIdentifiersErrorKey: $0] } ?? [:])
            return IdentifierMapping.mapping(
                forCloudIdentifier: "cloud", candidates: SystemPhotosReader.candidates(in: error),
                fetched: [shown: .asset(Fixtures.asset("A"))])
        }
        #expect(answer(3201).failure == IdentifierMapping.notVisible)
        #expect(answer(3169).failure?.name == "networkError")
        #expect(answer(3202, [withheld, shown]).object?.localIdentifier == shown)
    }

    @Test("An asset no fetch returns gets the same answer from every tool that takes one, and nothing changes")
    func notFetched() async throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let one: Value = .string(withheld)
        let edit: [String: Value] = [
            "localIdentifier": one, "fileURL": .string(try workspace.file("render.jpg")), "formatIdentifier": "x",
            "formatVersion": "1", "data": "AAAA", "expected_name": "x", "confirm": true,
        ]
        let calls: [(String, [String: Value])] = [
            (ToolCatalog.getName, ["localIdentifier": one]), (ToolCatalog.getImageName, ["localIdentifier": one]),
            (ToolCatalog.exportResourceName, ["localIdentifier": one]), (ToolCatalog.editAssetName, edit),
            (ToolCatalog.updateAssetName, ["localIdentifiers": [one], "isFavorite": true]),
            (ToolCatalog.revertAssetName, ["localIdentifier": one, "expected_name": "x", "confirm": true]),
            (ToolCatalog.deleteAssetsName, ["localIdentifiers": [one], "expected_names": ["x"], "confirm": true]),
            (ToolCatalog.createAlbumName, ["title": "New", "addAssets": [one]]),
            (ToolCatalog.updateAlbumName, ["localIdentifier": .string(album), "addAssets": [one]]),
            (ToolCatalog.updateAlbumName, ["localIdentifier": .string(album), "removeAssets": [one]]),
        ]
        let fake = library()
        for (name, arguments) in calls {
            let result = await call(name, arguments, fake: fake, workspace: workspace)
            #expect(result.isError && result.text.contains("this server does not tell which"), "\(name): \(result.text)")
        }
        #expect(fake.state.withLock { $0.edited.isEmpty && $0.deleted.isEmpty && $0.exported.isEmpty && $0.albums.count == 1 })
    }

    @Test("Several fetched matches of a cloud identifier are all given, with PhotoKit's name for the error")
    func severalMatches() async {
        let fake = library()
        fake.state.withLock { $0.cloudMatches["several"] = [shown, Fixtures.identifier("B")] }
        let result = await call(ToolCatalog.mapIdentifiersName, ["cloudIdentifiers": ["several"]], fake: fake)
        #expect(result.text.contains("multipleIdentifiersFound") && result.objects.count == 2)
    }

    @Test("No tool has an option that asks for hidden photos or hides one, nor an album edit by position")
    func noOption() async {
        #expect(!ToolCatalog.all().map { "\($0.inputSchema)" }.joined().contains("Hidden"))
        #expect(Set(ToolCatalog.argumentNames(of: ToolCatalog.updateAlbumName)) == ["localIdentifier", "addAssets", "removeAssets"])
        #expect(await call(ToolCatalog.listName, ["includeHiddenAssets": true], fake: library()).isError)
    }

    @Test("The status and every listing of photos say that hidden ones are left out")
    func said() async {
        let fake = library()
        for arguments: [String: Value] in [[:], ["query": "zzz"], ["assetCollection": .string(album)], ["offset": 9]] {
            let result = await call(ToolCatalog.listName, arguments, fake: fake)
            #expect(result.text.contains(PhotoTools.hiddenPhotosNote), "\(arguments)")
        }
        #expect(await call(ToolCatalog.statusName, fake: fake).text.contains(PhotoTools.hiddenPhotosNote))
    }
}

@Suite("The change history is read in pages")
struct ChangeHistoryTests {

    @Test("A limit cuts the lists of a change and keeps its totals")
    func limit() throws {
        let record = try #require(
            ChangeRecord(
                changeToken: "t", objectType: "asset", inserted: ["a", "b"], updated: ["c", "x"], deleted: ["y"], limit: 1,
                fetch: { identifiers in Dictionary(uniqueKeysWithValues: identifiers.filter { $0 != "x" }.map { ($0, $0) }) },
                record: { .asset(AssetRecord(localIdentifier: $0)) }))
        #expect(record.inserted.map(\.localIdentifier) == ["a"] && record.updated.isEmpty && record.isCut)
        #expect(record.insertedTotal == 2 && record.updatedTotal == 1 && record.deletedCollectionsTotal == 0)
    }

    @Test("Pages chain, and a change with nothing to list uses the limit up too, so no history is read without bound")
    func pages() async throws {
        let fake = FakePhotoLibrary(assets: [Fixtures.asset("A")])
        let shown = FakeChange(updated: [Fixtures.identifier("A")])
        fake.state.withLock { $0.changes = [FakeChange(deleted: ["GONE"]), shown, FakeChange(), shown] }
        let first = try await fake.changes(since: "token", objectType: "asset", identifierLimit: 2)
        #expect(first.changes.count == 1 && first.moreChangesExist && first.continueFrom?.hasPrefix("token-2") == true)
        let second = try await fake.changes(since: try #require(first.continueFrom), objectType: "asset", identifierLimit: 2)
        #expect(second.changes.count == 1 && !second.moreChangesExist && second.continueFrom == nil)
        #expect(second.changes.first?.changeToken.hasPrefix("token-4") == true)
        let whole = try await fake.changes(since: "token", objectType: "asset", identifierLimit: 4)
        #expect(whole.changes.count == 2 && !whole.moreChangesExist && whole.continueFrom == nil)
    }

    @Test("A page with nothing to list says so when more changes exist")
    func emptyPage() async {
        let fake = FakePhotoLibrary(assets: [Fixtures.asset("A")])
        fake.state.withLock { $0.changes = [FakeChange(deleted: ["GONE"]), FakeChange(updated: [Fixtures.identifier("A")])] }
        let empty = await call(ToolCatalog.listChangesName, ["changeToken": "token", "limit": 1], fake: fake)
        #expect(!empty.isError && empty.text.contains("nothing to list") && empty.text.contains("More changes exist"))
        #expect(!empty.text.contains("GONE"))
        let last = await call(ToolCatalog.listChangesName, ["changeToken": "token-1", "limit": 1], fake: fake)
        #expect(last.text.contains(Fixtures.identifier("A")) && !last.text.contains("nothing to list"))
    }

    @Test("A change that no longer fits is left whole for the next page, and only one larger than the limit is cut")
    func cutOnlyWhenLarger() async throws {
        let assets = ["A", "B", "C"].map { Fixtures.asset($0) }
        let fake = FakePhotoLibrary(assets: assets)
        fake.state.withLock { $0.changes = [FakeChange(deleted: ["GONE"]), FakeChange(inserted: Set(assets.map(\.localIdentifier)))] }
        let first = try await fake.changes(since: "token", objectType: "asset", identifierLimit: 3)
        #expect(first.changes.isEmpty && first.moreChangesExist && first.continueFrom?.hasPrefix("token-1") == true)
        let rest = try #require(first.continueFrom)
        let next = try await fake.changes(since: rest, objectType: "asset", identifierLimit: 3)
        #expect(next.changes.first?.inserted.count == 3 && next.changes.first?.isCut == false)
        let cut = try await fake.changes(since: rest, objectType: "asset", identifierLimit: 2)
        #expect(cut.changes.first?.isCut == true)
    }
}
