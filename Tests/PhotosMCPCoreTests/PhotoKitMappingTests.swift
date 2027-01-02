import CoreGraphics
import CoreLocation
import Foundation
import ImageIO
import Photos
import Testing

@testable import PhotosMCPCore

@Suite("What is handed to PhotoKit and what its values become, without a library")
struct PhotoKitMappingTests {

    private func image(width: Int, height: Int) throws -> CGImage {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let bytes = try #require(context.data).bindMemory(to: UInt64.self, capacity: width * height / 2)
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        for index in 0..<(width * height / 2) {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            bytes[index] = state
        }
        return try #require(context.makeImage())
    }

    private func decodedSize(_ result: ImageResult) throws -> [Int] {
        let source = try #require(CGImageSourceCreateWithData(result.data as CFData, nil))
        let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return [decoded.width, decoded.height]
    }

    @Test("An image that fits is encoded as a JPEG of its own size")
    func smallImage() throws {
        let result = try SystemPhotosReader.encode(try image(width: 64, height: 32))
        #expect(result.mimeType == "image/jpeg" && !result.scaledDown)
        #expect(result.pixelWidth == 64 && result.pixelHeight == 32)
        #expect(try decodedSize(result) == [64, 32])
    }

    @Test("An image past the size and byte limits is scaled in proportion, kept under both and said to be smaller")
    func largeImage() throws {
        let result = try SystemPhotosReader.encode(try image(width: 3_200, height: 2_400))
        #expect(result.scaledDown)
        #expect(result.data.count <= Configuration.imageByteLimit)
        #expect(result.pixelWidth == 1_568 && result.pixelHeight == 1_176)
        #expect(try decodedSize(result) == [1_568, 1_176])
    }

    @Test("An image request passes its version, its crop and the permission to download")
    func imageRequest() {
        func options(_ version: String, crop: CropRect? = nil, network: Bool = false) -> PHImageRequestOptions {
            SystemPhotosReader.imageOptions(
                for: ImageRequest(
                    localIdentifier: "x", width: 10, height: 10, contentMode: "aspectFit", version: version,
                    normalizedCropRect: crop, isNetworkAccessAllowed: network))
        }
        #expect(options("current").version == .current)
        #expect(options("unadjusted").version == .unadjusted)
        #expect(options("original").version == .original)
        #expect(!options("current").isNetworkAccessAllowed && options("current", network: true).isNetworkAccessAllowed)
        #expect(options("current").normalizedCropRect == .zero)
        #expect(
            options("current", crop: CropRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4)).normalizedCropRect
                == CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4))
    }

    @Test("A listing is sorted as asked, newest first by default, and an album keeps its own order")
    func listingOptions() {
        func order(_ query: AssetQuery) -> [String] {
            (LibraryFetch.assetOptions(for: query).sortDescriptors ?? []).map { "\($0.key ?? "") \($0.ascending)" }
        }
        var query = AssetQuery()
        #expect(order(query) == ["creationDate false"])
        query.source = .collection("x", keyAssetsOnly: false)
        #expect(order(query).isEmpty)
        query.sort = [SortKey(key: .isFavorite, ascending: false), SortKey(key: .duration, ascending: true)]
        query.includeAssetSourceTypes = ["userLibrary", "iTunesSynced"]
        #expect(order(query) == ["isFavorite false", "duration true"])
        #expect(LibraryFetch.assetOptions(for: query).includeAssetSourceTypes == PHAssetSourceType([.typeUserLibrary, .typeiTunesSynced]))
    }

    @Test("A predicate term keeps the photos its operator names")
    func predicatesSelect() {
        func keeps(_ key: AssetKey, _ predicateOperator: PredicateOperator, _ operand: Operand, _ value: Any) -> Bool {
            PhotoMapping.predicate(Term(key: key, predicateOperator: predicateOperator, operand: operand))
                .evaluate(with: [key.rawValue: value])
        }
        let day = Fixtures.date(2026, 8, 9)
        #expect(keeps(.creationDate, .greaterThanOrEqual, .date(day), day))
        #expect(!keeps(.creationDate, .greaterThan, .date(day), day))
        #expect(keeps(.creationDate, .lessThan, .date(day), day.addingTimeInterval(-1)))
        #expect(keeps(.mediaType, .in, .names(["image", "video"]), PHAssetMediaType.video.rawValue))
        #expect(!keeps(.mediaType, .in, .names(["image", "video"]), PHAssetMediaType.audio.rawValue))
        #expect(keeps(.mediaType, .notEqual, .names(["image"]), PHAssetMediaType.video.rawValue))
        let live = PHAssetMediaSubtype([.photoLive, .photoHDR]).rawValue
        #expect(keeps(.mediaSubtypes, .hasAnyOf, .names(["photoLive", "photoPanorama"]), live))
        #expect(!keeps(.mediaSubtypes, .hasNoneOf, .names(["photoLive", "photoPanorama"]), live))
    }

    @Test("A location keeps its coordinate, altitude, accuracies and time")
    func location() {
        let moment = Fixtures.date(2026, 8, 9)
        let location = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 12.5, longitude: -45.25), altitude: 7, horizontalAccuracy: 3,
            verticalAccuracy: 4, timestamp: moment)
        #expect(
            PhotoMapping.location(location)
                == LocationRecord(
                    latitude: 12.5, longitude: -45.25, altitude: 7, horizontalAccuracy: 3, verticalAccuracy: 4,
                    timestamp: moment))
        #expect(PhotoMapping.location(nil) == nil)
    }

    @Test("A change token this server did not give is refused as an argument")
    func foreignToken() throws {
        let archived = try NSKeyedArchiver.archivedData(withRootObject: "x" as NSString, requiringSecureCoding: true)
        for text in ["not base64!", "AAAA", archived.base64EncodedString()] {
            #expect(throws: ToolError.badArgument(name: "changeToken", reason: "it is not a token this tool returned")) {
                try SystemPhotosReader.unarchive(text)
            }
        }
    }

    @Test("A folder edit with a position past the end is refused, and one at the end is not")
    func folderPositions() {
        func accepted(_ change: (inout FolderEdit) -> Void) -> Bool {
            var edit = FolderEdit()
            change(&edit)
            return (try? SystemPhotosEditor.validate(edit, count: 3)) != nil
        }
        #expect(accepted { $0.insert = .init(identifiers: ["x", "y"], indexes: [3, 4]) })
        #expect(!accepted { $0.insert = .init(identifiers: ["x", "y"], indexes: [3, 5]) })
        #expect(!accepted { $0.insert = .init(identifiers: ["x"], indexes: [0, 1]) })
        #expect(accepted { $0.replace = .init(identifiers: ["x"], indexes: [2]) })
        #expect(!accepted { $0.replace = .init(identifiers: ["x"], indexes: [3]) })
        #expect(!accepted { $0.replace = .init(identifiers: ["x", "y"], indexes: [0]) })
        #expect(accepted { $0.move = .init(fromIndexes: [0, 1], toIndex: 1) })
        #expect(!accepted { $0.move = .init(fromIndexes: [0, 1], toIndex: 2) })
        #expect(!accepted { $0.move = .init(fromIndexes: [3], toIndex: 0) })
    }

    @Test("Positions given out of order still put each album at the position it was given")
    func positionsPair() {
        let indexes = [4, 0, 2]
        let paired = zip(SystemPhotosEditor.indexSet(indexes), SystemPhotosEditor.ordered(["four", "zero", "two"], by: indexes))
        #expect(paired.map { "\($0) \($1)" } == ["0 zero", "2 two", "4 four"])
    }
}
