# apple-photos-mcp

A local MCP server, written in Swift, that gives Claude the photo library of this Mac through `PhotoKit`, Apple's photo framework, and nothing else. It ships as a Claude extension. It has no text recognition: export a file and read it with `apple-vision-mcp`.

No network, no credentials, no cloud API. iCloud is only the sync engine, and the gate is macOS privacy consent: System Settings › Privacy & Security › Photos. The grant covers the whole library, for reading and for changing it. The permission for each tool is switched on or off in Claude's settings, so you choose what Claude may do.

Every name is PhotoKit's. Arguments and results use `PHAsset`, `PHAssetCollection`, `PHCollectionList` and `PHAssetResource` property names, enumerations by their Swift case names, dates in ISO 8601. The server adds no logic of its own beyond validating arguments, bounding size and time, checking the one folder files may use, following a Finder alias given as a file to its original and reading a write back to confirm it took effect.

Every object is shown by a name beside its identifier. An asset is its original file name, its date and time in this Mac's time zone, and its caption (cut to 40 characters) when it has one, such as `IMG_0042.HEIC, 2026-08-12 09:30, caption: Sunset`. An album or a folder is its path of folder titles ending in its own title, such as `Trips/2026/Italy`. Renaming an album or a folder is its own tool, which needs the present name, and the update tools refuse a `title`. Deleting assets, albums and folders, reverting an asset and editing an asset need the present name (`expected_name`, or `expected_names` in the order of the identifiers) and `confirm=true`; a name that differs leaves everything as it was and the error gives the present one.

Hidden photos are left out by PhotoKit itself. Every fetch of photos, by identifier too, sets `includeHiddenAssets` to `false` and carries the predicate `isHidden == NO`, a key Apple documents as supported. The server does not check what Photos returns, so the exclusion holds as far as PhotoKit applies it. No argument asks for hidden photos and no tool hides or unhides one. PhotoKit has no such filter for the change history and for identifier mapping, so there the server gives only what a fetch with that exclusion returns. The status, every listing of photos, identifier mapping and the change history of photos say that hidden ones are left out, never whether there are any, and an identifier that no fetch returns gets the same answer whether its photo is hidden, deleted or unknown, except in the cloud identifier case under Known limits.

Arguments are checked before Photos is asked for access, so a call refused for its arguments never opens the permission dialog.

Not affiliated with or endorsed by Apple Inc.

## Tools

| Tool | Effect | PhotoKit |
|---|---|---|
| `photos_status` | read | `authorizationStatus(for:)`, `unavailabilityReason` |
| `photos_list` | read | `PHAsset.fetchAssets(with:)`, `(in:options:)`, `(withBurstIdentifier:options:)`, `fetchKeyAssets(in:options:)` |
| `photos_get` | read | `extendedMetadata`, `PHAssetResource.assetResources(for:)`, `canPerform`, `fetchAssetCollectionsContaining` |
| `photos_choose_folder` | opens the macOS folder panel, where you pick the folders this server may use | `NSOpenPanel`, security-scoped bookmarks |
| `photos_get_image` | read; downloads from iCloud when `isNetworkAccessAllowed=true` | `PHImageManager.requestImage` |
| `photos_list_albums` | read | `PHAssetCollection.fetchAssetCollections(with:subtype:options:)`, `(withLocalIdentifiers:options:)` |
| `photos_list_folders` | read | `PHCollection.fetchTopLevelUserCollections`, `fetchCollections(in:)`, `PHCollectionList.fetchCollectionLists` |
| `photos_map_identifiers` | read | `cloudIdentifierMappings(forLocalIdentifiers:)`, `localIdentifierMappings(for:)`, `(forSynced:)` |
| `photos_list_changes` | read | `currentChangeToken`, `fetchPersistentChanges(since:)`, `changeDetails(for:)` |
| `photos_export_resource` | writes a file into the folder chosen last; downloads from iCloud when `isNetworkAccessAllowed=true` | `PHAssetResourceManager.writeData(for:toFile:options:)` |
| `photos_create_asset` | changes the library | `PHAssetCreationRequest` |
| `photos_update_asset` | changes the library | `PHAssetChangeRequest(for:)` |
| `photos_edit_asset` | replaces an edit, `expected_name` and `confirm=true` | `PHContentEditingOutput`, `PHAdjustmentData` |
| `photos_create_album`, `photos_update_album`, `photos_rename_album` | changes the library, renaming needs `expected_name` | `PHAssetCollectionChangeRequest` |
| `photos_create_folder`, `photos_update_folder`, `photos_rename_folder` | changes the library, renaming needs `expected_name` | `PHCollectionListChangeRequest` |
| `photos_revert_asset` | discards edits, `expected_name` and `confirm=true` | `revertAssetContentToOriginal` |
| `photos_delete_assets` | deletes, `expected_names` and `confirm=true` | `deleteAssets(_:)` |
| `photos_delete_album`, `photos_delete_folder` | deletes, `expected_name` and `confirm=true` | `deleteAssetCollections(_:)`, `deleteCollectionLists(_:)` |

Filters are typed `predicate` and `sortDescriptors` terms over the keys `PHFetchOptions` documents. Photos cannot search rating, added date or location, so no tool does.

**The one declared exception over the library to "no logic of its own": `photos_list` `query`.** Following Finder aliases, the other logic of its own, concerns files only and is described under What it can reach. PhotoKit has no predicate for text, so this server filters itself: after Apple's predicate, album and dates have narrowed, it examines assets in the listing's order (with extended metadata prefetched) and keeps those whose caption, keywords or original filename contain the text, ignoring case and diacritics. It examines at most 5000 assets within 20 seconds; when assets are left unexamined the result says so with the standard scan notice and the predicate that goes on, and it never claims a total it did not count.

## What it can reach

The server runs inside the macOS App Sandbox, signed with these entitlements:

- `com.apple.security.personal-information.photos-library`: the photo library. macOS asks for it the first time a tool other than `photos_status` needs it.
- `com.apple.security.files.user-selected.read-write` and `com.apple.security.files.bookmarks.app-scope`: the folders you choose in the macOS folder panel that `photos_choose_folder` opens, and the memory of that choice. No entitlement and no line of code names a folder of yours. `photos_create_asset` and `photos_edit_asset` read from any chosen folder and `photos_export_resource` writes into the one chosen last; a path elsewhere is refused before Photos is asked anything, and the error says to call `photos_choose_folder`. A chosen folder is open to the server with everything inside it, so choose the narrowest one that holds what you need. A Finder alias given as a file is followed to its original, which has to be in a chosen folder too, and the result says so. The choice holds after a restart. To withdraw every choice, delete `chosen-folders.plist` from `~/Library/Containers/codes.eneko.apple-photos-mcp/Data/Library/Application Support` and restart Claude.
- `com.apple.security.temporary-exception.files.home-relative-path.read-write` for `/Library/Logs/codes.eneko.mcp/`: the log below.

Exports go straight into the folder chosen last, under the resource's own name, with ` 2`, ` 3` added when the name is taken. Nothing is overwritten: the file is written to a hidden staging folder inside it and linked to its final name only if that name is free, so a failed or abandoned export leaves no partial file. The staging folder goes with the call; one left by a call that died is removed by the first export made a day or more later, which lists only that hidden folder and nothing else there. Imports copy files into the library and never move or remove them.

## Log

Every call is appended to `~/Library/Logs/codes.eneko.mcp/apple-photos-mcp-<date>.jsonl`, readable by your account only and kept for 90 days. A line holds the time, the server and its version, the tool, the effect, the kind of object, the name and identifier of each asset, album or folder it touched (a name is cut to 60 characters), how many there were, the outcome, the kind of error and the duration. A call that deletes is written once before it acts and once after. A line never holds a result, a search text, a path or the value of an argument other than the expected names. Standard error holds events, tools, kinds of error and durations, no name and no identifier.

## Install

Requirements: macOS 27 or later, Swift 6 (Xcode 27), a code signing identity (ad hoc works, but every rebuild then asks for permission again).

Run `./scripts/pack.sh`. It builds the release binary for Apple silicon, takes the icon of Photos from the application installed on this Mac (a drawing of our own stands in where Photos is missing; the icon is never committed), signs the binary with the sandbox entitlements, checks that the server answers inside the sandbox and that every tool is described, named and declared, and writes `dist/apple-photos-mcp.mcpb`; open that file with Claude. Set `MCPB_SIGN_IDENTITY` to a certificate's name or hash to keep permissions across rebuilds.

## Known limits

What ran against fakes: every tool, every refusal, every read-back and every bound, in the test suite. What ran with the packed 2.1.0 on macOS 27.3, against a real library with full access and one invented image: importing it from Downloads, putting it in a new album, `photos_get`, `photos_list` on the library and on the album, identifier mapping, the change history and deleting the album. The other tools did not run against Photos with 2.1.0, so the handling of image answers, exports, edits and deleting photos was not seen working in it. Version 3.0.0, which replaced Downloads by the folders you choose, has not run against Photos.

Seen on macOS 27.3 against a real library with invented images, with an earlier version whose calls were the same except those named under "Not exercised": importing, exporting, properties, caption and keywords, the text query, editing and reverting, showing an image, albums and folders, cloud identifiers, the change history and deleting.

- With 2.1.0, Photos left a hidden photo out while its Hidden album was not locked. Every call below found the photo before it was hidden and none did afterwards: `photos_get`, `photos_list` on its album and on the library by `localIdentifier`, and `photos_map_identifiers` from its local identifier. The way back, from its cloud identifier, was tried only afterwards and answered `notVisible`. The fetch by identifier matters most, because the SDK header says it includes hidden photos by default.
- A change token was still good a day later, in a new process.
- Deleting assets, an album or a folder makes Photos ask for confirmation on screen; importing, editing and reverting did not. A call abandoned after 55 seconds is still applied if someone answers later; the error says so.
- Creating an album or a folder makes Photos report the user's other albums as updated in the change history, although the request names only the new one.
- In one session `photos_get_image` got no image and no error from Photos three times in a row, just after an import and an edit. The same steps worked every time afterwards, and the cause is not known. A later callback without an image can no longer replace one already delivered, a lower-quality image is said to be one, and when no image arrives the error says what Photos answered, in words, and that asking again has worked.

Not exercised; these follow Apple's documentation and the SDK headers:

- Whether `deleteAssets` moves assets to Recently Deleted. No tool lists or restores that album: PhotoKit has no interface for it.
- Whether iCloud downloads need the network entitlement. The sandbox has none; an asset not on this Mac fails unless `isNetworkAccessAllowed=true` works without it.
- Which documented predicate and sort keys Photos rejects for each class, and the `mediaSubtypes` bit test (`mediaSubtypes & mask != 0`), which is built as a format string the Photos documentation does not spell out.
- That Photos also excludes hidden photos from the fetches not named above, those of key assets and of a burst, and on other versions of macOS. The server relies on it everywhere and has no check of its own. A photo hidden after a call fetched it is still in that call's reply.
- That a fetch by identifier, or of an album's members to read an edit back, returns every frame of a burst with `includeAllBurstAssets`, which the server sets there.
- Which frames of a burst Photos returns when the burst's main photo is hidden. The server shows the frames it gets.
- Whether adding to an album or taking photos out of it leaves its hidden members alone. The request, `PHAssetCollectionChangeRequest(for:)` without a list, names only the photos to add or remove, and Apple leaves the place of an added photo undefined.
- Whether adding or removing one frame of a burst brings or takes its other frames. The read-back of an album allows for it: after adding, it checks that the earlier and the added photos are there; after removing, only that the removed ones are gone, so it would not notice another photo leaving with them.
- `PHAssetResourceManager.writeData` overwriting an existing file: the server only ever writes to a name that does not exist.
- What the change history says of a photo that is hidden or deleted. An inserted or updated photo is listed only if a fetch returns it. Deleted photos are never listed, because no fetch returns them; deleted albums and folders are, by identifier.
- The read-back of `insertChildCollections`, `replaceChildCollections` and `moveChildCollections` assumes the positions `NSMutableArray` gives them; when an inserted or replacing identifier is already in the list only membership is compared.
- `setLivePhotoVideoPlaybackEnabled`: Photos' own check for it exists only in the macOS 27.3 SDK. The server asks it by raw value and refuses when the system cannot answer.
- The path of an album or a folder follows `PHCollectionList.fetchCollectionListsContaining`, one parent a level, up to 20 levels.

Some traces of hidden photos remain. The change token and an album's `modificationDate` move when anything changes, which may include a hidden photo. Each change the history reads counts as at least one towards `limit`, so a page may list nothing and still say that more changes exist, for instance when its changes are only of photos no fetch returns; the result says so. If Photos returns its Hidden album among the smart albums or as a changed album, it is listed like any other, and the exclusion leaves its contents empty. An album that lists as empty may hold hidden photos, and deleting it takes them out of it; they stay in the library. A cloud identifier that matches several photos is answered with those a fetch returns, so a single match may not be the only one; and because Photos looks for a synced record first and for equal content second, the identifier of a deleted photo may lead to a copy of it while that of a hidden one answers `notVisible`. The log keeps the expected names a call was given and the names it recorded while a photo was not hidden; version 2.0.1 and earlier could reach hidden photos, so their entries may name one.

Left out: inserting, replacing and moving photos by position in an album, because PhotoKit takes positions from a fetch of the album's photos, that fetch lacks the hidden ones, and Apple does not say what becomes of a photo missing from it; `estimatedAssetCount`, which may count hidden members (`photos_list` on an album gives the number a fetch returns), the asset time zone (`timeZone`, macOS 27.3 SDK only), upload jobs, change observers, projects, Live Photo editing contexts, caching, `exportedAssetID`, `shouldMoveFile`, `requestExportSession`, `PHLivePhoto` and player items.

## Licence

MIT, see `LICENSE`.
