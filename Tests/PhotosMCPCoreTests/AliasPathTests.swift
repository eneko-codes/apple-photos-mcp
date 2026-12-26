import Foundation
import Testing

@testable import PhotosMCPCore

@Suite("A Finder alias given as a path")
struct AliasPathTests {

    private func alias(at path: String, of original: String) throws {
        let data = try URL(fileURLWithPath: original).bookmarkData(options: .suitableForBookmarkFile)
        try URL.writeBookmarkData(data, to: URL(fileURLWithPath: path))
    }

    private func importing(_ path: String, fake: FakePhotoLibrary, workspace: Workspace) async -> ToolOutput {
        await call(
            ToolCatalog.createAssetName, ["resources": [["type": "photo", "fileURL": .string(path)]]],
            fake: fake, workspace: workspace)
    }

    @Test("PhotoKit is handed the original, and the result says so")
    func followsToTheOriginal() async throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let original = try workspace.file("photo.heic")
        let aliasPath = workspace.downloads.appendingPathComponent("photo alias").path
        try alias(at: aliasPath, of: original)
        let fake = FakePhotoLibrary()
        let output = await importing(aliasPath, fake: fake, workspace: workspace)
        #expect(!output.isError && output.text.contains("is a Finder alias of"), "\(output.text)")
        let handed = fake.state.withLock { $0.created }.flatMap { $0 }.map(\.path)
        #expect(handed.count == 1 && handed.allSatisfy { $0.hasSuffix("/Downloads/photo.heic") }, "\(handed)")
    }

    @Test("An original outside Downloads is refused without its path")
    func refusesAnOriginalOutside() async throws {
        let workspace = try Workspace()
        defer { workspace.remove() }
        let original = try workspace.file("secret.heic", in: workspace.imports)
        let aliasPath = workspace.downloads.appendingPathComponent("photo alias").path
        try alias(at: aliasPath, of: original)
        let fake = FakePhotoLibrary()
        let output = await importing(aliasPath, fake: fake, workspace: workspace)
        #expect(output.isError && output.text.contains("this server cannot read"), "\(output.text)")
        #expect(!output.text.contains("Imports") && !output.text.contains("secret"))
        #expect(fake.state.withLock { $0.created }.isEmpty)
    }
}
