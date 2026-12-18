import Foundation

public enum PhotoNames {

    public static let mediaType = ["unknown", "image", "video", "audio"]

    public static let mediaSubtypes = [
        "photoPanorama", "photoHDR", "photoScreenshot", "photoLive", "photoDepthEffect",
        "photoAnimation", "spatialMedia", "videoStreamed", "videoHighFrameRate",
        "videoTimelapse", "videoScreenRecording", "videoCinematic",
    ]

    public static let playbackStyle = [
        "unsupported", "image", "imageAnimated", "livePhoto", "video", "videoLooping",
    ]

    public static let playbackVariation = ["none", "autoloop", "mirror", "longExposure"]

    public static let burstSelectionTypes = ["autoPick", "userPick"]

    public static let sourceType = ["userLibrary", "cloudShared", "iTunesSynced"]

    public static let adjustmentsState = ["none", "userAdjusted", "cameraAutoAdjusted"]

    public static let originalResourceChoice = ["compressed", "raw"]

    public static let resourceType = [
        "photo", "video", "audio", "alternatePhoto", "fullSizePhoto", "fullSizeVideo",
        "adjustmentData", "adjustmentBasePhoto", "pairedVideo", "fullSizePairedVideo",
        "adjustmentBasePairedVideo", "adjustmentBaseVideo", "photoProxy",
    ]

    public static let assetCollectionType = ["album", "smartAlbum"]

    public static let assetCollectionSubtype = [
        "any", "albumRegular", "albumSyncedEvent", "albumSyncedFaces", "albumSyncedAlbum",
        "albumImported", "albumMyPhotoStream", "albumCloudShared", "smartAlbumGeneric",
        "smartAlbumPanoramas", "smartAlbumVideos", "smartAlbumFavorites",
        "smartAlbumTimelapses", "smartAlbumAllHidden", "smartAlbumRecentlyAdded",
        "smartAlbumBursts", "smartAlbumSlomoVideos", "smartAlbumUserLibrary",
        "smartAlbumSelfPortraits", "smartAlbumScreenshots", "smartAlbumDepthEffect",
        "smartAlbumLivePhotos", "smartAlbumAnimated", "smartAlbumLongExposures",
        "smartAlbumUnableToUpload", "smartAlbumRAW", "smartAlbumCinematic",
        "smartAlbumSpatial", "smartAlbumScreenRecordings",
    ]

    public static let collectionListType = ["folder", "smartFolder"]

    public static let collectionListSubtype = [
        "any", "regularFolder", "rootFolder", "smartFolderEvents", "smartFolderFaces",
    ]

    public static let collectionEditOperations = [
        "deleteContent", "removeContent", "addContent", "createContent", "rearrangeContent",
        "delete", "rename",
    ]

    public static let contentMode = ["aspectFit", "aspectFill"]

    public static let imageVersion = ["current", "unadjusted", "original"]

    public static let objectType = ["asset", "assetCollection", "collectionList"]
}
