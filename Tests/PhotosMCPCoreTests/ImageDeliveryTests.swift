import Foundation
import Photos
import Testing

@testable import PhotosMCPCore

@Suite("What Photos answers to an image request")
struct ImageDeliveryTests {

    @Test("A later answer without an image never replaces the image already delivered")
    func laterEmptyAnswer() {
        var delivery = ImageDelivery<String>()
        delivery.record("pixels", info: [:])
        delivery.record(nil, info: [PHImageCancelledKey: true])
        #expect(delivery.best == "pixels")
        #expect(!delivery.bestIsDegraded)
    }

    @Test("A full-quality image replaces a degraded one and never the reverse")
    func degraded() {
        var delivery = ImageDelivery<String>()
        delivery.record("thumbnail", info: [PHImageResultIsDegradedKey: true])
        #expect(delivery.best == "thumbnail" && delivery.bestIsDegraded)
        delivery.record("full", info: [PHImageResultIsDegradedKey: false])
        #expect(delivery.best == "full" && !delivery.bestIsDegraded)
        delivery.record("thumbnail again", info: [PHImageResultIsDegradedKey: true])
        #expect(delivery.best == "full" && !delivery.bestIsDegraded)
    }

    @Test("Photos' own error is kept for the caller to raise")
    func error() {
        var delivery = ImageDelivery<String>()
        delivery.record(nil, info: [PHImageErrorKey: NSError(domain: "PHPhotosErrorDomain", code: 3164)])
        #expect(delivery.error?.code == 3164)
    }

    @Test("Every way of ending without an image is put in words, even when Photos gives no reason")
    func reasons() {
        var never = ImageDelivery<String>()
        #expect(never.whyThereIsNoImage(asset: "IMG_1.HEIC", networkAllowed: false).contains("never answered"))
        never.record(nil, info: [PHImageCancelledKey: true])
        #expect(never.whyThereIsNoImage(asset: "IMG_1.HEIC", networkAllowed: false).contains("cancelled"))

        var cloud = ImageDelivery<String>()
        cloud.record(nil, info: [PHImageResultIsInCloudKey: true])
        #expect(cloud.whyThereIsNoImage(asset: "IMG_1.HEIC", networkAllowed: false).contains("isNetworkAccessAllowed=true"))
        #expect(!cloud.whyThereIsNoImage(asset: "IMG_1.HEIC", networkAllowed: true).contains("pass isNetworkAccessAllowed"))

        var silent = ImageDelivery<String>()
        silent.record(nil, info: ["PHImageResultRequestIDKey": 7])
        silent.record(nil, info: nil)
        let text = silent.whyThereIsNoImage(asset: "IMG_1.HEIC", networkAllowed: false)
        #expect(text.contains("answered 2 time(s)") && text.contains("PHImageResultRequestIDKey") && text.contains("asked again"))
    }

    @Test("The error that carries a missing image is a message of its own")
    func noImageError() {
        #expect(ToolError.noImage("Photos never answered").message == "Photos never answered")
    }
}
