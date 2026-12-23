import Foundation
import Photos
import Testing

@testable import PhotosMCPCore

@Suite("Arguments, paths and settings")
struct ArgumentsTests {

    @Test("Every key of the typed predicate becomes a predicate Foundation can build")
    func predicatesBuild() {
        for key in AssetKey.allCases {
            let operand: Operand =
                switch key.kind {
                case .text: .text("x")
                case .date: .date(Fixtures.date(2026, 8, 9))
                case .number: .number(1)
                case .integer: .integer(1)
                case .flag: .flag(true)
                case .mediaType: .names(["image"])
                case .mediaSubtypes: .names(["photoLive", "photoHDR"])
                }
            for predicateOperator in key.kind.operators {
                let predicate = PhotoMapping.predicate(Term(key: key, predicateOperator: predicateOperator, operand: operand))
                #expect(predicate.predicateFormat.contains(key.rawValue), "\(key) \(predicateOperator)")
            }
        }
        let live = PhotoMapping.predicate(Term(key: AssetKey.mediaSubtypes, predicateOperator: .hasAnyOf, operand: .names(["photoLive"])))
        #expect(live.predicateFormat == "mediaSubtypes & 8 != 0")
    }

    @Test("Every name the schemas offer is one the Photos mapping knows")
    func namesAreMapped() {
        #expect(PhotoMapping.mediaTypes.map(\.0) == PhotoNames.mediaType)
        #expect(PhotoMapping.mediaSubtypes.map(\.0) == PhotoNames.mediaSubtypes)
        #expect(PhotoMapping.resourceTypes.map(\.0) == PhotoNames.resourceType)
        #expect(PhotoMapping.assetCollectionSubtypes.map(\.0).filter { $0 != "smartAlbumAllHidden" } == PhotoNames.assetCollectionSubtype)
        #expect(PhotoMapping.collectionListSubtypes.map(\.0) == PhotoNames.collectionListSubtype)
        #expect(PhotoMapping.collectionEditOperations.map(\.0) == PhotoNames.collectionEditOperations)
        #expect(PhotoMapping.sourceTypes.map(\.0) == PhotoNames.sourceType)
        #expect(PhotoMapping.burstSelectionTypes.map(\.0) == PhotoNames.burstSelectionTypes)
    }

    @Test("A path is canonicalised before it is compared, so a sibling, a parent or a link cannot slip out of Downloads")
    func downloadsFolder() throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let sibling = workspace.root.appendingPathComponent("Downloads-old")
        try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: workspace.downloads.appendingPathComponent("link"), withDestinationURL: workspace.imports)
        let folder = DownloadsFolder(url: workspace.downloads)
        #expect(throws: ToolError.self) { try folder.resolve(sibling.appendingPathComponent("a.heic").path, argument: "fileURL") }
        #expect(throws: ToolError.self) { try folder.resolve(workspace.downloads.path + "/link/a.heic", argument: "fileURL") }
        #expect(throws: ToolError.self) { try folder.resolve(workspace.downloads.path + "/../Imports/a.heic", argument: "fileURL") }
        #expect(throws: ToolError.self) { try folder.resolve(workspace.downloads.path, argument: "fileURL") }
        #expect(throws: ToolError.self) { try folder.resolve("relative.heic", argument: "fileURL") }
        #expect((try? folder.resolve(workspace.downloads.path + "/a.heic", argument: "fileURL")) != nil)
    }

    @Test("Dates that do not exist are refused, never moved")
    func dates() {
        for text in ["2026-02-30", "2026-08-12T25:00", "10/08/2026", "2026-08-12T09:00:00+02:00x"] {
            #expect(throws: ToolError.self) { try DateParsing.parse(text, argument: "creationDate", calendar: Fixtures.calendar) }
        }
        #expect((try? DateParsing.parse("2026-08-12T09:00:00+02:00", argument: "x", calendar: Fixtures.calendar)) != nil)
    }
}
