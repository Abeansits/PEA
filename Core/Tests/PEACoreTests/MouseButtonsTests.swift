import XCTest
@testable import PEACore

final class MouseButtonsTests: XCTestCase {
    private let defaults = Dictionary(uniqueKeysWithValues: MouseButton.allCases.map { ($0, $0.defaultAction) })

    func testDefaultsMapSideButtonsToBackAndForward() {
        XCTAssertEqual(MouseButton.back.defaultAction, .back)
        XCTAssertEqual(MouseButton.forward.defaultAction, .forward)
        XCTAssertEqual(MouseButton.middle.defaultAction, .leaveAlone)
    }

    func testKeystrokes() {
        XCTAssertNil(MouseButtonAction.leaveAlone.keystroke)
        XCTAssertEqual(MouseButtonAction.back.keystroke, MouseKeystroke(.character("["), command: true))
        XCTAssertEqual(MouseButtonAction.forward.keystroke, MouseKeystroke(.character("]"), command: true))
        XCTAssertEqual(MouseButtonAction.previousTab.keystroke, MouseKeystroke(.tab, shift: true, control: true))
        XCTAssertEqual(MouseButtonAction.nextTab.keystroke, MouseKeystroke(.tab, control: true))
        // Every other action sends something.
        for action in MouseButtonAction.allCases where action != .leaveAlone {
            XCTAssertNotNil(action.keystroke, "\(action)")
        }
    }

    func testRemappedClickRunsOnceAndIsSwallowedWhole() {
        var router = MouseButtonRouter(actions: defaults)
        XCTAssertEqual(router.route(button: 3, phase: .down), .perform(.back))
        XCTAssertEqual(router.route(button: 3, phase: .dragged), .swallow)
        XCTAssertEqual(router.route(button: 3, phase: .up), .swallow)
        // A stray release after that passes through.
        XCTAssertEqual(router.route(button: 3, phase: .up), .passThrough)
    }

    func testLeftAloneAndUnknownButtonsPassThrough() {
        var router = MouseButtonRouter(actions: defaults)
        for button in [0, 1, 2, 5, 6, 31] {
            XCTAssertEqual(router.route(button: button, phase: .down), .passThrough, "button \(button)")
            XCTAssertEqual(router.route(button: button, phase: .dragged), .passThrough, "button \(button)")
            XCTAssertEqual(router.route(button: button, phase: .up), .passThrough, "button \(button)")
        }
    }

    func testMissingActionMeansLeaveAlone() {
        var router = MouseButtonRouter(actions: [.forward: .forward])
        XCTAssertEqual(router.route(button: 3, phase: .down), .passThrough)
        XCTAssertEqual(router.route(button: 4, phase: .down), .perform(.forward))
    }

    func testChangingTheSettingMidPressKeepsTheClickWhole() {
        var router = MouseButtonRouter(actions: defaults)
        XCTAssertEqual(router.route(button: 3, phase: .down), .perform(.back))
        router.actions[.back] = .leaveAlone
        XCTAssertEqual(router.route(button: 3, phase: .up), .swallow)

        XCTAssertEqual(router.route(button: 3, phase: .down), .passThrough)
        router.actions[.back] = .back
        XCTAssertEqual(router.route(button: 3, phase: .up), .passThrough)
    }

    func testButtonsAreTrackedSeparately() {
        var router = MouseButtonRouter(actions: defaults)
        XCTAssertEqual(router.route(button: 3, phase: .down), .perform(.back))
        XCTAssertEqual(router.route(button: 2, phase: .down), .passThrough)
        XCTAssertEqual(router.route(button: 2, phase: .up), .passThrough)
        XCTAssertEqual(router.route(button: 3, phase: .up), .swallow)
    }

    func testResetForgetsHeldButtons() {
        var router = MouseButtonRouter(actions: defaults)
        _ = router.route(button: 4, phase: .down)
        router.reset()
        XCTAssertEqual(router.route(button: 4, phase: .up), .passThrough)
    }
}
