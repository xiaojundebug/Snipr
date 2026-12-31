import CoreGraphics
import SniprCore
import XCTest

final class GeometryTests: XCTestCase {
    func testFlippingBetweenQuartzAndAppKitCoordinates() {
        let r = CGRect(x: 10, y: 20, width: 100, height: 50)
        XCTAssertEqual(r.flippedVertically(within: 1000), CGRect(x: 10, y: 930, width: 100, height: 50))
        XCTAssertEqual(r.flippedVertically(within: 1000).flippedVertically(within: 1000), r)
        // A display above the primary one has a negative Quartz y.
        XCTAssertEqual(
            CGRect(x: 0, y: -1080, width: 1920, height: 1080).flippedVertically(within: 900),
            CGRect(x: 0, y: 900, width: 1920, height: 1080))
    }

    func testRectFromCornersIsStandardized() {
        XCTAssertEqual(
            CGRect(corner: CGPoint(x: 50, y: 50), opposite: CGPoint(x: 10, y: 70)),
            CGRect(x: 10, y: 50, width: 40, height: 20))
    }

    func testSquareKeepsAnchorAndDirection() {
        XCTAssertEqual(
            CGRect(squareFrom: CGPoint(x: 100, y: 100), toward: CGPoint(x: 70, y: 140)),
            CGRect(x: 60, y: 100, width: 40, height: 40))
    }

    func testSnappingTo45Degrees() {
        let p = CGPoint(x: 10, y: 1).snappedTo45Degrees(around: .zero)
        XCTAssertEqual(p.y, 0, accuracy: 1e-9)
        XCTAssertEqual(p.x, (101.0).squareRoot(), accuracy: 1e-9)
        let d = CGPoint(x: 10, y: 9).snappedTo45Degrees(around: .zero)
        XCTAssertEqual(d.x, d.y, accuracy: 1e-9)
    }

    func testPixelAlignment() {
        XCTAssertEqual(
            CGRect(x: 10.3, y: 5.2, width: 20.3, height: 9.9).pixelAligned(scale: 2),
            CGRect(x: 10.5, y: 5, width: 20, height: 10))
    }

    func testClampingKeepsTheSizeAndStaysInside() {
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        XCTAssertEqual(
            CGRect(x: 90, y: -5, width: 20, height: 20).clamped(to: bounds), CGRect(x: 80, y: 0, width: 20, height: 20))
        XCTAssertEqual(CGPoint(x: 120, y: -3).clamped(to: bounds), CGPoint(x: 100, y: 0))
    }

    func testResizeHandleFlipsPastTheOppositeEdge() {
        let left = ResizeHandle(dx: -1, dy: 0)
        XCTAssertEqual(
            left.resize(CGRect(x: 0, y: 0, width: 10, height: 10), by: CGPoint(x: 15, y: 99)),
            CGRect(x: 10, y: 0, width: 5, height: 10))
        XCTAssertEqual(ResizeHandle.all.count, 8)
    }
}
