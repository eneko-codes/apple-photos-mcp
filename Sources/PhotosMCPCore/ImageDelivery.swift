import Foundation
import Photos

struct ImageDelivery<Image> {
    struct Answer: Equatable {
        var hasImage: Bool
        var isDegraded: Bool
        var isCancelled: Bool
        var isInCloud: Bool
        var error: NSError?
        var keys: [String]
    }

    private(set) var best: Image?
    private(set) var bestIsDegraded = false
    private(set) var answers: [Answer] = []

    mutating func record(_ image: Image?, info: [AnyHashable: Any]?) {
        func flag(_ key: String) -> Bool { (info?[key] as? NSNumber)?.boolValue == true }
        let answer = Answer(
            hasImage: image != nil, isDegraded: flag(PHImageResultIsDegradedKey),
            isCancelled: flag(PHImageCancelledKey), isInCloud: flag(PHImageResultIsInCloudKey),
            error: info?[PHImageErrorKey] as? NSError,
            keys: (info ?? [:]).keys.map { "\($0)" }.sorted())
        answers.append(answer)
        guard let image else { return }
        if best == nil || bestIsDegraded || !answer.isDegraded {
            best = image
            bestIsDegraded = answer.isDegraded
        }
    }

    var error: NSError? { answers.compactMap(\.error).first }

    func whyThereIsNoImage(asset: String, networkAllowed: Bool) -> String {
        if answers.isEmpty {
            return "Photos never answered the request for \(asset)."
        }
        if answers.contains(where: \.isCancelled) {
            return "Photos cancelled the request for \(asset) before it delivered an image."
        }
        if answers.contains(where: \.isInCloud) {
            return networkAllowed
                ? "The image of \(asset) is only in iCloud and Photos could not download it."
                : "The image of \(asset) is only in iCloud: pass isNetworkAccessAllowed=true to download it."
        }
        let keys = Set(answers.flatMap(\.keys)).sorted().joined(separator: ", ")
        return """
            Photos answered \(answers.count) time(s) for \(asset) without an image, an error, a cancellation or an iCloud flag. The keys of its answers were [\(keys)]. Photos gave no reason; the same request has succeeded when asked again a moment later.
            """
    }
}
