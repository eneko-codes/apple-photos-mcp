import AppKit
import Foundation
import ImageIO
import Photos
import UniformTypeIdentifiers

public struct SystemPhotosReader: PhotosReading {

    public init() {}

    public func authorization() -> PhotoAuthorization {
        Self.map(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    public func requestAccess() async -> PhotoAuthorization {
        Self.map(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
    }

    static func map(_ status: PHAuthorizationStatus) -> PhotoAuthorization {
        switch status {
        case .authorized: .authorized
        case .limited: .limited
        case .denied: .denied
        case .restricted: .restricted
        case .notDetermined: .notDetermined
        @unknown default: .denied
        }
    }

    public func unavailabilityReason() -> FailureRecord? {
        PHPhotoLibrary.shared().unavailabilityReason.map(PhotoMapping.failure)
    }


    static func visibleAssets(withIdentifiers identifiers: [String], includeHiddenAssets: Bool) -> [PHAsset] {
        let options = PHFetchOptions()
        options.includeHiddenAssets = includeHiddenAssets
        options.prefetchAssetExtendedMetadata = true
        var found: [String: PHAsset] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: options).enumerateObjects { asset, _, _ in
            if includeHiddenAssets || !asset.isHidden { found[asset.localIdentifier] = asset }
        }
        return identifiers.compactMap { found[$0] }
    }

    static func requireAssets(_ identifiers: [String], includeHiddenAssets: Bool) throws -> [PHAsset] {
        let found = visibleAssets(withIdentifiers: identifiers, includeHiddenAssets: includeHiddenAssets)
        let present = Set(found.map(\.localIdentifier))
        let missing = identifiers.filter { !present.contains($0) }
        guard missing.isEmpty else {
            throw identifiers.count == 1
                ? ToolError.assetNotFound(missing[0]) : ToolError.assetsNotFound(missing)
        }
        return found
    }

    static func requireAsset(_ identifier: String, includeHiddenAssets: Bool) throws -> PHAsset {
        try requireAssets([identifier], includeHiddenAssets: includeHiddenAssets)[0]
    }

    static func requireAssetCollection(_ identifier: String) throws -> PHAssetCollection {
        guard
            let album = PHAssetCollection.fetchAssetCollections(
                withLocalIdentifiers: [identifier], options: nil
            ).firstObject
        else { throw ToolError.collectionNotFound(kind: "album", identifier: identifier) }
        return album
    }

    static func requireCollectionList(_ identifier: String) throws -> PHCollectionList {
        guard
            let list = PHCollectionList.fetchCollectionLists(
                withLocalIdentifiers: [identifier], options: nil
            ).firstObject
        else { throw ToolError.collectionNotFound(kind: "folder", identifier: identifier) }
        return list
    }

    static func collections(withIdentifiers identifiers: [String], strict: Bool = true) throws -> [PHCollection] {
        var found: [String: PHCollection] = [:]
        PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: identifiers, options: nil)
            .enumerateObjects { collection, _, _ in found[collection.localIdentifier] = collection }
        PHCollectionList.fetchCollectionLists(withLocalIdentifiers: identifiers, options: nil)
            .enumerateObjects { collection, _, _ in found[collection.localIdentifier] = collection }
        let missing = identifiers.filter { found[$0] == nil }
        if strict, let first = missing.first {
            throw ToolError.collectionNotFound(kind: "album or folder", identifier: first)
        }
        return identifiers.compactMap { found[$0] }
    }


    static func options(for query: AssetQuery) -> PHFetchOptions {
        let options = PHFetchOptions()
        var predicates = query.terms.map(PhotoMapping.predicate)
        if !query.includeHiddenAssets { predicates.append(NSPredicate(format: "isHidden == NO")) }
        if !predicates.isEmpty { options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: predicates) }
        let sort =
            query.sort.isEmpty && !query.isNaturalOrder
            ? [SortKey(key: AssetKey.creationDate, ascending: false)] : query.sort
        if !sort.isEmpty {
            options.sortDescriptors = sort.map { NSSortDescriptor(key: $0.key.rawValue, ascending: $0.ascending) }
        }
        options.includeHiddenAssets = query.includeHiddenAssets
        options.prefetchAssetExtendedMetadata = true
        options.includeAllBurstAssets = query.includeAllBurstAssets
        if !query.includeAssetSourceTypes.isEmpty {
            options.includeAssetSourceTypes = PhotoMapping.mask(
                of: query.includeAssetSourceTypes, in: PhotoMapping.sourceTypes)
        }
        return options
    }

    public func assets(_ query: AssetQuery, limit: Int, offset: Int) async throws -> PhotoPage<AssetRecord> {
        let options = Self.options(for: query)
        let fetched: PHFetchResult<PHAsset>
        switch query.source {
        case .library:
            fetched = PHAsset.fetchAssets(with: options)
        case .collection(let identifier, let keyAssetsOnly):
            let album = try Self.requireAssetCollection(identifier)
            if keyAssetsOnly {
                guard let key = PHAsset.fetchKeyAssets(in: album, options: options) else {
                    return PhotoPage(rows: [], total: 0)
                }
                fetched = key
            } else {
                fetched = PHAsset.fetchAssets(in: album, options: options)
            }
        case .burst(let identifier):
            fetched = PHAsset.fetchAssets(withBurstIdentifier: identifier, options: options)
        }
        let total = fetched.count
        let sort = query.sort.isEmpty ? [SortKey(key: AssetKey.creationDate, ascending: false)] : query.sort
        let indexes =
            query.isNaturalOrder
            ? Array(min(offset, total)..<min(offset + limit, total))
            : PageOrder.indexes(
                count: total, offset: offset, limit: limit,
                sortKey: { index in sort.map { PhotoMapping.sortValue(of: fetched.object(at: index), key: $0.key) } },
                identifier: { fetched.object(at: $0).localIdentifier })
        return PhotoPage(rows: indexes.map { PhotoMapping.record(fetched.object(at: $0)) }, total: total)
    }

    public func searchAssets(
        _ query: AssetQuery, text: String, limit: Int, offset: Int, ceiling: Int, budget: Duration
    ) async throws -> TextSearchResult {
        let deadline = ContinuousClock.now + budget
        let options = Self.options(for: query)
        let fetched: PHFetchResult<PHAsset>
        switch query.source {
        case .library:
            fetched = PHAsset.fetchAssets(with: options)
        case .collection(let identifier, let keyAssetsOnly):
            let album = try Self.requireAssetCollection(identifier)
            if keyAssetsOnly {
                guard let key = PHAsset.fetchKeyAssets(in: album, options: options) else {
                    return TextSearchResult(rows: [], matches: 0, examined: 0, stop: .end, lastExaminedDate: nil)
                }
                fetched = key
            } else {
                fetched = PHAsset.fetchAssets(in: album, options: options)
            }
        case .burst(let identifier):
            fetched = PHAsset.fetchAssets(withBurstIdentifier: identifier, options: options)
        }
        let total = fetched.count
        let reach = min(total, ceiling)
        let sort = query.sort.isEmpty ? [SortKey(key: AssetKey.creationDate, ascending: false)] : query.sort
        let order =
            query.isNaturalOrder
            ? Array(0..<reach)
            : PageOrder.indexes(
                count: total, offset: 0, limit: reach,
                sortKey: { index in sort.map { PhotoMapping.sortValue(of: fetched.object(at: index), key: $0.key) } },
                identifier: { fetched.object(at: $0).localIdentifier })
        return TextScan.run(
            order: order, total: total, offset: offset, limit: limit, deadline: deadline,
            examine: { index in
                let asset = fetched.object(at: index)
                let metadata = asset.extendedMetadata
                let matches = TextFilter.matches(
                    query: text, caption: metadata.caption, keywords: metadata.keywords,
                    originalFilename: metadata.originalFilename)
                return (matches, asset.creationDate)
            },
            record: { PhotoMapping.record(fetched.object(at: $0)) })
    }

    public func detail(of localIdentifier: String, includeHiddenAssets: Bool, albumLimit: Int, albumOffset: Int)
        async throws -> AssetDetail
    {
        let asset = try Self.requireAsset(localIdentifier, includeHiddenAssets: includeHiddenAssets)
        let metadata = asset.extendedMetadata
        let albums = PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil)
        let rows = (min(albumOffset, albums.count)..<min(albumOffset + albumLimit, albums.count))
            .map { PhotoMapping.record(albums.object(at: $0)) }
        return AssetDetail(
            asset: PhotoMapping.record(asset), caption: metadata.caption,
            originalFilename: metadata.originalFilename, keywords: metadata.keywords,
            resources: PHAssetResource.assetResources(for: asset).map(PhotoMapping.record),
            allowedEditOperations: PhotoMapping.allowedOperations(asset), albums: rows,
            albumsTotal: albums.count)
    }

    public func resources(of localIdentifier: String, includeHiddenAssets: Bool) async throws -> [ResourceRecord] {
        let asset = try Self.requireAsset(localIdentifier, includeHiddenAssets: includeHiddenAssets)
        return PHAssetResource.assetResources(for: asset).map(PhotoMapping.record)
    }


    public func image(_ request: ImageRequest) async throws -> ImageResult {
        let asset = try Self.requireAsset(request.localIdentifier, includeHiddenAssets: request.includeHiddenAssets)
        return try await withCheckedThrowingContinuation { continuation in
            Thread.detachNewThread {
                continuation.resume(with: Result { try Self.renderImage(of: asset, request) })
            }
        }
    }

    private static func renderImage(of asset: PHAsset, _ request: ImageRequest) throws -> ImageResult {
        let options = PHImageRequestOptions()
        options.version =
            switch request.version {
            case "unadjusted": .unadjusted
            case "original": .original
            default: .current
            }
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        options.isSynchronous = true
        options.isNetworkAccessAllowed = request.isNetworkAccessAllowed
        if let crop = request.normalizedCropRect {
            options.normalizedCropRect = CGRect(x: crop.x, y: crop.y, width: crop.width, height: crop.height)
        }
        var delivery = ImageDelivery<NSImage>()
        PHImageManager.default().requestImage(
            for: asset, targetSize: CGSize(width: request.width, height: request.height),
            contentMode: request.contentMode == "aspectFill" ? .aspectFill : .aspectFit, options: options
        ) { image, details in
            delivery.record(image, info: details)
        }
        if let error = delivery.error { throw ToolError.photosFailure(error) }
        guard let image = delivery.best else {
            throw ToolError.noImage(
                delivery.whyThereIsNoImage(asset: request.localIdentifier, networkAllowed: request.isNetworkAccessAllowed))
        }
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            throw ToolError.noImage("Photos delivered an image of \(image.size) that could not be read as pixels.")
        }
        var result = try encode(cgImage)
        result.degraded = delivery.bestIsDegraded
        return result
    }

    private static func encode(_ image: CGImage) throws -> ImageResult {
        var current = image
        var scaled = false
        let longest = max(image.width, image.height)
        if longest > Configuration.imageSizeRange.upperBound {
            let ratio = Double(Configuration.imageSizeRange.upperBound) / Double(longest)
            guard
                let fitted = resized(
                    image, width: max(Int(Double(image.width) * ratio), 1), height: max(Int(Double(image.height) * ratio), 1))
            else { throw ToolError.storeFailure("the image could not be scaled") }
            current = fitted
            scaled = true
        }
        while true {
            for quality in Configuration.imageQualities {
                let data = NSMutableData()
                guard
                    let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
                else { throw ToolError.storeFailure("the image could not be encoded") }
                CGImageDestinationAddImage(
                    destination, current, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
                guard CGImageDestinationFinalize(destination) else {
                    throw ToolError.storeFailure("the image could not be encoded")
                }
                if data.length <= Configuration.imageByteLimit {
                    return ImageResult(
                        data: data as Data, mimeType: "image/jpeg", pixelWidth: current.width,
                        pixelHeight: current.height, scaledDown: scaled)
                }
            }
            guard current.width > 1, current.height > 1, let smaller = halved(current) else {
                throw ToolError.imageTooLarge(bytes: Configuration.imageByteLimit)
            }
            current = smaller
            scaled = true
        }
    }

    private static func halved(_ image: CGImage) -> CGImage? {
        resized(image, width: max(image.width / 2, 1), height: max(image.height / 2, 1))
    }

    private static func resized(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    public func exportResource(
        of localIdentifier: String, includeHiddenAssets: Bool, type: String, to destination: URL,
        isNetworkAccessAllowed: Bool
    ) async throws -> ExportedResource {
        let asset = try Self.requireAsset(localIdentifier, includeHiddenAssets: includeHiddenAssets)
        let resources = PHAssetResource.assetResources(for: asset)
        guard let resource = resources.first(where: { PhotoMapping.resourceTypeName($0.type) == type }) else {
            throw ToolError.resourceNotFound(
                type: type, available: resources.map { PhotoMapping.resourceTypeName($0.type) })
        }
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = isNetworkAccessAllowed
        do {
            try await PHAssetResourceManager.default().writeData(for: resource, toFile: destination, options: options)
        } catch {
            throw ToolError.photosFailure(error)
        }
        let attributes = try? FileManager.default.attributesOfItem(atPath: destination.path)
        guard let size = (attributes?[.size] as? NSNumber)?.intValue else {
            throw ToolError.writeNotVerified("the exported file is not at \(destination.path)")
        }
        return ExportedResource(path: destination.path, size: size)
    }


    public func albums(_ query: AlbumQuery, limit: Int, offset: Int) async throws -> PhotoPage<CollectionRecord> {
        let options = PHFetchOptions()
        if !query.terms.isEmpty {
            options.predicate = NSCompoundPredicate(
                andPredicateWithSubpredicates: query.terms.map(PhotoMapping.predicate))
        }
        if !query.sort.isEmpty {
            options.sortDescriptors = query.sort.map { NSSortDescriptor(key: $0.key.rawValue, ascending: $0.ascending) }
        }
        let fetched: PHFetchResult<PHAssetCollection>
        if let identifiers = query.localIdentifiers {
            fetched = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: identifiers, options: options)
        } else {
            let type: PHAssetCollectionType = query.assetCollectionType == "smartAlbum" ? .smartAlbum : .album
            let subtype =
                PhotoMapping.value(of: query.assetCollectionSubtype, in: PhotoMapping.assetCollectionSubtypes)
                ?? .any
            fetched = PHAssetCollection.fetchAssetCollections(with: type, subtype: subtype, options: options)
        }
        let total = fetched.count
        let indexes =
            query.sort.isEmpty
            ? Array(min(offset, total)..<min(offset + limit, total))
            : PageOrder.indexes(
                count: total, offset: offset, limit: limit,
                sortKey: { index in query.sort.map { PhotoMapping.sortValue(of: fetched.object(at: index), key: $0.key) } },
                identifier: { fetched.object(at: $0).localIdentifier })
        return PhotoPage(rows: indexes.map { PhotoMapping.record(fetched.object(at: $0)) }, total: total)
    }

    private static func page<Collection: PHCollection>(_ fetched: PHFetchResult<Collection>, limit: Int, offset: Int)
        -> PhotoPage<CollectionRecord>
    {
        let total = fetched.count
        let rows = (min(offset, total)..<min(offset + limit, total)).map { PhotoMapping.record(fetched.object(at: $0)) }
        return PhotoPage(rows: rows, total: total)
    }

    public func collections(_ listing: CollectionListing, limit: Int, offset: Int) async throws
        -> PhotoPage<CollectionRecord>
    {
        switch listing {
        case .topLevel:
            return Self.page(PHCollection.fetchTopLevelUserCollections(with: nil), limit: limit, offset: offset)
        case .children(let identifier):
            let list = try Self.requireCollectionList(identifier)
            return Self.page(PHCollection.fetchCollections(in: list, options: nil), limit: limit, offset: offset)
        case .lists(let type, let subtype):
            let listType: PHCollectionListType = type == "smartFolder" ? .smartFolder : .folder
            let listSubtype = PhotoMapping.value(of: subtype, in: PhotoMapping.collectionListSubtypes) ?? .any
            return Self.page(
                PHCollectionList.fetchCollectionLists(with: listType, subtype: listSubtype, options: nil),
                limit: limit, offset: offset)
        }
    }

    public func albumMembers(_ localIdentifier: String) async throws -> [String] {
        let album = try Self.requireAssetCollection(localIdentifier)
        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        var members: [String] = []
        PHAsset.fetchAssets(in: album, options: options).enumerateObjects { asset, _, _ in
            members.append(asset.localIdentifier)
        }
        return members
    }

    public func folderChildren(_ localIdentifier: String?) async throws -> [String] {
        let children: PHFetchResult<PHCollection> =
            if let localIdentifier {
                PHCollection.fetchCollections(in: try Self.requireCollectionList(localIdentifier), options: nil)
            } else {
                PHCollection.fetchTopLevelUserCollections(with: nil)
            }
        var members: [String] = []
        children.enumerateObjects { collection, _, _ in members.append(collection.localIdentifier) }
        return members
    }

    public func assetRecords(_ localIdentifiers: [String], includeHiddenAssets: Bool) async -> [AssetRecord] {
        Self.visibleAssets(withIdentifiers: localIdentifiers, includeHiddenAssets: includeHiddenAssets)
            .map(PhotoMapping.record)
    }

    public func collectionRecords(_ localIdentifiers: [String]) async -> [CollectionRecord] {
        ((try? Self.collections(withIdentifiers: localIdentifiers, strict: false)) ?? []).map(PhotoMapping.record)
    }

    public func existingAssets(_ localIdentifiers: [String]) async -> Set<String> {
        Set(Self.visibleAssets(withIdentifiers: localIdentifiers, includeHiddenAssets: true).map(\.localIdentifier))
    }

    public func existingCollections(_ localIdentifiers: [String]) async -> Set<String> {
        guard let found = try? Self.collections(withIdentifiers: localIdentifiers, strict: false) else { return [] }
        return Set(found.map(\.localIdentifier))
    }

    public func album(_ localIdentifier: String) async throws -> CollectionRecord {
        PhotoMapping.record(try Self.requireAssetCollection(localIdentifier))
    }

    public func folder(_ localIdentifier: String?) async throws -> CollectionRecord {
        if let localIdentifier { return PhotoMapping.record(try Self.requireCollectionList(localIdentifier)) }
        guard
            let root = PHCollectionList.fetchCollectionLists(with: .folder, subtype: .rootFolder, options: nil)
                .firstObject
        else { throw ToolError.collectionNotFound(kind: "root folder", identifier: "") }
        return PhotoMapping.record(root)
    }


    public func identifierMappings(forLocalIdentifiers identifiers: [String]) async throws -> [IdentifierMapping] {
        let mappings = PHPhotoLibrary.shared().cloudIdentifierMappings(forLocalIdentifiers: identifiers)
        return identifiers.map { identifier in
            switch mappings[identifier] {
            case .success(let cloud)?:
                IdentifierMapping(
                    requested: identifier, localIdentifier: identifier, cloudIdentifier: cloud.archivalStringValue)
            case .failure(let error)?:
                IdentifierMapping(
                    requested: identifier, localIdentifier: identifier, failure: PhotoMapping.failure(error))
            case nil:
                IdentifierMapping(
                    requested: identifier, localIdentifier: identifier,
                    failure: FailureRecord(domain: "PHPhotosErrorDomain", code: 3201, name: "identifierNotFound"))
            }
        }
    }

    public func identifierMappings(forCloudIdentifiers archived: [String], syncedOnly: Bool) async throws
        -> [IdentifierMapping]
    {
        let parsed = archived.map { ($0, PHCloudIdentifier(archivalStringValue: $0)) }
        let identifiers = parsed.compactMap(\.1)
        let mappings =
            syncedOnly
            ? PHPhotoLibrary.shared().localIdentifierMappings(forSynced: identifiers)
            : PHPhotoLibrary.shared().localIdentifierMappings(for: identifiers)
        return parsed.map { requested, identifier in
            guard let identifier else {
                return IdentifierMapping(
                    requested: requested, cloudIdentifier: requested,
                    failure: FailureRecord(domain: "apple-photos-mcp", code: 0, name: "notAnArchivalString"))
            }
            switch mappings[identifier] {
            case .success(let local)?:
                return IdentifierMapping(requested: requested, localIdentifier: local, cloudIdentifier: requested)
            case .failure(let error)?:
                let matches = (error as NSError).userInfo[PHLocalIdentifiersErrorKey] as? [String] ?? []
                return IdentifierMapping(
                    requested: requested, cloudIdentifier: requested, matchingLocalIdentifiers: matches,
                    failure: PhotoMapping.failure(error))
            case nil:
                return IdentifierMapping(
                    requested: requested, cloudIdentifier: requested,
                    failure: FailureRecord(domain: "PHPhotosErrorDomain", code: 3201, name: "identifierNotFound"))
            }
        }
    }


    static func archive(_ token: PHPersistentChangeToken) throws -> String {
        do {
            return try NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
                .base64EncodedString()
        } catch {
            throw ToolError.storeFailure("a change token could not be archived")
        }
    }

    static func unarchive(_ text: String) throws -> PHPersistentChangeToken {
        guard let data = Data(base64Encoded: text),
            let token = try? NSKeyedUnarchiver.unarchivedObject(ofClass: PHPersistentChangeToken.self, from: data)
        else { throw ToolError.badArgument(name: "changeToken", reason: "it is not a token this tool returned") }
        return token
    }

    public func currentChangeToken() async throws -> String {
        try Self.archive(PHPhotoLibrary.shared().currentChangeToken)
    }

    public func changes(since token: String, objectType: String, identifierLimit: Int, includeHiddenAssets: Bool)
        async throws -> ChangeBatch
    {
        let type: PHObjectType =
            switch objectType {
            case "assetCollection": .assetCollection
            case "collectionList": .collectionList
            default: .asset
            }
        let current = try await currentChangeToken()
        let fetched: PHPersistentChangeFetchResult
        do {
            fetched = try PHPhotoLibrary.shared().fetchPersistentChanges(since: try Self.unarchive(token))
        } catch let error as ToolError {
            throw error
        } catch {
            throw ToolError.photosFailure(error)
        }
        var records: [ChangeRecord] = []
        var budget = identifierLimit
        var examined: String?
        var more = false
        for change in fetched {
            if budget <= 0 {
                more = true
                break
            }
            examined = try Self.archive(change.changeToken)
            let details: PHPersistentObjectChangeDetails?
            do {
                details = try change.changeDetails(for: type)
            } catch {
                throw ToolError.photosFailure(error)
            }
            guard let details, let tokenText = examined else { continue }
            let hiding = type == .asset && !includeHiddenAssets
            let inserted = Self.withoutHidden(details.insertedLocalIdentifiers.sorted(), when: hiding)
            let updated = Self.withoutHidden(details.updatedLocalIdentifiers.sorted(), when: hiding)
            let deleted = details.deletedLocalIdentifiers.sorted()
            if inserted.isEmpty && updated.isEmpty && deleted.isEmpty { continue }
            let kept = Self.share(budget, among: [inserted, updated, deleted])
            records.append(
                ChangeRecord(
                    changeToken: tokenText, objectType: objectType, inserted: Array(inserted.prefix(kept[0])),
                    updated: Array(updated.prefix(kept[1])), deleted: Array(deleted.prefix(kept[2])),
                    insertedTotal: inserted.count, updatedTotal: updated.count, deletedTotal: deleted.count))
            budget -= kept.reduce(0, +)
        }
        return ChangeBatch(
            changes: records, moreChangesExist: more, continueFrom: more ? examined : nil,
            currentChangeToken: current)
    }

    static func withoutHidden(_ identifiers: [String], when hiding: Bool) -> [String] {
        guard hiding, !identifiers.isEmpty else { return identifiers }
        let hidden = Set(
            visibleAssets(withIdentifiers: identifiers, includeHiddenAssets: true).filter(\.isHidden).map(\.localIdentifier))
        return identifiers.filter { !hidden.contains($0) }
    }

    static func share(_ budget: Int, among lists: [[String]]) -> [Int] {
        var remaining = budget
        return lists.map { list in
            let kept = min(list.count, max(remaining, 0))
            remaining -= kept
            return kept
        }
    }
}
