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


    private static func order(of fetched: PHFetchResult<PHAsset>, _ query: AssetQuery, limit: Int, offset: Int) -> [Int] {
        guard !query.isNaturalOrder else { return Array((0..<fetched.count).dropFirst(offset).prefix(limit)) }
        return PageOrder.indexes(
            count: fetched.count, offset: offset, limit: limit,
            sortKey: { index in
                query.effectiveSort.map { PhotoMapping.sortValue(of: fetched.object(at: index), key: $0.key) }
            },
            identifier: { fetched.object(at: $0).localIdentifier })
    }

    public func assets(_ query: AssetQuery, limit: Int, offset: Int) async throws -> PhotoPage<AssetRecord> {
        guard let fetched = try LibraryFetch.assets(query) else { return PhotoPage(rows: [], total: 0) }
        let order = Self.order(of: fetched, query, limit: limit, offset: offset)
        return PhotoPage(rows: order.map { PhotoMapping.record(fetched.object(at: $0)) }, total: fetched.count)
    }

    public func searchAssets(
        _ query: AssetQuery, text: String, limit: Int, offset: Int, ceiling: Int, budget: Duration
    ) async throws -> TextSearchResult {
        let deadline = ContinuousClock.now + budget
        guard let fetched = try LibraryFetch.assets(query) else {
            return TextSearchResult(rows: [], matches: 0, examined: 0, stop: .end, lastExaminedDate: nil)
        }
        return TextScan.run(
            order: Self.order(of: fetched, query, limit: ceiling, offset: 0), total: fetched.count, offset: offset,
            limit: limit, deadline: deadline,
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

    public func detail(of localIdentifier: String, albumLimit: Int, albumOffset: Int) async throws -> AssetDetail {
        let asset = try LibraryFetch.requireAsset(localIdentifier)
        let metadata = asset.extendedMetadata
        let albums = Self.page(LibraryFetch.albums(containing: asset), limit: albumLimit, offset: albumOffset)
        return AssetDetail(
            asset: PhotoMapping.record(asset), caption: metadata.caption,
            originalFilename: metadata.originalFilename, keywords: metadata.keywords,
            resources: PHAssetResource.assetResources(for: asset).map(PhotoMapping.record),
            allowedEditOperations: PhotoMapping.allowedOperations(asset), albums: albums.rows,
            albumsTotal: albums.total)
    }

    public func resources(of localIdentifier: String) async throws -> [ResourceRecord] {
        PHAssetResource.assetResources(for: try LibraryFetch.requireAsset(localIdentifier)).map(PhotoMapping.record)
    }


    public func image(_ request: ImageRequest) async throws -> ImageResult {
        let asset = try LibraryFetch.requireAsset(request.localIdentifier)
        return try await withCheckedThrowingContinuation { continuation in
            Thread.detachNewThread {
                continuation.resume(with: Result { try Self.renderImage(of: asset, request) })
            }
        }
    }

    static func imageOptions(for request: ImageRequest) -> PHImageRequestOptions {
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
        return options
    }

    private static func renderImage(of asset: PHAsset, _ request: ImageRequest) throws -> ImageResult {
        let options = imageOptions(for: request)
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

    static func encode(_ image: CGImage) throws -> ImageResult {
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
        of localIdentifier: String, type: String, to destination: URL, isNetworkAccessAllowed: Bool
    ) async throws -> ExportedResource {
        let asset = try LibraryFetch.requireAsset(localIdentifier)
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


    private static func page<Collection: PHCollection>(_ fetched: PHFetchResult<Collection>, limit: Int, offset: Int)
        -> PhotoPage<CollectionRecord>
    {
        PhotoPage(
            rows: (0..<fetched.count).dropFirst(offset).prefix(limit).map { PhotoMapping.record(fetched.object(at: $0)) },
            total: fetched.count)
    }

    public func albums(_ query: AlbumQuery, limit: Int, offset: Int) async throws -> PhotoPage<CollectionRecord> {
        let fetched = LibraryFetch.albums(query)
        guard !query.sort.isEmpty else { return Self.page(fetched, limit: limit, offset: offset) }
        let order = PageOrder.indexes(
            count: fetched.count, offset: offset, limit: limit,
            sortKey: { index in query.sort.map { PhotoMapping.sortValue(of: fetched.object(at: index), key: $0.key) } },
            identifier: { fetched.object(at: $0).localIdentifier })
        return PhotoPage(rows: order.map { PhotoMapping.record(fetched.object(at: $0)) }, total: fetched.count)
    }

    public func collections(_ listing: CollectionListing, limit: Int, offset: Int) async throws
        -> PhotoPage<CollectionRecord>
    {
        switch listing {
        case .topLevel:
            return Self.page(LibraryFetch.children(of: nil), limit: limit, offset: offset)
        case .children(let identifier):
            let folder = try LibraryFetch.requireFolder(identifier)
            return Self.page(LibraryFetch.children(of: folder), limit: limit, offset: offset)
        case .lists(let type, let subtype):
            let folders = LibraryFetch.folders(
                type: type == "smartFolder" ? .smartFolder : .folder,
                subtype: PhotoMapping.value(of: subtype, in: PhotoMapping.collectionListSubtypes) ?? .any)
            return Self.page(folders, limit: limit, offset: offset)
        }
    }

    public func albumMembers(_ localIdentifier: String) async throws -> [String] {
        try LibraryFetch.members(ofAlbum: localIdentifier).map(\.localIdentifier)
    }

    public func folderChildren(_ localIdentifier: String?) async throws -> [String] {
        let folder = try localIdentifier.map(LibraryFetch.requireFolder)
        return LibraryFetch.objects(in: LibraryFetch.children(of: folder)).map(\.localIdentifier)
    }

    public func assetRecords(_ localIdentifiers: [String]) async throws -> [AssetRecord] {
        let found = LibraryFetch.assets(withIdentifiers: localIdentifiers)
        return localIdentifiers.compactMap { found[$0].map(PhotoMapping.record) }
    }

    public func existingCollections(_ localIdentifiers: [String]) async -> Set<String> {
        Set(LibraryFetch.collections(withIdentifiers: localIdentifiers).keys)
    }

    public func album(_ localIdentifier: String) async throws -> CollectionRecord {
        PhotoMapping.record(try LibraryFetch.requireAlbum(localIdentifier))
    }

    public func folder(_ localIdentifier: String?) async throws -> CollectionRecord {
        if let localIdentifier { return PhotoMapping.record(try LibraryFetch.requireFolder(localIdentifier)) }
        guard let root = LibraryFetch.rootFolder() else {
            throw ToolError.collectionNotFound(kind: "root folder", identifier: "")
        }
        return PhotoMapping.record(root)
    }


    private static func objects(_ identifiers: [String]) -> [String: LibraryObject] {
        let assets = LibraryFetch.assets(withIdentifiers: identifiers)
        let collections = LibraryFetch.collections(withIdentifiers: identifiers.filter { assets[$0] == nil })
        return assets.mapValues { .asset(PhotoMapping.record($0)) }
            .merging(collections.mapValues { .collection(PhotoMapping.record($0)) }) { asset, _ in asset }
    }

    public func identifierMappings(forLocalIdentifiers identifiers: [String]) async throws -> [IdentifierMapping] {
        IdentifierMapping.mappings(forLocalIdentifiers: identifiers, fetched: Self.objects(identifiers)) { fetched in
            PHPhotoLibrary.shared().cloudIdentifierMappings(forLocalIdentifiers: fetched).mapValues { result in
                result.map(\.archivalStringValue).mapError(PhotoMapping.failure)
            }
        }
    }

    static func candidates(in error: any Error) -> Result<[String], FailureRecord> {
        if let matches = (error as NSError).userInfo[PHLocalIdentifiersErrorKey] as? [String] { return .success(matches) }
        let failure = PhotoMapping.failure(error)
        return failure == IdentifierMapping.identifierNotFound ? .success([]) : .failure(failure)
    }

    public func identifierMappings(forCloudIdentifiers archived: [String], syncedOnly: Bool) async throws
        -> [IdentifierMapping]
    {
        let parsed = archived.map { ($0, PHCloudIdentifier(archivalStringValue: $0)) }
        let identifiers = parsed.compactMap(\.1)
        let mapped =
            syncedOnly
            ? PHPhotoLibrary.shared().localIdentifierMappings(forSynced: identifiers)
            : PHPhotoLibrary.shared().localIdentifierMappings(for: identifiers)
        let candidates = mapped.mapValues { $0.map { [$0] }.flatMapError(Self.candidates) }
        let fetched = Self.objects(Array(Set(candidates.values.flatMap { (try? $0.get()) ?? [] })))
        return parsed.map { requested, identifier in
            guard let identifier else {
                return IdentifierMapping(requested: requested, failure: IdentifierMapping.notAnArchivalString)
            }
            return IdentifierMapping.mapping(
                forCloudIdentifier: requested, candidates: candidates[identifier] ?? .success([]), fetched: fetched)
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

    private static func changeRecord(
        _ details: PHPersistentObjectChangeDetails, changeToken: String, objectType: String, limit: Int
    ) -> ChangeRecord? {
        func record<Found>(
            fetch: ([String]) -> [String: Found], record: (Found) -> LibraryObject
        ) -> ChangeRecord? {
            ChangeRecord(
                changeToken: changeToken, objectType: objectType, inserted: details.insertedLocalIdentifiers,
                updated: details.updatedLocalIdentifiers, deleted: details.deletedLocalIdentifiers, limit: limit,
                fetch: fetch, record: record)
        }
        return objectType == ChangeRecord.assetType
            ? record(fetch: LibraryFetch.assets(withIdentifiers:)) { .asset(PhotoMapping.record($0)) }
            : record(fetch: LibraryFetch.collections(withIdentifiers:)) { .collection(PhotoMapping.record($0)) }
    }

    public func changes(since token: String, objectType: String, identifierLimit: Int) async throws -> ChangeBatch {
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
        return try ChangeBatch(reading: fetched, identifierLimit: identifierLimit, currentChangeToken: current) {
            change, remaining in
            let changeToken = try Self.archive(change.changeToken)
            let details: PHPersistentObjectChangeDetails?
            do {
                details = try change.changeDetails(for: type)
            } catch {
                throw ToolError.photosFailure(error)
            }
            let record = details.flatMap {
                Self.changeRecord($0, changeToken: changeToken, objectType: objectType, limit: remaining)
            }
            return (changeToken, record)
        }
    }
}
