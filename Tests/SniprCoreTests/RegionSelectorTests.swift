import CoreGraphics
import SniprCore
import XCTest

final class RegionSelectorTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 800, height: 600)
    private let window = CGRect(x: 100, y: 100, width: 300, height: 200)

    private func click(_ selector: inout RegionSelector, at p: CGPoint) -> Bool {
        selector.press(at: p, action: selector.action(at: p))
        return selector.release(at: p)
    }

    private func drag(_ selector: inout RegionSelector, from a: CGPoint, to b: CGPoint) -> Bool {
        selector.press(at: a, action: selector.action(at: a))
        selector.drag(to: b)
        return selector.release(at: b)
    }

    func testHoverHighlightsTheWindowUnderTheCursorOrTheScreen() {
        var selector = RegionSelector(bounds: screen, windowFrames: [window], scale: 2)
        selector.hover(at: CGPoint(x: 150, y: 150))
        XCTAssertEqual(selector.hoveredWindow, window)
        selector.hover(at: CGPoint(x: 700, y: 50))
        XCTAssertEqual(selector.hoveredWindow, screen)
        selector.endHover()
        XCTAssertNil(selector.hoveredWindow)
    }

    func testAClickSelectsTheWindowAndADragSelectsARegion() {
        var selector = RegionSelector(bounds: screen, windowFrames: [window], scale: 2)
        XCTAssertTrue(drag(&selector, from: CGPoint(x: 150.1, y: 150.1), to: CGPoint(x: 150.3, y: 150.3)))
        XCTAssertEqual(selector.region, window)

        var other = RegionSelector(bounds: screen, windowFrames: [window], scale: 2)
        XCTAssertTrue(drag(&other, from: CGPoint(x: 10.2, y: 10.2), to: CGPoint(x: 900, y: 50)))
        XCTAssertEqual(other.region, CGRect(x: 10, y: 10, width: 790, height: 40))  // clamped and pixel-aligned
    }

    func testLiveAreaIgnoresTheDesktopAndRechecksTheWindowAtRelease() {
        var selector = RegionSelector(bounds: screen, windowFrames: [], scale: 2, selectsDesktop: false)
        let p = CGPoint(x: 180, y: 140)
        selector.hover(at: p)
        XCTAssertNil(selector.hoveredWindow)
        XCTAssertFalse(click(&selector, at: p))
        XCTAssertNil(selector.region)
        selector.updateWindows([window])
        selector.hover(at: p)
        XCTAssertEqual(selector.hoveredWindow, window)
        selector.press(at: p, action: .creating)
        let front = CGRect(x: 130, y: 120, width: 100, height: 100)
        selector.updateWindows([front, window])
        XCTAssertTrue(selector.release(at: p))
        XCTAssertEqual(selector.region, front)
        selector.updateWindows([])
        XCTAssertEqual(selector.region, front)
    }

    func testTheRegionMovesWithinTheScreenAndResizesByItsHandles() {
        var selector = RegionSelector(bounds: screen, windowFrames: [], scale: 2)
        _ = drag(&selector, from: CGPoint(x: 100, y: 200), to: CGPoint(x: 299.9, y: 100.1))
        XCTAssertFalse(drag(&selector, from: CGPoint(x: 200, y: 150), to: CGPoint(x: 900, y: 150)))  // not a new region
        XCTAssertEqual(selector.region, CGRect(x: 600, y: 100, width: 200, height: 100))
        _ = drag(&selector, from: CGPoint(x: 600, y: 150), to: CGPoint(x: 550, y: 150))  // the left handle
        XCTAssertEqual(selector.region, CGRect(x: 550, y: 100, width: 250, height: 100))
        selector.nudge(by: CGPoint(x: 0, y: -1000))
        XCTAssertEqual(selector.region?.minY, 0)
    }

    func testDragIncludesBothMagnifiedPixelsInEitherDirection() {
        let first = CGPoint(x: 50.45, y: 549.55), last = CGPoint(x: 99.55, y: 500.45)
        let expected = CGRect(x: 50, y: 500, width: 50, height: 50)
        for (a, b) in [(first, last), (last, first)] {
            var selector = RegionSelector(bounds: screen, windowFrames: [], scale: 2)
            selector.press(at: a, action: .creating)
            selector.drag(to: b)
            XCTAssertEqual(selector.region, expected)
            XCTAssertTrue(selector.release(at: b))
            XCTAssertEqual(selector.region, expected)
        }
    }

    func testMoveAndResizeSnapByPixelWithoutMovingTheOppositeEdge() {
        var selector = RegionSelector(bounds: screen, windowFrames: [], scale: 2)
        _ = drag(&selector, from: CGPoint(x: 100, y: 200), to: CGPoint(x: 299.9, y: 100.1))

        selector.press(at: CGPoint(x: 200, y: 150), action: .moving)
        selector.drag(to: CGPoint(x: 200.6, y: 150.3))
        XCTAssertEqual(selector.region, CGRect(x: 100.5, y: 100.5, width: 200, height: 100))
        _ = selector.release(at: CGPoint(x: 200.6, y: 150.3))
        XCTAssertEqual(selector.region, CGRect(x: 100.5, y: 100.5, width: 200, height: 100))

        let fixedRight = selector.region!.maxX
        selector.press(at: CGPoint(x: selector.region!.minX, y: 150), action: .resizing(ResizeHandle(dx: -1, dy: 0)))
        selector.drag(to: CGPoint(x: selector.region!.minX - 10.2, y: 150))
        XCTAssertEqual(selector.region?.maxX, fixedRight)
        XCTAssertEqual(selector.region!.minX, 90, accuracy: 0.0001)
        _ = selector.release(at: CGPoint(x: selector.region!.minX, y: 150))
        XCTAssertEqual(selector.region?.minX, 90)
    }

    func testHoveredWindowAndClickedWindowUseTheSamePixelAlignedFrame() {
        let fractionalWindow = CGRect(x: 100.2, y: 100.2, width: 100.3, height: 80.3)
        var selector = RegionSelector(bounds: screen, windowFrames: [fractionalWindow], scale: 2)
        let aligned = CGRect(x: 100, y: 100, width: 100.5, height: 80.5)
        selector.hover(at: CGPoint(x: 110, y: 110))
        XCTAssertEqual(selector.hoveredWindow, aligned)
        XCTAssertTrue(click(&selector, at: CGPoint(x: 110, y: 110)))
        XCTAssertEqual(selector.region, aligned)
    }

    func testHandleHitIncludesTheBorderButExcludesTheGaps() {
        var selector = RegionSelector(bounds: screen, windowFrames: [], scale: 2)
        _ = drag(&selector, from: CGPoint(x: 100.25, y: 100.25), to: CGPoint(x: 131.75, y: 131.75))
        let frame = selector.region!.insetBy(dx: -1, dy: -1)
        for zoom: CGFloat in [1, 0.25, 0.1] {
            let layout = HandleLayout(zoom: zoom)
            let positions = layout.positions(in: frame)
            XCTAssertNil(layout.nearest(to: CGPoint(x: frame.midX, y: frame.midY), among: positions))
            for (handle, center) in positions {
                let point = center.offsetBy(dx: 4.5 / zoom, dy: 0)
                XCTAssertNil(layout.nearest(to: center.offsetBy(dx: 5 / zoom, dy: 0), among: positions))
                XCTAssertNil(layout.nearest(to: center.offsetBy(dx: 4 / zoom, dy: 4 / zoom), among: positions))
                XCTAssertEqual(selector.action(at: point, handleFrame: frame, layout: layout), .resizing(handle))
            }
        }
    }

    func testPressingOutsideStartsOver() {
        var selector = RegionSelector(bounds: screen, windowFrames: [], scale: 2)
        _ = drag(&selector, from: CGPoint(x: 100, y: 200), to: CGPoint(x: 299.9, y: 100.1))
        let outside = CGPoint(x: 500, y: 500)
        selector.press(at: outside, action: selector.action(at: outside))
        XCTAssertNil(selector.region)
        XCTAssertEqual(selector.activity, .creating)
    }

    func testClickingAHandleKeepsTheRegionAndResizingStopsAtOnePoint() {
        var selector = RegionSelector(bounds: screen, windowFrames: [window], scale: 2)
        _ = click(&selector, at: CGPoint(x: 150, y: 150))
        let handle = CGPoint(x: window.maxX + 1, y: window.midY)
        _ = click(&selector, at: handle)
        XCTAssertEqual(selector.region, window)
        _ = drag(&selector, from: handle, to: CGPoint(x: 100.1, y: window.midY))
        XCTAssertEqual(selector.region, CGRect(x: 100, y: 100, width: 1, height: 200))
    }
}
