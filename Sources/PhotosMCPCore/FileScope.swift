import Foundation

public struct ScopedPath: Sendable, Equatable, Hashable {
    public let path: String

    fileprivate init(path: String) {
        self.path = path
    }
}

public struct FileScope: Sendable {
    let folders: ChosenFolders

    public init(folders: ChosenFolders = .shared) {
        self.folders = folders
    }

    func destination() throws -> URL {
        guard let folder = folders.destination else { throw ToolError.noFolderChosen }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue
        else { throw ToolError.chosenFolderUnavailable(path: folder.path) }
        return folder
    }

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

    private func followed(_ path: String) throws -> String {
        do {
            return try FinderAlias.following(path) { original in
                guard FinderAlias.processCanRead(original), let found = Self.canonical(original) else { return false }
                return folders.contains(found)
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
        guard folders.contains(path) else {
            throw ToolError.outsideChosenFolders(refusal: folders.refusal(path: path, prefix: "photos"))
        }
        guard !folders.paths.contains(path) else { throw ToolError.notARegularFile(path) }
        return ScopedPath(path: path)
    }
}
