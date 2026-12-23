import Foundation
import Photos

enum LibraryFetch {

    static func assetOptions(
        matching terms: [Term<AssetKey>] = [], includeAllBurstAssets: Bool = true, prefetchMetadata: Bool = true
    ) -> PHFetchOptions {
        let options = PHFetchOptions()
        options.includeHiddenAssets = false
        options.predicate = NSCompoundPredicate(
            andPredicateWithSubpredicates: terms.map(PhotoMapping.predicate) + [NSPredicate(format: "isHidden == NO")])
        options.includeAllBurstAssets = includeAllBurstAssets
        options.prefetchAssetExtendedMetadata = prefetchMetadata
        return options
    }

    static func assetOptions(for query: AssetQuery) -> PHFetchOptions {
        let options = assetOptions(matching: query.terms, includeAllBurstAssets: query.includeAllBurstAssets)
        if !query.isNaturalOrder { options.sortDescriptors = sortDescriptors(query.effectiveSort) }
        if !query.includeAssetSourceTypes.isEmpty {
            options.includeAssetSourceTypes = PhotoMapping.mask(
                of: query.includeAssetSourceTypes, in: PhotoMapping.sourceTypes)
        }
        return options
    }

    private static func sortDescriptors<Key: QueryKey>(_ sort: [SortKey<Key>]) -> [NSSortDescriptor] {
        sort.map { NSSortDescriptor(key: $0.key.rawValue, ascending: $0.ascending) }
    }

    static func objects<Object: PHObject>(in fetched: PHFetchResult<Object>) -> [Object] {
        fetched.objects(at: IndexSet(integersIn: 0..<fetched.count))
    }

    private static func byIdentifier<Object: PHObject>(_ objects: [Object]) -> [String: Object] {
        Dictionary(objects.map { ($0.localIdentifier, $0) }) { first, _ in first }
    }

    static func assets(_ query: AssetQuery) throws -> PHFetchResult<PHAsset>? {
        switch query.source {
        case .library:
            return PHAsset.fetchAssets(with: assetOptions(for: query))
        case .collection(let identifier, keyAssetsOnly: true):
            return PHAsset.fetchKeyAssets(in: try requireAlbum(identifier), options: assetOptions(for: query))
        case .collection(let identifier, keyAssetsOnly: false):
            return PHAsset.fetchAssets(in: try requireAlbum(identifier), options: assetOptions(for: query))
        case .burst(let identifier):
            return PHAsset.fetchAssets(withBurstIdentifier: identifier, options: assetOptions(for: query))
        }
    }

    static func members(ofAlbum identifier: String) throws -> [PHAsset] {
        objects(in: PHAsset.fetchAssets(in: try requireAlbum(identifier), options: assetOptions(prefetchMetadata: false)))
    }

    static func assets(withIdentifiers identifiers: [String]) -> [String: PHAsset] {
        byIdentifier(objects(in: PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: assetOptions())))
    }

    static func requireAssets(_ identifiers: [String]) throws -> [PHAsset] {
        let found = assets(withIdentifiers: identifiers)
        let missing = identifiers.filter { found[$0] == nil }
        guard missing.isEmpty else { throw ToolError.assetsNotFound(missing) }
        return identifiers.compactMap { found[$0] }
    }

    static func requireAsset(_ identifier: String) throws -> PHAsset {
        guard let asset = assets(withIdentifiers: [identifier])[identifier] else {
            throw ToolError.assetNotFound(identifier)
        }
        return asset
    }

    static func albums(_ query: AlbumQuery) -> PHFetchResult<PHAssetCollection> {
        let options = PHFetchOptions()
        if !query.terms.isEmpty {
            options.predicate = NSCompoundPredicate(
                andPredicateWithSubpredicates: query.terms.map(PhotoMapping.predicate))
        }
        if !query.sort.isEmpty { options.sortDescriptors = sortDescriptors(query.sort) }
        if let identifiers = query.localIdentifiers {
            return PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: identifiers, options: options)
        }
        return PHAssetCollection.fetchAssetCollections(
            with: query.assetCollectionType == "smartAlbum" ? .smartAlbum : .album,
            subtype: PhotoMapping.value(of: query.assetCollectionSubtype, in: PhotoMapping.assetCollectionSubtypes) ?? .any,
            options: options)
    }

    static func albums(containing asset: PHAsset) -> PHFetchResult<PHAssetCollection> {
        PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil)
    }

    static func requireAlbum(_ identifier: String) throws -> PHAssetCollection {
        let found = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [identifier], options: nil)
        guard let album = found.firstObject else {
            throw ToolError.collectionNotFound(kind: "album", identifier: identifier)
        }
        return album
    }

    static func requireFolder(_ identifier: String) throws -> PHCollectionList {
        let found = PHCollectionList.fetchCollectionLists(withLocalIdentifiers: [identifier], options: nil)
        guard let folder = found.firstObject else {
            throw ToolError.collectionNotFound(kind: "folder", identifier: identifier)
        }
        return folder
    }

    static func rootFolder() -> PHCollectionList? {
        folders(type: .folder, subtype: .rootFolder).firstObject
    }

    static func folders(type: PHCollectionListType, subtype: PHCollectionListSubtype) -> PHFetchResult<PHCollectionList> {
        PHCollectionList.fetchCollectionLists(with: type, subtype: subtype, options: nil)
    }

    static func folder(containing collection: PHCollection) -> PHCollectionList? {
        PHCollectionList.fetchCollectionListsContaining(collection, options: nil).firstObject
    }

    static func children(of folder: PHCollectionList?) -> PHFetchResult<PHCollection> {
        guard let folder else { return PHCollection.fetchTopLevelUserCollections(with: nil) }
        return PHCollection.fetchCollections(in: folder, options: nil)
    }

    static func collections(withIdentifiers identifiers: [String]) -> [String: PHCollection] {
        let albums = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: identifiers, options: nil)
        let folders = PHCollectionList.fetchCollectionLists(withLocalIdentifiers: identifiers, options: nil)
        return byIdentifier(objects(in: albums) as [PHCollection] + objects(in: folders))
    }

    static func requireCollections(_ identifiers: [String]) throws -> [PHCollection] {
        let found = collections(withIdentifiers: identifiers)
        if let missing = identifiers.first(where: { found[$0] == nil }) {
            throw ToolError.collectionNotFound(kind: "album or folder", identifier: missing)
        }
        return identifiers.compactMap { found[$0] }
    }
}
