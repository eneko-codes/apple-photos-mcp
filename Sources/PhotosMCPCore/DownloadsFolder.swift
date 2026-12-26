import Foundation

public struct ScopedPath: Sendable, Equatable, Hashable {
    public let path: String

    fileprivate init(path: String) {
        self.path = path
    }
}

public struct DownloadsFolder: Sendable {
    public let url: URL
    private let root: String

    public init(url: URL = UserHome.url.appendingPathComponent("Downloads", isDirectory: true)) {
        self.url = url
        self.root = Self.canonical(url.path) ?? url.path
    }

    var path: String { url.path }

    static func canonical(_ path: String) -> String? {
        guard path.hasPrefix("/") else { return nil }
        var existing = URL(fileURLWithPath: path).standardizedFileURL
        var remainder: [String] = []
        while !FileManager.default.fileExists(atPath: existing.path), existing.pathComponents.count > 1 {
            remainder.insert(existing.lastPathComponent, at: 0)
            existing = existing.deletingLastPathComponent()
        }
        let resolved = remainder.reduce(existing.resolvingSymlinksInPath()) { $0.appendingPathComponent($1) }.path
        guard resolved.count > 1, resolved.hasSuffix("/") else { return resolved }
        return String(resolved.dropLast())
    }

    static func contains(root: String, candidate: String) -> Bool {
        candidate.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }

    private func followed(_ path: String) throws -> String {
        do {
            return try FinderAlias.following(path) { original in
                guard FinderAlias.processCanRead(original), let found = Self.canonical(original) else { return false }
                return found == root || Self.contains(root: root, candidate: found)
            }
        } catch let problem as FinderAlias.Problem {
            throw ToolError.aliasNotFollowed(problem)
        }
    }

    public func resolve(_ raw: String, argument: String) throws -> ScopedPath {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ToolError.badArgument(name: argument, reason: "it is empty") }
        guard let path = Self.canonical(try followed(UserHome.expandingTilde(in: trimmed))) else {
            throw ToolError.badArgument(name: argument, reason: "an absolute path was expected")
        }
        guard Self.contains(root: root, candidate: path) else { throw ToolError.outsideDownloads(requested: trimmed) }
        return ScopedPath(path: path)
    }
}
