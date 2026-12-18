import Foundation
import Testing

@testable import PhotosMCPCore

@Suite("Version agreement and packaging")
struct VersionTests {

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func manifest() throws -> [String: Any] {
        let data = try Data(contentsOf: Self.root.appending(path: "extension/manifest.json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func plist(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: Self.root.appending(path: path))
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    private func script() throws -> String {
        try String(contentsOf: Self.root.appending(path: "scripts/pack.sh"), encoding: .utf8)
    }

    @Test("The manifest, the server constant and Info.plist carry the same version")
    func versionsAgree() throws {
        #expect(try manifest()["version"] as? String == PhotosMCPServer.version)
        #expect(try plist("Resources/Info.plist")["CFBundleShortVersionString"] as? String == PhotosMCPServer.version)
    }

    @Test("The manifest lists exactly the tools the server offers")
    func manifestListsEveryTool() throws {
        let listed = try #require(try manifest()["tools"] as? [[String: Any]])
        #expect(listed.compactMap { $0["name"] as? String } == ToolCatalog.all().map(\.name))
        for tool in listed { #expect((tool["description"] as? String)?.isEmpty == false) }
    }

    @Test("The manifest states the figures the server enforces")
    func manifestStatesTheSizes() throws {
        let description = try #require(try manifest()["long_description"] as? String)
        #expect(description.contains("after \(Configuration.callTimeout.components.seconds) seconds"))
        #expect(description.contains("\(Configuration.imageSizeRange.upperBound) pixels"))
    }

    @Test("The bundle identifier matches the one pack.sh signs with")
    func bundleIdentifierIsPinned() throws {
        let info = try plist("Resources/Info.plist")
        #expect(info["CFBundleIdentifier"] as? String == "codes.eneko.\(PhotosMCPServer.name)")
        #expect(info["CFBundleName"] as? String == PhotosMCPServer.name)
        let script = try script()
        #expect(script.contains("--identifier \"codes.eneko.$NAME\""))
        #expect(script.contains("NAME=\"\(PhotosMCPServer.name)\""))
    }

    @Test("The Info.plist carries the usage description pack.sh checks for, and no add-only key")
    func usageDescription() throws {
        let info = try plist("Resources/Info.plist")
        #expect((info["NSPhotoLibraryUsageDescription"] as? String)?.isEmpty == false)
        #expect(info["NSPhotoLibraryAddUsageDescription"] == nil)
        #expect(try script().contains("grep -q \"NSPhotoLibraryUsageDescription\""))
    }

    @Test("The entitlements are the sandbox, the Photos library, Downloads and the log folder, and nothing else")
    func entitlements() throws {
        let entitlements = try plist("Resources/entitlements.plist")
        #expect(entitlements["com.apple.security.app-sandbox"] as? Bool == true)
        #expect(entitlements["com.apple.security.personal-information.photos-library"] as? Bool == true)
        #expect(entitlements["com.apple.security.files.downloads.read-write"] as? Bool == true)
        #expect(
            entitlements["com.apple.security.temporary-exception.files.home-relative-path.read-write"] as? [String]
                == ["/Library/Logs/codes.eneko.mcp/"])
        #expect(entitlements.count == 4)
    }

    @Test("The server takes no setting and no argument")
    func noSettings() throws {
        let manifest = try manifest()
        #expect(manifest["user_config"] == nil)
        let server = try #require(manifest["server"] as? [String: Any])
        let mcp = try #require(server["mcp_config"] as? [String: Any])
        #expect(mcp["args"] == nil)
    }

    @Test("The Info.plist explains the Downloads folder")
    func downloadsDescription() throws {
        #expect((try plist("Resources/Info.plist")["NSDownloadsFolderUsageDescription"] as? String)?.isEmpty == false)
    }

    @Test("The package declares no third-party dependency")
    func noDependencies() throws {
        let package = try String(contentsOf: Self.root.appending(path: "Package.swift"), encoding: .utf8)
        #expect(!package.contains(".package("))
        #expect(!package.contains(".product("))
    }

    @Test("CI builds with Xcode 27.2 on the xcode-27 runner")
    func ciRunner() throws {
        let workflow = try String(contentsOf: Self.root.appending(path: ".github/workflows/ci.yml"), encoding: .utf8)
        #expect(!workflow.contains("macos-26"))
        #expect(workflow.components(separatedBy: "runs-on: xcode-27").count - 1 == 1)
        #expect(workflow.components(separatedBy: "sudo xcode-select -s /Applications/Xcode_27.2.app").count - 1 == 1)
    }
}
