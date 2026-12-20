import Foundation

public enum ToolCatalog {

    public static let statusName = "photos_status"
    public static let listName = "photos_list"
    public static let getName = "photos_get"
    public static let getImageName = "photos_get_image"
    public static let exportResourceName = "photos_export_resource"
    public static let createAssetName = "photos_create_asset"
    public static let updateAssetName = "photos_update_asset"
    public static let editAssetName = "photos_edit_asset"
    public static let revertAssetName = "photos_revert_asset"
    public static let deleteAssetsName = "photos_delete_assets"
    public static let listAlbumsName = "photos_list_albums"
    public static let createAlbumName = "photos_create_album"
    public static let updateAlbumName = "photos_update_album"
    public static let renameAlbumName = "photos_rename_album"
    public static let deleteAlbumName = "photos_delete_album"
    public static let listFoldersName = "photos_list_folders"
    public static let createFolderName = "photos_create_folder"
    public static let updateFolderName = "photos_update_folder"
    public static let renameFolderName = "photos_rename_folder"
    public static let deleteFolderName = "photos_delete_folder"
    public static let mapIdentifiersName = "photos_map_identifiers"
    public static let listChangesName = "photos_list_changes"

    public static let writingNames: Set<String> = [
        exportResourceName, createAssetName, updateAssetName, editAssetName, revertAssetName,
        deleteAssetsName, createAlbumName, updateAlbumName, deleteAlbumName, createFolderName,
        updateFolderName, deleteFolderName, renameAlbumName, renameFolderName,
    ]

    public static func all() -> [Tool] {
        [
            status, list, get, getImage, exportResource, createAsset, updateAsset, editAsset,
            revertAsset, deleteAssets, listAlbums, createAlbum, updateAlbum, renameAlbum, deleteAlbum,
            listFolders, createFolder, updateFolder, renameFolder, deleteFolder, mapIdentifiers, listChanges,
        ]
    }

    public static func argumentNames(of tool: String) -> [String] {
        guard let schema = all().first(where: { $0.name == tool })?.inputSchema.objectValue,
            let properties = schema["properties"]?.objectValue
        else { return [] }
        return properties.keys.sorted()
    }

    private static func object(properties: [String: Value], required: [String] = [], description: String? = nil)
        -> Value
    {
        var schema: [String: Value] = [
            "type": "object", "properties": .object(properties), "additionalProperties": false,
        ]
        if !required.isEmpty { schema["required"] = .array(required.map { .string($0) }) }
        if let description { schema["description"] = .string(description) }
        return .object(schema)
    }


    private static func string(_ description: String, maxLength: Int? = nil) -> Value {
        var schema: [String: Value] = ["type": "string", "description": .string(description)]
        if let maxLength { schema["maxLength"] = .int(maxLength) }
        return .object(schema)
    }

    private static func names(_ values: [String], _ description: String, default defaultValue: String? = nil) -> Value {
        var schema: [String: Value] = [
            "type": "string", "enum": .array(values.map { .string($0) }), "description": .string(description),
        ]
        if let defaultValue { schema["default"] = .string(defaultValue) }
        return .object(schema)
    }

    private static func number(_ description: String, range: ClosedRange<Double>? = nil, default defaultValue: Double? = nil)
        -> Value
    {
        var schema: [String: Value] = ["type": "number", "description": .string(description)]
        if let range {
            schema["minimum"] = .double(range.lowerBound)
            schema["maximum"] = .double(range.upperBound)
        }
        if let defaultValue { schema["default"] = .double(defaultValue) }
        return .object(schema)
    }

    private static func integer(_ description: String, range: ClosedRange<Int>, default defaultValue: Int) -> Value {
        [
            "type": "integer", "description": .string(description), "minimum": .int(range.lowerBound),
            "maximum": .int(range.upperBound), "default": .int(defaultValue),
        ]
    }

    private static func boolean(_ description: String, default defaultValue: Bool? = nil) -> Value {
        var schema: [String: Value] = ["type": "boolean", "description": .string(description)]
        if let defaultValue { schema["default"] = .bool(defaultValue) }
        return .object(schema)
    }

    private static func array(of items: Value, _ description: String, count: ClosedRange<Int>? = nil) -> Value {
        var schema: [String: Value] = ["type": "array", "items": items, "description": .string(description)]
        if let count {
            schema["minItems"] = .int(count.lowerBound)
            schema["maxItems"] = .int(count.upperBound)
        }
        return .object(schema)
    }

    private static func limit(_ things: String, range: ClosedRange<Int>, default defaultValue: Int) -> Value {
        integer("Number of \(things) to list.", range: range, default: defaultValue)
    }

    private static func offset(_ things: String) -> Value {
        integer("Number of \(things) to skip.", range: Configuration.offsetRange, default: 0)
    }

    private static let confirm: Value = [
        "type": "boolean", "default": false, "description": "Acknowledges the act.",
    ]

    private static let includeHiddenAssets = boolean("Includes hidden assets.", default: false)

    private static let isNetworkAccessAllowed = boolean(
        "Allows Photos to download the content from iCloud to this Mac.", default: false)

    private static let assetIdentifier = string("localIdentifier of the asset.")

    private static let albumIdentifier = string("localIdentifier of the album.")

    private static let folderIdentifier = string("localIdentifier of the folder.")

    private static func identifiers(_ things: String) -> Value {
        array(of: ["type": "string"], "localIdentifiers of the \(things).", count: Configuration.identifierRange)
    }

    private static func expectedName(_ kind: String) -> Value {
        string("The \(kind)'s present name.")
    }

    private static let expectedNames = array(
        of: ["type": "string"], "The assets' present names, one for each identifier, in the same order.")

    private static func predicate<Key: QueryKey>(_ keys: Key.Type) -> Value {
        let operators = PredicateOperator.allCases.map(\.rawValue)
        return array(
            of: object(
                properties: [
                    "key": names(Key.allCases.map(\.rawValue), "Property to filter on."),
                    "operator": names(operators, "How the property is compared with the value."),
                    "value": ["description": "Value to compare with."],
                ], required: ["key", "operator", "value"]),
            "Terms combined with AND.", count: 1...Configuration.predicateTerms)
    }

    private static func sortDescriptors<Key: QueryKey>(_ keys: Key.Type) -> Value {
        array(
            of: object(
                properties: [
                    "key": names(Key.allCases.map(\.rawValue), "Property to sort by."),
                    "ascending": boolean("Sorts from low to high.", default: true),
                ], required: ["key"]),
            "Sort order.", count: 1...Configuration.sortKeys)
    }

    private static let location = object(
        properties: [
            "latitude": number("Degrees.", range: -90...90), "longitude": number("Degrees.", range: -180...180),
            "altitude": number("Metres.", default: 0),
            "horizontalAccuracy": number("Metres.", default: 0),
            "verticalAccuracy": number("Metres; negative is invalid.", default: -1),
        ], required: ["latitude", "longitude"], description: "A CLLocation for the asset.")

    private static func keywords(_ description: String) -> Value {
        array(
            of: ["type": "string", "maxLength": .int(Configuration.keywordWidth)], description,
            count: 1...Configuration.keywordCountRange.upperBound)
    }

    private static let assetProperties: [String: Value] = [
        "creationDate": string("The asset's creation date."),
        "location": location,
        "clearLocation": boolean("Removes the asset's location."),
        "isFavorite": boolean("Marks the asset as a favorite."),
        "isHidden": boolean("Hides the asset."),
        "rating": ["type": "integer", "minimum": 0, "maximum": 5, "description": "PHAsset.Rating; 0 is unset."],
        "caption": string("The asset's caption; an empty string clears it.", maxLength: Configuration.captionWidth),
        "addKeyword": keywords("Keywords to add."),
        "removeKeyword": keywords("Keywords to remove."),
    ]

    private static func edits(_ extra: [String: Value] = [:]) -> [String: Value] {
        assetProperties.merging(extra) { first, _ in first }
    }

    private static func collectionOperations(_ things: String, _ noun: String) -> [String: Value] {
        let indexed: (String) -> Value = { description in
            object(
                properties: [
                    "identifiers": identifiers(things),
                    "indexes": array(of: ["type": "integer"], "Positions in the list, one for each identifier."),
                ], required: ["identifiers", "indexes"], description: description)
        }
        return [
            "add\(noun)": identifiers(things),
            "insert\(noun)": indexed("Inserts the identifiers at the indexes."),
            "remove\(noun)": identifiers(things),
            "replace\(noun)": indexed("Replaces the entries at the indexes with the identifiers."),
            "move\(noun)": object(
                properties: [
                    "fromIndexes": array(of: ["type": "integer"], "Positions to move."),
                    "toIndex": ["type": "integer", "description": "Where they go, counted after they are removed."],
                ], required: ["fromIndexes", "toIndex"], description: "Moves entries inside the list."),
        ]
    }

    private static let readOnly = Tool.Annotations(
        readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)

    private static let readOnlyFromICloud = Tool.Annotations(
        readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: true)

    private static let additive = Tool.Annotations(
        readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false)

    private static let additiveFromICloud = Tool.Annotations(
        readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: true)

    private static let replacing = Tool.Annotations(
        readOnlyHint: false, destructiveHint: true, idempotentHint: true, openWorldHint: false)

    private static let rearranging = Tool.Annotations(
        readOnlyHint: false, destructiveHint: true, idempotentHint: false, openWorldHint: false)

    private static let destructive = Tool.Annotations(
        readOnlyHint: false, destructiveHint: true, idempotentHint: false, openWorldHint: false)

    private static let destructiveFromICloud = Tool.Annotations(
        readOnlyHint: false, destructiveHint: true, idempotentHint: false, openWorldHint: true)

    static let status = Tool(
        name: statusName, title: "Check Photos access",
        description: "Reports whether Photos access is granted, where files go and come from, and the size limits.",
        inputSchema: object(properties: [:]), annotations: readOnly, effect: .read, on: "Photos access")

    static let list = Tool(
        name: listName, title: "List assets",
        description: "Lists assets in the photo library, filtered by album, burst, property or text.",
        inputSchema: object(properties: [
            "assetCollection": string("localIdentifier of an album or smart album whose assets to list."),
            "burstIdentifier": string("A burstIdentifier whose assets to list."),
            "fetchKeyAssets": boolean("With assetCollection: only its key assets."),
            "predicate": predicate(AssetKey.self),
            "sortDescriptors": sortDescriptors(AssetKey.self),
            "query": string(
                "Text to find in captions, keywords and original file names.", maxLength: Configuration.queryWidth),
            "includeHiddenAssets": includeHiddenAssets,
            "includeAllBurstAssets": boolean("Includes the hidden members of bursts.", default: false),
            "includeAssetSourceTypes": array(
                of: ["type": "string", "enum": .array(PhotoNames.sourceType.map { .string($0) })],
                "PHAssetSourceType values to include."),
            "limit": limit("assets", range: Configuration.assetLimitRange, default: Configuration.defaultAssetLimit),
            "offset": offset("assets"),
        ]), annotations: readOnly, effect: .read, on: "asset")

    static let get = Tool(
        name: getName, title: "Get an asset",
        description: "Reads one asset with its properties, metadata, resources and albums.",
        inputSchema: object(properties: [
            "localIdentifier": assetIdentifier, "includeHiddenAssets": includeHiddenAssets,
            "limit": limit("albums", range: Configuration.albumsPerAssetRange, default: Configuration.defaultAlbumsPerAsset),
            "offset": offset("albums"),
            "character_offset": integer("Number of characters to skip.", range: Configuration.offsetRange, default: 0),
            "max_characters": integer("Number of characters to read.", range: Configuration.maxCharactersRange, default: Configuration.defaultMaxCharacters),
        ], required: ["localIdentifier"]), annotations: readOnly, effect: .read, on: "asset")

    static let getImage = Tool(
        name: getImageName, title: "Show an asset as an image",
        description: "Shows one asset as a JPEG image, optionally cropped.",
        inputSchema: object(properties: [
            "localIdentifier": assetIdentifier,
            "targetSize": object(
                properties: [
                    "width": integer("Pixels.", range: Configuration.imageSizeRange, default: Configuration.imageSizeRange.upperBound),
                    "height": integer("Pixels.", range: Configuration.imageSizeRange, default: Configuration.imageSizeRange.upperBound),
                ], description: "PHImageManager targetSize in pixels."),
            "contentMode": names(PhotoNames.contentMode, "PHImageContentMode.", default: "aspectFit"),
            "version": names(PhotoNames.imageVersion, "PHImageRequestOptionsVersion.", default: "current"),
            "normalizedCropRect": object(
                properties: [
                    "x": number("Unit coordinate.", range: 0...1), "y": number("Unit coordinate.", range: 0...1),
                    "width": number("Unit length.", range: 0...1), "height": number("Unit length.", range: 0...1),
                ],
                required: ["x", "y", "width", "height"], description: "A crop in unit coordinates of the original image."),
            "isNetworkAccessAllowed": isNetworkAccessAllowed, "includeHiddenAssets": includeHiddenAssets,
        ], required: ["localIdentifier"]), annotations: readOnlyFromICloud, effect: .read, on: "asset")

    static let exportResource = Tool(
        name: exportResourceName, title: "Export an asset's file",
        description: "Writes one file of an asset into the Downloads folder.",
        inputSchema: object(properties: [
            "localIdentifier": assetIdentifier,
            "type": names(PhotoNames.resourceType, "PHAssetResourceType; left out, the photo, else the video, else the audio."),
            "filename": string("File name for the export instead of the resource's own.", maxLength: Configuration.filenameWidth),
            "isNetworkAccessAllowed": isNetworkAccessAllowed, "includeHiddenAssets": includeHiddenAssets,
        ], required: ["localIdentifier"]), annotations: additiveFromICloud, effect: .create, on: "file",
        unconfirmedBecause: "It writes one new file in Downloads and never overwrites or removes a file; the only data that comes from outside the Mac is an iCloud download, which happens only when isNetworkAccessAllowed=true is passed.")

    static let createAsset = Tool(
        name: createAssetName, title: "Import an asset",
        description: "Imports an asset into the library from files in the Downloads folder.",
        inputSchema: object(
            properties: edits([
                "resources": array(
                    of: object(
                        properties: [
                            "type": names(PhotoNames.resourceType, "PHAssetResourceType."),
                            "fileURL": string("Absolute path of the file."),
                            "originalFilename": string("Name stored for the resource; left out, the file's."),
                            "contentType": string("A uniform type identifier; left out, taken from the extension."),
                        ], required: ["type", "fileURL"]),
                    "The files that make the asset.", count: Configuration.resourceCountRange),
                "originalResourceChoice": names(PhotoNames.originalResourceChoice, "Which resource of a RAW+JPEG asset is the original."),
            ]), required: ["resources"]),
        annotations: additive, effect: .create, on: "asset")

    static let updateAsset = Tool(
        name: updateAssetName, title: "Update assets",
        description: "Changes the date, location, favorite, hidden, rating, caption and keywords of assets.",
        inputSchema: object(
            properties: edits([
                "localIdentifiers": identifiers("assets"),
                "includeHiddenAssets": includeHiddenAssets,
                "setLivePhotoVideoPlaybackEnabled": boolean("Enables or disables the video of a Live Photo."),
            ]), required: ["localIdentifiers"]),
        annotations: replacing, effect: .update, on: "asset",
        unconfirmedBecause: "It changes only the properties the call names, on at most \(Configuration.identifierRange.upperBound) assets it names; each is a plain property that can be set again, nothing leaves the library, and the result lists the values Photos stored.")

    static let editAsset = Tool(
        name: editAssetName, title: "Apply an edit to an asset",
        description: "Replaces an asset's last edit with a rendered file and its adjustment data.",
        inputSchema: object(
            properties: [
                "localIdentifier": assetIdentifier,
                "expected_name": expectedName("asset"),
                "confirm": confirm,
                "fileURL": string("Absolute path of the rendered file."),
                "formatIdentifier": string("PHAdjustmentData.formatIdentifier, the editing app's identifier."),
                "formatVersion": string("PHAdjustmentData.formatVersion."),
                "data": string("PHAdjustmentData.data, base64 encoded."),
                "isNetworkAccessAllowed": isNetworkAccessAllowed, "includeHiddenAssets": includeHiddenAssets,
            ], required: ["localIdentifier", "expected_name", "confirm", "fileURL", "formatIdentifier", "formatVersion", "data"]),
        annotations: destructiveFromICloud, effect: .update, on: "asset")

    static let revertAsset = Tool(
        name: revertAssetName, title: "Revert an asset to its original",
        description: "Discards every edit of an asset and restores its original.",
        inputSchema: object(
            properties: [
                "localIdentifier": assetIdentifier,
                "expected_name": expectedName("asset"),
                "originalResourceChoice": names(PhotoNames.originalResourceChoice, "Which resource of a RAW+JPEG asset is the base."),
                "includeHiddenAssets": includeHiddenAssets, "confirm": confirm,
            ], required: ["localIdentifier", "expected_name", "confirm"]),
        annotations: destructive, effect: .delete, on: "asset")

    static let deleteAssets = Tool(
        name: deleteAssetsName, title: "Delete assets",
        description: "Deletes assets from the photo library.",
        inputSchema: object(
            properties: [
                "localIdentifiers": identifiers("assets"),
                "expected_names": expectedNames,
                "includeHiddenAssets": includeHiddenAssets, "confirm": confirm,
            ], required: ["localIdentifiers", "expected_names", "confirm"]),
        annotations: destructive, effect: .delete, on: "asset")

    static let listAlbums = Tool(
        name: listAlbumsName, title: "List albums",
        description: "Lists the user's albums, or the smart albums Photos keeps, with filters and sorting.",
        inputSchema: object(properties: [
            "assetCollectionType": names(PhotoNames.assetCollectionType, "Own albums or smart albums.", default: "album"),
            "assetCollectionSubtype": names(PhotoNames.assetCollectionSubtype, "PHAssetCollectionSubtype.", default: "any"),
            "localIdentifiers": identifiers("albums"),
            "predicate": predicate(AlbumKey.self),
            "sortDescriptors": sortDescriptors(AlbumKey.self),
            "limit": limit("albums", range: Configuration.collectionLimitRange, default: Configuration.defaultCollectionLimit),
            "offset": offset("albums"),
        ]), annotations: readOnly, effect: .read, on: "album")

    static let createAlbum = Tool(
        name: createAlbumName, title: "Create an album",
        description: "Creates an album at the top level of the library, optionally with assets.",
        inputSchema: object(
            properties: [
                "title": string("The album's title.", maxLength: Configuration.titleWidth),
                "addAssets": identifiers("assets to put in it"),
                "includeHiddenAssets": includeHiddenAssets,
            ], required: ["title"]),
        annotations: additive, effect: .create, on: "album")

    static let updateAlbum = Tool(
        name: updateAlbumName, title: "Update an album",
        description: "Adds, removes, replaces or reorders the assets in an album.",
        inputSchema: object(
            properties: collectionOperations("assets", "Assets").merging([
                "localIdentifier": albumIdentifier, "includeHiddenAssets": includeHiddenAssets,
            ]) { first, _ in first }, required: ["localIdentifier"]),
        annotations: rearranging, effect: .update, on: "album",
        unconfirmedBecause: "Taking assets out of an album never removes them from the library, and an order can be set again; the result lists the album as Photos stored it.")

    static let renameAlbum = Tool(
        name: renameAlbumName, title: "Rename an album",
        description: "Renames an album.",
        inputSchema: object(
            properties: [
                "localIdentifier": albumIdentifier,
                "expected_name": expectedName("album"),
                "title": string("The new title.", maxLength: Configuration.titleWidth),
            ], required: ["localIdentifier", "expected_name", "title"]),
        annotations: replacing, effect: .update, on: "album",
        unconfirmedBecause: "It changes only the title, which can be set again, and nothing leaves the library; the result shows the album as Photos stored it.")

    static let deleteAlbum = Tool(
        name: deleteAlbumName, title: "Delete an album",
        description: "Deletes an album; its assets stay in the library.",
        inputSchema: object(
            properties: [
                "localIdentifier": albumIdentifier,
                "expected_name": expectedName("album"), "confirm": confirm,
            ], required: ["localIdentifier", "expected_name", "confirm"]),
        annotations: destructive, effect: .delete, on: "album")

    static let listFolders = Tool(
        name: listFoldersName, title: "List folders",
        description: "Lists the top-level albums and folders, or the contents of one folder.",
        inputSchema: object(properties: [
            "collectionList": string("localIdentifier of a folder whose children to list."),
            "collectionListType": names(PhotoNames.collectionListType, "Lists collection lists of this type instead."),
            "collectionListSubtype": names(PhotoNames.collectionListSubtype, "With collectionListType.", default: "any"),
            "limit": limit("collections", range: Configuration.collectionLimitRange, default: Configuration.defaultCollectionLimit),
            "offset": offset("collections"),
        ]), annotations: readOnly, effect: .read, on: "folder")

    static let createFolder = Tool(
        name: createFolderName, title: "Create a folder",
        description: "Creates a folder at the top level of the library, optionally with albums or folders inside.",
        inputSchema: object(
            properties: [
                "title": string("The folder's title.", maxLength: Configuration.titleWidth),
                "addChildCollections": identifiers("albums or folders to put in it"),
            ], required: ["title"]),
        annotations: additive, effect: .create, on: "folder")

    static let updateFolder = Tool(
        name: updateFolderName, title: "Update a folder",
        description: "Adds, removes, replaces or reorders the albums and folders in a folder.",
        inputSchema: object(
            properties: collectionOperations("albums or folders", "ChildCollections").merging([
                "localIdentifier": string("localIdentifier of the folder; left out, the top level of the library.")
            ]) { first, _ in first }),
        annotations: rearranging, effect: .update, on: "folder",
        unconfirmedBecause: "Taking albums or folders out of a folder never deletes them, and an order can be set again; the result lists the folder as Photos stored it.")

    static let renameFolder = Tool(
        name: renameFolderName, title: "Rename a folder",
        description: "Renames a folder.",
        inputSchema: object(
            properties: [
                "localIdentifier": folderIdentifier,
                "expected_name": expectedName("folder"),
                "title": string("The new title.", maxLength: Configuration.titleWidth),
            ], required: ["localIdentifier", "expected_name", "title"]),
        annotations: replacing, effect: .update, on: "folder",
        unconfirmedBecause: "It changes only the title, which can be set again, and nothing leaves the library; the result shows the folder as Photos stored it.")

    static let deleteFolder = Tool(
        name: deleteFolderName, title: "Delete a folder",
        description: "Deletes a folder and the albums and folders inside it; their assets stay in the library.",
        inputSchema: object(
            properties: [
                "localIdentifier": folderIdentifier,
                "expected_name": expectedName("folder"), "confirm": confirm,
            ], required: ["localIdentifier", "expected_name", "confirm"]),
        annotations: destructive, effect: .delete, on: "folder")

    static let mapIdentifiers = Tool(
        name: mapIdentifiersName, title: "Map identifiers to cloud identifiers",
        description: "Maps local identifiers to iCloud identifiers, or back.",
        inputSchema: object(properties: [
            "localIdentifiers": identifiers("assets or collections"),
            "cloudIdentifiers": array(
                of: ["type": "string"], "Cloud identifiers (archival strings).", count: Configuration.identifierRange),
            "syncedOnly": boolean("With cloudIdentifiers: only identifiers synced through iCloud Photos."),
        ]), annotations: readOnly, effect: .read, on: "identifier")

    static let listChanges = Tool(
        name: listChangesName, title: "List changes since a token",
        description: "Lists what changed in the library since a change token.",
        inputSchema: object(properties: [
            "changeToken": string("A token from an earlier change listing."),
            "objectType": names(PhotoNames.objectType, "PHObjectType.", default: "asset"),
            "limit": integer("Number of identifiers to list.", range: Configuration.changeIdentifierLimitRange, default: Configuration.defaultChangeIdentifierLimit),
            "includeHiddenAssets": boolean("With objectType asset: includes the identifiers of hidden assets."),
        ]), annotations: readOnly, effect: .read, on: "change")
}
