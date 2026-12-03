import Foundation
import XCTest
import ForkKit

final class TaskbarGeometryPolicyTests: XCTestCase {
    func testFullWidthUsesDisplayPointsAndAvoidsNativeDockOnEitherEdge() {
        let display = CGRect(x: -900, y: 600, width: 900, height: 1400)
        func bar(_ visible: CGRect, dock: Bool) -> CGRect {
            TaskbarGeometryPolicy.frame(screenFrame: display, visibleFrame: visible,
                                        nativeDockVisible: dock, barHeight: 54,
                                        horizontalMargin: 10, bottomMargin: 8)
        }
        let leftDock = CGRect(x: -840, y: 600, width: 840, height: 1376)
        XCTAssertEqual(bar(leftDock, dock: false), CGRect(x: -890, y: 608, width: 880, height: 54))
        XCTAssertEqual(bar(leftDock, dock: true), CGRect(x: -830, y: 608, width: 820, height: 54))
        let bottomDock = CGRect(x: -900, y: 670, width: 900, height: 1306)
        XCTAssertEqual(bar(bottomDock, dock: true), CGRect(x: -890, y: 678, width: 880, height: 54))
        let rightDisplay = CGRect(x: 0, y: -200, width: 1920, height: 1080)
        XCTAssertEqual(TaskbarGeometryPolicy.frame(screenFrame: rightDisplay, visibleFrame: rightDisplay,
                                                   nativeDockVisible: false, barHeight: 54,
                                                   horizontalMargin: 16, bottomMargin: 12),
                       CGRect(x: 16, y: -188, width: 1888, height: 54))
    }

    func testConcentricRadiiScaleWithHeight() {
        let compact = TaskbarGeometryPolicy.Tokens(barHeight: 32)
        XCTAssertEqual(compact.outerRadius, 11.2, accuracy: 0.001)
        XCTAssertEqual(compact.verticalPadding, 4)
        XCTAssertEqual(compact.innerRadius, 7.2, accuracy: 0.001)
        let tall = TaskbarGeometryPolicy.Tokens(barHeight: 120)
        XCTAssertEqual(tall.outerRadius, 16)
        XCTAssertEqual(tall.verticalPadding, 12)
        XCTAssertEqual(tall.innerRadius, 4)
    }

    func testThreeZonesPreferScreenCenterThenCenterWithinAvailableWidthThenScroll() {
        func center(_ width: CGFloat) -> TaskbarGeometryPolicy.CenterZone {
            TaskbarGeometryPolicy.centerZone(barWidth: 800, preferredMidX: 390,
                                            leftWidth: 170, rightWidth: 60, contentWidth: width)
        }
        XCTAssertEqual(center(200).origin, 290)
        XCTAssertEqual(center(200).width, 200)
        XCTAssertEqual(center(500).origin, 205)
        XCTAssertFalse(center(500).scrolls)
        XCTAssertEqual(center(650).origin, 178)
        XCTAssertEqual(center(650).width, 554)
        XCTAssertEqual(center(650).fadeWidth, 16)
        XCTAssertTrue(center(650).scrolls)
    }

    func testDrawerAnchorUsesCommittedPanelFrame() {
        let panel = CGRect(x: -890, y: 608, width: 880, height: 54)
        let anchor = DrawerAnchorPolicy.integrated(in: panel)
        XCTAssertEqual(anchor.frame.minX, -61.2, accuracy: 0.001)
        XCTAssertEqual(anchor.frame.minY, 613.4, accuracy: 0.001)
        XCTAssertEqual(anchor.frame.maxX, -18, accuracy: 0.001)
        XCTAssertEqual(anchor.popupTop, 662)
        let capsule = CGRect(x: -100, y: 50, width: 94, height: 94)
        let classic = DrawerAnchorPolicy.classic(capsuleFrame: capsule, shadowInset: 20)
        XCTAssertEqual(classic.frame, capsule)
        XCTAssertEqual(classic.visibleFrame, CGRect(x: -80, y: 70, width: 54, height: 54))
        XCTAssertEqual(classic.popupTop, 124)
    }

    func testReservationUsesVisibleTopWithOneClearanceAndFivePointHysteresis() {
        let bar = CGRect(x: 10, y: 80, width: 980, height: 54)
        XCTAssertNil(TaskbarGeometryPolicy.reservedTop(barFrame: bar, isVisible: false))
        XCTAssertEqual(TaskbarGeometryPolicy.reservedTop(barFrame: bar, isVisible: true,
                                                        frozenHeight: 48), 128)
        XCTAssertEqual(TaskbarGeometryPolicy.reservedTop(barFrame: bar, isVisible: true,
                                                        clearance: 2), 136)
        XCTAssertTrue(TaskbarGeometryPolicy.overlapsReservation(windowBottom: 135, reservedTop: 136, wasOverlapping: false))
        XCTAssertTrue(TaskbarGeometryPolicy.overlapsReservation(windowBottom: 139, reservedTop: 136, wasOverlapping: true))
        XCTAssertFalse(TaskbarGeometryPolicy.overlapsReservation(windowBottom: 141, reservedTop: 136, wasOverlapping: true))
    }
}
