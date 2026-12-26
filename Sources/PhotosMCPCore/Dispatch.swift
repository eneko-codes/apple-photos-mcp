import Foundation
import Synchronization

public struct ToolReply: Sendable {
    public var content: [ToolOutput.Block]
    public var objects: [TouchedObject]
    public var count: Int?

    public init(content: [ToolOutput.Block], objects: [TouchedObject], count: Int? = nil) {
        self.content = content
        self.objects = objects
        self.count = count
    }

    public init(_ text: String, objects: [TouchedObject], count: Int? = nil) {
        self.init(content: [.text(text)], objects: objects, count: count)
    }
}

final class Subject: Sendable {
    private let held = Mutex<[TouchedObject]>([])
    var objects: [TouchedObject] { held.withLock { $0 } }
    func set(_ objects: [TouchedObject]) { held.withLock { $0 = objects } }
}

public struct PhotoTools: ToolHandler {
    @TaskLocal static var subject: Subject?

    let library: PhotoLibrary
    let downloads: DownloadsFolder
    let calendar: Calendar
    let format: Format
    let timeout: Duration

    public init(
        library: PhotoLibrary, downloads: DownloadsFolder = DownloadsFolder(), calendar: Calendar = .current,
        timeout: Duration = Configuration.callTimeout
    ) {
        self.library = library
        self.downloads = downloads
        self.calendar = calendar
        self.format = Format(calendar: calendar)
        self.timeout = timeout
    }

    public func handle(_ call: ToolCall) async -> ToolOutput {
        let started = ContinuousClock.now
        let subject = Subject()
        let trail = FinderAlias.Trail()
        let outcome = await Self.$subject.withValue(subject) {
            await FinderAlias.$trail.withValue(trail) {
                await ToolStandard.$noticesAddedLater.withValue({ trail.notices }) {
                    await Deadline.run(within: timeout) {
                        do {
                            return Result<ToolReply, any Error>.success(try await run(call))
                        } catch {
                            return .failure(error)
                        }
                    }
                }
            }
        }
        switch outcome {
        case .success(let reply)?:
            let notices: [ToolOutput.Block] = trail.notices.isEmpty ? [] : [.text(trail.notices.joined(separator: "\n"))]
            return ToolOutput(content: notices + reply.content, objects: reply.objects, count: reply.count)
        case .failure(let error)?:
            return failure(error, tool: call.name, since: started, objects: subject.objects, notices: trail.notices)
        case nil:
            return failure(
                ToolError.timedOut(
                    seconds: Int(timeout.components.seconds), writes: ToolCatalog.writingNames.contains(call.name)),
                tool: call.name, since: started, objects: subject.objects, notices: trail.notices)
        }
    }

    private func failure(
        _ error: any Error, tool: String, since started: ContinuousClock.Instant, objects: [TouchedObject], notices: [String]
    ) -> ToolOutput {
        Diagnostics.toolFailed(tool, error: error, since: started)
        let known = error as? ToolError ?? ToolError.photosFailure(error)
        return ToolOutput(failure: Diagnostics.kind(of: known), text: ToolStandard.withNotices(notices, known.message), objects: objects)
    }

    func concerning(_ objects: [TouchedObject]) { Self.subject?.set(objects) }

    func object(_ asset: AssetRecord) -> TouchedObject { Naming.object(asset, calendar: calendar) }
    func object(_ collection: CollectionRecord) -> TouchedObject { Naming.object(collection) }

    static let limitedAccessNote = """
        NOTE: Photos access is a LIMITED SELECTION, so only the assets in that selection are visible, and Photos does not allow user albums to be changed. Call photos_status for how to widen it.
        """

    static let hiddenPhotosNote = "Hidden photos are left out: PhotoKit excludes them from every fetch this server makes, and nothing here says whether there are any."

    static let emptyPageNote = "The changes read for this page hold nothing to list. Each change read counts as at least one towards limit."

    static let deletedPhotosNote = "Deleted photos are left out too: only what a fetch returns now is listed."

    static let notVisibleNote = "notVisible means that no fetch returns the object. It may be hidden, deleted, outside a limited selection or from another library; this server does not tell which."

    private func run(_ call: ToolCall) async throws -> ToolReply {
        guard ToolCatalog.all().contains(where: { $0.name == call.name }) else {
            throw ToolError.unknownTool(call.name)
        }
        try refuseRenaming(call)
        let arguments = try Arguments(
            call.arguments, calendar: calendar, allowed: ToolCatalog.argumentNames(of: call.name))
        if call.name == ToolCatalog.statusName { return ToolReply(status(), objects: []) }

        let session = CallSession(library)
        switch call.name {
        case ToolCatalog.listName: return try await list(arguments, session)
        case ToolCatalog.getName: return try await get(arguments, session)
        case ToolCatalog.getImageName: return try await getImage(arguments, session)
        case ToolCatalog.exportResourceName: return try await exportResource(arguments, session)
        case ToolCatalog.createAssetName: return try await createAsset(arguments, session)
        case ToolCatalog.updateAssetName: return try await updateAsset(arguments, session)
        case ToolCatalog.editAssetName: return try await editAsset(arguments, session)
        case ToolCatalog.revertAssetName: return try await revertAsset(arguments, session)
        case ToolCatalog.deleteAssetsName: return try await deleteAssets(arguments, session)
        case ToolCatalog.listAlbumsName: return try await listAlbums(arguments, session)
        case ToolCatalog.createAlbumName: return try await createAlbum(arguments, session)
        case ToolCatalog.updateAlbumName: return try await updateAlbum(arguments, session)
        case ToolCatalog.renameAlbumName: return try await renameAlbum(arguments, session)
        case ToolCatalog.deleteAlbumName: return try await deleteAlbum(arguments, session)
        case ToolCatalog.listFoldersName: return try await listFolders(arguments, session)
        case ToolCatalog.createFolderName: return try await createFolder(arguments, session)
        case ToolCatalog.updateFolderName: return try await updateFolder(arguments, session)
        case ToolCatalog.renameFolderName: return try await renameFolder(arguments, session)
        case ToolCatalog.deleteFolderName: return try await deleteFolder(arguments, session)
        case ToolCatalog.mapIdentifiersName: return try await mapIdentifiers(arguments, session)
        default: return try await listChanges(arguments, session)
        }
    }

    private func refuseRenaming(_ call: ToolCall) throws {
        guard call.arguments?["title"] != nil else { return }
        if call.name == ToolCatalog.updateAlbumName {
            throw ToolError.conflictingArguments("This tool does not rename. Use \(ToolCatalog.renameAlbumName) to change an album's title.")
        }
        if call.name == ToolCatalog.updateFolderName {
            throw ToolError.conflictingArguments("This tool does not rename. Use \(ToolCatalog.renameFolderName) to change a folder's title.")
        }
    }

    func status() -> String {
        let authorization = library.reading.authorization()
        var lines = [ToolError.authorizationMessage(authorization), Self.hiddenPhotosNote]
        if let reason = library.reading.unavailabilityReason() {
            lines.append("The library is unavailable: \(reason.domain) error \(reason.code)\(reason.name.map { " (\($0))" } ?? "").")
        }
        var isDirectory: ObjCBool = false
        let reachable = FileManager.default.fileExists(atPath: downloads.path, isDirectory: &isDirectory) && isDirectory.boolValue
        lines.append(
            "Files go only to and come only from \(downloads.path) (\(reachable ? "reachable" : "not a folder this process can reach")): photos_export_resource writes there, photos_create_asset and photos_edit_asset read from there.")
        lines.append(
            """
            Sizes: assets \(Configuration.defaultAssetLimit) a page (at most \(Configuration.assetLimitRange.upperBound)); collections \(Configuration.defaultCollectionLimit) a page (at most \(Configuration.collectionLimitRange.upperBound)); \(Configuration.identifierRange.lowerBound) to \(Configuration.identifierRange.upperBound) identifiers per change; images up to \(Configuration.imageSizeRange.upperBound) pixels a side and \(Configuration.imageByteLimit) bytes; calls abandoned after \(Configuration.callTimeout.components.seconds) seconds.
            Binary: \(Self.binaryPath)
            """)
        return lines.joined(separator: "\n\n")
    }

    static var binaryPath: String {
        CommandLine.arguments.first.map { URL(fileURLWithPath: $0).standardizedFileURL.path } ?? "(unknown)"
    }

    func requireName(_ expected: String, is present: String, kind: String) throws {
        guard Naming.matches(expected, present) else {
            throw ToolError.nameMismatch(kind: kind, expected: expected, present: present)
        }
    }

    func requireNames(_ expected: [String], are records: [AssetRecord]) throws {
        let present = records.map(format.name)
        let differing = zip(expected, present).enumerated().compactMap { position, pair in
            Naming.matches(pair.0, pair.1) ? nil : NameDifference(position: position, expected: pair.0, present: pair.1)
        }
        guard differing.isEmpty else {
            throw ToolError.namesMismatch(kind: "asset", differing: differing, total: records.count)
        }
    }

    func fit(_ rows: Int, render: (Int) -> String) -> (text: String, size: Int) {
        var used = rows
        let text = ToolStandard.fitting(rows) { size in
            used = size
            return render(size)
        }
        return (text, used)
    }

    func pagedReply<Row: Sendable>(
        _ page: PhotoPage<Row>, offset: Int, things: String, notices: [String], note: String? = nil,
        render: ([Row]) -> String,
        object: (Row) -> TouchedObject
    ) -> ToolReply {
        let fitted = fit(page.rows.count) { size in
            let shown = Array(page.rows.prefix(size))
            let position =
                page.rows.isEmpty && offset == 0
                ? "No \(things) matched these arguments in the library this process can see."
                : Notice.page(offset: offset, count: shown.count, total: page.total, things: things)
            return ToolStandard.withNotices(notices + [position, note].compactMap { $0 }, render(shown))
        }
        return ToolReply(fitted.text, objects: page.rows.prefix(fitted.size).map(object))
    }

    func assetsReply(_ assets: [AssetRecord], _ arguments: Arguments, _ limited: [String], remainder: String) -> ToolReply {
        let fitted = fit(assets.count) { size in
            var notices = limited + arguments.notices
            if size < assets.count {
                notices.append("Showing 1–\(size) of \(assets.count) assets. \(remainder)")
            }
            return ToolStandard.withNotices(notices, format.rows(Array(assets.prefix(size))))
        }
        return ToolReply(fitted.text, objects: assets.map(object))
    }

    func receipt(_ arguments: Arguments, _ limited: [String], _ body: String, objects: [TouchedObject]) -> ToolReply {
        ToolReply(ToolStandard.withNotices(limited + arguments.notices, body), objects: objects)
    }
}
