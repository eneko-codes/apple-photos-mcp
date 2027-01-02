# CLAUDE.md

## Data rule

This server reads and changes the owner's photo library, so it can create, change and delete real photographs.

Tests run against fakes: in-memory doubles, fixtures, data invented for the test. Never the owner's real photo library, and never out of convenience.

Debugging against live data is legitimate, but it is the owner's call, not yours. Ask in chat as an explicit choice, saying exactly what you will run, which live data it would touch, and what it would create, change or delete and whether that is undoable. A yes covers that run only.

Then take the gentlest route that answers it: read without writing; failing that, create your own asset or album and work on that; failing that, ask the owner for a throwaway one. Anything you create is named `TESTING: ...` and removed in the same session. Deleting a photograph is not undoable from here.

## What this is

PhotoKit only, through [PhotoKit](https://developer.apple.com/documentation/photokit). Consent key: `NSPhotoLibraryUsageDescription`. `NSPhotoLibraryAddUsageDescription` is deliberately absent: the server holds `.readWrite`.

## Native surface not used

Check here before proposing a tool.

- Upload jobs (`PHAssetResourceUploadJob*`): they need a `com.apple.photos.background-upload` app extension.
- Change and availability observers (`PHChange`, `registerChangeObserver`): callbacks do not fit request and response; `photos_list_changes` replaces them.
- `PHLivePhoto`, player items, `AVAsset`, transient collections, `PHCachingImageManager`: in-memory objects or no result. `requestExportSession` is AVFoundation work.
- `PHLivePhotoEditingContext`, `PHProject` changes, `exportedAssetID`: they need app code or an app extension.
- `PHAssetResourceCreationOptions.shouldMoveFile`: it removes the source file, so a create switch would also delete.
- `timeZone` of `PHAssetChangeRequest` and `PHAssetExtendedMetadata`, and `PHAssetEditOperation.setLivePhotoVideoPlaybackEnabled`: macOS 27.3 SDK only, and Xcode 27.2 must be able to build the package. `SourceLayoutTests` fails if they appear.
- Hidden photos, by the owner's rule: `includeHiddenAssets = true`, `isHidden` of a change request, `isHidden` as a filter, sort key or result, the album subtype `smartAlbumAllHidden` as an argument, and `estimatedAssetCount`, which may count hidden members. `insertAssets`, `replaceAssets` and `moveAssets` of an album, for the reason given with `AlbumEdit` below.
- No public API at all: Recently Deleted, people, memories, creating shared albums, Photos' own search.

## The one exception to "no logic of its own"

`photos_list` takes an optional `query`, a text filter over `PHAssetExtendedMetadata` caption, keywords and originalFilename, ignoring case and diacritics, because PhotoKit has no predicate for text. It is the owner's approved exception and the only one over the library: `SystemPhotosReader.searchAssets` runs after the typed predicate and the album have narrowed the fetch, examines at most `Configuration.textSearchCeiling` assets in the listing's order within `Configuration.textSearchBudget`, and `PhotoTools.search` reports `Notice.scanStopped` or `Notice.partial` with the exact continuation. Never claim a total that was not counted. Rating, added date and location stay without a filter.

The owner also authorised the logic Finder aliases need: `FileScope.resolve` follows them (`FinderAlias.swift`) before the chosen-folder rule and hands PhotoKit the original.

## Architecture

- Reading, editing and deleting are three source files and three protocols: `PhotosReading` (`SystemPhotosReader`), `PhotosEditing` (`SystemPhotosEditor`), `PhotosDeleting` (`SystemPhotosDeleter`). Every change request lives in the last two, and `SourceLayoutTests` fails when one appears elsewhere, when the editing file deletes, or when the deleting file creates or edits. The fake in the tests implements all three.
- Every change runs through `ChangeBlock`: it checks `canPerform` first (a request Photos does not allow raises an Objective-C exception Swift cannot catch), resolves identifiers before the block and never nests a block. Each write is read back through `PhotosReading` and compared by the dispatcher; a mismatch is `ToolError.writeNotVerified`. `CollectionVerification` compares a folder with the exact list the edit should leave, or by membership when an inserted or replacing identifier was already in it, and an album by membership only, because Photos may bring or take the other frames of a burst: after adding, every earlier member and the added ones are there; after removing, the removed ones are gone, and the rest is not compared.
- Access is asked for lazily. Handlers get a `CallSession` whose `reading`, `editing` and `deleting` are gated (`AccessGate`): the permission request happens at the first library call, after every argument has been parsed. `AccessOrderTests` fails when any tool asks earlier.
- PhotoKit alone decides which photos are hidden and leaves them out, by the owner's decision: do not add code that inspects, filters or infers hidden state. `LibraryFetch` is the only file that fetches assets, albums and folders, and every fetch of assets takes options made by `assetOptions`, which set `includeHiddenAssets = false` and the predicate `isHidden == NO`, because a fetch by identifier includes hidden assets by default. `SourceLayoutTests` fails otherwise. Pages and counts are those of the fetch result.
- PhotoKit has no such filter for the change history and for identifier mapping, so a photo's identifier read from either leaves only if a fetch returns it. `ChangeRecord` lists nothing else, except deleted albums and folders, and `IdentifierMapping` answers `notVisible` for the rest.
- `AlbumEdit` has no positions, unlike `FolderEdit`: PhotoKit needs the album's fetch result for them, a fetch lacks the hidden members, and what then becomes of those is not documented.
- Filters are typed. `AssetKey` and `AlbumKey` are enums of the keys `PHFetchOptions` supports, each with the operand kind and operators it takes; `PhotoMapping.predicate` builds `NSPredicate` without a format string except the `mediaSubtypes` bit test. `PageOrder` breaks ties on equal sort values by `localIdentifier` so pages join.
- Names are PhotoKit's. `PhotoNames` lists the Swift case names of every enumeration the tools read or write, `PhotoMapping` maps them to PhotoKit and back, and `ArgumentsTests` holds the two lists equal, but for `smartAlbumAllHidden`, which is read and never asked for.
- Object names live in `Naming`: an asset is its original file name, date and clipped caption, a collection is its path (`PhotoMapping.path` walks `fetchCollectionListsContaining`). `expected_name` is compared against the name as `Naming` builds it, so the name a result shows is the name a call needs.
- Files go through `FileScope`, which canonicalises before comparing and refuses anything outside the folders the person chose; the sandbox is the real limit. `ChosenFolders` opens the panel and keeps the bookmarks; ask it on each call, because a folder can be chosen while the server runs. Exports are staged in `Configuration.stagingFolderName` inside the folder chosen last and placed with `link` by `PhotoTools.publish`.
- Images are requested synchronously on a thread of their own, so the main queue is not needed. `ImageDelivery` collects every answer Photos gives, keeps the first image against later empty callbacks and puts the reason for a missing image in words.
- `PhotoTools.handle` abandons any call at `Configuration.callTimeout`; for a tool that writes, the error says the change may still land.
