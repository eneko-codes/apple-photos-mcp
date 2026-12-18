import CoreLocation
import Foundation
import Photos

enum PhotoMapping {

    static let mediaTypes: [(String, PHAssetMediaType)] = [
        ("unknown", .unknown), ("image", .image), ("video", .video), ("audio", .audio),
    ]

    static let mediaSubtypes: [(String, PHAssetMediaSubtype)] = [
        ("photoPanorama", .photoPanorama), ("photoHDR", .photoHDR),
        ("photoScreenshot", .photoScreenshot), ("photoLive", .photoLive),
        ("photoDepthEffect", .photoDepthEffect), ("photoAnimation", .photoAnimation),
        ("spatialMedia", .spatialMedia), ("videoStreamed", .videoStreamed),
        ("videoHighFrameRate", .videoHighFrameRate), ("videoTimelapse", .videoTimelapse),
        ("videoScreenRecording", .videoScreenRecording), ("videoCinematic", .videoCinematic),
    ]

    static let burstSelectionTypes: [(String, PHAssetBurstSelectionType)] = [
        ("autoPick", .autoPick), ("userPick", .userPick),
    ]

    static let sourceTypes: [(String, PHAssetSourceType)] = [
        ("userLibrary", .typeUserLibrary), ("cloudShared", .typeCloudShared),
        ("iTunesSynced", .typeiTunesSynced),
    ]

    static let resourceTypes: [(String, PHAssetResourceType)] = [
        ("photo", .photo), ("video", .video), ("audio", .audio), ("alternatePhoto", .alternatePhoto),
        ("fullSizePhoto", .fullSizePhoto), ("fullSizeVideo", .fullSizeVideo),
        ("adjustmentData", .adjustmentData), ("adjustmentBasePhoto", .adjustmentBasePhoto),
        ("pairedVideo", .pairedVideo), ("fullSizePairedVideo", .fullSizePairedVideo),
        ("adjustmentBasePairedVideo", .adjustmentBasePairedVideo),
        ("adjustmentBaseVideo", .adjustmentBaseVideo), ("photoProxy", .photoProxy),
    ]

    static let assetCollectionSubtypes: [(String, PHAssetCollectionSubtype)] = [
        ("any", .any), ("albumRegular", .albumRegular), ("albumSyncedEvent", .albumSyncedEvent),
        ("albumSyncedFaces", .albumSyncedFaces), ("albumSyncedAlbum", .albumSyncedAlbum),
        ("albumImported", .albumImported), ("albumMyPhotoStream", .albumMyPhotoStream),
        ("albumCloudShared", .albumCloudShared), ("smartAlbumGeneric", .smartAlbumGeneric),
        ("smartAlbumPanoramas", .smartAlbumPanoramas), ("smartAlbumVideos", .smartAlbumVideos),
        ("smartAlbumFavorites", .smartAlbumFavorites),
        ("smartAlbumTimelapses", .smartAlbumTimelapses),
        ("smartAlbumAllHidden", .smartAlbumAllHidden),
        ("smartAlbumRecentlyAdded", .smartAlbumRecentlyAdded),
        ("smartAlbumBursts", .smartAlbumBursts), ("smartAlbumSlomoVideos", .smartAlbumSlomoVideos),
        ("smartAlbumUserLibrary", .smartAlbumUserLibrary),
        ("smartAlbumSelfPortraits", .smartAlbumSelfPortraits),
        ("smartAlbumScreenshots", .smartAlbumScreenshots),
        ("smartAlbumDepthEffect", .smartAlbumDepthEffect),
        ("smartAlbumLivePhotos", .smartAlbumLivePhotos),
        ("smartAlbumAnimated", .smartAlbumAnimated),
        ("smartAlbumLongExposures", .smartAlbumLongExposures),
        ("smartAlbumUnableToUpload", .smartAlbumUnableToUpload), ("smartAlbumRAW", .smartAlbumRAW),
        ("smartAlbumCinematic", .smartAlbumCinematic), ("smartAlbumSpatial", .smartAlbumSpatial),
        ("smartAlbumScreenRecordings", .smartAlbumScreenRecordings),
    ]

    static let collectionListSubtypes: [(String, PHCollectionListSubtype)] = [
        ("any", .any), ("regularFolder", .regularFolder), ("rootFolder", .rootFolder),
        ("smartFolderEvents", .smartFolderEvents), ("smartFolderFaces", .smartFolderFaces),
    ]

    static let collectionEditOperations: [(String, PHCollectionEditOperation)] = [
        ("deleteContent", .deleteContent), ("removeContent", .removeContent),
        ("addContent", .addContent), ("createContent", .createContent),
        ("rearrangeContent", .rearrangeContent), ("delete", .delete), ("rename", .rename),
    ]

    static func name<T: Equatable>(of value: T, in table: [(String, T)], unknown: String) -> String {
        table.first { $0.1 == value }?.0 ?? unknown
    }

    static func value<T>(of name: String, in table: [(String, T)]) -> T? {
        table.first { $0.0 == name }?.1
    }

    static func names<T: OptionSet>(of set: T, in table: [(String, T)]) -> [String] where T.Element == T {
        table.filter { set.contains($0.1) }.map(\.0)
    }

    static func mask<T: OptionSet>(of names: [String], in table: [(String, T)]) -> T where T.Element == T {
        names.reduce(into: T()) { result, name in
            if let element = value(of: name, in: table) { result.formUnion(element) }
        }
    }

    static func playbackStyle(_ style: PHAsset.PlaybackStyle) -> String {
        switch style {
        case .unsupported: "unsupported"
        case .image: "image"
        case .imageAnimated: "imageAnimated"
        case .livePhoto: "livePhoto"
        case .video: "video"
        case .videoLooping: "videoLooping"
        @unknown default: "unknown"
        }
    }

    static func playbackVariation(_ variation: PHAsset.PlaybackVariation) -> String {
        switch variation {
        case .none: "none"
        case .autoloop: "autoloop"
        case .mirror: "mirror"
        case .longExposure: "longExposure"
        @unknown default: "unknown"
        }
    }

    static func adjustmentsState(_ state: PHAsset.AdjustmentsState) -> String {
        switch state {
        case .none: "none"
        case .userAdjusted: "userAdjusted"
        case .cameraAutoAdjusted: "cameraAutoAdjusted"
        @unknown default: "unknown"
        }
    }

    static func originalResourceChoice(_ choice: PHAsset.OriginalResourceChoice) -> String {
        switch choice {
        case .compressed: "compressed"
        case .raw: "raw"
        @unknown default: "unknown"
        }
    }

    static func originalResourceChoice(named name: String) -> PHAsset.OriginalResourceChoice {
        name == "raw" ? .raw : .compressed
    }

    static func resourceTypeName(_ type: PHAssetResourceType) -> String {
        name(of: type, in: resourceTypes, unknown: "unknown(\(type.rawValue))")
    }

    static func assetCollectionTypeName(_ type: PHAssetCollectionType) -> String {
        switch type {
        case .album: "album"
        case .smartAlbum: "smartAlbum"
        @unknown default: "unknown(\(type.rawValue))"
        }
    }

    static func collectionListTypeName(_ type: PHCollectionListType) -> String {
        switch type {
        case .folder: "folder"
        case .smartFolder: "smartFolder"
        @unknown default: "unknown(\(type.rawValue))"
        }
    }

    static func location(_ location: CLLocation?) -> LocationRecord? {
        guard let location else { return nil }
        return LocationRecord(
            latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
            altitude: location.altitude, horizontalAccuracy: location.horizontalAccuracy,
            verticalAccuracy: location.verticalAccuracy, timestamp: location.timestamp)
    }

    static func record(_ asset: PHAsset) -> AssetRecord {
        let metadata = asset.extendedMetadata
        let originalFilename =
            metadata.originalFilename.flatMap { $0.isEmpty ? nil : $0 }
            ?? PHAssetResource.assetResources(for: asset).first?.filename
        return AssetRecord(
            localIdentifier: asset.localIdentifier,
            mediaType: name(of: asset.mediaType, in: mediaTypes, unknown: "unknown"),
            mediaSubtypes: names(of: asset.mediaSubtypes, in: mediaSubtypes),
            playbackStyle: playbackStyle(asset.playbackStyle),
            playbackVariation: playbackVariation(asset.playbackVariation),
            contentType: asset.contentType.identifier, pixelWidth: asset.pixelWidth,
            pixelHeight: asset.pixelHeight, creationDate: asset.creationDate,
            modificationDate: asset.modificationDate, addedDate: asset.addedDate,
            location: location(asset.location), duration: asset.duration, isHidden: asset.isHidden,
            isFavorite: asset.isFavorite, rating: asset.rating.rawValue,
            burstIdentifier: asset.burstIdentifier,
            burstSelectionTypes: names(of: asset.burstSelectionTypes, in: burstSelectionTypes),
            representsBurst: asset.representsBurst,
            sourceType: names(of: asset.sourceType, in: sourceTypes),
            hasAdjustments: asset.hasAdjustments,
            adjustmentFormatIdentifier: asset.adjustmentFormatIdentifier,
            originalResourceChoice: originalResourceChoice(asset.originalResourceChoice),
            adjustmentsState: adjustmentsState(asset.adjustmentsState),
            adjustmentTimestamp: asset.adjustmentTimestamp, originalFilename: originalFilename,
            caption: metadata.caption)
    }

    static func record(_ resource: PHAssetResource) -> ResourceRecord {
        ResourceRecord(
            type: resourceTypeName(resource.type), filename: resource.filename,
            contentType: resource.contentType.identifier, pixelWidth: resource.pixelWidth,
            pixelHeight: resource.pixelHeight, dataSize: resource.dataSize)
    }

    static func allowedOperations(_ asset: PHAsset) -> [String: Bool] {
        [
            "delete": asset.canPerform(.delete), "content": asset.canPerform(.content),
            "properties": asset.canPerform(.properties),
        ]
    }

    static func path(of collection: PHCollection) -> String {
        var titles = [collection.localizedTitle ?? ""]
        var current = collection
        for _ in 0..<Configuration.pathDepth {
            guard let parent = PHCollectionList.fetchCollectionListsContaining(current, options: nil).firstObject,
                parent.collectionListSubtype != .rootFolder
            else { break }
            titles.insert(parent.localizedTitle ?? "", at: 0)
            current = parent
        }
        return titles.joined(separator: "/")
    }

    static func record(_ collection: PHCollection) -> CollectionRecord {
        var record = CollectionRecord(
            localIdentifier: collection.localIdentifier, localizedTitle: collection.localizedTitle,
            canContainAssets: collection.canContainAssets,
            canContainCollections: collection.canContainCollections,
            modificationDate: collection.modificationDate,
            allowedEditOperations: Dictionary(
                uniqueKeysWithValues: collectionEditOperations.map { ($0.0, collection.canPerform($0.1)) }),
            path: path(of: collection))
        if let album = collection as? PHAssetCollection {
            record.kind = CollectionRecord.assetCollectionKind
            record.assetCollectionType = assetCollectionTypeName(album.assetCollectionType)
            record.assetCollectionSubtype = name(
                of: album.assetCollectionSubtype, in: assetCollectionSubtypes,
                unknown: "unknown(\(album.assetCollectionSubtype.rawValue))")
            record.estimatedAssetCount =
                album.estimatedAssetCount == NSNotFound || album.assetCollectionSubtype == .smartAlbumAllHidden
                ? nil : album.estimatedAssetCount
        } else if let list = collection as? PHCollectionList {
            record.kind = CollectionRecord.collectionListKind
            record.collectionListType = collectionListTypeName(list.collectionListType)
            record.collectionListSubtype = name(
                of: list.collectionListSubtype, in: collectionListSubtypes,
                unknown: "unknown(\(list.collectionListSubtype.rawValue))")
        }
        return record
    }

    static func failure(_ error: any Error) -> FailureRecord {
        let bridged = error as NSError
        return FailureRecord(
            domain: bridged.domain, code: bridged.code, name: ToolError.photosErrorName(bridged))
    }

    static func predicate<Key: QueryKey>(_ term: Term<Key>) -> NSPredicate {
        let path = term.key.rawValue
        if case .names(let names) = term.operand, term.key.kind == .mediaSubtypes {
            let mask: PHAssetMediaSubtype = mask(of: names, in: mediaSubtypes)
            let comparison = term.predicateOperator == .hasAnyOf ? "!=" : "=="
            return NSPredicate(format: "(\(path) & %d) \(comparison) 0", Int(mask.rawValue))
        }
        let constant: Any
        switch term.operand {
        case .text(let text): constant = text
        case .texts(let texts): constant = texts
        case .date(let date): constant = date as NSDate
        case .number(let number): constant = number
        case .integer(let integer): constant = integer
        case .flag(let flag): constant = flag
        case .names(let names):
            let types = names.compactMap { value(of: $0, in: mediaTypes)?.rawValue }
            constant = term.predicateOperator == .in ? types : (types.first ?? 0)
        }
        let type: NSComparisonPredicate.Operator =
            switch term.predicateOperator {
            case .equal: .equalTo
            case .notEqual: .notEqualTo
            case .lessThan: .lessThan
            case .lessThanOrEqual: .lessThanOrEqualTo
            case .greaterThan: .greaterThan
            case .greaterThanOrEqual: .greaterThanOrEqualTo
            case .in, .hasAnyOf, .hasNoneOf: .in
            }
        return NSComparisonPredicate(
            leftExpression: NSExpression(forKeyPath: path),
            rightExpression: NSExpression(forConstantValue: constant), modifier: .direct, type: type,
            options: [])
    }

    static func sortValue(of asset: PHAsset, key: AssetKey) -> String {
        switch key {
        case .localIdentifier: asset.localIdentifier
        case .creationDate: asset.creationDate.map { String($0.timeIntervalSinceReferenceDate) } ?? ""
        case .modificationDate:
            asset.modificationDate.map { String($0.timeIntervalSinceReferenceDate) } ?? ""
        case .mediaType: String(asset.mediaType.rawValue)
        case .mediaSubtypes: String(asset.mediaSubtypes.rawValue)
        case .duration: String(asset.duration)
        case .pixelWidth: String(asset.pixelWidth)
        case .pixelHeight: String(asset.pixelHeight)
        case .isFavorite: String(asset.isFavorite)
        case .isHidden: String(asset.isHidden)
        case .burstIdentifier: asset.burstIdentifier ?? ""
        }
    }

    static func sortValue(of collection: PHAssetCollection, key: AlbumKey) -> String {
        switch key {
        case .localIdentifier: collection.localIdentifier
        case .localizedTitle: collection.localizedTitle ?? ""
        case .estimatedAssetCount: String(collection.estimatedAssetCount)
        }
    }
}
