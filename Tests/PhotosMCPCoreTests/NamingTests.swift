import Foundation
import Testing

@testable import PhotosMCPCore

@Suite("Names a person knows beside every identifier")
struct NamingTests {

    private func asset(caption: String? = nil, filename: String? = "IMG_0042.HEIC") -> AssetRecord {
        AssetRecord(
            localIdentifier: "ID/1", creationDate: Fixtures.date(2026, 8, 12, 9, 30), originalFilename: filename, caption: caption)
    }

    @Test("An asset is its original file name and its date, and its caption when it has one")
    func assetName() {
        #expect(Naming.asset(asset(), calendar: Fixtures.calendar) == "IMG_0042.HEIC, 2026-08-12 09:30")
        #expect(Naming.asset(asset(caption: "Sunset"), calendar: Fixtures.calendar) == "IMG_0042.HEIC, 2026-08-12 09:30, caption: Sunset")
        #expect(Naming.asset(asset(caption: ""), calendar: Fixtures.calendar) == "IMG_0042.HEIC, 2026-08-12 09:30")
    }

    @Test("A long caption is cut at the same place everywhere, and its line breaks become spaces")
    func captionCut() {
        let long = String(repeating: "a", count: Configuration.nameCaptionWidth + 10)
        let name = Naming.asset(asset(caption: long), calendar: Fixtures.calendar)
        #expect(name.hasSuffix(String(repeating: "a", count: Configuration.nameCaptionWidth) + "…"))
        #expect(Naming.asset(asset(caption: "one\ntwo"), calendar: Fixtures.calendar).hasSuffix("caption: one two"))
    }

    @Test("An asset without a file name or a date is still told apart by what it is")
    func unnamed() {
        let bare = AssetRecord(localIdentifier: "ID/2", mediaType: "video")
        #expect(Naming.asset(bare, calendar: Fixtures.calendar) == "unnamed video, no date")
    }

    @Test("The time zone of the calendar decides the clock time")
    func timeZone() {
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .gmt
        #expect(Naming.asset(asset(), calendar: tokyo) == "IMG_0042.HEIC, 2026-08-12 22:30")
    }

    @Test("An album or a folder is its path, which ends in its title")
    func collectionName() {
        let album = CollectionRecord(localIdentifier: "A", localizedTitle: "Italy", path: "Trips/2026/Italy")
        #expect(Naming.collection(album) == "Trips/2026/Italy")
        #expect(Naming.collection(CollectionRecord(localIdentifier: "B", localizedTitle: "Favorites")) == "Favorites")
        let root = CollectionRecord(
            localIdentifier: "R", kind: CollectionRecord.collectionListKind, localizedTitle: nil, collectionListSubtype: "rootFolder")
        #expect(Naming.collection(root) == "top level")
        #expect(Naming.collection(CollectionRecord(localIdentifier: "C", localizedTitle: nil)) == "untitled album")
    }

    @Test("Names are compared ignoring letter case and surrounding spaces, and nothing else")
    func comparison() {
        #expect(Naming.matches("  trips/2026/ITALY ", "Trips/2026/Italy"))
        #expect(!Naming.matches("Trips/2026", "Trips/2026/Italy"))
        #expect(!Naming.matches("IMG_1.HEIC,  2026", "IMG_1.HEIC, 2026"))
    }

    @Test("Every result row carries its name beside its identifier")
    func rowsCarryNames() async {
        let fake = FakePhotoLibrary(assets: [Fixtures.asset("A")])
        fake.state.withLock { $0.albums = [Fixtures.album("AL", title: "Trip")] }
        let assets = await call(ToolCatalog.listName, fake: fake)
        #expect(assets.text.contains("\"name\":\"IMG_A.HEIC, 2026-08-09 12:00\""))
        #expect(assets.objects == [TouchedObject(name: "IMG_A.HEIC, 2026-08-09 12:00", identifier: Fixtures.identifier("A"))])
        let albums = await call(ToolCatalog.listAlbumsName, fake: fake)
        #expect(albums.text.contains("\"name\":\"Trip\""))
        #expect(albums.objects == [TouchedObject(name: "Trip", identifier: Fixtures.identifier("AL"))])
    }

    @Test("Mapped identifiers and changed objects are named, and a deleted object says why it is not")
    func mappingsAndChangesAreNamed() async {
        let fake = FakePhotoLibrary(assets: [Fixtures.asset("a")])
        let mapped = await call(ToolCatalog.mapIdentifiersName, ["localIdentifiers": [.string(Fixtures.identifier("a")), "gone"]], fake: fake)
        #expect(mapped.text.contains("\"name\":\"IMG_a.HEIC, 2026-08-09 12:00\""))
        #expect(mapped.text.contains("no object with this identifier is visible to this call"))
        let changes = await call(ToolCatalog.listChangesName, ["changeToken": "token-now"], fake: fake)
        #expect(changes.text.contains("\"inserted\":[{"))
    }

    @Test("Every tool has a title, a declared effect and a kind of object")
    func declarations() {
        for tool in ToolCatalog.all() {
            #expect(tool.title?.isEmpty == false, "\(tool.name)")
            #expect(!tool.objectKind.isEmpty, "\(tool.name)")
        }
        let titles = ToolCatalog.all().compactMap(\.title)
        #expect(Set(titles).count == titles.count)
    }

    @Test("The tools that can download from iCloud say so in their hints and descriptions")
    func iCloudIsDeclared() {
        for name in [ToolCatalog.getImageName, ToolCatalog.exportResourceName] {
            let tool = ToolCatalog.all().first { $0.name == name }
            #expect(tool?.annotations.openWorldHint == true, "\(name)")
            #expect(tool?.description?.contains("iCloud") == true, "\(name)")
        }
        #expect(ToolCatalog.editAsset.description?.contains("iCloud") == true)
        let local = ToolCatalog.all().filter { $0.annotations.openWorldHint == true }.map(\.name)
        #expect(Set(local) == [ToolCatalog.getImageName, ToolCatalog.exportResourceName, ToolCatalog.editAssetName])
    }
}
