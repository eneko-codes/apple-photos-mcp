import Foundation
import Synchronization

public protocol PhotosReading: Sendable {
    func authorization() -> PhotoAuthorization
    func requestAccess() async -> PhotoAuthorization
    func unavailabilityReason() -> FailureRecord?

    func assets(_ query: AssetQuery, limit: Int, offset: Int) async throws -> PhotoPage<AssetRecord>
    func searchAssets(
        _ query: AssetQuery, text: String, limit: Int, offset: Int, ceiling: Int, budget: Duration
    ) async throws -> TextSearchResult
    func albumMembers(_ localIdentifier: String) async throws -> [String]
    func folderChildren(_ localIdentifier: String?) async throws -> [String]
    func assetRecords(_ localIdentifiers: [String], includeHiddenAssets: Bool) async throws -> [AssetRecord]
    func collectionRecords(_ localIdentifiers: [String]) async throws -> [CollectionRecord]
    func existingAssets(_ localIdentifiers: [String]) async -> Set<String>
    func existingCollections(_ localIdentifiers: [String]) async -> Set<String>
    func detail(of localIdentifier: String, includeHiddenAssets: Bool, albumLimit: Int, albumOffset: Int)
        async throws -> AssetDetail
    func image(_ request: ImageRequest) async throws -> ImageResult
    func resources(of localIdentifier: String, includeHiddenAssets: Bool) async throws -> [ResourceRecord]
    func exportResource(
        of localIdentifier: String, includeHiddenAssets: Bool, type: String, to destination: URL,
        isNetworkAccessAllowed: Bool
    ) async throws -> ExportedResource

    func albums(_ query: AlbumQuery, limit: Int, offset: Int) async throws -> PhotoPage<CollectionRecord>
    func collections(_ listing: CollectionListing, limit: Int, offset: Int) async throws
        -> PhotoPage<CollectionRecord>
    func album(_ localIdentifier: String) async throws -> CollectionRecord
    func folder(_ localIdentifier: String?) async throws -> CollectionRecord

    func identifierMappings(forLocalIdentifiers: [String]) async throws -> [IdentifierMapping]
    func identifierMappings(forCloudIdentifiers: [String], syncedOnly: Bool) async throws -> [IdentifierMapping]

    func currentChangeToken() async throws -> String
    func changes(since token: String, objectType: String, identifierLimit: Int, includeHiddenAssets: Bool)
        async throws -> ChangeBatch
}

public protocol PhotosEditing: Sendable {
    func createAsset(
        resources: [ResourceInput], originalResourceChoice: String?, edits: AssetEdits
    ) async throws -> AssetRecord
    func updateAssets(_ localIdentifiers: [String], includeHiddenAssets: Bool, edits: AssetEdits)
        async throws -> [AssetRecord]
    func editAsset(_ edit: ContentEdit) async throws -> AssetRecord
    func revertAsset(
        _ localIdentifier: String, includeHiddenAssets: Bool, originalResourceChoice: String?
    ) async throws -> AssetRecord

    func createAlbum(title: String, assetIdentifiers: [String], includeHiddenAssets: Bool) async throws
        -> CollectionRecord
    func updateAlbum(_ localIdentifier: String, edit: CollectionEdit, includeHiddenAssets: Bool)
        async throws -> CollectionRecord
    func createFolder(title: String, childIdentifiers: [String]) async throws -> CollectionRecord
    func updateFolder(_ localIdentifier: String?, edit: CollectionEdit) async throws -> CollectionRecord
}

public protocol PhotosDeleting: Sendable {
    func deleteAssets(_ localIdentifiers: [String], includeHiddenAssets: Bool) async throws -> [AssetRecord]
    func deleteAlbum(_ localIdentifier: String) async throws -> CollectionRecord
    func deleteFolder(_ localIdentifier: String) async throws -> FolderDeletion
}

public struct PhotoLibrary: Sendable {
    public let reading: any PhotosReading
    public let editing: any PhotosEditing
    public let deleting: any PhotosDeleting

    public init(reading: any PhotosReading, editing: any PhotosEditing, deleting: any PhotosDeleting) {
        self.reading = reading
        self.editing = editing
        self.deleting = deleting
    }

    public static func system() -> PhotoLibrary {
        PhotoLibrary(
            reading: SystemPhotosReader(), editing: SystemPhotosEditor(), deleting: SystemPhotosDeleter())
    }
}

final class AccessGate: Sendable {
    private let reading: any PhotosReading
    private let limited = Mutex(false)

    init(reading: any PhotosReading) {
        self.reading = reading
    }

    var notes: [String] { limited.withLock { $0 } ? [PhotoTools.limitedAccessNote] : [] }

    func ensure() async throws {
        var authorization = reading.authorization()
        if authorization == .notDetermined { authorization = await reading.requestAccess() }
        guard authorization.isUsable else { throw ToolError.notAuthorized(authorization) }
        limited.withLock { $0 = authorization == .limited }
    }
}

struct GatedReading: PhotosReading {
    let base: any PhotosReading
    let gate: AccessGate

    func authorization() -> PhotoAuthorization { base.authorization() }
    func requestAccess() async -> PhotoAuthorization { await base.requestAccess() }
    func unavailabilityReason() -> FailureRecord? { base.unavailabilityReason() }

    func assets(_ query: AssetQuery, limit: Int, offset: Int) async throws -> PhotoPage<AssetRecord> {
        try await gate.ensure()
        return try await base.assets(query, limit: limit, offset: offset)
    }
    func searchAssets(_ query: AssetQuery, text: String, limit: Int, offset: Int, ceiling: Int, budget: Duration)
        async throws -> TextSearchResult
    {
        try await gate.ensure()
        return try await base.searchAssets(query, text: text, limit: limit, offset: offset, ceiling: ceiling, budget: budget)
    }
    func albumMembers(_ localIdentifier: String) async throws -> [String] {
        try await gate.ensure()
        return try await base.albumMembers(localIdentifier)
    }
    func folderChildren(_ localIdentifier: String?) async throws -> [String] {
        try await gate.ensure()
        return try await base.folderChildren(localIdentifier)
    }
    func assetRecords(_ localIdentifiers: [String], includeHiddenAssets: Bool) async throws -> [AssetRecord] {
        try await gate.ensure()
        return try await base.assetRecords(localIdentifiers, includeHiddenAssets: includeHiddenAssets)
    }
    func collectionRecords(_ localIdentifiers: [String]) async throws -> [CollectionRecord] {
        try await gate.ensure()
        return try await base.collectionRecords(localIdentifiers)
    }
    func existingAssets(_ localIdentifiers: [String]) async -> Set<String> {
        await base.existingAssets(localIdentifiers)
    }
    func existingCollections(_ localIdentifiers: [String]) async -> Set<String> {
        await base.existingCollections(localIdentifiers)
    }
    func detail(of localIdentifier: String, includeHiddenAssets: Bool, albumLimit: Int, albumOffset: Int)
        async throws -> AssetDetail
    {
        try await gate.ensure()
        return try await base.detail(
            of: localIdentifier, includeHiddenAssets: includeHiddenAssets, albumLimit: albumLimit, albumOffset: albumOffset)
    }
    func image(_ request: ImageRequest) async throws -> ImageResult {
        try await gate.ensure()
        return try await base.image(request)
    }
    func resources(of localIdentifier: String, includeHiddenAssets: Bool) async throws -> [ResourceRecord] {
        try await gate.ensure()
        return try await base.resources(of: localIdentifier, includeHiddenAssets: includeHiddenAssets)
    }
    func exportResource(
        of localIdentifier: String, includeHiddenAssets: Bool, type: String, to destination: URL,
        isNetworkAccessAllowed: Bool
    ) async throws -> ExportedResource {
        try await gate.ensure()
        return try await base.exportResource(
            of: localIdentifier, includeHiddenAssets: includeHiddenAssets, type: type, to: destination,
            isNetworkAccessAllowed: isNetworkAccessAllowed)
    }
    func albums(_ query: AlbumQuery, limit: Int, offset: Int) async throws -> PhotoPage<CollectionRecord> {
        try await gate.ensure()
        return try await base.albums(query, limit: limit, offset: offset)
    }
    func collections(_ listing: CollectionListing, limit: Int, offset: Int) async throws -> PhotoPage<CollectionRecord> {
        try await gate.ensure()
        return try await base.collections(listing, limit: limit, offset: offset)
    }
    func album(_ localIdentifier: String) async throws -> CollectionRecord {
        try await gate.ensure()
        return try await base.album(localIdentifier)
    }
    func folder(_ localIdentifier: String?) async throws -> CollectionRecord {
        try await gate.ensure()
        return try await base.folder(localIdentifier)
    }
    func identifierMappings(forLocalIdentifiers: [String]) async throws -> [IdentifierMapping] {
        try await gate.ensure()
        return try await base.identifierMappings(forLocalIdentifiers: forLocalIdentifiers)
    }
    func identifierMappings(forCloudIdentifiers: [String], syncedOnly: Bool) async throws -> [IdentifierMapping] {
        try await gate.ensure()
        return try await base.identifierMappings(forCloudIdentifiers: forCloudIdentifiers, syncedOnly: syncedOnly)
    }
    func currentChangeToken() async throws -> String {
        try await gate.ensure()
        return try await base.currentChangeToken()
    }
    func changes(since token: String, objectType: String, identifierLimit: Int, includeHiddenAssets: Bool)
        async throws -> ChangeBatch
    {
        try await gate.ensure()
        return try await base.changes(
            since: token, objectType: objectType, identifierLimit: identifierLimit, includeHiddenAssets: includeHiddenAssets)
    }
}

struct GatedEditing: PhotosEditing {
    let base: any PhotosEditing
    let gate: AccessGate

    func createAsset(resources: [ResourceInput], originalResourceChoice: String?, edits: AssetEdits) async throws
        -> AssetRecord
    {
        try await gate.ensure()
        return try await base.createAsset(resources: resources, originalResourceChoice: originalResourceChoice, edits: edits)
    }
    func updateAssets(_ localIdentifiers: [String], includeHiddenAssets: Bool, edits: AssetEdits) async throws
        -> [AssetRecord]
    {
        try await gate.ensure()
        return try await base.updateAssets(localIdentifiers, includeHiddenAssets: includeHiddenAssets, edits: edits)
    }
    func editAsset(_ edit: ContentEdit) async throws -> AssetRecord {
        try await gate.ensure()
        return try await base.editAsset(edit)
    }
    func revertAsset(_ localIdentifier: String, includeHiddenAssets: Bool, originalResourceChoice: String?)
        async throws -> AssetRecord
    {
        try await gate.ensure()
        return try await base.revertAsset(
            localIdentifier, includeHiddenAssets: includeHiddenAssets, originalResourceChoice: originalResourceChoice)
    }
    func createAlbum(title: String, assetIdentifiers: [String], includeHiddenAssets: Bool) async throws
        -> CollectionRecord
    {
        try await gate.ensure()
        return try await base.createAlbum(title: title, assetIdentifiers: assetIdentifiers, includeHiddenAssets: includeHiddenAssets)
    }
    func updateAlbum(_ localIdentifier: String, edit: CollectionEdit, includeHiddenAssets: Bool) async throws
        -> CollectionRecord
    {
        try await gate.ensure()
        return try await base.updateAlbum(localIdentifier, edit: edit, includeHiddenAssets: includeHiddenAssets)
    }
    func createFolder(title: String, childIdentifiers: [String]) async throws -> CollectionRecord {
        try await gate.ensure()
        return try await base.createFolder(title: title, childIdentifiers: childIdentifiers)
    }
    func updateFolder(_ localIdentifier: String?, edit: CollectionEdit) async throws -> CollectionRecord {
        try await gate.ensure()
        return try await base.updateFolder(localIdentifier, edit: edit)
    }
}

struct GatedDeleting: PhotosDeleting {
    let base: any PhotosDeleting
    let gate: AccessGate

    func deleteAssets(_ localIdentifiers: [String], includeHiddenAssets: Bool) async throws -> [AssetRecord] {
        try await gate.ensure()
        return try await base.deleteAssets(localIdentifiers, includeHiddenAssets: includeHiddenAssets)
    }
    func deleteAlbum(_ localIdentifier: String) async throws -> CollectionRecord {
        try await gate.ensure()
        return try await base.deleteAlbum(localIdentifier)
    }
    func deleteFolder(_ localIdentifier: String) async throws -> FolderDeletion {
        try await gate.ensure()
        return try await base.deleteFolder(localIdentifier)
    }
}

struct CallSession: Sendable {
    let gate: AccessGate
    let reading: any PhotosReading
    let editing: any PhotosEditing
    let deleting: any PhotosDeleting

    init(_ library: PhotoLibrary) {
        gate = AccessGate(reading: library.reading)
        reading = GatedReading(base: library.reading, gate: gate)
        editing = GatedEditing(base: library.editing, gate: gate)
        deleting = GatedDeleting(base: library.deleting, gate: gate)
    }

    var notes: [String] { gate.notes }
}
