import Foundation

public enum PhotosMCPServer {

    public static let name = "apple-photos-mcp"
    public static let version = "3.1.0"

    public static func run(library: PhotoLibrary = .system()) async {
        Diagnostics.started(version: version)
        let log = CallLog(server: name)
        await serveStandardStreams(handler: handler(tools: PhotoTools(library: library), log: log.append))
    }

    public static func handler(
        tools: PhotoTools, log: @escaping @Sendable (String) -> Void = { _ in }
    ) -> MCPHandler {
        MCPHandler(
            name: name, version: version, catalog: ToolCatalog.all(), tools: FolderChoosing(tools, server: name), log: log)
    }
}
