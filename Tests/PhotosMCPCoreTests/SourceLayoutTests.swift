import Foundation
import Testing

@Suite("Where the code that changes the library lives")
struct SourceLayoutTests {

    private static let sources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/PhotosMCPCore")

    private func text(_ name: String) throws -> String {
        try String(contentsOf: Self.sources.appendingPathComponent(name), encoding: .utf8)
    }

    private func swiftFiles() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: Self.sources.path).filter { $0.hasSuffix(".swift") }
    }

    @Test("Change requests appear in the editing and the deleting file and nowhere else")
    func changeRequestsStayPut() throws {
        let banned = ["ChangeRequest", "performChanges", "PHAssetCreationRequest", "PHContentEditingOutput"]
        for file in try swiftFiles() where !["PhotosEditing.swift", "PhotosDeleting.swift", "ToolCatalog.swift", "Server.swift", "ToolError.swift"].contains(file) {
            let content = try text(file)
            for token in banned {
                #expect(!content.contains(token), "\(file) mentions \(token)")
            }
        }
    }

    @Test("LibraryFetch.swift alone fetches assets, albums and folders and decides what a fetch excludes")
    func onlyLibraryFetchFetches() throws {
        for file in try swiftFiles() where file != "LibraryFetch.swift" {
            let content = try text(file)
            #expect(!content.contains(#/\bPH\w+\.fetch/#), "\(file) fetches from Photos: add the fetch to LibraryFetch")
            #expect(!content.contains(#/includeHiddenAssets|\bisHidden\b/#), "\(file) handles hidden state: leave it to PhotoKit")
        }
    }

    @Test("Every fetch of assets takes the options that exclude hidden ones")
    func everyAssetFetchExcludesHidden() throws {
        let source = try text("LibraryFetch.swift")
        let fetches = source.split(separator: "\n").filter { $0.contains("PHAsset.fetch") }
        #expect(!fetches.isEmpty)
        for fetch in fetches {
            #expect(fetch.contains(#/(options|with): assetOptions/#), "Pass assetOptions to this fetch: \(fetch)")
        }
        #expect(source.matches(of: #/includeHiddenAssets|isHidden/#).count == 2, "Only assetOptions(matching:) names hidden state")
    }

    @Test("The editing file deletes nothing and the deleting file creates and edits nothing")
    func editingAndDeletingAreSeparate() throws {
        let editing = try text("PhotosEditing.swift")
        for token in ["deleteAssets(", "deleteAssetCollections", "deleteCollectionLists"] {
            #expect(!editing.contains(token), "PhotosEditing.swift mentions \(token)")
        }
        let deleting = try text("PhotosDeleting.swift")
        for token in [
            "PHAssetChangeRequest(for", "creationRequest", "PHAssetCreationRequest", "changeRequest", "PHAssetCollectionChangeRequest(for",
        ] {
            #expect(!deleting.contains(token), "PhotosDeleting.swift mentions \(token)")
        }
    }

    @Test("No symbol that exists only in the macOS 27.3 SDK is used, so that Xcode 27.2 can build the package")
    func noSymbolOfTheNewestSDK() throws {
        for file in try swiftFiles() {
            let content = try text(file)
            guard content.contains("import Photos") else { continue }
            for token in [".timeZone", "PHAssetEditOperation.setLivePhotoVideoPlaybackEnabled", ".setLivePhotoVideoPlaybackEnabled,"] {
                #expect(!content.contains(token), "\(file) uses \(token)")
            }
        }
    }

    @Test("A file is copied into the library, never moved out of the folder it came from")
    func neverMovesFiles() throws {
        for file in try swiftFiles() {
            #expect(!(try text(file)).contains("shouldMoveFile = true"), "\(file)")
        }
    }

    @Test("No comments in the code")
    func noComments() throws {
        let shared: Set = ["MCPServer.swift", "Value.swift", "ToolStandard.swift"]
        for file in try swiftFiles() where !shared.contains(file) {
            for line in try text(file).split(separator: "\n") {
                #expect(!line.trimmingCharacters(in: .whitespaces).hasPrefix("//"), "\(file): \(line)")
            }
        }
    }
}
