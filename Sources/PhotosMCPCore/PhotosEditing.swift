import CoreLocation
import Foundation
import Photos
import Synchronization
import UniformTypeIdentifiers

struct Handoff<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}

enum ChangeBlock {

    static func perform(_ changes: @escaping @Sendable () -> Void) async throws {
        do {
            try await PHPhotoLibrary.shared().performChanges(changes)
        } catch {
            throw ToolError.photosFailure(error)
        }
    }

    static func requireAllowed(_ assets: [PHAsset], _ operation: PHAssetEditOperation, name: String) throws {
        let refused = assets.filter { !$0.canPerform(operation) }.map(\.localIdentifier)
        guard refused.isEmpty else { throw ToolError.editNotAllowed(operation: name, identifiers: refused) }
    }

    static func requireAllowed(_ collection: PHCollection, _ operation: PHCollectionEditOperation, name: String)
        throws
    {
        guard collection.canPerform(operation) else {
            throw ToolError.editNotAllowed(operation: name, identifiers: [collection.localIdentifier])
        }
    }
}

public struct SystemPhotosEditor: PhotosEditing {

    public init() {}

    private static func readBack(_ identifier: String) throws -> AssetRecord {
        guard let asset = LibraryFetch.assets(withIdentifiers: [identifier])[identifier] else {
            throw ToolError.writeNotVerified("the asset cannot be read back")
        }
        return PhotoMapping.record(asset)
    }

    private static let livePhotoPlaybackOperation = PHAssetEditOperation(rawValue: 4)

    private static func apply(_ edits: AssetEdits, to request: PHAssetChangeRequest) {
        if let creationDate = edits.creationDate { request.creationDate = creationDate }
        switch edits.location {
        case .set(let location)?:
            request.location = CLLocation(
                coordinate: CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude),
                altitude: location.altitude, horizontalAccuracy: location.horizontalAccuracy,
                verticalAccuracy: location.verticalAccuracy, timestamp: Date())
        case .clear?:
            request.location = nil
        case nil:
            break
        }
        if let isFavorite = edits.isFavorite { request.isFavorite = isFavorite }
        if let rating = edits.rating { request.rating = PHAsset.Rating(rawValue: rating) ?? .unset }
        if let caption = edits.caption { request.caption = caption }
        for keyword in edits.addKeywords { request.addKeyword(keyword) }
        for keyword in edits.removeKeywords { request.removeKeyword(keyword) }
        if let enabled = edits.livePhotoVideoPlaybackEnabled {
            request.setLivePhotoVideoPlaybackEnabled(enabled)
        }
    }

    private static func requireLivePhotoPlayback(_ assets: [PHAsset]) throws {
        guard let operation = livePhotoPlaybackOperation else {
            throw ToolError.unsupportedHere(
                "This macOS cannot say whether setLivePhotoVideoPlaybackEnabled is allowed on an asset, and a request Photos does not allow raises an exception. Nothing was changed.")
        }
        let refused = assets.filter { !$0.mediaSubtypes.contains(.photoLive) || !$0.canPerform(operation) }
        guard refused.isEmpty else {
            throw ToolError.editNotAllowed(
                operation: "setLivePhotoVideoPlaybackEnabled", identifiers: refused.map(\.localIdentifier))
        }
    }

    public func createAsset(resources: [ResourceInput], originalResourceChoice: String?, edits: AssetEdits)
        async throws -> AssetRecord
    {
        let types = resources.compactMap { PhotoMapping.value(of: $0.type, in: PhotoMapping.resourceTypes) }
        guard PHAssetCreationRequest.supportsAssetResourceTypes(types.map { NSNumber(value: $0.rawValue) }) else {
            throw ToolError.unsupportedResources(resources.map(\.type))
        }
        guard edits.livePhotoVideoPlaybackEnabled == nil else {
            throw ToolError.badArgument(
                name: "setLivePhotoVideoPlaybackEnabled", reason: "it applies to an existing asset; use photos_update_asset")
        }
        var prepared: [(PHAssetResourceType, URL, PHAssetResourceCreationOptions)] = []
        for resource in resources {
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = resource.originalFilename
            if let identifier = resource.contentType {
                guard let contentType = UTType(identifier) else {
                    throw ToolError.badArgument(name: "resources", reason: "\"\(ToolStandard.echo(identifier))\" is not a uniform type identifier")
                }
                options.contentType = contentType
            }
            guard let type = PhotoMapping.value(of: resource.type, in: PhotoMapping.resourceTypes) else { continue }
            prepared.append((type, URL(fileURLWithPath: resource.path), options))
        }
        let created = Mutex<String?>(nil)
        let work = Handoff(prepared)
        try await ChangeBlock.perform {
            let request = PHAssetCreationRequest.forAsset()
            if let choice = originalResourceChoice {
                request.originalResourceChoice = PhotoMapping.originalResourceChoice(named: choice)
            }
            for (type, url, options) in work.value { request.addResource(with: type, fileURL: url, options: options) }
            Self.apply(edits, to: request)
            created.withLock { $0 = request.placeholderForCreatedAsset?.localIdentifier }
        }
        guard let identifier = created.withLock({ $0 }) else {
            throw ToolError.writeNotVerified("Photos gave no identifier for the new asset")
        }
        return try Self.readBack(identifier)
    }

    public func updateAssets(_ identifiers: [String], edits: AssetEdits) async throws -> [AssetRecord] {
        let assets = try LibraryFetch.requireAssets(identifiers)
        try ChangeBlock.requireAllowed(assets, .properties, name: "properties")
        if edits.needsEditOperation { try Self.requireLivePhotoPlayback(assets) }
        try await ChangeBlock.perform {
            for asset in assets { Self.apply(edits, to: PHAssetChangeRequest(for: asset)) }
        }
        return try await SystemPhotosReader().assetRecords(identifiers)
    }

    public func editAsset(_ edit: ContentEdit) async throws -> AssetRecord {
        let asset = try LibraryFetch.requireAsset(edit.localIdentifier)
        try ChangeBlock.requireAllowed([asset], .content, name: "content")
        let input = try await Self.contentEditingInput(for: asset, isNetworkAccessAllowed: edit.isNetworkAccessAllowed)
        let output = PHContentEditingOutput(contentEditingInput: input.value)
        output.adjustmentData = PHAdjustmentData(
            formatIdentifier: edit.formatIdentifier, formatVersion: edit.formatVersion, data: edit.data)
        let source = URL(fileURLWithPath: edit.renderedFile)
        guard let type = UTType(filenameExtension: source.pathExtension) else {
            throw ToolError.notRenderable(contentType: "an unknown type", supported: output.supportedRenderedContentTypes.map(\.identifier))
        }
        let destination: URL
        do {
            destination = try output.renderedContentURL(for: type)
        } catch {
            throw ToolError.notRenderable(contentType: type.identifier, supported: output.supportedRenderedContentTypes.map(\.identifier))
        }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.copyItem(at: source, to: destination)
        } catch {
            throw ToolError.photosFailure(error)
        }
        let rendered = Handoff(output)
        try await ChangeBlock.perform {
            PHAssetChangeRequest(for: asset).contentEditingOutput = rendered.value
        }
        return try Self.readBack(edit.localIdentifier)
    }

    private static func contentEditingInput(for asset: PHAsset, isNetworkAccessAllowed: Bool) async throws
        -> Handoff<PHContentEditingInput>
    {
        let options = PHContentEditingInputRequestOptions()
        options.isNetworkAccessAllowed = isNetworkAccessAllowed
        options.canHandleAdjustmentData = { _ in false }
        return try await withCheckedThrowingContinuation { continuation in
            asset.requestContentEditingInput(with: options) { input, info in
                if let input {
                    continuation.resume(returning: Handoff(input))
                } else if let error = info[PHContentEditingInputErrorKey] as? NSError {
                    continuation.resume(throwing: ToolError.photosFailure(error))
                } else if (info[PHContentEditingInputResultIsInCloudKey] as? NSNumber)?.boolValue == true {
                    continuation.resume(throwing: ToolError.storeFailure("the original is in iCloud; pass isNetworkAccessAllowed=true to download it"))
                } else {
                    continuation.resume(throwing: ToolError.storeFailure("Photos gave no editing input for this asset"))
                }
            }
        }
    }

    public func revertAsset(_ identifier: String, originalResourceChoice: String?) async throws -> AssetRecord {
        let asset = try LibraryFetch.requireAsset(identifier)
        try ChangeBlock.requireAllowed([asset], .content, name: "content")
        try await ChangeBlock.perform {
            let request = PHAssetChangeRequest(for: asset)
            if let choice = originalResourceChoice {
                request.revertAssetContent(to: PhotoMapping.originalResourceChoice(named: choice))
            } else {
                request.revertAssetContentToOriginal()
            }
        }
        return try Self.readBack(identifier)
    }


    public func createAlbum(title: String, assetIdentifiers: [String]) async throws -> CollectionRecord {
        let assets = try LibraryFetch.requireAssets(assetIdentifiers)
        let created = Mutex<String?>(nil)
        try await ChangeBlock.perform {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
            if !assets.isEmpty { request.addAssets(assets as NSArray) }
            created.withLock { $0 = request.placeholderForCreatedAssetCollection.localIdentifier }
        }
        guard let identifier = created.withLock({ $0 }) else {
            throw ToolError.writeNotVerified("Photos gave no identifier for the new album")
        }
        return try await SystemPhotosReader().album(identifier)
    }

    private static func validate(_ edit: FolderEdit, count: Int) throws {
        func fail(_ reason: String) -> ToolError { .badArgument(name: "folder", reason: reason) }
        if let insert = edit.insert {
            guard insert.identifiers.count == insert.indexes.count else { throw fail("identifiers and indexes must have the same count") }
            guard insert.indexes.allSatisfy({ $0 < count + insert.identifiers.count }) else {
                throw fail("an index is past the end: the list holds \(count) entries, so indexes are 0 to \(count + insert.identifiers.count - 1) after the insertion")
            }
        }
        if let replace = edit.replace {
            guard replace.identifiers.count == replace.indexes.count else { throw fail("identifiers and indexes must have the same count") }
            guard replace.indexes.allSatisfy({ $0 < count }) else { throw fail("an index is past the end: the list holds \(count) entries") }
        }
        if let move = edit.move {
            guard move.fromIndexes.allSatisfy({ $0 < count }) else { throw fail("a fromIndexes entry is past the end: the list holds \(count) entries") }
            guard move.toIndex <= count - move.fromIndexes.count else {
                throw fail("toIndex is counted after the moved entries are removed: 0 to \(count - move.fromIndexes.count)")
            }
        }
    }

    private static func indexSet(_ indexes: [Int]) -> IndexSet {
        indexes.reduce(into: IndexSet()) { $0.insert($1) }
    }

    private static func ordered<T>(_ items: [T], by indexes: [Int]) -> [T] {
        zip(indexes, items).sorted { $0.0 < $1.0 }.map(\.1)
    }

    public func updateAlbum(_ identifier: String, edit: AlbumEdit) async throws -> CollectionRecord {
        let album = try LibraryFetch.requireAlbum(identifier)
        if edit.title != nil { try ChangeBlock.requireAllowed(album, .rename, name: "rename") }
        if !edit.add.isEmpty { try ChangeBlock.requireAllowed(album, .addContent, name: "addContent") }
        if !edit.remove.isEmpty { try ChangeBlock.requireAllowed(album, .removeContent, name: "removeContent") }
        let toAdd = try LibraryFetch.requireAssets(edit.add)
        let toRemove = try LibraryFetch.requireAssets(edit.remove)
        let refused = Mutex(false)
        try await ChangeBlock.perform {
            guard let request = PHAssetCollectionChangeRequest(for: album) else {
                refused.withLock { $0 = true }
                return
            }
            if let title = edit.title { request.title = title }
            if !toAdd.isEmpty { request.addAssets(toAdd as NSArray) }
            if !toRemove.isEmpty { request.removeAssets(toRemove as NSArray) }
        }
        if refused.withLock({ $0 }) { throw ToolError.writeNotVerified("Photos did not accept the request for this album") }
        return try await SystemPhotosReader().album(identifier)
    }


    public func createFolder(title: String, childIdentifiers: [String]) async throws -> CollectionRecord {
        let children = try LibraryFetch.requireCollections(childIdentifiers)
        let created = Mutex<String?>(nil)
        try await ChangeBlock.perform {
            let request = PHCollectionListChangeRequest.creationRequestForCollectionList(withTitle: title)
            if !children.isEmpty { request.addChildCollections(children as NSArray) }
            created.withLock { $0 = request.placeholderForCreatedCollectionList.localIdentifier }
        }
        guard let identifier = created.withLock({ $0 }) else {
            throw ToolError.writeNotVerified("Photos gave no identifier for the new folder")
        }
        return try await SystemPhotosReader().folder(identifier)
    }

    public func updateFolder(_ identifier: String?, edit: FolderEdit) async throws -> CollectionRecord {
        let list = try identifier.map(LibraryFetch.requireFolder)
        if let list {
            if edit.title != nil { try ChangeBlock.requireAllowed(list, .rename, name: "rename") }
            if !edit.add.isEmpty || edit.insert != nil || edit.replace != nil {
                try ChangeBlock.requireAllowed(list, .addContent, name: "addContent")
            }
            if !edit.remove.isEmpty || edit.replace != nil { try ChangeBlock.requireAllowed(list, .removeContent, name: "removeContent") }
            if edit.move != nil { try ChangeBlock.requireAllowed(list, .rearrangeContent, name: "rearrangeContent") }
        } else {
            if edit.title != nil {
                throw ToolError.badArgument(name: "title", reason: "the top level has no title; pass localIdentifier to rename a folder")
            }
            if let root = LibraryFetch.rootFolder() {
                if !edit.add.isEmpty || edit.insert != nil || edit.replace != nil {
                    try ChangeBlock.requireAllowed(root, .addContent, name: "addContent")
                }
                if !edit.remove.isEmpty || edit.replace != nil { try ChangeBlock.requireAllowed(root, .removeContent, name: "removeContent") }
                if edit.move != nil { try ChangeBlock.requireAllowed(root, .rearrangeContent, name: "rearrangeContent") }
            }
        }
        let current = LibraryFetch.children(of: list)
        try Self.validate(edit, count: current.count)
        let toAdd = try LibraryFetch.requireCollections(edit.add)
        let toRemove = try LibraryFetch.requireCollections(edit.remove)
        let toInsert = try LibraryFetch.requireCollections(edit.insert?.identifiers ?? [])
        let toReplace = try LibraryFetch.requireCollections(edit.replace?.identifiers ?? [])
        let refused = Mutex(false)
        try await ChangeBlock.perform {
            let request =
                list.flatMap { PHCollectionListChangeRequest(for: $0, childCollections: current) }
                ?? (list == nil ? PHCollectionListChangeRequest(forTopLevelCollectionListUserCollections: current) : nil)
            guard let request else {
                refused.withLock { $0 = true }
                return
            }
            if let title = edit.title { request.title = title }
            if !toAdd.isEmpty { request.addChildCollections(toAdd as NSArray) }
            if let insert = edit.insert {
                request.insertChildCollections(Self.ordered(toInsert, by: insert.indexes) as NSArray, at: Self.indexSet(insert.indexes))
            }
            if !toRemove.isEmpty { request.removeChildCollections(toRemove as NSArray) }
            if let replace = edit.replace {
                request.replaceChildCollections(at: Self.indexSet(replace.indexes), withChildCollections: Self.ordered(toReplace, by: replace.indexes) as NSArray)
            }
            if let move = edit.move {
                request.moveChildCollections(at: Self.indexSet(move.fromIndexes), to: move.toIndex)
            }
        }
        if refused.withLock({ $0 }) { throw ToolError.writeNotVerified("Photos did not accept the request for this folder") }
        return try await SystemPhotosReader().folder(identifier)
    }
}
