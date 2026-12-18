import Foundation

public enum PhotosMCPServer {

    public static let name = "apple-photos-mcp"
    public static let version = "1.0.0"

    public static let instructions = """
        Reads and changes the macOS photo library through PhotoKit, and nothing else. Arguments and results use PhotoKit's names (PHAsset, PHAssetCollection, PHCollectionList, PHAssetResource), enumerations by their Swift case names, dates in ISO 8601. Each tool's description and arguments say all a call needs.

        Every object is shown by a name beside its localIdentifier: an asset by its original file name, its date and its caption when it has one; an album or a folder by its path of folder titles ending in its own title. Identifiers are opaque and change when a library is rebuilt: look them up again. Deleting assets, albums and folders, reverting and editing an asset need expected_name or expected_names, the present names as a result shows them, and confirm=true.

        Files come only from ~/Downloads (imports and edits) and go only there (exports). photos_get_image and photos_export_resource can download an asset from iCloud when isNetworkAccessAllowed=true.

        Results come in pages and windows; the first lines of a result say what it left out and the exact arguments for the rest. Hidden assets appear only with includeHiddenAssets=true. A call not finished after \(Configuration.callTimeout.components.seconds) seconds is abandoned; a change may still be applied afterwards, for instance when someone answers a Photos dialog later, so look before repeating it.
        """

    public static func run(library: PhotoLibrary = .system()) async {
        Diagnostics.started(version: version)
        let log = CallLog(server: name)
        await serveStandardStreams(handler: handler(tools: PhotoTools(library: library), log: log.append))
    }

    public static func handler(
        tools: PhotoTools, log: @escaping @Sendable (String) -> Void = { _ in }
    ) -> MCPHandler {
        MCPHandler(
            name: name, version: version, instructions: instructions, catalog: ToolCatalog.all(), tools: tools,
            log: log)
    }
}
