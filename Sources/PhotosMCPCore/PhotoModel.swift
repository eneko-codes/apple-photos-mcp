import Foundation

public enum PhotoAuthorization: Sendable, Equatable {
    case notDetermined
    case restricted
    case denied
    case limited
    case authorized

    public var isUsable: Bool { self == .authorized || self == .limited }
}

public struct LocationRecord: Sendable, Equatable {
    public var latitude: Double
    public var longitude: Double
    public var altitude: Double
    public var horizontalAccuracy: Double
    public var verticalAccuracy: Double
    public var timestamp: Date?

    public init(
        latitude: Double, longitude: Double, altitude: Double = 0, horizontalAccuracy: Double = 0,
        verticalAccuracy: Double = -1, timestamp: Date? = nil
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.altitude = altitude
        self.horizontalAccuracy = horizontalAccuracy
        self.verticalAccuracy = verticalAccuracy
        self.timestamp = timestamp
    }
}

public struct AssetRecord: Sendable, Equatable {
    public var localIdentifier: String
    public var mediaType: String
    public var mediaSubtypes: [String]
    public var playbackStyle: String
    public var playbackVariation: String
    public var contentType: String?
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var creationDate: Date?
    public var modificationDate: Date?
    public var addedDate: Date?
    public var location: LocationRecord?
    public var duration: Double
    public var isHidden: Bool
    public var isFavorite: Bool
    public var rating: Int
    public var burstIdentifier: String?
    public var burstSelectionTypes: [String]
    public var representsBurst: Bool
    public var sourceType: [String]
    public var hasAdjustments: Bool
    public var adjustmentFormatIdentifier: String?
    public var originalResourceChoice: String
    public var adjustmentsState: String
    public var adjustmentTimestamp: Date?
    public var originalFilename: String?
    public var caption: String?

    public init(
        localIdentifier: String, mediaType: String = "image", mediaSubtypes: [String] = [],
        playbackStyle: String = "image", playbackVariation: String = "none",
        contentType: String? = nil, pixelWidth: Int = 0, pixelHeight: Int = 0,
        creationDate: Date? = nil, modificationDate: Date? = nil, addedDate: Date? = nil,
        location: LocationRecord? = nil, duration: Double = 0, isHidden: Bool = false,
        isFavorite: Bool = false, rating: Int = 0, burstIdentifier: String? = nil,
        burstSelectionTypes: [String] = [], representsBurst: Bool = false,
        sourceType: [String] = ["userLibrary"], hasAdjustments: Bool = false,
        adjustmentFormatIdentifier: String? = nil, originalResourceChoice: String = "compressed",
        adjustmentsState: String = "none", adjustmentTimestamp: Date? = nil,
        originalFilename: String? = nil, caption: String? = nil
    ) {
        self.localIdentifier = localIdentifier
        self.originalFilename = originalFilename
        self.caption = caption
        self.mediaType = mediaType
        self.mediaSubtypes = mediaSubtypes
        self.playbackStyle = playbackStyle
        self.playbackVariation = playbackVariation
        self.contentType = contentType
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.creationDate = creationDate
        self.modificationDate = modificationDate
        self.addedDate = addedDate
        self.location = location
        self.duration = duration
        self.isHidden = isHidden
        self.isFavorite = isFavorite
        self.rating = rating
        self.burstIdentifier = burstIdentifier
        self.burstSelectionTypes = burstSelectionTypes
        self.representsBurst = representsBurst
        self.sourceType = sourceType
        self.hasAdjustments = hasAdjustments
        self.adjustmentFormatIdentifier = adjustmentFormatIdentifier
        self.originalResourceChoice = originalResourceChoice
        self.adjustmentsState = adjustmentsState
        self.adjustmentTimestamp = adjustmentTimestamp
    }
}

public struct ResourceRecord: Sendable, Equatable {
    public var type: String
    public var filename: String?
    public var contentType: String
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var dataSize: Int?

    public init(
        type: String, filename: String?, contentType: String, pixelWidth: Int = 0,
        pixelHeight: Int = 0, dataSize: Int? = nil
    ) {
        self.type = type
        self.filename = filename
        self.contentType = contentType
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.dataSize = dataSize
    }
}

public struct CollectionRecord: Sendable, Equatable {
    public var localIdentifier: String
    public var kind: String
    public var localizedTitle: String?
    public var path: String?
    public var assetCollectionType: String?
    public var assetCollectionSubtype: String?
    public var collectionListType: String?
    public var collectionListSubtype: String?
    public var estimatedAssetCount: Int?
    public var canContainAssets: Bool
    public var canContainCollections: Bool
    public var modificationDate: Date?
    public var allowedEditOperations: [String: Bool]

    public static let assetCollectionKind = "PHAssetCollection"
    public static let collectionListKind = "PHCollectionList"

    public init(
        localIdentifier: String, kind: String = CollectionRecord.assetCollectionKind,
        localizedTitle: String?, assetCollectionType: String? = nil,
        assetCollectionSubtype: String? = nil, collectionListType: String? = nil,
        collectionListSubtype: String? = nil, estimatedAssetCount: Int? = nil,
        canContainAssets: Bool = false, canContainCollections: Bool = false,
        modificationDate: Date? = nil, allowedEditOperations: [String: Bool] = [:], path: String? = nil
    ) {
        self.localIdentifier = localIdentifier
        self.kind = kind
        self.localizedTitle = localizedTitle
        self.path = path
        self.assetCollectionType = assetCollectionType
        self.assetCollectionSubtype = assetCollectionSubtype
        self.collectionListType = collectionListType
        self.collectionListSubtype = collectionListSubtype
        self.estimatedAssetCount = estimatedAssetCount
        self.canContainAssets = canContainAssets
        self.canContainCollections = canContainCollections
        self.modificationDate = modificationDate
        self.allowedEditOperations = allowedEditOperations
    }
}

public struct AssetDetail: Sendable, Equatable {
    public var asset: AssetRecord
    public var caption: String?
    public var originalFilename: String?
    public var keywords: [String]
    public var resources: [ResourceRecord]
    public var allowedEditOperations: [String: Bool]
    public var albums: [CollectionRecord]
    public var albumsTotal: Int

    public init(
        asset: AssetRecord, caption: String? = nil, originalFilename: String? = nil,
        keywords: [String] = [], resources: [ResourceRecord] = [],
        allowedEditOperations: [String: Bool] = [:], albums: [CollectionRecord] = [],
        albumsTotal: Int = 0
    ) {
        self.asset = asset
        self.caption = caption
        self.originalFilename = originalFilename
        self.keywords = keywords
        self.resources = resources
        self.allowedEditOperations = allowedEditOperations
        self.albums = albums
        self.albumsTotal = albumsTotal
    }
}

public enum LocationEdit: Sendable, Equatable {
    case set(LocationRecord)
    case clear
}

public struct AssetEdits: Sendable, Equatable {
    public var creationDate: Date?
    public var location: LocationEdit?
    public var isFavorite: Bool?
    public var isHidden: Bool?
    public var rating: Int?
    public var caption: String?
    public var addKeywords: [String] = []
    public var removeKeywords: [String] = []
    public var livePhotoVideoPlaybackEnabled: Bool?

    public init() {}

    public var isEmpty: Bool { self == AssetEdits() }

    public var needsEditOperation: Bool { livePhotoVideoPlaybackEnabled != nil }
}

public struct ResourceInput: Sendable, Equatable {
    public var type: String
    public var path: String
    public var originalFilename: String?
    public var contentType: String?

    public init(type: String, path: String, originalFilename: String?, contentType: String?) {
        self.type = type
        self.path = path
        self.originalFilename = originalFilename
        self.contentType = contentType
    }
}

public struct CollectionEdit: Sendable, Equatable {
    public struct Insertion: Sendable, Equatable {
        public var identifiers: [String]
        public var indexes: [Int]

        public init(identifiers: [String], indexes: [Int]) {
            self.identifiers = identifiers
            self.indexes = indexes
        }
    }

    public struct Move: Sendable, Equatable {
        public var fromIndexes: [Int]
        public var toIndex: Int

        public init(fromIndexes: [Int], toIndex: Int) {
            self.fromIndexes = fromIndexes
            self.toIndex = toIndex
        }
    }

    public var title: String?
    public var add: [String] = []
    public var insert: Insertion?
    public var remove: [String] = []
    public var replace: Insertion?
    public var move: Move?

    public init() {}

    public var isEmpty: Bool { self == CollectionEdit() }

    public var changesContent: Bool {
        !add.isEmpty || insert != nil || !remove.isEmpty || replace != nil || move != nil
    }
}

public struct ImageRequest: Sendable, Equatable {
    public var localIdentifier: String
    public var includeHiddenAssets: Bool
    public var width: Int
    public var height: Int
    public var contentMode: String
    public var version: String
    public var normalizedCropRect: CropRect?
    public var isNetworkAccessAllowed: Bool

    public init(
        localIdentifier: String, includeHiddenAssets: Bool, width: Int, height: Int,
        contentMode: String, version: String, normalizedCropRect: CropRect?,
        isNetworkAccessAllowed: Bool
    ) {
        self.localIdentifier = localIdentifier
        self.includeHiddenAssets = includeHiddenAssets
        self.width = width
        self.height = height
        self.contentMode = contentMode
        self.version = version
        self.normalizedCropRect = normalizedCropRect
        self.isNetworkAccessAllowed = isNetworkAccessAllowed
    }
}

public struct CropRect: Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public struct ImageResult: Sendable, Equatable {
    public var data: Data
    public var mimeType: String
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var scaledDown = false
    public var degraded = false

    public init(
        data: Data, mimeType: String, pixelWidth: Int, pixelHeight: Int, scaledDown: Bool = false,
        degraded: Bool = false
    ) {
        self.scaledDown = scaledDown
        self.degraded = degraded
        self.data = data
        self.mimeType = mimeType
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

public struct ContentEdit: Sendable, Equatable {
    public var localIdentifier: String
    public var includeHiddenAssets: Bool
    public var renderedFile: String
    public var formatIdentifier: String
    public var formatVersion: String
    public var data: Data
    public var isNetworkAccessAllowed: Bool

    public init(
        localIdentifier: String, includeHiddenAssets: Bool, renderedFile: String,
        formatIdentifier: String, formatVersion: String, data: Data, isNetworkAccessAllowed: Bool
    ) {
        self.localIdentifier = localIdentifier
        self.includeHiddenAssets = includeHiddenAssets
        self.renderedFile = renderedFile
        self.formatIdentifier = formatIdentifier
        self.formatVersion = formatVersion
        self.data = data
        self.isNetworkAccessAllowed = isNetworkAccessAllowed
    }
}

public struct FailureRecord: Sendable, Equatable {
    public var domain: String
    public var code: Int
    public var name: String?

    public init(domain: String, code: Int, name: String?) {
        self.domain = domain
        self.code = code
        self.name = name
    }
}

public struct IdentifierMapping: Sendable, Equatable {
    public var requested: String
    public var localIdentifier: String?
    public var cloudIdentifier: String?
    public var matchingLocalIdentifiers: [String]
    public var failure: FailureRecord?

    public init(
        requested: String, localIdentifier: String? = nil, cloudIdentifier: String? = nil,
        matchingLocalIdentifiers: [String] = [], failure: FailureRecord? = nil
    ) {
        self.requested = requested
        self.localIdentifier = localIdentifier
        self.cloudIdentifier = cloudIdentifier
        self.matchingLocalIdentifiers = matchingLocalIdentifiers
        self.failure = failure
    }
}

public struct ChangeRecord: Sendable, Equatable {
    public var changeToken: String
    public var objectType: String
    public var inserted: [String]
    public var updated: [String]
    public var deleted: [String]
    public var insertedTotal: Int
    public var updatedTotal: Int
    public var deletedTotal: Int

    public init(
        changeToken: String, objectType: String, inserted: [String], updated: [String],
        deleted: [String], insertedTotal: Int? = nil, updatedTotal: Int? = nil,
        deletedTotal: Int? = nil
    ) {
        self.changeToken = changeToken
        self.objectType = objectType
        self.inserted = inserted
        self.updated = updated
        self.deleted = deleted
        self.insertedTotal = insertedTotal ?? inserted.count
        self.updatedTotal = updatedTotal ?? updated.count
        self.deletedTotal = deletedTotal ?? deleted.count
    }

    public var isCut: Bool {
        insertedTotal > inserted.count || updatedTotal > updated.count || deletedTotal > deleted.count
    }
}

public struct ChangeBatch: Sendable, Equatable {
    public var changes: [ChangeRecord]
    public var moreChangesExist: Bool
    public var continueFrom: String?
    public var currentChangeToken: String

    public init(
        changes: [ChangeRecord], moreChangesExist: Bool, continueFrom: String?, currentChangeToken: String
    ) {
        self.changes = changes
        self.moreChangesExist = moreChangesExist
        self.continueFrom = continueFrom
        self.currentChangeToken = currentChangeToken
    }
}

public struct FolderDeletion: Sendable, Equatable {
    public var folder: CollectionRecord
    public var descendants: [CollectionRecord]
    public var descendantsTotal: Int
    public var descendantIdentifiers: [String]

    public init(
        folder: CollectionRecord, descendants: [CollectionRecord], descendantsTotal: Int,
        descendantIdentifiers: [String] = []
    ) {
        self.folder = folder
        self.descendants = descendants
        self.descendantsTotal = descendantsTotal
        self.descendantIdentifiers = descendantIdentifiers
    }
}

public struct ExportedResource: Sendable, Equatable {
    public var path: String
    public var size: Int

    public init(path: String, size: Int) {
        self.path = path
        self.size = size
    }
}
