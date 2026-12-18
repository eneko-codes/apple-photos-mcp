import Foundation

public enum Configuration {

    public static let assetLimitRange = 1...30
    public static let defaultAssetLimit = 8

    public static let collectionLimitRange = 1...50
    public static let defaultCollectionLimit = 20

    public static let albumsPerAssetRange = 1...50
    public static let defaultAlbumsPerAsset = 20

    public static let identifierRange = 1...100

    public static let changeIdentifierLimitRange = 1...60
    public static let defaultChangeIdentifierLimit = 40

    public static let offsetRange = 0...10_000_000

    public static let maxCharactersRange = 1...(ToolStandard.longestResult / 2)
    public static let defaultMaxCharacters = ToolStandard.usualPage

    public static let imageSizeRange = 1...1568
    public static let imageByteLimit = 1_500_000
    public static let imageQualities: [Double] = [0.85, 0.7, 0.55, 0.4, 0.25]

    public static let resourceCountRange = 1...20
    public static let keywordCountRange = 0...50
    public static let keywordWidth = 200
    public static let titleWidth = 255
    public static let captionWidth = 5_000
    public static let filenameWidth = 200
    public static let adjustmentDataBytes = 8_000_000

    public static let descendantRows = 40

    public static let nameCaptionWidth = 40
    public static let pathDepth = 20
    public static let mappedNames = 100

    public static let callTimeout = Duration.seconds(55)

    public static let storeFailureWidth = 500

    public static let textSearchCeiling = 5_000
    public static let textSearchBudget = Duration.seconds(20)
    public static let queryWidth = 200

    public static let stagingFolderName = ".apple-photos-mcp-staging"
    public static let stagingAttempts = 3
    public static let stagingMaxAge: TimeInterval = 86_400
    public static let exportNameAttempts = 10_000
}

extension Configuration {
    public static let predicateTerms = 10
    public static let sortKeys = 3
}
