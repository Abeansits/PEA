import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import XCTest
@testable import PEACore

final class DragSnapTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    private func zone(_ x: CGFloat, _ y: CGFloat, _ screen: CGRect? = nil) -> WindowAction? {
        DragSnap.action(at: CGPoint(x: x, y: y), screen: screen ?? self.screen)
    }

    func testEdges() {
        XCTAssertEqual(zone(0, 450), .leftHalf)
        XCTAssertEqual(zone(1439, 450), .rightHalf)
        XCTAssertEqual(zone(720, 0), .maximize)
        XCTAssertNil(zone(720, 450))
        XCTAssertNil(zone(20, 450), "20 pt in is not the edge")
    }

    func testCornersReachAlongBothEdges() {
        XCTAssertEqual(zone(0, 0), .topLeft)
        XCTAssertEqual(zone(0, 60), .topLeft, "down the left edge")
        XCTAssertEqual(zone(60, 0), .topLeft, "along the top edge")
        XCTAssertEqual(zone(1439, 0), .topRight)
        XCTAssertEqual(zone(0, 899), .bottomLeft)
        XCTAssertEqual(zone(1439, 899), .bottomRight)
        XCTAssertEqual(zone(1400, 899), .bottomRight)
        XCTAssertEqual(zone(0, 200), .leftHalf, "past the corner")
    }

    func testBottomEdgeThirds() {
        XCTAssertEqual(zone(200, 899), .leftThird)
        XCTAssertEqual(zone(720, 899), .centerThird)
        XCTAssertEqual(zone(1200, 899), .rightThird)
    }

    func testSecondScreenWithNegativeOrigin() {
        let left = CGRect(x: -1920, y: 100, width: 1920, height: 1080)
        XCTAssertEqual(zone(-1920, 600, left), .leftHalf)
        XCTAssertEqual(zone(-960, 100, left), .maximize)
        XCTAssertEqual(zone(-1, 600, left), .rightHalf)
        XCTAssertEqual(zone(-1900, 1179, left), .bottomLeft)
    }

    func testMoveVersusResize() {
        let start = CGRect(x: 100, y: 100, width: 800, height: 600)
        XCTAssertTrue(DragSnap.isMove(from: start, to: start.offsetBy(dx: 30, dy: 5)))
        XCTAssertFalse(DragSnap.isMove(from: start, to: start), "standing still")
        let resized = CGRect(x: 100, y: 100, width: 820, height: 600)
        XCTAssertFalse(DragSnap.isMove(from: start, to: resized))
        XCTAssertTrue(DragSnap.isResize(from: start, to: resized))
        XCTAssertFalse(DragSnap.isResize(from: start, to: start.offsetBy(dx: 30, dy: 0)))
    }

    func testDisplayUnderPointer() {
        let main = Display(frame: screen, visibleFrame: screen)
        let left = Display(
            frame: CGRect(x: -1920, y: 100, width: 1920, height: 1080),
            visibleFrame: CGRect(x: -1920, y: 125, width: 1920, height: 1055)
        )
        XCTAssertEqual(DragSnap.displayIndex(at: CGPoint(x: 10, y: 10), among: [main, left]), 0)
        XCTAssertEqual(DragSnap.displayIndex(at: CGPoint(x: -10, y: 500), among: [main, left]), 1)
        XCTAssertEqual(DragSnap.displayIndex(at: CGPoint(x: 1440, y: 300), among: [main, left]), 0, "just past the edge")
        XCTAssertNil(DragSnap.displayIndex(at: .zero, among: []))
    }
}
