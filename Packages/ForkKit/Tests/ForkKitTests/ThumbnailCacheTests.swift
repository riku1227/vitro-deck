import CoreGraphics
import XCTest
@testable import ForkKit

final class ThumbnailCacheTests: XCTestCase {
    @MainActor
    func testChargesPaddedRowsAndEvictsBeforeInsertion() throws {
        let cache = ThumbnailCache()
        let image = try XCTUnwrap(CGContext(
            data: nil, width: 2, height: 1024, bitsPerComponent: 8, bytesPerRow: 16_384,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.makeImage())
        func key(_ id: UInt32) -> PreviewWindowIdentity { .init(windowID: id, pid: 100, trackerGeneration: "seat") }
        XCTAssertEqual(ThumbnailCache.byteLimit, 33_554_432)
        cache.insert(image, for: key(1))
        cache.insert(image, for: key(2))
        XCTAssertEqual(cache.totalBytes, ThumbnailCache.byteLimit)
        XCTAssertNotNil(cache.image(for: key(1)))
        cache.insert(image, for: key(3))
        XCTAssertNil(cache.image(for: key(2)))
        XCTAssertNotNil(cache.image(for: key(1)))
        cache.remove(key(1))
        XCTAssertEqual(cache.totalBytes, image.bytesPerRow * image.height)
        cache.removeAll()
        XCTAssertNil(cache.image(for: key(3)))
        XCTAssertEqual(cache.totalBytes, 0)
    }
}
