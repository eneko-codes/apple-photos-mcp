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
    public static let deleteAlbumName = "photos_delete_album"
    public static let listFoldersName = "photos_list_folders"
    public static let createFolderName = "photos_create_folder"
    public static let updateFolderName = "photos_update_folder"
    public static let deleteFolderName = "photos_delete_folder"
    public static let mapIdentifiersName = "photos_map_identifiers"
    public static let listChangesName = "photos_list_changes"

    public static let writingNames: Set<String> = [
        exportResourceName, createAssetName, updateAssetName, editAssetName, revertAssetName,
        deleteAssetsName, createAlbumName, updateAlbumName, deleteAlbumName, createFolderName,
        updateFolderName, deleteFolderName,
    ]

    public static func all() -> [Tool] {
        [
            status, list, get, getImage, exportResource, createAsset, updateAsset, editAsset,
            revertAsset, deleteAssets, listAlbums, createAlbum, updateAlbum, deleteAlbum, listFolders,
            createFolder, updateFolder, deleteFolder, mapIdentifiers, listChanges,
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

    private static func string(_ description: String, examples: [String] = []) -> Value {
        var schema: [String: Value] = ["type": "string", "description": .string(description)]
        if !examples.isEmpty { schema["examples"] = .array(examples.map { .string($0) }) }
        return .object(schema)
    }

    private static func names(_ values: [String], _ description: String) -> Value {
        ["type": "string", "enum": .array(values.map { .string($0) }), "description": .string(description)]
    }

    private static func number(_ description: String) -> Value {
        ["type": "number", "description": .string(description)]
    }

    private static func integer(_ description: String, range: ClosedRange<Int>, default defaultValue: Int) -> Value {
        [
            "type": "integer", "description": .string(description), "minimum": .int(range.lowerBound),
            "maximum": .int(range.upperBound), "default": .int(defaultValue),
        ]
    }

    private static func boolean(_ description: String) -> Value {
        ["type": "boolean", "description": .string(description)]
    }

    private static func array(of items: Value, _ description: String) -> Value {
        ["type": "array", "items": items, "description": .string(description)]
    }

    private static func limit(_ things: String, range: ClosedRange<Int>, default defaultValue: Int) -> Value {
        integer("Maximum number of \(things) in one page.", range: range, default: defaultValue)
    }

    private static func offset(_ things: String) -> Value {
        integer(
            "Number of \(things) to skip. A result that does not hold every one says, in its first lines, the offset to pass for the next page.",
            range: Configuration.offsetRange, default: 0)
    }

    private static let confirm: Value = [
        "type": "boolean", "default": false, "description": "Must be true. Without it the call is refused.",
    ]

    private static let includeHiddenAssets = boolean(
        "Hidden assets are neither listed nor reachable by identifier unless this is true (PHFetchOptions.includeHiddenAssets). Photos may still withhold them while its hidden-album authentication setting is on.")

    private static let isNetworkAccessAllowed = boolean(
        "Allow Photos to download the content from iCloud to this Mac (default false). Without it an asset that is not on this Mac fails; with it the download can take long and fills the library's local storage.")

    private static let assetIdentifier = string(
        "An asset's localIdentifier, as photos_list or photos_create_asset returns it.")

    private static let albumIdentifier = string(
        "An album's localIdentifier, as photos_list_albums returns it.")

    private static let folderIdentifier = string(
        "A folder's localIdentifier, as photos_list_folders returns it.")

    private static func identifiers(_ things: String, from tool: String) -> Value {
        array(
            of: ["type": "string"],
            "\(Configuration.identifierRange.lowerBound) to \(Configuration.identifierRange.upperBound) \(things), as \(tool) returns them.")
    }

    private static func expectedName(_ kind: String, shown: String) -> Value {
        string(
            "The \(kind)'s present name, exactly as \(shown) shows it in name. The call is refused and nothing is changed when the present name differs; letter case and surrounding spaces are ignored.")
    }

    private static let expectedNames = array(
        of: ["type": "string"],
        "The assets' present names, exactly as photos_list shows them in name, one for each localIdentifiers entry and in the same order. The call is refused and nothing is changed when any present name differs; letter case and surrounding spaces are ignored.")

    private static func predicate<Key: QueryKey>(_ keys: Key.Type, _ extra: String) -> Value {
        let operators = PredicateOperator.allCases.map(\.rawValue)
        return array(
            of: object(
                properties: [
                    "key": names(Key.allCases.map(\.rawValue), "A key PHFetchOptions supports for this kind of object."),
                    "operator": names(operators, "equal, notEqual, lessThan, lessThanOrEqual, greaterThan and greaterThanOrEqual compare; in matches a list of values; hasAnyOf and hasNoneOf test the bits of mediaSubtypes. Each key takes the operators that make sense for it."),
                    "value": ["description": "The value: text, an ISO 8601 date, a number, true or false, a media type name, or a list of names or texts, as the key needs."],
                ], required: ["key", "operator", "value"]),
            "Terms combined with AND, at most \(Configuration.predicateTerms). \(extra)")
    }

    private static func sortDescriptors<Key: QueryKey>(_ keys: Key.Type, _ fallback: String) -> Value {
        array(
            of: object(
                properties: [
                    "key": names(Key.allCases.map(\.rawValue), "A key PHFetchOptions supports for sorting."),
                    "ascending": boolean("Default true."),
                ], required: ["key"]),
            "NSSortDescriptors, at most \(Configuration.sortKeys). \(fallback)")
    }

    private static let location = object(
        properties: [
            "latitude": number("Degrees, −90 to 90."), "longitude": number("Degrees, −180 to 180."),
            "altitude": number("Metres; 0 when left out."),
            "horizontalAccuracy": number("Metres; 0 when left out."),
            "verticalAccuracy": number("Metres; −1 (invalid) when left out."),
        ], required: ["latitude", "longitude"], description: "A CLLocation for the asset.")

    private static let assetProperties: [String: Value] = [
        "creationDate": string("PHAssetChangeRequest.creationDate. \(DateParsing.acceptedForms)"),
        "location": location,
        "clearLocation": boolean("Removes the asset's location (sets it to nil)."),
        "isFavorite": boolean("PHAssetChangeRequest.isFavorite."),
        "isHidden": boolean("PHAssetChangeRequest.isHidden."),
        "rating": ["type": "integer", "minimum": 0, "maximum": 5, "description": "PHAsset.Rating: 0 is unset, 1 to 5."],
        "caption": string("The asset's caption, at most \(Configuration.captionWidth) characters; an empty string clears it."),
        "addKeyword": array(of: ["type": "string"], "Up to \(Configuration.keywordCountRange.upperBound) keywords of at most \(Configuration.keywordWidth) characters to add. One already present is ignored."),
        "removeKeyword": array(of: ["type": "string"], "Up to \(Configuration.keywordCountRange.upperBound) keywords of at most \(Configuration.keywordWidth) characters to remove. One that is absent is ignored."),
    ]

    private static func edits(_ extra: [String: Value] = [:]) -> [String: Value] {
        assetProperties.merging(extra) { first, _ in first }
    }

    private static func collectionOperations(_ things: String, _ noun: String, from tool: String) -> [String: Value] {
        let indexed: (String) -> Value = { description in
            object(
                properties: [
                    "identifiers": identifiers(things, from: tool),
                    "indexes": array(of: ["type": "integer"], "Positions in the list, one for each identifier."),
                ], required: ["identifiers", "indexes"], description: description)
        }
        return [
            "title": string("The new title (PHCollectionChangeRequest.title), at most \(Configuration.titleWidth) characters."),
            "add\(noun)": identifiers(things, from: tool),
            "insert\(noun)": indexed("Inserts the identifiers at the indexes (positions after the insertion)."),
            "remove\(noun)": identifiers(things, from: tool),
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

    private static let assetFields = """
        name (the original file name, the creation date and time in this Mac's time zone, and the caption cut to \(Configuration.nameCaptionWidth) characters when there is one, such as IMG_0042.HEIC, 2026-08-12 09:30, caption: Sunset), localIdentifier, mediaType (unknown, image, video or audio), mediaSubtypes, playbackStyle, playbackVariation, contentType (a uniform type identifier), pixelWidth, pixelHeight, creationDate, modificationDate and addedDate (ISO 8601), location (latitude and longitude in degrees to six decimals, altitude and accuracies in metres, timestamp; null without one), duration (seconds, 0 for a photo), isHidden, isFavorite, rating (0 unset, 1 to 5), burstIdentifier, burstSelectionTypes, representsBurst, sourceType, hasAdjustments, adjustmentFormatIdentifier, originalResourceChoice (compressed or raw), adjustmentsState and adjustmentTimestamp
        """

    private static let collectionFields = """
        name (the path of folder titles ending in the collection's own title, such as Trips/2026/Italy; a smart album or a top-level collection is just its title), localIdentifier, class (PHAssetCollection for an album, PHCollectionList for a folder), localizedTitle, canContainAssets, canContainCollections, modificationDate (ISO 8601), allowedEditOperations (the names of the PHCollectionEditOperation values Photos allows on it: deleteContent, removeContent, addContent, createContent, rearrangeContent, delete, rename), and for an album assetCollectionType, assetCollectionSubtype and estimatedAssetCount (null when Photos cannot say quickly), for a folder collectionListType and collectionListSubtype
        """

    static let status = Tool(
        name: statusName, title: "Check Photos access",
        description: """
            Reports PHAuthorizationStatus for read-write access, PHPhotoLibrary.unavailabilityReason, the one folder files go to and come from, and the sizes results keep to. Never asks for access and reads no photo.

            Returns text: the access status with the steps to grant it, the library's unavailability reason when there is one, the Downloads folder path and whether this process can reach it, the page sizes, the image limits, the call time limit and the binary's path.
            """,
        inputSchema: object(properties: [:]), annotations: readOnly, effect: .read, on: "Photos access")

    static let list = Tool(
        name: listName, title: "List assets",
        description: """
            Lists assets (PHAsset), \(Configuration.defaultAssetLimit) to a page (at most \(Configuration.assetLimitRange.upperBound)), newest creationDate first unless sortDescriptors say otherwise, ties broken by localIdentifier so pages join. Without assetCollection or burstIdentifier it fetches PHAsset.fetchAssets(with:), which covers the user library; assetCollection fetches the assets of an album or smart album in the collection's own order unless sorted; fetchKeyAssets gives only its key assets; burstIdentifier gives the assets of one burst. Hidden assets need includeHiddenAssets=true. Filters are typed predicate terms, never a format string; query is the one text filter and is this server's own.

            Returns the assets of the page, each with \(assetFields).
            """,
        inputSchema: object(properties: [
            "assetCollection": string("localIdentifier of an album or smart album, as photos_list_albums returns it; fetches PHAsset.fetchAssets(in:options:)."),
            "burstIdentifier": string("A burstIdentifier, as photos_list or photos_get returns it in an asset's burstIdentifier; fetches the assets of that burst."),
            "fetchKeyAssets": boolean("With assetCollection: only its key assets (fetchKeyAssets(in:options:))."),
            "predicate": predicate(AssetKey.self, "Not every asset property can be filtered: only these keys are supported by Photos."),
            "sortDescriptors": sortDescriptors(AssetKey.self, "Default: creationDate descending (natural order when assetCollection is given)."),
            "query": string("A text filter that is this server's own and not PhotoKit's: assets whose caption, keywords or originalFilename (PHAssetExtendedMetadata) contain it, ignoring case and diacritics, at most \(Configuration.queryWidth) characters. Apple's predicate, album and dates narrow first; then at most \(Configuration.textSearchCeiling) assets are examined in the listing's order within \(Configuration.textSearchBudget.components.seconds) seconds, and the result says when it stopped before examining all and how to go on. No total is claimed unless every asset was examined. offset counts matches."),
            "includeHiddenAssets": includeHiddenAssets,
            "includeAllBurstAssets": boolean("Include the hidden members of bursts (PHFetchOptions.includeAllBurstAssets)."),
            "includeAssetSourceTypes": array(of: ["type": "string", "enum": .array(PhotoNames.sourceType.map { .string($0) })], "PHAssetSourceType values to include; left out, Photos infers them from the query."),
            "limit": limit("assets", range: Configuration.assetLimitRange, default: Configuration.defaultAssetLimit),
            "offset": offset("assets"),
        ]), annotations: readOnly, effect: .read, on: "asset")

    static let get = Tool(
        name: getName, title: "Get an asset",
        description: """
            Reads one asset with every PHAsset property, its extended metadata (caption, keywords), its PHAssetResource list, the edit operations Photos allows on it, and the albums that contain it (smart albums are not included by Photos), \(Configuration.defaultAlbumsPerAsset) albums to a page, in Photos' order.

            Returns one record: \(assetFields), then originalFilename, caption (the whole text), keywords, resources (each with type, filename, contentType, pixelWidth, pixelHeight and dataSize in bytes), allowedEditOperations (the PHAssetEditOperation names Photos allows: delete, content, properties), albumsTotal and albums (each with \(collectionFields)). A long record comes in a window of \(Configuration.defaultMaxCharacters) characters.
            """,
        inputSchema: object(properties: [
            "localIdentifier": assetIdentifier, "includeHiddenAssets": includeHiddenAssets,
            "limit": limit("albums", range: Configuration.albumsPerAssetRange, default: Configuration.defaultAlbumsPerAsset),
            "offset": offset("albums"),
            "character_offset": integer("Number of characters to skip.", range: Configuration.offsetRange, default: 0),
            "max_characters": integer("Largest window of the record.", range: Configuration.maxCharactersRange, default: Configuration.defaultMaxCharacters),
        ], required: ["localIdentifier"]), annotations: readOnly, effect: .read, on: "asset")

    static let getImage = Tool(
        name: getImageName, title: "Show an asset as an image",
        description: """
            Shows one asset as an image: PHImageManager.requestImage, high quality, as JPEG of at most \(Configuration.imageSizeRange.upperBound) pixels a side and \(Configuration.imageByteLimit) bytes (a video gives its poster frame). Larger images are scaled down to fit. With isNetworkAccessAllowed=true Photos downloads an asset that is only in iCloud, which leaves iCloud for this Mac and stays in the library's local storage. Writes no file.

            Returns one image and a line with the asset's name, the pixel size, the type and the byte count. When Photos delivers only a lower-quality version, or the image was scaled down, a notice says so. When Photos gives no image the error says what it answered.
            """,
        inputSchema: object(properties: [
            "localIdentifier": assetIdentifier,
            "targetSize": object(
                properties: [
                    "width": integer("Pixels.", range: Configuration.imageSizeRange, default: Configuration.imageSizeRange.upperBound),
                    "height": integer("Pixels.", range: Configuration.imageSizeRange, default: Configuration.imageSizeRange.upperBound),
                ], description: "PHImageManager targetSize in pixels; each side defaults to \(Configuration.imageSizeRange.upperBound)."),
            "contentMode": names(PhotoNames.contentMode, "PHImageContentMode; default aspectFit."),
            "version": names(PhotoNames.imageVersion, "PHImageRequestOptionsVersion; default current (edits applied)."),
            "normalizedCropRect": object(
                properties: ["x": number("0–1."), "y": number("0–1."), "width": number("0–1."), "height": number("0–1.")],
                required: ["x", "y", "width", "height"], description: "A crop in unit coordinates of the original image."),
            "isNetworkAccessAllowed": isNetworkAccessAllowed, "includeHiddenAssets": includeHiddenAssets,
        ], required: ["localIdentifier"]), annotations: readOnlyFromICloud, effect: .read, on: "asset")

    static let exportResource = Tool(
        name: exportResourceName, title: "Export an asset's file",
        description: """
            Writes one resource of an asset (PHAssetResourceManager.writeData) as a file straight into the Downloads folder, with its own file name made safe (a slash, colon, control character or leading dot is replaced or removed, and the result says so), or with ' 2', ' 3' added when that name is taken. Never overwrites. While it runs it keeps a hidden staging folder inside Downloads, removed when the call ends; one left by a call that died and older than a day is removed by the next export. With isNetworkAccessAllowed=true Photos downloads a resource that is only in iCloud, which leaves iCloud for this Mac and stays in the library's local storage.

            Returns the asset's name, the path of the file, the resource's type (a PHAssetResourceType name), its contentType and its dataSize in bytes.
            """,
        inputSchema: object(properties: [
            "localIdentifier": assetIdentifier,
            "type": names(PhotoNames.resourceType, "PHAssetResourceType; default photo, else video, else audio."),
            "filename": string("A file name of at most \(Configuration.filenameWidth) bytes for the export instead of the resource's own; no folder."),
            "isNetworkAccessAllowed": isNetworkAccessAllowed, "includeHiddenAssets": includeHiddenAssets,
        ], required: ["localIdentifier"]), annotations: additiveFromICloud, effect: .create, on: "file",
        unconfirmedBecause: "It writes one new file in Downloads and never overwrites or removes a file; the only data that comes from outside the Mac is an iCloud download, which happens only when isNetworkAccessAllowed=true is passed.")

    static let createAsset = Tool(
        name: createAssetName, title: "Import an asset",
        description: """
            Imports an asset from files in the Downloads folder (PHAssetCreationRequest.addResource). A photo is one photo resource, a video one video, a Live Photo a photo and a pairedVideo. The files are copied, never moved or removed. Photos may ask the user to confirm.

            Returns the new asset, with \(assetFields).
            """,
        inputSchema: object(
            properties: edits([
                "resources": array(
                    of: object(
                        properties: [
                            "type": names(PhotoNames.resourceType, "PHAssetResourceType."),
                            "fileURL": string("Absolute path of the file, inside the Downloads folder, such as /Users/user/Downloads/IMG_0042.HEIC."),
                            "originalFilename": string("Name stored for the resource; default the file's."),
                            "contentType": string("A uniform type identifier such as public.heic; default from the extension."),
                        ], required: ["type", "fileURL"]),
                    "\(Configuration.resourceCountRange.lowerBound) to \(Configuration.resourceCountRange.upperBound) resources."),
                "originalResourceChoice": names(PhotoNames.originalResourceChoice, "For a RAW+JPEG asset only: which resource is the original."),
            ]), required: ["resources"]),
        annotations: additive, effect: .create, on: "asset")

    static let updateAsset = Tool(
        name: updateAssetName, title: "Update assets",
        description: """
            Changes properties of \(Configuration.identifierRange.lowerBound) to \(Configuration.identifierRange.upperBound) assets in one change (PHAssetChangeRequest): creationDate, location, isFavorite, isHidden, rating, caption, keywords and the Live Photo video. A property left out stays; a value replaces the earlier one, which is not kept. An asset Photos does not allow it on refuses the whole call. Every property is read back.

            Returns the stored assets, each with \(assetFields).
            """,
        inputSchema: object(
            properties: edits([
                "localIdentifiers": identifiers("localIdentifiers of the assets", from: "photos_list"),
                "includeHiddenAssets": includeHiddenAssets,
                "setLivePhotoVideoPlaybackEnabled": boolean("Enables or disables the video of a Live Photo."),
            ]), required: ["localIdentifiers"]),
        annotations: replacing, effect: .update, on: "asset",
        unconfirmedBecause: "It changes only the properties the call names, on at most \(Configuration.identifierRange.upperBound) assets it names; each is a plain property that can be set again, nothing leaves the library, and the result lists the values Photos stored.")

    static let editAsset = Tool(
        name: editAssetName, title: "Apply an edit to an asset",
        description: """
            Applies an edit made elsewhere: a rendered file from the Downloads folder and the adjustment data that describes it (PHContentEditingOutput, PHAdjustmentData). It REPLACES the asset's last edit, which cannot be read back; the original is kept. The file must be a type Photos accepts for this asset. With isNetworkAccessAllowed=true Photos downloads the original from iCloud when it is only there. Photos may ask the user to confirm.

            Returns the edited asset, with \(assetFields).

            Refuses a call without confirm=true, and a call whose expected_name differs from the asset's present name.
            """,
        inputSchema: object(
            properties: [
                "localIdentifier": assetIdentifier,
                "expected_name": expectedName("asset", shown: "photos_list"),
                "confirm": confirm,
                "fileURL": string("Absolute path of the rendered file, inside the Downloads folder, such as /Users/user/Downloads/edited.jpeg."),
                "formatIdentifier": string("PHAdjustmentData.formatIdentifier, the editing app's identifier.", examples: ["com.example.app"]),
                "formatVersion": string("PHAdjustmentData.formatVersion."),
                "data": string("PHAdjustmentData.data, base64 encoded, at most \(Configuration.adjustmentDataBytes) bytes decoded."),
                "isNetworkAccessAllowed": isNetworkAccessAllowed, "includeHiddenAssets": includeHiddenAssets,
            ], required: ["localIdentifier", "expected_name", "confirm", "fileURL", "formatIdentifier", "formatVersion", "data"]),
        annotations: destructiveFromICloud, effect: .update, on: "asset")

    static let revertAsset = Tool(
        name: revertAssetName, title: "Revert an asset to its original",
        description: """
            Discards every edit of an asset and returns it to its original (PHAssetChangeRequest.revertAssetContentToOriginal). The original resources must already be on this Mac. For a RAW+JPEG asset originalResourceChoice picks the base.

            Returns the reverted asset, with \(assetFields).

            Refuses a call without confirm=true, and a call whose expected_name differs from the asset's present name.
            """,
        inputSchema: object(
            properties: [
                "localIdentifier": assetIdentifier,
                "expected_name": expectedName("asset", shown: "photos_list"),
                "originalResourceChoice": names(PhotoNames.originalResourceChoice, "RAW+JPEG assets only."),
                "includeHiddenAssets": includeHiddenAssets, "confirm": confirm,
            ], required: ["localIdentifier", "expected_name", "confirm"]),
        annotations: destructive, effect: .delete, on: "asset")

    static let deleteAssets = Tool(
        name: deleteAssetsName, title: "Delete assets",
        description: """
            Deletes assets from the library (PHAssetChangeRequest.deleteAssets); Photos may show a confirmation dialog, and may keep them in Recently Deleted, which no tool here lists or restores. Deleting is read back.

            Returns the assets as they were, each with \(assetFields).

            Refuses a call without confirm=true, and a call whose expected_names differ from the present names of the assets.
            """,
        inputSchema: object(
            properties: [
                "localIdentifiers": identifiers("localIdentifiers of the assets", from: "photos_list"),
                "expected_names": expectedNames,
                "includeHiddenAssets": includeHiddenAssets, "confirm": confirm,
            ], required: ["localIdentifiers", "expected_names", "confirm"]),
        annotations: destructive, effect: .delete, on: "asset")

    static let listAlbums = Tool(
        name: listAlbumsName, title: "List albums",
        description: """
            Lists the user's own albums (PHAssetCollection of type album), or with assetCollectionType=smartAlbum the smart albums such as Favorites, Screenshots, Recently Added and the hidden album, in Photos' order unless sorted, \(Configuration.defaultCollectionLimit) to a page (at most \(Configuration.collectionLimitRange.upperBound)).

            Returns the albums of the page, each with \(collectionFields).
            """,
        inputSchema: object(properties: [
            "assetCollectionType": names(PhotoNames.assetCollectionType, "album for the user's own albums, smartAlbum for the ones Photos keeps; default album."),
            "assetCollectionSubtype": names(PhotoNames.assetCollectionSubtype, "Default any."),
            "localIdentifiers": identifiers("localIdentifiers of albums", from: "photos_list_albums"),
            "predicate": predicate(AlbumKey.self, "Applied to the albums."),
            "sortDescriptors": sortDescriptors(AlbumKey.self, "Default: Photos' own order."),
            "limit": limit("albums", range: Configuration.collectionLimitRange, default: Configuration.defaultCollectionLimit),
            "offset": offset("albums"),
        ]), annotations: readOnly, effect: .read, on: "album")

    static let createAlbum = Tool(
        name: createAlbumName, title: "Create an album",
        description: """
            Creates an album (PHAssetCollectionChangeRequest) at the top level of the user's collections, with a title and optional assets. A title already in use does not stop it: Photos allows two albums with one title.

            Returns the new album, with \(collectionFields).
            """,
        inputSchema: object(
            properties: [
                "title": string("The album's title, at most \(Configuration.titleWidth) characters."),
                "addAssets": identifiers("localIdentifiers of assets to put in it", from: "photos_list"),
                "includeHiddenAssets": includeHiddenAssets,
            ], required: ["title"]),
        annotations: additive, effect: .create, on: "album")

    static let updateAlbum = Tool(
        name: updateAlbumName, title: "Update an album",
        description: """
            Renames an album or changes its assets (PHAssetCollectionChangeRequest): give title, and at most one of addAssets, insertAssets, removeAssets, replaceAssets, moveAssets. Removing takes assets out of the album, not out of the library. Smart albums cannot be changed. The change is read back.

            Returns the album, with \(collectionFields).
            """,
        inputSchema: object(
            properties: collectionOperations("localIdentifiers of assets", "Assets", from: "photos_list").merging([
                "localIdentifier": albumIdentifier, "includeHiddenAssets": includeHiddenAssets,
            ]) { first, _ in first }, required: ["localIdentifier"]),
        annotations: rearranging, effect: .update, on: "album",
        unconfirmedBecause: "Taking assets out of an album never removes them from the library, and a title or an order can be set again; the result lists the album as Photos stored it.")

    static let deleteAlbum = Tool(
        name: deleteAlbumName, title: "Delete an album",
        description: """
            Deletes an album (PHAssetCollectionChangeRequest.deleteAssetCollections). Its assets stay in the library. Photos asks the user to confirm on screen. Deleting is read back.

            Returns the album as it was, with \(collectionFields).

            Refuses a call without confirm=true, and a call whose expected_name differs from the album's present name.
            """,
        inputSchema: object(
            properties: [
                "localIdentifier": albumIdentifier,
                "expected_name": expectedName("album", shown: "photos_list_albums"), "confirm": confirm,
            ], required: ["localIdentifier", "expected_name", "confirm"]),
        annotations: destructive, effect: .delete, on: "album")

    static let listFolders = Tool(
        name: listFoldersName, title: "List folders",
        description: """
            Lists the top level of the user's albums and folders in the user's own order, or the children of one folder (collectionList), or collection lists by type (collectionListType), \(Configuration.defaultCollectionLimit) to a page (at most \(Configuration.collectionLimitRange.upperBound)). Rows are PHCollection records: albums and folders.

            Returns the collections of the page, each with \(collectionFields).
            """,
        inputSchema: object(properties: [
            "collectionList": string("localIdentifier of a folder whose children to list, as photos_list_folders returns it."),
            "collectionListType": names(PhotoNames.collectionListType, "List collection lists of this type instead."),
            "collectionListSubtype": names(PhotoNames.collectionListSubtype, "With collectionListType; default any."),
            "limit": limit("collections", range: Configuration.collectionLimitRange, default: Configuration.defaultCollectionLimit),
            "offset": offset("collections"),
        ]), annotations: readOnly, effect: .read, on: "folder")

    static let createFolder = Tool(
        name: createFolderName, title: "Create a folder",
        description: """
            Creates a folder (PHCollectionListChangeRequest) at the top level of the user's collections, with a title and optional albums or folders as children. A collection has one parent.

            Returns the new folder, with \(collectionFields).
            """,
        inputSchema: object(
            properties: [
                "title": string("The folder's title, at most \(Configuration.titleWidth) characters."),
                "addChildCollections": identifiers("localIdentifiers of albums or folders", from: "photos_list_folders"),
            ], required: ["title"]),
        annotations: additive, effect: .create, on: "folder")

    static let updateFolder = Tool(
        name: updateFolderName, title: "Update a folder",
        description: """
            Renames a folder or changes its children (PHCollectionListChangeRequest): give title, and at most one of addChildCollections, insertChildCollections, removeChildCollections, replaceChildCollections, moveChildCollections. Without localIdentifier it changes the top level of the user's collections. The change is read back.

            Returns the folder, with \(collectionFields).
            """,
        inputSchema: object(
            properties: collectionOperations("localIdentifiers of albums or folders", "ChildCollections", from: "photos_list_folders").merging([
                "localIdentifier": string("A folder's localIdentifier, as photos_list_folders returns it; left out, the top level of the user's collections.")
            ]) { first, _ in first }),
        annotations: rearranging, effect: .update, on: "folder",
        unconfirmedBecause: "Taking albums or folders out of a folder never deletes them, and a title or an order can be set again; the result lists the folder as Photos stored it.")

    static let deleteFolder = Tool(
        name: deleteFolderName, title: "Delete a folder",
        description: """
            Deletes a folder and, recursively, the albums and folders in it (PHCollectionListChangeRequest.deleteCollectionLists). The assets stay in the library. Photos asks the user to confirm on screen. Deleting is read back.

            Returns removedFolder, the folder as it was with \(collectionFields), removedDescendantsTotal and removedDescendants, the first \(Configuration.descendantRows) albums and folders that were inside, each with the same fields.

            Refuses a call without confirm=true, and a call whose expected_name differs from the folder's present name.
            """,
        inputSchema: object(
            properties: [
                "localIdentifier": folderIdentifier,
                "expected_name": expectedName("folder", shown: "photos_list_folders"), "confirm": confirm,
            ], required: ["localIdentifier", "expected_name", "confirm"]),
        annotations: destructive, effect: .delete, on: "folder")

    static let mapIdentifiers = Tool(
        name: mapIdentifiersName, title: "Map identifiers to cloud identifiers",
        description: """
            Maps local identifiers to cloud identifiers (PHCloudIdentifier archival strings) or back, each with its own result or error. Give localIdentifiers or cloudIdentifiers. Mapping is expensive and its media-content fallback can match several assets; syncedOnly skips that fallback.

            Returns one entry for each identifier given: requested, localIdentifier, name (the asset's or collection's name as the listing tools show it, or a statement that no visible object has this identifier; a hidden asset has no name here), cloudIdentifier, matchingLocalIdentifiers (the local identifiers of the several assets that matched) and error (domain, code and name, or null).
            """,
        inputSchema: object(properties: [
            "localIdentifiers": identifiers("localIdentifiers of assets or collections", from: "photos_list, photos_list_albums or photos_list_folders"),
            "cloudIdentifiers": array(
                of: ["type": "string"],
                "\(Configuration.identifierRange.lowerBound) to \(Configuration.identifierRange.upperBound) cloud identifiers (archival strings), as photos_map_identifiers returns them in cloudIdentifier."),
            "syncedOnly": boolean("With cloudIdentifiers: only identifiers synced through iCloud Photos."),
        ]), annotations: readOnly, effect: .read, on: "identifier")

    static let listChanges = Tool(
        name: listChangesName, title: "List changes since a token",
        description: """
            Reads the library's change history (PHPersistentChange). Without changeToken it returns the current token and no changes. With a token it returns the changes after it, for one object type, at most limit identifiers. A token Photos no longer holds fails with persistentChangeTokenExpired.

            Returns currentChangeToken, continueFrom (the token for the next changes, null when this is all) and changes, each with objectType, inserted and updated (entries of localIdentifier and name, the name as the listing tools show it, null when the object is no longer visible), deleted (entries of localIdentifier and a null name, because Photos keeps nothing but the identifier of a deleted object), and insertedTotal, updatedTotal and deletedTotal.
            """,
        inputSchema: object(properties: [
            "changeToken": string("A token this tool returned in currentChangeToken or continueFrom."),
            "objectType": names(PhotoNames.objectType, "PHObjectType; default asset."),
            "limit": integer("Most identifiers in one result.", range: Configuration.changeIdentifierLimitRange, default: Configuration.defaultChangeIdentifierLimit),
            "includeHiddenAssets": boolean("Without it, inserted and updated asset identifiers that belong to hidden assets are left out. Deleted identifiers cannot be told apart and are always listed. Only for objectType asset."),
        ]), annotations: readOnly, effect: .read, on: "change")
}
