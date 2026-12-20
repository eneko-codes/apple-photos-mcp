import Foundation
import Synchronization

@testable import PhotosMCPCore

enum Fixtures {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        return calendar
    }

    static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    static func identifier(_ suffix: String) -> String { "FAKE-\(suffix)/L0/001" }

    static func asset(
        _ suffix: String, at date: Date? = nil, mediaType: String = "image", favorite: Bool = false,
        hidden: Bool = false
    ) -> AssetRecord {
        AssetRecord(
            localIdentifier: identifier(suffix), mediaType: mediaType, pixelWidth: 4032, pixelHeight: 3024,
            creationDate: date ?? Fixtures.date(2026, 8, 9), isHidden: hidden, isFavorite: favorite,
            originalFilename: "IMG_\(suffix).HEIC")
    }

    static func album(_ suffix: String, title: String) -> CollectionRecord {
        CollectionRecord(
            localIdentifier: identifier(suffix), localizedTitle: title, assetCollectionType: "album",
            assetCollectionSubtype: "albumRegular", estimatedAssetCount: 0, canContainAssets: true,
            allowedEditOperations: ["rename": true, "delete": true], path: title)
    }

    static func folder(_ suffix: String, title: String) -> CollectionRecord {
        CollectionRecord(
            localIdentifier: identifier(suffix), kind: CollectionRecord.collectionListKind,
            localizedTitle: title, collectionListType: "folder", collectionListSubtype: "regularFolder",
            canContainCollections: true, allowedEditOperations: ["rename": true, "delete": true], path: title)
    }
}

final class FakePhotoLibrary: PhotosReading, PhotosEditing, PhotosDeleting, @unchecked Sendable {

    struct State {
        var authorization = PhotoAuthorization.authorized
        var requested = 0
        var assets: [AssetRecord] = []
        var albums: [CollectionRecord] = []
        var folders: [CollectionRecord] = []
        var membership: [String: [String]] = [:]
        var resources: [String: [ResourceRecord]] = [:]
        var exported: [URL] = []
        var created: [[ResourceInput]] = []
        var edited: [ContentEdit] = []
        var deleted: [String] = []
        var updateIgnored = false
        var hang = false
        var changeCount = 1
        var wideChange = 0
        var children: [String: [String]] = [:]
        var ignoreDeletes = false
        var changesHiddenFlag: [Bool] = []
        var exportFailsAfterPartialWrite = false
        var ignoreMembership = false
        var metadata: [String: (caption: String?, keywords: [String], filename: String?)] = [:]
    }

    let state = Mutex(State())

    init(assets: [AssetRecord] = [], authorization: PhotoAuthorization = .authorized) {
        state.withLock {
            $0.assets = assets
            $0.authorization = authorization
        }
    }

    var library: PhotoLibrary { PhotoLibrary(reading: self, editing: self, deleting: self) }

    func authorization() -> PhotoAuthorization { state.withLock { $0.authorization } }

    func requestAccess() async -> PhotoAuthorization {
        state.withLock {
            $0.requested += 1
            return $0.authorization
        }
    }

    func unavailabilityReason() -> FailureRecord? { nil }

    private func visible(_ includeHidden: Bool) -> [AssetRecord] {
        state.withLock { $0.assets }.filter { includeHidden || !$0.isHidden }
    }

    private func matches(_ asset: AssetRecord, _ term: Term<AssetKey>) -> Bool {
        switch (term.key, term.operand) {
        case (.isFavorite, .flag(let flag)): return (asset.isFavorite == flag) == (term.predicateOperator == .equal)
        case (.isHidden, .flag(let flag)): return (asset.isHidden == flag) == (term.predicateOperator == .equal)
        case (.mediaType, .names(let names)): return names.contains(asset.mediaType) == (term.predicateOperator != .notEqual)
        case (.creationDate, .date(let date)):
            guard let created = asset.creationDate else { return false }
            return term.predicateOperator == .lessThan ? created < date : created >= date
        default: return true
        }
    }

    func assets(_ query: AssetQuery, limit: Int, offset: Int) async throws -> PhotoPage<AssetRecord> {
        if state.withLock({ $0.hang }) { try await Task.sleep(for: .seconds(60)) }
        var rows = visible(query.includeHiddenAssets).filter { asset in query.terms.allSatisfy { matches(asset, $0) } }
        if case .collection(let identifier, _) = query.source {
            let members = state.withLock { $0.membership[identifier] ?? [] }
            rows = members.compactMap { member in rows.first { $0.localIdentifier == member } }
        } else {
            rows.sort { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
        }
        let indexes =
            query.isNaturalOrder
            ? Array(min(offset, rows.count)..<min(offset + limit, rows.count))
            : PageOrder.indexes(
                count: rows.count, offset: offset, limit: limit, sortKey: { rows[$0].creationDate },
                identifier: { rows[$0].localIdentifier })
        return PhotoPage(rows: indexes.map { rows[$0] }, total: rows.count)
    }

    func searchAssets(
        _ query: AssetQuery, text: String, limit: Int, offset: Int, ceiling: Int, budget: Duration
    ) async throws -> TextSearchResult {
        var rows = visible(query.includeHiddenAssets).filter { asset in query.terms.allSatisfy { matches(asset, $0) } }
        rows.sort {
            let (left, right) = ($0.creationDate ?? .distantPast, $1.creationDate ?? .distantPast)
            return left == right ? $0.localIdentifier < $1.localIdentifier : left > right
        }
        let order = Array(0..<min(rows.count, ceiling))
        return TextScan.run(
            order: order, total: rows.count, offset: offset, limit: limit, deadline: ContinuousClock.now + budget,
            examine: { index in
                let meta = self.state.withLock { $0.metadata[rows[index].localIdentifier] }
                return (
                    TextFilter.matches(query: text, caption: meta?.caption, keywords: meta?.keywords ?? [], originalFilename: meta?.filename),
                    rows[index].creationDate
                )
            }, record: { rows[$0] })
    }

    func albumMembers(_ identifier: String) async throws -> [String] {
        state.withLock { $0.membership[identifier] ?? [] }
    }

    func folderChildren(_ identifier: String?) async throws -> [String] {
        state.withLock { $0.children[identifier ?? ""] ?? [] }
    }

    func assetRecords(_ identifiers: [String], includeHiddenAssets: Bool) async throws -> [AssetRecord] {
        let rows = visible(includeHiddenAssets)
        return identifiers.compactMap { identifier in rows.first { $0.localIdentifier == identifier } }
    }

    func collectionRecords(_ identifiers: [String]) async throws -> [CollectionRecord] {
        let rows = state.withLock { $0.albums + $0.folders }
        return identifiers.compactMap { identifier in rows.first { $0.localIdentifier == identifier } }
    }

    func existingAssets(_ identifiers: [String]) async -> Set<String> {
        let present = Set(state.withLock { $0.assets }.map(\.localIdentifier))
        return Set(identifiers.filter(present.contains))
    }

    func existingCollections(_ identifiers: [String]) async -> Set<String> {
        let present = Set(state.withLock { ($0.albums + $0.folders).map(\.localIdentifier) })
        return Set(identifiers.filter(present.contains))
    }

    func detail(of identifier: String, includeHiddenAssets: Bool, albumLimit: Int, albumOffset: Int) async throws
        -> AssetDetail
    {
        guard let asset = visible(includeHiddenAssets).first(where: { $0.localIdentifier == identifier }) else {
            throw ToolError.assetNotFound(identifier)
        }
        let containing = state.withLock { state in
            state.albums.filter { state.membership[$0.localIdentifier]?.contains(identifier) == true }
        }
        return AssetDetail(
            asset: asset, caption: "A caption", originalFilename: "IMG_0001.HEIC", keywords: ["trip"],
            resources: state.withLock { $0.resources[identifier] ?? [] },
            allowedEditOperations: ["delete": true, "content": true, "properties": true],
            albums: Array(containing.dropFirst(albumOffset).prefix(albumLimit)), albumsTotal: containing.count)
    }

    func image(_ request: ImageRequest) async throws -> ImageResult {
        guard visible(request.includeHiddenAssets).contains(where: { $0.localIdentifier == request.localIdentifier }) else {
            throw ToolError.assetNotFound(request.localIdentifier)
        }
        return ImageResult(data: Data([0xFF, 0xD8, 0xFF, 0xD9]), mimeType: "image/jpeg", pixelWidth: request.width, pixelHeight: request.height)
    }

    func resources(of identifier: String, includeHiddenAssets: Bool) async throws -> [ResourceRecord] {
        guard visible(includeHiddenAssets).contains(where: { $0.localIdentifier == identifier }) else {
            throw ToolError.assetNotFound(identifier)
        }
        return state.withLock { $0.resources[identifier] ?? [] }
    }

    func exportResource(
        of identifier: String, includeHiddenAssets: Bool, type: String, to destination: URL, isNetworkAccessAllowed: Bool
    ) async throws -> ExportedResource {
        if state.withLock({ $0.exportFailsAfterPartialWrite }) {
            try Data("part".utf8).write(to: destination)
            throw ToolError.photosFailure(domain: "PHPhotosErrorDomain", code: 3164, name: "networkAccessRequired")
        }
        try Data("exported".utf8).write(to: destination)
        state.withLock { $0.exported.append(destination) }
        return ExportedResource(path: destination.path, size: 8)
    }

    func albums(_ query: AlbumQuery, limit: Int, offset: Int) async throws -> PhotoPage<CollectionRecord> {
        let rows = state.withLock { $0.albums }
        return PhotoPage(rows: Array(rows.dropFirst(offset).prefix(limit)), total: rows.count)
    }

    func collections(_ listing: CollectionListing, limit: Int, offset: Int) async throws -> PhotoPage<CollectionRecord> {
        let rows = state.withLock { $0.folders + $0.albums }
        return PhotoPage(rows: Array(rows.dropFirst(offset).prefix(limit)), total: rows.count)
    }

    func album(_ identifier: String) async throws -> CollectionRecord {
        guard let album = state.withLock({ $0.albums.first { $0.localIdentifier == identifier } }) else {
            throw ToolError.collectionNotFound(kind: "album", identifier: identifier)
        }
        return album
    }

    func folder(_ identifier: String?) async throws -> CollectionRecord {
        guard let identifier else {
            return CollectionRecord(
                localIdentifier: "ROOT", kind: CollectionRecord.collectionListKind, localizedTitle: nil,
                collectionListType: "folder", collectionListSubtype: "rootFolder", canContainCollections: true)
        }
        guard let folder = state.withLock({ $0.folders.first { $0.localIdentifier == identifier } }) else {
            throw ToolError.collectionNotFound(kind: "folder", identifier: identifier)
        }
        return folder
    }

    func identifierMappings(forLocalIdentifiers identifiers: [String]) async throws -> [IdentifierMapping] {
        identifiers.map { IdentifierMapping(requested: $0, localIdentifier: $0, cloudIdentifier: "cloud-\($0)") }
    }

    func identifierMappings(forCloudIdentifiers identifiers: [String], syncedOnly: Bool) async throws -> [IdentifierMapping] {
        identifiers.map { IdentifierMapping(requested: $0, localIdentifier: String($0.dropFirst(6)), cloudIdentifier: $0) }
    }

    func currentChangeToken() async throws -> String { "token-now" }

    func changes(since token: String, objectType: String, identifierLimit: Int, includeHiddenAssets: Bool) async throws -> ChangeBatch {
        state.withLock { $0.changesHiddenFlag.append(includeHiddenAssets) }
        let count = state.withLock { $0.changeCount }
        let wide = state.withLock { $0.wideChange }
        if wide > 0 {
            let identifiers = (0..<min(wide, identifierLimit)).map { Fixtures.identifier("W\($0)") }
            let change = ChangeRecord(changeToken: "token-wide", objectType: objectType, inserted: identifiers, updated: [], deleted: [])
            return ChangeBatch(changes: [change], moreChangesExist: false, continueFrom: nil, currentChangeToken: "token-now")
        }
        let changes = (1...count).map {
            ChangeRecord(
                changeToken: "token-\($0)" + String(repeating: "T", count: count > 1 ? 400 : 0), objectType: objectType,
                inserted: ["a", "b", "c"], updated: [], deleted: [], insertedTotal: count > 1 ? 3 : 5)
        }
        return ChangeBatch(changes: changes, moreChangesExist: true, continueFrom: changes.last?.changeToken, currentChangeToken: "token-now")
    }

    func createAsset(resources: [ResourceInput], originalResourceChoice: String?, edits: AssetEdits) async throws
        -> AssetRecord
    {
        let asset = Fixtures.asset("NEW\(state.withLock { $0.assets.count })")
        state.withLock {
            $0.created.append(resources)
            $0.assets.append(asset)
        }
        return asset
    }

    func updateAssets(_ identifiers: [String], includeHiddenAssets: Bool, edits: AssetEdits) async throws -> [AssetRecord] {
        try state.withLock { state in
            for identifier in identifiers {
                guard let index = state.assets.firstIndex(where: { $0.localIdentifier == identifier && (includeHiddenAssets || !$0.isHidden) })
                else { throw ToolError.assetNotFound(identifier) }
                if state.updateIgnored { continue }
                if let favorite = edits.isFavorite { state.assets[index].isFavorite = favorite }
                if let hidden = edits.isHidden { state.assets[index].isHidden = hidden }
                if let rating = edits.rating { state.assets[index].rating = rating }
            }
            return state.assets.filter { identifiers.contains($0.localIdentifier) }
        }
    }

    func editAsset(_ edit: ContentEdit) async throws -> AssetRecord {
        state.withLock { $0.edited.append(edit) }
        return Fixtures.asset("EDITED")
    }

    func revertAsset(_ identifier: String, includeHiddenAssets: Bool, originalResourceChoice: String?) async throws -> AssetRecord {
        Fixtures.asset("REVERTED")
    }

    func createAlbum(title: String, assetIdentifiers: [String], includeHiddenAssets: Bool) async throws -> CollectionRecord {
        let album = Fixtures.album("ALBUM\(state.withLock { $0.albums.count })", title: title)
        state.withLock {
            $0.albums.append(album)
            $0.membership[album.localIdentifier] = $0.ignoreMembership ? [] : assetIdentifiers
        }
        return album
    }

    func updateAlbum(_ identifier: String, edit: CollectionEdit, includeHiddenAssets: Bool) async throws -> CollectionRecord {
        try state.withLock { state in
            guard let index = state.albums.firstIndex(where: { $0.localIdentifier == identifier }) else {
                throw ToolError.collectionNotFound(kind: "album", identifier: identifier)
            }
            if let title = edit.title { state.albums[index].localizedTitle = title }
            if !state.ignoreMembership {
                var members = state.membership[identifier, default: []]
                members = CollectionVerification.expected(edit, before: members)
                state.membership[identifier] = members
            }
            return state.albums[index]
        }
    }

    func createFolder(title: String, childIdentifiers: [String]) async throws -> CollectionRecord {
        let folder = Fixtures.folder("FOLDER\(state.withLock { $0.folders.count })", title: title)
        state.withLock {
            $0.folders.append(folder)
            $0.children[folder.localIdentifier] = $0.ignoreMembership ? [] : childIdentifiers
        }
        return folder
    }

    func updateFolder(_ identifier: String?, edit: CollectionEdit) async throws -> CollectionRecord {
        state.withLock { state in
            if let title = edit.title, let index = state.folders.firstIndex(where: { $0.localIdentifier == identifier }) {
                state.folders[index].localizedTitle = title
            }
            if !state.ignoreMembership {
                state.children[identifier ?? "", default: []] = CollectionVerification.expected(edit, before: state.children[identifier ?? ""] ?? [])
            }
        }
        return try await folder(identifier)
    }

    func deleteAssets(_ identifiers: [String], includeHiddenAssets: Bool) async throws -> [AssetRecord] {
        try state.withLock { state in
            let found = state.assets.filter { identifiers.contains($0.localIdentifier) && (includeHiddenAssets || !$0.isHidden) }
            guard found.count == identifiers.count else { throw ToolError.assetsNotFound(identifiers) }
            if !state.ignoreDeletes { state.assets.removeAll { identifiers.contains($0.localIdentifier) } }
            state.deleted += identifiers
            return found
        }
    }

    func deleteAlbum(_ identifier: String) async throws -> CollectionRecord {
        let album = try await album(identifier)
        state.withLock { if !$0.ignoreDeletes { $0.albums.removeAll { $0.localIdentifier == identifier } } }
        return album
    }

    func deleteFolder(_ identifier: String) async throws -> FolderDeletion {
        let folder = try await folder(identifier)
        let nested = state.withLock { $0.children[identifier] ?? [] }
        state.withLock {
            if !$0.ignoreDeletes {
                $0.folders.removeAll { $0.localIdentifier == identifier }
                $0.albums.removeAll { nested.contains($0.localIdentifier) }
            }
        }
        return FolderDeletion(
            folder: folder, descendants: [Fixtures.album("CHILD", title: "Inside")], descendantsTotal: 3,
            descendantIdentifiers: nested)
    }
}
