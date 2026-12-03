import XCTest
@testable import ForkKit

final class SafeTrianglePolicyTests: XCTestCase {
    func testGapAndClampedLowerEdgeExpireAt300Milliseconds() {
        let screen = CGRect(x: -1000, y: 0, width: 1000, height: 800)
        let bar = CGRect(x: -990, y: 10, width: 980, height: 50)
        let panel = SafeTrianglePolicy.panelFrame(
            size: CGSize(width: 260, height: 224), centeredOn: -25, bar: bar, screen: screen
        )
        XCTAssertEqual(panel.maxX, -8)
        XCTAssertEqual(panel.minY - bar.maxY, 10)
        let triangle = SafeTrianglePolicy(origin: CGPoint(x: -25, y: 58), startedAt: 0)
        XCTAssertTrue(triangle.contains(CGPoint(x: -45, y: 64), panel: panel, screen: screen, at: 0.1))
        XCTAssertTrue(triangle.contains(CGPoint(x: -270, y: 70), panel: panel, screen: screen, at: 0.299))
        XCTAssertFalse(triangle.contains(CGPoint(x: -281, y: 70), panel: panel, screen: screen, at: 0.299))
        XCTAssertFalse(triangle.contains(CGPoint(x: -45, y: 64), panel: panel, screen: screen, at: 0.301))
        XCTAssertFalse(triangle.contains(CGPoint(x: 1, y: 70), panel: panel, screen: screen, at: 0.1))
    }
}
