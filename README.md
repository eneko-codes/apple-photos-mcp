# apple-photos-mcp

A local MCP server, written in Swift, that gives Claude the photo library of this Mac through `PhotoKit`, Apple's photo framework, and nothing else. It ships as a Claude extension. It has no text recognition: export a file and read it with `apple-vision-mcp`.

No network, no credentials, no cloud API. iCloud is only the sync engine, and the gate is macOS privacy consent: System Settings › Privacy & Security › Photos. The grant covers the whole library, for reading and for changing it. The permission for each tool is switched on or off in Claude's settings, so you choose what Claude may do.

Every name is PhotoKit's. Arguments and results use `PHAsset`, `PHAssetCollection`, `PHCollectionList` and `PHAssetResource` property names, enumerations by their Swift case names, dates in ISO 8601. The server adds no logic of its own beyond validating arguments, bounding size and time, checking the one folder files may use and reading a write back to confirm it took effect.

Every object is shown by a name beside its identifier. An asset is its original file name, its date and time in this Mac's time zone, and its caption (cut to 40 characters) when it has one, such as `IMG_0042.HEIC, 2026-08-12 09:30, caption: Sunset`. An album or a folder is its path of folder titles ending in its own title, such as `Trips/2026/Italy`. Renaming an album or a folder is its own tool, which needs the present name, and the update tools refuse a `title`. Deleting assets, albums and folders, reverting an asset and editing an asset need the present name (`expected_name`, or `expected_names` in the order of the identifiers) and `confirm=true`; a name that differs leaves everything as it was and the error gives the present one.

Arguments are checked before Photos is asked for access, so a call refused for its arguments never opens the permission dialog.

Not affiliated with or endorsed by Apple Inc.

## Tools

| Tool | Effect | PhotoKit |
|---|---|---|
| `photos_status` | read | `authorizationStatus(for:)`, `unavailabilityReason` |
| `photos_list` | read | `PHAsset.fetchAssets(with:)`, `(in:options:)`, `(withBurstIdentifier:options:)`, `fetchKeyAssets(in:options:)` |
| `photos_get` | read | `extendedMetadata`, `PHAssetResource.assetResources(for:)`, `canPerform`, `fetchAssetCollectionsContaining` |
| `photos_get_image` | read; downloads from iCloud when `isNetworkAccessAllowed=true` | `PHImageManager.requestImage` |
| `photos_list_albums` | read | `PHAssetCollection.fetchAssetCollections(with:subtype:options:)`, `(withLocalIdentifiers:options:)` |
| `photos_list_folders` | read | `PHCollection.fetchTopLevelUserCollections`, `fetchCollections(in:)`, `PHCollectionList.fetchCollectionLists` |
| `photos_map_identifiers` | read | `cloudIdentifierMappings(forLocalIdentifiers:)`, `localIdentifierMappings(for:)`, `(forSynced:)` |
| `photos_list_changes` | read | `currentChangeToken`, `fetchPersistentChanges(since:)`, `changeDetails(for:)` |
| `photos_export_resource` | writes a file into Downloads; downloads from iCloud when `isNetworkAccessAllowed=true` | `PHAssetResourceManager.writeData(for:toFile:options:)` |
| `photos_create_asset` | changes the library | `PHAssetCreationRequest` |
| `photos_update_asset` | changes the library | `PHAssetChangeRequest(for:)` |
| `photos_edit_asset` | replaces an edit, `expected_name` and `confirm=true` | `PHContentEditingOutput`, `PHAdjustmentData` |
| `photos_create_album`, `photos_update_album`, `photos_rename_album` | changes the library, renaming needs `expected_name` | `PHAssetCollectionChangeRequest` |
| `photos_create_folder`, `photos_update_folder`, `photos_rename_folder` | changes the library, renaming needs `expected_name` | `PHCollectionListChangeRequest` |
| `photos_revert_asset` | discards edits, `expected_name` and `confirm=true` | `revertAssetContentToOriginal` |
| `photos_delete_assets` | deletes, `expected_names` and `confirm=true` | `deleteAssets(_:)` |
| `photos_delete_album`, `photos_delete_folder` | deletes, `expected_name` and `confirm=true` | `deleteAssetCollections(_:)`, `deleteCollectionLists(_:)` |

Filters are typed `predicate` and `sortDescriptors` terms over the keys `PHFetchOptions` documents. Photos cannot search rating, added date or location, so no tool does.

**The one declared exception to "no logic of its own": `photos_list` `query`.** PhotoKit has no predicate for text, so this server filters itself: after Apple's predicate, album and dates have narrowed, it examines assets in the listing's order (with extended metadata prefetched) and keeps those whose caption, keywords or original filename contain the text, ignoring case and diacritics. It examines at most 5000 assets within 20 seconds; when assets are left unexamined the result says so with the standard scan notice and the predicate that goes on, and it never claims a total it did not count. Hidden assets stay excluded without `includeHiddenAssets`.

## What it can reach

The server runs inside the macOS App Sandbox, signed with these entitlements:

- `com.apple.security.personal-information.photos-library`: the photo library. macOS asks for it the first time a tool other than `photos_status` needs it.
- `com.apple.security.files.downloads.read-write`: `~/Downloads`, the one folder files go to (`photos_export_resource`) and come from (`photos_create_asset`, `photos_edit_asset`). There is no setting for folders and no other folder: macOS refuses the rest, and the code names `~/Downloads` in its error before asking Photos anything. macOS may ask once for access to Downloads.
- `com.apple.security.temporary-exception.files.home-relative-path.read-write` for `/Library/Logs/codes.eneko.mcp/`: the log below.

Exports go straight into `~/Downloads`, under the resource's own name, with ` 2`, ` 3` added when the name is taken. Nothing is overwritten: the file is written to a hidden staging folder inside Downloads and linked to its final name only if that name is free, so a failed or abandoned export leaves no partial file. The staging folder goes with the call; one left by a call that died is removed by the next export, which lists only that hidden folder and nothing else in Downloads. Imports copy files into the library and never move or remove them.

## Log

Every call is appended to `~/Library/Logs/codes.eneko.mcp/apple-photos-mcp-<date>.jsonl`, readable by your account only and kept for 90 days. A line holds the time, the server and its version, the tool, the effect, the kind of object, the name and identifier of each asset, album or folder it touched (a name is cut to 60 characters), how many there were, the outcome, the kind of error and the duration. A call that deletes is written once before it acts and once after. A line never holds a result, a search text, a path or the value of an argument other than the expected names. Standard error holds events, tools, kinds of error and durations, no name and no identifier.

## Install

Requirements: macOS 27 or later, Swift 6 (Xcode 27), a code signing identity (ad hoc works, but every rebuild then asks for permission again).

Run `./scripts/pack.sh`. It builds the release binary for Apple silicon, takes the icon of Photos from the application installed on this Mac (a drawing of our own stands in where Photos is missing; the icon is never committed), signs the binary with the sandbox entitlements, checks that the server answers inside the sandbox and that every tool is described, named and declared, and writes `dist/apple-photos-mcp.mcpb`; open that file with Claude. Set `MCPB_SIGN_IDENTITY` to a certificate's name or hash to keep permissions across rebuilds.

## Known limits

What ran against the packed binary: `initialize`, `tools/list` and calls refused for their arguments, none of which touches Photos. What ran against fakes: every tool, every refusal, every read-back and every bound, in the test suite. What did not run: any tool against Photos with this build, so the Downloads-only access, the names and `expected_name` checks and the handling of image answers have not been seen working on a real library.

Seen on macOS 27.3 against a real library with invented images, with the same PhotoKit calls: importing, exporting, properties, caption and keywords, the text query, editing and reverting, showing an image, albums and folders, cloud identifiers, the change history and deleting.

- Deleting assets, an album or a folder makes Photos ask for confirmation on screen; importing, editing and reverting did not. A call abandoned after 55 seconds is still applied if someone answers later; the error says so.
- Creating an album or a folder makes Photos report the user's other albums as updated in the change history, although the request names only the new one.
- In one session `photos_get_image` got no image and no error from Photos three times in a row, just after an import and an edit. The same steps worked every time afterwards, and the cause is not known. A later callback without an image can no longer replace one already delivered, a lower-quality image is said to be one, and when no image arrives the error says what Photos answered, in words, and that asking again has worked.

Not exercised; these follow Apple's documentation and the SDK headers:

- Whether `deleteAssets` moves assets to Recently Deleted. No tool lists or restores that album: PhotoKit has no interface for it.
- Whether iCloud downloads need the network entitlement. The sandbox has none; an asset not on this Mac fails unless `isNetworkAccessAllowed=true` works without it.
- Which documented predicate and sort keys Photos rejects for each class, and the `mediaSubtypes` bit test (`mediaSubtypes & mask != 0`), which is built as a format string the Photos documentation does not spell out.
- Hidden assets: with the "require authentication" setting on, Photos withholds them even with `includeHiddenAssets=true`.
- `PHAssetResourceManager.writeData` overwriting an existing file: the server only ever writes to a name that does not exist.
- Whether a change token survives archiving and a restart.
- `photos_list_changes` without `includeHiddenAssets` drops hidden assets from inserted and updated identifiers; identifiers of deleted assets cannot be named and are always listed.
- The read-back of `insertAssets`, `replaceAssets` and `moveAssets` (and the child-collection equivalents) assumes the positions `NSMutableArray` gives them; when an inserted or replacing identifier is already in the list only membership is compared.
- `setLivePhotoVideoPlaybackEnabled`: Photos' own check for it exists only in the macOS 27.3 SDK. The server asks it by raw value and refuses when the system cannot answer.
- The path of an album or a folder follows `PHCollectionList.fetchCollectionListsContaining`, one parent a level, up to 20 levels.

Left out: the asset time zone (`timeZone`, macOS 27.3 SDK only), upload jobs, change observers, projects, Live Photo editing contexts, caching, `exportedAssetID`, `shouldMoveFile`, `requestExportSession`, `PHLivePhoto` and player items.

## Licence

MIT, see `LICENSE`.
