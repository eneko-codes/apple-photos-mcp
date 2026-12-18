import Foundation
import Photos

public struct SystemPhotosDeleter: PhotosDeleting {

    public init() {}

    public func deleteAssets(_ identifiers: [String], includeHiddenAssets: Bool) async throws -> [AssetRecord] {
        let assets = try SystemPhotosReader.requireAssets(identifiers, includeHiddenAssets: includeHiddenAssets)
        try ChangeBlock.requireAllowed(assets, .delete, name: "delete")
        let records = assets.map(PhotoMapping.record)
        try await ChangeBlock.perform { PHAssetChangeRequest.deleteAssets(assets as NSArray) }
        return records
    }

    public func deleteAlbum(_ identifier: String) async throws -> CollectionRecord {
        let album = try SystemPhotosReader.requireAssetCollection(identifier)
        try ChangeBlock.requireAllowed(album, .delete, name: "delete")
        let record = PhotoMapping.record(album)
        try await ChangeBlock.perform { PHAssetCollectionChangeRequest.deleteAssetCollections([album] as NSArray) }
        return record
    }

    private static func descendants(of list: PHCollectionList, into rows: inout [CollectionRecord], identifiers: inout [String], total: inout Int) {
        let children = PHCollection.fetchCollections(in: list, options: nil)
        for index in 0..<children.count {
            let child = children.object(at: index)
            total += 1
            identifiers.append(child.localIdentifier)
            if rows.count < Configuration.descendantRows { rows.append(PhotoMapping.record(child)) }
            if let nested = child as? PHCollectionList { descendants(of: nested, into: &rows, identifiers: &identifiers, total: &total) }
        }
    }

    public func deleteFolder(_ identifier: String) async throws -> FolderDeletion {
        let list = try SystemPhotosReader.requireCollectionList(identifier)
        try ChangeBlock.requireAllowed(list, .delete, name: "delete")
        var rows: [CollectionRecord] = []
        var total = 0
        var identifiers: [String] = []
        Self.descendants(of: list, into: &rows, identifiers: &identifiers, total: &total)
        let record = PhotoMapping.record(list)
        try await ChangeBlock.perform { PHCollectionListChangeRequest.deleteCollectionLists([list] as NSArray) }
        return FolderDeletion(folder: record, descendants: rows, descendantsTotal: total, descendantIdentifiers: identifiers)
    }
}
