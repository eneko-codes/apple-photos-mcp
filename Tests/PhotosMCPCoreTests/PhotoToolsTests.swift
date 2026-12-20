import Foundation
import Testing

@testable import PhotosMCPCore

struct Workspace {
    let root: URL
    let downloads: URL
    let imports: URL

    init() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("photos-test-\(UUID().uuidString)")
        root = base
        downloads = base.appendingPathComponent("Downloads")
        imports = base.appendingPathComponent("Imports")
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: imports, withIntermediateDirectories: true)
    }

    func file(_ name: String, in folder: URL? = nil) throws -> String {
        let url = (folder ?? downloads).appendingPathComponent(name)
        try Data("pixels".utf8).write(to: url)
        return url.path
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
}

func call(
    _ name: String, _ arguments: [String: Value] = [:], fake: FakePhotoLibrary, workspace: Workspace? = nil,
    timeout: Duration = Configuration.callTimeout
) async -> ToolOutput {
    let tools = PhotoTools(
        library: fake.library,
        downloads: DownloadsFolder(url: workspace?.downloads ?? URL(fileURLWithPath: "/nonexistent-downloads")),
        calendar: Fixtures.calendar, timeout: timeout)
    return await tools.handle(.init(name: name, arguments: arguments))
}

@Suite("Tools")
struct PhotoToolsTests {

    private func library(_ count: Int = 3) -> FakePhotoLibrary {
        FakePhotoLibrary(assets: (0..<count).map { Fixtures.asset("A\($0)", at: Fixtures.date(2026, 8, 9).addingTimeInterval(Double(-$0 * 60))) })
    }

    @Test("photos_status answers without asking for access")
    func statusNeverAsks() async {
        let fake = FakePhotoLibrary(authorization: .notDetermined)
        let result = await call(ToolCatalog.statusName, fake: fake)
        #expect(!result.isError)
        #expect(result.text.contains("No Photos access"))
        #expect(fake.state.withLock { $0.requested } == 0)
    }

    @Test("Any other tool asks once and is refused with the way to grant access")
    func deniedAccess() async {
        let fake = FakePhotoLibrary(authorization: .notDetermined)
        let result = await call(ToolCatalog.listName, fake: fake)
        #expect(result.isError)
        #expect(fake.state.withLock { $0.requested } == 1)
        #expect(result.text.contains("photos_status"))
    }

    @Test("Limited access is announced before the data")
    func limitedAccess() async {
        let fake = FakePhotoLibrary(assets: [Fixtures.asset("A")], authorization: .limited)
        let result = await call(ToolCatalog.listName, fake: fake)
        #expect(result.text.hasPrefix("NOTE: Photos access is a LIMITED SELECTION"))
    }

    @Test("A hidden asset is listed only with includeHiddenAssets, and named by identifier only with it too")
    func hiddenAssets() async {
        let fake = FakePhotoLibrary(assets: [Fixtures.asset("A"), Fixtures.asset("H", hidden: true)])
        let plain = await call(ToolCatalog.listName, fake: fake)
        #expect(plain.text.contains(Fixtures.identifier("A")) && !plain.text.contains(Fixtures.identifier("H")))
        let included = await call(ToolCatalog.listName, ["includeHiddenAssets": true], fake: fake)
        #expect(included.text.contains(Fixtures.identifier("H")))
        let byIdentifier = await call(ToolCatalog.getName, ["localIdentifier": .string(Fixtures.identifier("H"))], fake: fake)
        #expect(byIdentifier.isError && byIdentifier.text.contains("includeHiddenAssets=true"))
        let image = await call(ToolCatalog.getImageName, ["localIdentifier": .string(Fixtures.identifier("H"))], fake: fake)
        #expect(image.isError)
        let shown = await call(
            ToolCatalog.getName, ["localIdentifier": .string(Fixtures.identifier("H")), "includeHiddenAssets": true], fake: fake)
        #expect(!shown.isError)
    }

    @Test("Typed predicate terms filter, and a term that does not fit its key is refused")
    func predicates() async {
        let fake = FakePhotoLibrary(assets: [
            Fixtures.asset("A", favorite: true), Fixtures.asset("B"), Fixtures.asset("V", mediaType: "video"),
        ])
        let favorites = await call(
            ToolCatalog.listName,
            ["predicate": [["key": "isFavorite", "operator": "equal", "value": true]]], fake: fake)
        #expect(favorites.text.contains(Fixtures.identifier("A")) && !favorites.text.contains(Fixtures.identifier("B")))
        let videos = await call(
            ToolCatalog.listName,
            ["predicate": [["key": "mediaType", "operator": "in", "value": ["video"]]]], fake: fake)
        #expect(videos.text.contains(Fixtures.identifier("V")) && !videos.text.contains(Fixtures.identifier("A")))
        for bad: Value in [
            ["key": "caption", "operator": "equal", "value": "x"],
            ["key": "isFavorite", "operator": "lessThan", "value": true],
            ["key": "isFavorite", "operator": "equal", "value": "yes"],
            ["key": "mediaType", "operator": "equal", "value": "photo"],
            ["key": "creationDate", "operator": "lessThan", "value": "2026-02-30"],
            ["key": "mediaSubtypes", "operator": "equal", "value": ["photoLive"]],
        ] {
            let refused = await call(ToolCatalog.listName, ["predicate": [bad]], fake: fake)
            #expect(refused.isError, "\(bad)")
        }
    }

    @Test("Conflicting source arguments and unknown arguments are refused")
    func refusals() async {
        let fake = library()
        let both = await call(ToolCatalog.listName, ["assetCollection": "x", "burstIdentifier": "y"], fake: fake)
        #expect(both.isError)
        let keyOnly = await call(ToolCatalog.listName, ["fetchKeyAssets": true], fake: fake)
        #expect(keyOnly.isError)
        let unknown = await call(ToolCatalog.listName, ["q": "beach"], fake: fake)
        #expect(unknown.isError && unknown.text.contains("Not an argument"))
    }

    @Test("photos_get returns the record and a page of albums")
    func getRecord() async {
        let fake = library()
        let result = await call(ToolCatalog.getName, ["localIdentifier": .string(Fixtures.identifier("A0"))], fake: fake)
        #expect(!result.isError)
        #expect(result.text.contains("\"keywords\":[\"trip\"]"))
        #expect(result.text.contains("\"allowedEditOperations\""))
    }

    @Test("photos_get_image returns one image block and a line about it")
    func image() async {
        let result = await call(
            ToolCatalog.getImageName,
            ["localIdentifier": .string(Fixtures.identifier("A0")), "targetSize": ["width": 2000, "height": 100]], fake: library())
        #expect(!result.isError)
        #expect(result.content.count == 2)
        guard case .image(_, let mime) = result.content[1] else { Issue.record("no image block"); return }
        #expect(mime == "image/jpeg")
        #expect(result.text.contains("targetSize.width=2000 is outside 1–1568; 1568 was used."))
    }

    @Test("Export goes straight into Downloads, keeps the file name and numbers a taken one, never overwriting")
    func export() async throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let fake = library()
        fake.state.withLock {
            $0.resources[Fixtures.identifier("A0")] = [
                ResourceRecord(type: "photo", filename: "IMG_0001.HEIC", contentType: "public.heic", dataSize: 8),
                ResourceRecord(type: "adjustmentData", filename: "Adjustments.plist", contentType: "com.apple.property-list"),
            ]
        }
        let arguments: [String: Value] = ["localIdentifier": .string(Fixtures.identifier("A0"))]
        let first = await call(ToolCatalog.exportResourceName, arguments, fake: fake, workspace: workspace)
        let second = await call(ToolCatalog.exportResourceName, arguments, fake: fake, workspace: workspace)
        #expect(first.text.contains(workspace.downloads.appendingPathComponent("IMG_0001.HEIC").path))
        #expect(second.text.contains(workspace.downloads.appendingPathComponent("IMG_0001 2.HEIC").path))
        let names = try FileManager.default.contentsOfDirectory(atPath: workspace.downloads.path).sorted()
        #expect(names == ["IMG_0001 2.HEIC", "IMG_0001.HEIC"])
        let named = await call(
            ToolCatalog.exportResourceName, ["localIdentifier": arguments["localIdentifier"] ?? "", "filename": "../../escape.heic"],
            fake: fake, workspace: workspace)
        #expect(named.text.contains(workspace.downloads.appendingPathComponent("_.._escape.heic").path))
        let missing = await call(
            ToolCatalog.exportResourceName, ["localIdentifier": arguments["localIdentifier"] ?? "", "type": "pairedVideo"],
            fake: fake, workspace: workspace)
        #expect(missing.isError && missing.text.contains("no resource of type 'pairedVideo'"))
    }

    @Test("Without a Downloads folder an export fails before anything is written")
    func exportWithoutDownloads() async {
        let fake = library()
        fake.state.withLock { $0.resources[Fixtures.identifier("A0")] = [ResourceRecord(type: "photo", filename: "a.heic", contentType: "public.heic")] }
        let result = await call(ToolCatalog.exportResourceName, ["localIdentifier": .string(Fixtures.identifier("A0"))], fake: fake)
        #expect(result.isError)
        #expect(fake.state.withLock { $0.exported }.isEmpty)
    }

    @Test("Imports read files only from the Downloads folder")
    func importScope() async throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let inside = try workspace.file("photo.heic")
        let outside = try workspace.file("secret.heic", in: workspace.imports)
        let fake = library()
        func resources(_ path: String) -> [String: Value] { ["resources": [["type": "photo", "fileURL": .string(path)]]] }
        let allowed = await call(ToolCatalog.createAssetName, resources(inside), fake: fake, workspace: workspace)
        #expect(!allowed.isError)
        let refused = await call(ToolCatalog.createAssetName, resources(outside), fake: fake, workspace: workspace)
        #expect(refused.isError && refused.text.contains("not inside the Downloads folder"))
        let escape = await call(
            ToolCatalog.createAssetName, resources(workspace.downloads.path + "/../Imports/secret.heic"),
            fake: fake, workspace: workspace)
        #expect(escape.isError)
        let link = workspace.downloads.appendingPathComponent("link.heic")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: outside)
        let linked = await call(ToolCatalog.createAssetName, resources(link.path), fake: fake, workspace: workspace)
        #expect(linked.isError)
        let directory = await call(ToolCatalog.createAssetName, resources(workspace.downloads.path), fake: fake, workspace: workspace)
        #expect(directory.isError)
        #expect(fake.state.withLock { $0.created }.count == 1)
    }

    @Test("An update changes what it says and reads it back; one that did not take effect is reported")
    func updateVerified() async {
        let fake = library()
        let arguments: [String: Value] = ["localIdentifiers": [.string(Fixtures.identifier("A0"))], "isFavorite": true, "rating": 4]
        let done = await call(ToolCatalog.updateAssetName, arguments, fake: fake)
        #expect(!done.isError && done.text.contains("\"isFavorite\":true") && done.text.contains("\"rating\":4"))
        fake.state.withLock { $0.updateIgnored = true }
        let ignored = await call(
            ToolCatalog.updateAssetName, ["localIdentifiers": [.string(Fixtures.identifier("A1"))], "isFavorite": true], fake: fake)
        #expect(ignored.isError && ignored.text.contains("reading the library back"))
        let nothing = await call(ToolCatalog.updateAssetName, ["localIdentifiers": [.string(Fixtures.identifier("A1"))]], fake: fake)
        #expect(nothing.isError && nothing.text.contains("No property to change"))
        let badRating = await call(ToolCatalog.updateAssetName, ["localIdentifiers": [.string(Fixtures.identifier("A1"))], "rating": 6], fake: fake)
        #expect(badRating.isError)
        let both = await call(
            ToolCatalog.updateAssetName,
            ["localIdentifiers": [.string(Fixtures.identifier("A1"))], "location": ["latitude": 1, "longitude": 2], "clearLocation": true], fake: fake)
        #expect(both.isError)
        let outOfRange = await call(
            ToolCatalog.updateAssetName,
            ["localIdentifiers": [.string(Fixtures.identifier("A1"))], "location": ["latitude": 91, "longitude": 2]], fake: fake)
        #expect(outOfRange.isError)
    }

    @Test("Revert and every delete need expected names and confirm=true and touch nothing without them")
    func confirmations() async {
        let fake = library()
        fake.state.withLock { $0.albums = [Fixtures.album("AL", title: "Trip")]; $0.folders = [Fixtures.folder("FO", title: "Years")] }
        let identifier: Value = .string(Fixtures.identifier("A0"))
        let assetName = Value.string(assetName("A0"))
        for (name, arguments): (String, [String: Value]) in [
            (ToolCatalog.revertAssetName, ["localIdentifier": identifier, "expected_name": assetName]),
            (ToolCatalog.deleteAssetsName, ["localIdentifiers": [identifier], "expected_names": [assetName]]),
            (ToolCatalog.deleteAlbumName, ["localIdentifier": .string(Fixtures.identifier("AL")), "expected_name": "Trip"]),
            (ToolCatalog.deleteFolderName, ["localIdentifier": .string(Fixtures.identifier("FO")), "expected_name": "Years"]),
        ] {
            let refused = await call(name, arguments, fake: fake)
            #expect(refused.isError && refused.text.contains("requires confirm=true"), "\(name)")
            let falsy = await call(name, arguments.merging(["confirm": false]) { $1 }, fake: fake)
            #expect(falsy.isError, "\(name)")
        }
        #expect(fake.state.withLock { $0.deleted }.isEmpty)
        #expect(fake.state.withLock { $0.albums.count + $0.folders.count + $0.assets.count } == 5)
        let deleted = await call(
            ToolCatalog.deleteAssetsName, ["localIdentifiers": [identifier], "expected_names": [assetName], "confirm": true], fake: fake)
        #expect(!deleted.isError && fake.state.withLock { $0.deleted } == [Fixtures.identifier("A0")])
        let folder = await call(
            ToolCatalog.deleteFolderName,
            ["localIdentifier": .string(Fixtures.identifier("FO")), "expected_name": "Years", "confirm": true], fake: fake)
        #expect(folder.text.hasPrefix("Showing 1–1 of 3 albums and folders that were inside. The rest were deleted too and cannot be read again."))
    }

    private func assetName(_ suffix: String) -> String {
        Naming.asset(Fixtures.asset(suffix), calendar: Fixtures.calendar)
    }

    @Test("A name that is not the present one leaves everything as it was and says both names")
    func nameMismatch() async {
        let fake = library()
        fake.state.withLock { $0.albums = [Fixtures.album("AL", title: "Trip")]; $0.folders = [Fixtures.folder("FO", title: "Years")] }
        let identifier: Value = .string(Fixtures.identifier("A0"))
        let wrong = Value.string("IMG_other.HEIC, 2026-08-09 12:00")
        let cases: [(String, [String: Value])] = [
            (ToolCatalog.revertAssetName, ["localIdentifier": identifier, "expected_name": wrong, "confirm": true]),
            (ToolCatalog.deleteAssetsName, ["localIdentifiers": [identifier], "expected_names": [wrong], "confirm": true]),
            (ToolCatalog.deleteAlbumName, ["localIdentifier": .string(Fixtures.identifier("AL")), "expected_name": "Holiday", "confirm": true]),
            (ToolCatalog.deleteFolderName, ["localIdentifier": .string(Fixtures.identifier("FO")), "expected_name": "Decades", "confirm": true]),
        ]
        for (name, arguments) in cases {
            let refused = await call(name, arguments, fake: fake)
            #expect(refused.isError && refused.text.contains("Nothing was changed"), "\(name)")
            #expect(refused.text.contains("IMG_A0.HEIC") || refused.text.contains("Trip") || refused.text.contains("Years"), "\(name)")
            #expect(refused.objects.count == 1, "\(name)")
        }
        let few = await call(
            ToolCatalog.deleteAssetsName, ["localIdentifiers": [identifier], "expected_names": [], "confirm": true], fake: fake)
        #expect(few.isError && few.text.contains("0 expected_names were given for 1 assets"))
        #expect(fake.state.withLock { $0.deleted }.isEmpty)
        #expect(fake.state.withLock { $0.albums.count + $0.folders.count + $0.assets.count } == 5)
        let loose = await call(
            ToolCatalog.deleteAlbumName,
            ["localIdentifier": .string(Fixtures.identifier("AL")), "expected_name": "  trip ", "confirm": true], fake: fake)
        #expect(!loose.isError)
    }

    @Test("Album and folder tools: one operation at a time, and no change is no call")
    func collectionEdits() async {
        let fake = library()
        fake.state.withLock { $0.albums = [Fixtures.album("AL", title: "Trip")] }
        let identifier = Value.string(Fixtures.identifier("AL"))
        let refused = await call(ToolCatalog.updateAlbumName, ["localIdentifier": identifier, "title": "Holiday"], fake: fake)
        #expect(refused.isError && refused.text.contains(ToolCatalog.renameAlbumName))
        let stillNamed = await call(
            ToolCatalog.renameAlbumName,
            ["localIdentifier": identifier, "expected_name": "Other", "title": "Holiday"], fake: fake)
        #expect(stillNamed.isError && stillNamed.text.contains("Trip") && !stillNamed.text.contains("Holiday"))
        #expect(fake.state.withLock { $0.albums.first?.localizedTitle } == "Trip")
        let renamed = await call(
            ToolCatalog.renameAlbumName,
            ["localIdentifier": identifier, "expected_name": " trip ", "title": "Holiday"], fake: fake)
        #expect(!renamed.isError && renamed.text.contains("Holiday"))
        let two = await call(
            ToolCatalog.updateAlbumName,
            ["localIdentifier": identifier, "addAssets": ["a"], "removeAssets": ["b"]], fake: fake)
        #expect(two.isError && two.text.contains("at most one"))
        let nothing = await call(ToolCatalog.updateAlbumName, ["localIdentifier": identifier], fake: fake)
        #expect(nothing.isError)
        let badMove = await call(
            ToolCatalog.updateAlbumName,
            ["localIdentifier": identifier, "moveAssets": ["fromIndexes": [0, 0], "toIndex": 1]], fake: fake)
        #expect(badMove.isError)
        let created = await call(ToolCatalog.createFolderName, ["title": "Years", "addChildCollections": [identifier]], fake: fake)
        #expect(!created.isError && created.text.contains("PHCollectionList"))
        let blank = await call(ToolCatalog.createAlbumName, ["title": "  "], fake: fake)
        #expect(blank.isError)
    }

    @Test("Renaming a folder needs its present name, and update_folder refuses a title")
    func folderRenaming() async {
        let fake = library()
        fake.state.withLock { $0.folders = [Fixtures.folder("FO", title: "Years")] }
        let identifier = Value.string(Fixtures.identifier("FO"))
        let refused = await call(ToolCatalog.updateFolderName, ["localIdentifier": identifier, "title": "Decades"], fake: fake)
        #expect(refused.isError && refused.text.contains(ToolCatalog.renameFolderName))
        let wrong = await call(
            ToolCatalog.renameFolderName,
            ["localIdentifier": identifier, "expected_name": "Other", "title": "Decades"], fake: fake)
        #expect(wrong.isError && wrong.text.contains("Years"))
        #expect(fake.state.withLock { $0.folders.first?.localizedTitle } == "Years")
        let done = await call(
            ToolCatalog.renameFolderName,
            ["localIdentifier": identifier, "expected_name": "years", "title": "Decades"], fake: fake)
        #expect(!done.isError && done.text.contains("Decades"))
    }

    @Test("Listing folders: children and types cannot be asked together")
    func folders() async {
        let fake = library()
        let both = await call(ToolCatalog.listFoldersName, ["collectionList": "x", "collectionListType": "folder"], fake: fake)
        #expect(both.isError)
        let subtype = await call(ToolCatalog.listFoldersName, ["collectionListSubtype": "rootFolder"], fake: fake)
        #expect(subtype.isError)
    }

    @Test("Identifier mapping takes one direction at a time")
    func mapping() async {
        let fake = library()
        let neither = await call(ToolCatalog.mapIdentifiersName, [:], fake: fake)
        #expect(neither.isError)
        let both = await call(ToolCatalog.mapIdentifiersName, ["localIdentifiers": ["a"], "cloudIdentifiers": ["b"]], fake: fake)
        #expect(both.isError)
        let local = await call(ToolCatalog.mapIdentifiersName, ["localIdentifiers": ["a"]], fake: fake)
        #expect(local.text.contains("cloud-a"))
        let synced = await call(ToolCatalog.mapIdentifiersName, ["localIdentifiers": ["a"], "syncedOnly": true], fake: fake)
        #expect(synced.isError)
    }

    @Test("Change history: no token returns the current one, a token returns changes and says what was cut")
    func changes() async {
        let fake = library()
        let current = await call(ToolCatalog.listChangesName, [:], fake: fake)
        #expect(current.text.contains("\"currentChangeToken\":\"token-now\"") && current.text.contains("current change token"))
        let since = await call(ToolCatalog.listChangesName, ["changeToken": "token-now"], fake: fake)
        #expect(since.text.contains("More changes exist") && since.text.contains("are cut"))
    }

    @Test("An edit needs its rendered file inside Downloads, valid base64 data, the asset's name and confirm")
    func editScope() async throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let fake = library()
        let file = try workspace.file("render.jpg")
        let arguments: [String: Value] = [
            "localIdentifier": .string(Fixtures.identifier("A0")), "fileURL": .string(file),
            "formatIdentifier": "com.example.app", "formatVersion": "1.0", "data": .string(Data("adjust".utf8).base64EncodedString()),
            "expected_name": .string(assetName("A0")), "confirm": true,
        ]
        let done = await call(ToolCatalog.editAssetName, arguments, fake: fake, workspace: workspace)
        #expect(!done.isError && fake.state.withLock { $0.edited }.first?.data == Data("adjust".utf8))
        let badData = await call(ToolCatalog.editAssetName, arguments.merging(["data": "not base64!"]) { $1 }, fake: fake, workspace: workspace)
        #expect(badData.isError)
        let outside = try workspace.file("render.jpg", in: workspace.imports)
        let refused = await call(ToolCatalog.editAssetName, arguments.merging(["fileURL": .string(outside)]) { $1 }, fake: fake, workspace: workspace)
        #expect(refused.isError)
        let unconfirmed = await call(ToolCatalog.editAssetName, arguments.merging(["confirm": false]) { $1 }, fake: fake, workspace: workspace)
        #expect(unconfirmed.isError && unconfirmed.text.contains("requires confirm=true"))
        let renamed = await call(
            ToolCatalog.editAssetName, arguments.merging(["expected_name": "IMG_other.HEIC"]) { $1 }, fake: fake, workspace: workspace)
        #expect(renamed.isError && renamed.text.contains("Nothing was changed"))
        #expect(fake.state.withLock { $0.edited }.count == 1)
    }
}
