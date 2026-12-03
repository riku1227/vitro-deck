import XCTest
@testable import ForkKit

final class PreviewGenerationGuardTests: XCTestCase {
    func testDelayedCaptureFromClosedWindowCannotReachSameProcessNeighbor() {
        let a = PreviewWindowIdentity(windowID: 10, pid: 99, trackerGeneration: "A")
        let b = PreviewWindowIdentity(windowID: 11, pid: 99, trackerGeneration: "B")
        let original = PreviewCaptureStamp(window: a, hoverGeneration: 1, settingsGeneration: 1, authorized: true)
        let current = PreviewCaptureStamp(window: b, hoverGeneration: 2, settingsGeneration: 1, authorized: true)
        XCTAssertFalse(original.accepts(current))
        XCTAssertFalse(original.accepts(nil))
        XCTAssertTrue(current.accepts(current))

        var cached: [PreviewWindowIdentity] = []
        var displayed: [PreviewWindowIdentity] = []
        original.commit(current: { current }, cache: { cached.append(a) },
                        discard: { cached.removeAll() }, display: { displayed.append(a) })
        current.commit(current: { current }, cache: { cached.append(b) },
                       discard: { cached.removeAll() }, display: { displayed.append(b) })
        XCTAssertEqual(cached, [b])
        XCTAssertEqual(displayed, [b])
    }

    func testOffThenOnDiscardsOldGenerationAndRevocationDowngrades() {
        let window = PreviewWindowIdentity(windowID: 10, pid: 99, trackerGeneration: "A")
        let original = PreviewCaptureStamp(window: window, hoverGeneration: 1, settingsGeneration: 1, authorized: true)
        let afterOff = PreviewCaptureStamp(window: window, hoverGeneration: 1, settingsGeneration: 3, authorized: true)
        let revoked = PreviewCaptureStamp(window: window, hoverGeneration: 1, settingsGeneration: 4, authorized: false)
        XCTAssertFalse(original.accepts(afterOff))
        XCTAssertFalse(original.accepts(revoked))

        var current = afterOff
        var cached = false
        var displayed = false
        original.commit(current: { current }, cache: { cached = true },
                        discard: { cached = false }, display: { displayed = true })
        XCTAssertFalse(cached)
        XCTAssertFalse(displayed)
        // Revalidate again at delivery even if the stamp was current at cache registration.
        afterOff.commit(current: { current }, cache: {
            cached = true
            current = revoked
        }, discard: { cached = false }, display: { displayed = true })
        XCTAssertFalse(cached)
        XCTAssertFalse(displayed)
        XCTAssertEqual(PreviewCaptureStamp.presentation(mode: .off, authorized: false), .off)
        XCTAssertEqual(PreviewCaptureStamp.presentation(mode: .thumbnail, authorized: false), .metadataOnly)
    }
}
