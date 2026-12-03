import XCTest
@testable import ForkKit

final class HoverPreviewStateMachineTests: XCTestCase {
    func testOpenSlideAndCloseDeadlines() {
        var state = HoverPreviewStateMachine()
        state.hover("A", at: 0, delay: 0.280)
        state.advance(to: 0.279)
        XCTAssertNil(state.visibleID)
        state.advance(to: 0.280)
        XCTAssertEqual(state.visibleID, "A")
        state.hover("B", at: 0.3, delay: 0.280, protected: true)
        XCTAssertEqual(state.visibleID, "A")
        state.hover("B", at: 0.31, delay: 0.280)
        XCTAssertEqual(state.visibleID, "B")
        state.leave(at: 0.5)
        state.advance(to: 0.649)
        XCTAssertEqual(state.visibleID, "B")
        state.advance(to: 0.651)
        XCTAssertNil(state.visibleID)
    }

    func testPanelPressHoldsUntilMouseUpAndConflictsCloseImmediately() {
        var state = HoverPreviewStateMachine()
        state.openFromKeyboard("A")
        state.panelPressed()
        state.leave(at: 1)
        state.advance(to: 2)
        XCTAssertEqual(state.visibleID, "A")
        state.panelReleased()
        state.leave(at: 2)
        state.advance(to: 3)
        XCTAssertNil(state.visibleID)
        for conflict in HoverPreviewStateMachine.Conflict.allCases {
            state.openFromKeyboard("B")
            state.panelPressed()
            state.interrupt(conflict)
            XCTAssertNil(state.visibleID, "\(conflict)")
            XCTAssertNil(state.deadline)
        }
    }

    func testScrollSuppressesThroughMomentumAndDebounce() {
        var state = HoverPreviewStateMachine()
        state.openFromKeyboard("A")
        state.scroll(at: 1, gestureActive: true)
        XCTAssertNil(state.visibleID)
        state.advance(to: 2)
        state.hover("B", at: 2, delay: 0)
        XCTAssertNil(state.visibleID)
        state.scroll(at: 2, gestureActive: false)
        state.hover("B", at: 2.179, delay: 0)
        XCTAssertNil(state.visibleID)
        state.advance(to: 2.181)
        state.hover("B", at: 2.181, delay: 0)
        XCTAssertEqual(state.visibleID, "B")
    }
}
