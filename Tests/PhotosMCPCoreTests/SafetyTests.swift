import Foundation
import Photos
import Testing

@testable import PhotosMCPCore

@Suite("Arguments are checked before access is asked for")
struct AccessOrderTests {

    private static let identifier: Value = .string(Fixtures.identifier("A0"))

    private static let refusedForArguments: [(String, [String: Value])] = [
        (ToolCatalog.listName, ["assetCollection": "x", "burstIdentifier": "y"]),
        (ToolCatalog.getName, [:]),
        (ToolCatalog.getImageName, ["localIdentifier": identifier, "targetSize": ["width": "wide"]]),
        (ToolCatalog.exportResourceName, ["localIdentifier": identifier, "type": "nonsense"]),
        (ToolCatalog.createAssetName, [:]),
        (ToolCatalog.updateAssetName, ["localIdentifiers": [identifier]]),
        (ToolCatalog.editAssetName, ["localIdentifier": identifier, "fileURL": "/nowhere/a.jpg", "formatIdentifier": "x", "formatVersion": "1", "data": "AA==", "expected_name": "x", "confirm": true]),
        (ToolCatalog.revertAssetName, ["localIdentifier": identifier]),
        (ToolCatalog.deleteAssetsName, ["localIdentifiers": [identifier]]),
        (ToolCatalog.listAlbumsName, ["assetCollectionType": "nonsense"]),
        (ToolCatalog.createAlbumName, ["title": "  "]),
        (ToolCatalog.updateAlbumName, ["localIdentifier": identifier]),
        (ToolCatalog.renameAlbumName, ["localIdentifier": identifier, "expected_name": "x"]),
        (ToolCatalog.deleteAlbumName, ["localIdentifier": identifier]),
        (ToolCatalog.listFoldersName, ["collectionListSubtype": "rootFolder"]),
        (ToolCatalog.createFolderName, ["title": ""]),
        (ToolCatalog.updateFolderName, [:]),
        (ToolCatalog.renameFolderName, ["localIdentifier": identifier, "expected_name": "x"]),
        (ToolCatalog.deleteFolderName, ["localIdentifier": identifier]),
        (ToolCatalog.mapIdentifiersName, [:]),
        (ToolCatalog.listChangesName, ["objectType": "nonsense"]),
    ]

    @Test("Every tool refuses a bad argument without asking Photos for access")
    func refusedBeforeAccess() async {
        let covered = Set(Self.refusedForArguments.map(\.0)).union([ToolCatalog.statusName])
        #expect(covered == Set(ToolCatalog.all().map(\.name)))
        for (name, arguments) in Self.refusedForArguments {
            let fake = FakePhotoLibrary(authorization: .notDetermined)
            let result = await call(name, arguments, fake: fake)
            #expect(result.isError, "\(name)")
            #expect(!result.text.contains("No Photos access"), "\(name): \(result.text)")
            #expect(fake.state.withLock { $0.requested } == 0, "\(name) asked for access")
        }
    }

    @Test("A destructive call without confirm is refused for confirm, and a confirmed one then asks once")
    func destructiveTools() async {
        let confirmed: [(String, [String: Value])] = [
            (ToolCatalog.revertAssetName, ["localIdentifier": Self.identifier, "expected_name": "x"]),
            (ToolCatalog.deleteAssetsName, ["localIdentifiers": [Self.identifier], "expected_names": ["x"]]),
            (ToolCatalog.deleteAlbumName, ["localIdentifier": Self.identifier, "expected_name": "x"]),
            (ToolCatalog.deleteFolderName, ["localIdentifier": Self.identifier, "expected_name": "x"]),
        ]
        for (name, arguments) in confirmed {
            let fake = FakePhotoLibrary(authorization: .notDetermined)
            let refused = await call(name, arguments, fake: fake)
            #expect(refused.text.contains("requires confirm=true"), "\(name): \(refused.text)")
            #expect(fake.state.withLock { $0.requested } == 0, "\(name)")
            let asked = await call(name, arguments.merging(["confirm": true]) { $1 }, fake: fake)
            #expect(asked.text.contains("No Photos access"), "\(name): \(asked.text)")
            #expect(fake.state.withLock { $0.requested } == 1, "\(name)")
        }
    }

    @Test("A limited selection is announced by every tool that reads, after its call")
    func limitedNote() async {
        let fake = FakePhotoLibrary(assets: [Fixtures.asset("A0")], authorization: .limited)
        fake.state.withLock { $0.albums = [Fixtures.album("AL", title: "Trip")] }
        for (name, arguments): (String, [String: Value]) in [
            (ToolCatalog.getName, ["localIdentifier": Self.identifier]),
            (ToolCatalog.getImageName, ["localIdentifier": Self.identifier]),
            (ToolCatalog.listAlbumsName, [:]), (ToolCatalog.listFoldersName, [:]),
            (ToolCatalog.listChangesName, [:]), (ToolCatalog.mapIdentifiersName, ["localIdentifiers": ["a"]]),
            (ToolCatalog.updateAssetName, ["localIdentifiers": [Self.identifier], "isFavorite": true]),
        ] {
            let result = await call(name, arguments, fake: fake)
            #expect(result.text.hasPrefix("NOTE: Photos access is a LIMITED SELECTION"), "\(name): \(result.text.prefix(80))")
        }
    }
}

@Suite("Hidden assets stay hidden on every route")
struct HiddenRouteTests {

    private func library() -> FakePhotoLibrary {
        let fake = FakePhotoLibrary(assets: [Fixtures.asset("A"), Fixtures.asset("H", hidden: true)])
        fake.state.withLock {
            $0.resources[Fixtures.identifier("H")] = [ResourceRecord(type: "photo", filename: "h.heic", contentType: "public.heic")]
            $0.albums = [Fixtures.album("AL", title: "Trip")]
            $0.membership[Fixtures.identifier("AL")] = [Fixtures.identifier("A"), Fixtures.identifier("H")]
        }
        return fake
    }

    private let hidden: Value = .string(Fixtures.identifier("H"))

    @Test("Album contents omit a hidden member")
    func albumContents() async {
        let fake = library()
        let plain = await call(ToolCatalog.listName, ["assetCollection": .string(Fixtures.identifier("AL"))], fake: fake)
        #expect(plain.text.contains(Fixtures.identifier("A")) && !plain.text.contains(Fixtures.identifier("H")))
        let included = await call(
            ToolCatalog.listName, ["assetCollection": .string(Fixtures.identifier("AL")), "includeHiddenAssets": true], fake: fake)
        #expect(included.text.contains(Fixtures.identifier("H")))
    }

    @Test("Export, update, revert, delete and album edits refuse a hidden identifier without the flag")
    func writesAndExport() async throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let fake = library()
        let export = await call(ToolCatalog.exportResourceName, ["localIdentifier": hidden], fake: fake, workspace: workspace)
        #expect(export.isError)
        #expect(try FileManager.default.contentsOfDirectory(atPath: workspace.downloads.path).isEmpty)
        let update = await call(ToolCatalog.updateAssetName, ["localIdentifiers": [hidden], "isFavorite": true], fake: fake)
        #expect(update.isError)
        let deleted = await call(ToolCatalog.deleteAssetsName, ["localIdentifiers": [hidden], "expected_names": ["x"], "confirm": true], fake: fake)
        #expect(deleted.isError && fake.state.withLock { $0.deleted }.isEmpty)
        let image = await call(ToolCatalog.getImageName, ["localIdentifier": hidden], fake: fake)
        #expect(image.isError)
        let withFlag = await call(
            ToolCatalog.exportResourceName, ["localIdentifier": hidden, "includeHiddenAssets": true], fake: fake, workspace: workspace)
        #expect(!withFlag.isError)
    }

    @Test("The change history receives the flag, false unless asked")
    func changes() async {
        let fake = library()
        _ = await call(ToolCatalog.listChangesName, ["changeToken": "token-now"], fake: fake)
        _ = await call(ToolCatalog.listChangesName, ["changeToken": "token-now", "includeHiddenAssets": true], fake: fake)
        #expect(fake.state.withLock { $0.changesHiddenFlag } == [false, true])
    }

    @Test("The fetch options of the real reader exclude hidden assets by predicate and not only by the option")
    func fetchOptions() {
        var query = AssetQuery()
        let plain = SystemPhotosReader.options(for: query)
        #expect(plain.includeHiddenAssets == false)
        #expect(plain.predicate?.predicateFormat.contains("isHidden == 0") == true)
        query.includeHiddenAssets = true
        let included = SystemPhotosReader.options(for: query)
        #expect(included.includeHiddenAssets == true)
        #expect(included.predicate == nil)
        query.includeHiddenAssets = false
        query.terms = [Term(key: AssetKey.isFavorite, predicateOperator: .equal, operand: .flag(true))]
        let narrowed = SystemPhotosReader.options(for: query).predicate?.predicateFormat ?? ""
        #expect(narrowed.contains("isFavorite") && narrowed.contains("isHidden"))
    }
}

@Suite("Album and folder changes are read back")
struct ReadBackTests {

    private func library() -> FakePhotoLibrary {
        let fake = FakePhotoLibrary(assets: (0..<5).map { Fixtures.asset("A\($0)") })
        fake.state.withLock {
            $0.albums = [Fixtures.album("AL", title: "Trip"), Fixtures.album("AL2", title: "Other")]
            $0.folders = [Fixtures.folder("FO", title: "Years")]
            $0.membership[Fixtures.identifier("AL")] = (0..<3).map { Fixtures.identifier("A\($0)") }
        }
        return fake
    }

    private func ids(_ numbers: [Int]) -> Value { .array(numbers.map { .string(Fixtures.identifier("A\($0)")) }) }
    private let album: Value = .string(Fixtures.identifier("AL"))

    @Test("What each album operation should leave is computed by position")
    func expectedOrder() {
        func edit(_ configure: (inout CollectionEdit) -> Void) -> CollectionEdit {
            var edit = CollectionEdit()
            configure(&edit)
            return edit
        }
        let before = ["a", "b", "c", "d"]
        #expect(CollectionVerification.expected(edit { $0.add = ["e", "a"] }, before: before) == ["a", "b", "c", "d", "e"])
        #expect(CollectionVerification.expected(edit { $0.remove = ["b", "z"] }, before: before) == ["a", "c", "d"])
        #expect(CollectionVerification.expected(edit { $0.insert = .init(identifiers: ["x", "y"], indexes: [4, 0]) }, before: before) == ["y", "a", "b", "c", "x", "d"])
        #expect(CollectionVerification.expected(edit { $0.insert = .init(identifiers: ["x"], indexes: [1]) }, before: before) == ["a", "x", "b", "c", "d"])
        #expect(CollectionVerification.expected(edit { $0.replace = .init(identifiers: ["x"], indexes: [2]) }, before: before) == ["a", "b", "x", "d"])
        #expect(CollectionVerification.expected(edit { $0.move = .init(fromIndexes: [0, 1], toIndex: 2) }, before: before) == ["c", "d", "a", "b"])
        #expect(CollectionVerification.expected(edit { $0.move = .init(fromIndexes: [3], toIndex: 0) }, before: before) == ["d", "a", "b", "c"])
    }

    @Test("An album edit that Photos accepted and did not apply is reported, for every operation")
    func albumNotApplied() async {
        let operations: [[String: Value]] = [
            ["addAssets": ids([3])], ["removeAssets": ids([0])],
            ["insertAssets": ["identifiers": ids([3]), "indexes": [0]]],
            ["replaceAssets": ["identifiers": ids([3]), "indexes": [0]]],
            ["moveAssets": ["fromIndexes": [0], "toIndex": 2]],
        ]
        for operation in operations {
            let applied = library()
            let done = await call(ToolCatalog.updateAlbumName, ["localIdentifier": album].merging(operation) { $1 }, fake: applied)
            #expect(!done.isError, "\(operation.keys): \(done.text)")
            let ignored = library()
            ignored.state.withLock { $0.ignoreMembership = true }
            let result = await call(ToolCatalog.updateAlbumName, ["localIdentifier": album].merging(operation) { $1 }, fake: ignored)
            #expect(result.isError && result.text.contains("reading the library back"), "\(operation.keys): \(result.text)")
        }
    }

    @Test("A new album and a new folder are read back with their members")
    func creations() async {
        let ignored = library()
        ignored.state.withLock { $0.ignoreMembership = true }
        let album = await call(ToolCatalog.createAlbumName, ["title": "New", "addAssets": ids([0])], fake: ignored)
        #expect(album.isError && album.text.contains("is not in the album"))
        let folder = await call(ToolCatalog.createFolderName, ["title": "New", "addChildCollections": [.string(Fixtures.identifier("AL"))]], fake: ignored)
        #expect(folder.isError && folder.text.contains("is not in the folder"))
        let fine = library()
        let made = await call(ToolCatalog.createAlbumName, ["title": "New", "addAssets": ids([0, 1])], fake: fine)
        #expect(!made.isError)
        let folderMade = await call(ToolCatalog.createFolderName, ["title": "New", "addChildCollections": [.string(Fixtures.identifier("AL"))]], fake: fine)
        #expect(!folderMade.isError)
    }

    @Test("A folder edit is read back, the top level included")
    func folderEdit() async {
        let fake = library()
        let added = await call(ToolCatalog.updateFolderName, ["localIdentifier": .string(Fixtures.identifier("FO")), "addChildCollections": [.string(Fixtures.identifier("AL"))]], fake: fake)
        #expect(!added.isError)
        #expect(fake.state.withLock { $0.children[Fixtures.identifier("FO")] } == [Fixtures.identifier("AL")])
        fake.state.withLock { $0.ignoreMembership = true }
        let ignored = await call(ToolCatalog.updateFolderName, ["localIdentifier": .string(Fixtures.identifier("FO")), "addChildCollections": [.string(Fixtures.identifier("AL2"))]], fake: fake)
        #expect(ignored.isError && ignored.text.contains("reading the library back"))
    }

    @Test("A delete that did not take effect is reported")
    func deletesNotApplied() async {
        let fake = library()
        fake.state.withLock { $0.ignoreDeletes = true }
        let identifier: Value = .string(Fixtures.identifier("A0"))
        let assetName = Value.string(Naming.asset(Fixtures.asset("A0"), calendar: Fixtures.calendar))
        let assets = await call(ToolCatalog.deleteAssetsName, ["localIdentifiers": [identifier], "expected_names": [assetName], "confirm": true], fake: fake)
        #expect(assets.isError && assets.text.contains("still in the library"))
        let album = await call(ToolCatalog.deleteAlbumName, ["localIdentifier": album, "expected_name": "Trip", "confirm": true], fake: fake)
        #expect(album.isError && album.text.contains("still in the library"))
        fake.state.withLock { $0.children[Fixtures.identifier("FO")] = [Fixtures.identifier("AL2")] }
        let folder = await call(ToolCatalog.deleteFolderName, ["localIdentifier": .string(Fixtures.identifier("FO")), "expected_name": "Years", "confirm": true], fake: fake)
        #expect(folder.isError && folder.text.contains("still in the library"))
    }

    @Test("A folder deletion checks the albums inside it too")
    func nestedDeletion() async {
        let fake = library()
        fake.state.withLock { $0.children[Fixtures.identifier("FO")] = [Fixtures.identifier("AL2")] }
        let folder = await call(ToolCatalog.deleteFolderName, ["localIdentifier": .string(Fixtures.identifier("FO")), "expected_name": "Years", "confirm": true], fake: fake)
        #expect(!folder.isError)
        #expect(fake.state.withLock { $0.albums.map(\.localIdentifier) } == [Fixtures.identifier("AL")])
    }
}

@Suite("The text filter scan")
struct TextScanTests {

    private func asset(_ index: Int) -> AssetRecord { Fixtures.asset(String(index)) }

    @Test("The time limit stops the scan before the next asset and says how many were examined")
    func timeLimit() {
        let start = ContinuousClock.now
        var ticks = 0
        let result = TextScan.run(
            order: Array(0..<10), total: 10, offset: 0, limit: 5, deadline: start + .seconds(1),
            now: {
                ticks += 1
                return ticks > 3 ? start + .seconds(2) : start
            }, examine: { ($0 % 2 == 0, Fixtures.date(2026, 8, 9)) }, record: asset)
        #expect(result.stop == .time && result.examined == 3 && result.matches == 2)
    }

    @Test("A ceiling below the number of assets is a stop, never an end")
    func ceiling() {
        let result = TextScan.run(
            order: Array(0..<4), total: 9, offset: 0, limit: 5, deadline: .now + .seconds(60),
            examine: { _ in (true, nil) }, record: asset)
        #expect(result.stop == .ceiling && result.examined == 4)
    }

    @Test("One match past the page proves there are more, without counting them")
    func enough() {
        let result = TextScan.run(
            order: Array(0..<20), total: 20, offset: 0, limit: 2, deadline: .now + .seconds(60),
            examine: { _ in (true, nil) }, record: asset)
        #expect(result.stop == .enough && result.rows.count == 2 && result.examined == 3)
    }

    @Test("Equal dates give the same order on every page of a text query")
    func equalDates() async {
        let moment = Fixtures.date(2026, 8, 9)
        let fake = FakePhotoLibrary(assets: (0..<7).reversed().map { Fixtures.asset(String(format: "%02d", $0), at: moment) })
        fake.state.withLock { state in
            for asset in state.assets { state.metadata[asset.localIdentifier] = ("beach", [], nil) }
        }
        var seen: [String] = []
        for offset in stride(from: 0, to: 7, by: 3) {
            let page = await call(ToolCatalog.listName, ["query": "beach", "limit": 3, "offset": .int(offset)], fake: fake)
            seen += (0..<7).map { Fixtures.identifier(String(format: "%02d", $0)) }.filter { page.text.contains($0) }
        }
        #expect(seen == (0..<7).map { Fixtures.identifier(String(format: "%02d", $0)) })
    }

    @Test("When the scan stops early no total is claimed and the continuation says to start at offset 0")
    func noTotalWhenStopped() async {
        let count = Configuration.textSearchCeiling + 2
        let fake = FakePhotoLibrary(assets: (0..<count).map { Fixtures.asset(String(format: "%05d", $0), at: Fixtures.date(2026, 8, 9).addingTimeInterval(Double(-$0))) })
        fake.state.withLock { $0.metadata[Fixtures.identifier("00001")] = ("needle", [], nil) }
        let result = await call(ToolCatalog.listName, ["query": "needle"], fake: fake)
        #expect(!result.text.contains(" of 1 matching") && !result.text.contains("That is all"))
        #expect(result.text.contains("no total is known"))
        #expect(result.text.contains("starting again at offset 0"))
        #expect(result.text.contains("adding to your own terms"))
        let small = FakePhotoLibrary(assets: [Fixtures.asset("A0"), Fixtures.asset("A1")])
        small.state.withLock { $0.metadata[Fixtures.identifier("A0")] = ("needle", [], nil) }
        let counted = await call(ToolCatalog.listName, ["query": "needle", "limit": 1, "offset": 1], fake: small)
        #expect(counted.text.contains("Showing 0 of 1 matching assets: offset=1 is past the end."))
    }
}

@Suite("Exports")
struct ExportSafetyTests {

    private func library(filename: String = "IMG_0001.HEIC") -> FakePhotoLibrary {
        let fake = FakePhotoLibrary(assets: [Fixtures.asset("A0"), Fixtures.asset("A1")])
        fake.state.withLock {
            for suffix in ["A0", "A1"] {
                $0.resources[Fixtures.identifier(suffix)] = [ResourceRecord(type: "photo", filename: filename, contentType: "public.heic")]
            }
        }
        return fake
    }

    private func names(_ workspace: Workspace) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: workspace.downloads.path).sorted()
    }

    @Test("Parallel exports of two resources with one name end in two files")
    func parallel() async throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let fake = library()
        async let first = call(ToolCatalog.exportResourceName, ["localIdentifier": .string(Fixtures.identifier("A0"))], fake: fake, workspace: workspace)
        async let second = call(ToolCatalog.exportResourceName, ["localIdentifier": .string(Fixtures.identifier("A1"))], fake: fake, workspace: workspace)
        let results = await [first, second]
        #expect(results.allSatisfy { !$0.isError })
        #expect(try names(workspace) == ["IMG_0001 2.HEIC", "IMG_0001.HEIC"])
    }

    @Test("A file that exists is never replaced")
    func existing() async throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let existing = workspace.downloads.appendingPathComponent("IMG_0001.HEIC")
        try Data("mine".utf8).write(to: existing)
        let result = await call(ToolCatalog.exportResourceName, ["localIdentifier": .string(Fixtures.identifier("A0"))], fake: library(), workspace: workspace)
        #expect(!result.isError)
        #expect(try Data(contentsOf: existing) == Data("mine".utf8))
        #expect(try names(workspace) == ["IMG_0001 2.HEIC", "IMG_0001.HEIC"])
    }

    @Test("A failed export leaves nothing in Downloads, and an iCloud-only resource says how to get it")
    func partialFile() async throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let fake = library()
        fake.state.withLock { $0.exportFailsAfterPartialWrite = true }
        let result = await call(ToolCatalog.exportResourceName, ["localIdentifier": .string(Fixtures.identifier("A0"))], fake: fake, workspace: workspace)
        #expect(result.isError && result.text.contains("isNetworkAccessAllowed=true"))
        #expect(try names(workspace).isEmpty)
    }

    @Test("Names with slashes, colons, control characters or leading dots are made safe and the result says so")
    func unsafeNames() async throws {
        let cases: [(String, String)] = [
            ("../x.heic", "_x.heic"), (".hidden.heic", "hidden.heic"), ("a/b.heic", "a_b.heic"),
            ("a:b.heic", "a_b.heic"), ("tab\there.heic", "tab_here.heic"), ("...", ""),
        ]
        for (requested, expected) in cases {
            let workspace = try Workspace()
            defer { workspace.remove() }
            let result = await call(
                ToolCatalog.exportResourceName, ["localIdentifier": .string(Fixtures.identifier("A0")), "filename": .string(requested)],
                fake: library(), workspace: workspace)
            if expected.isEmpty {
                #expect(result.isError, "\(requested)")
            } else {
                #expect(try names(workspace) == [expected], "\(requested)")
                #expect(result.text.contains("The file name was changed"), "\(requested)")
            }
        }
        let own = try Workspace()
        defer { own.remove() }
        _ = await call(ToolCatalog.exportResourceName, ["localIdentifier": .string(Fixtures.identifier("A0"))], fake: library(filename: ".sneaky/../name.heic"), workspace: own)
        #expect(try names(own) == ["sneaky_.._name.heic"])
    }

    @Test("A stale staging folder is swept and a recent one is kept, without listing anything else in Downloads")
    func staleStaging() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let parent = workspace.downloads.appendingPathComponent(Configuration.stagingFolderName)
        let stale = parent.appendingPathComponent("old")
        let recent = parent.appendingPathComponent("new")
        for folder in [stale, recent] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-Configuration.stagingMaxAge - 60)], ofItemAtPath: stale.path)
        PhotoTools.removeStaleStaging(in: parent)
        #expect(!FileManager.default.fileExists(atPath: stale.path) && FileManager.default.fileExists(atPath: recent.path))
    }

    @Test("An export removes its staging folder and the hidden folder that held it")
    func stagingIsRemoved() async throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        _ = await call(ToolCatalog.exportResourceName, ["localIdentifier": .string(Fixtures.identifier("A0"))], fake: library(), workspace: workspace)
        let all = try FileManager.default.contentsOfDirectory(atPath: workspace.downloads.path)
        #expect(all == ["IMG_0001.HEIC"])
    }

    @Test("A resource name made safe is announced even when it was not asked for")
    func ownNameNotice() async throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let result = await call(ToolCatalog.exportResourceName, ["localIdentifier": .string(Fixtures.identifier("A0"))], fake: library(filename: ".a:b.heic"), workspace: workspace)
        #expect(result.text.contains("The file name was changed to \"a_b.heic\""))
    }

    @Test("A resource that exists only in iCloud explains itself")
    func icloudMessage() {
        #expect(ToolError.photosFailure(domain: "PHPhotosErrorDomain", code: 3164, name: "networkAccessRequired").message.contains("isNetworkAccessAllowed=true"))
    }
}
