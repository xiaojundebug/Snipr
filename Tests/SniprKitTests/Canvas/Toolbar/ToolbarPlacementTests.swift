import CoreGraphics
import XCTest
@testable import SniprKit

@MainActor
final class ToolbarPlacementTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let border = RegionChrome.Border.selection.width

    func testDragMovesBothRowsAndKeepsMainRowAnchoredUntilNewSelection() throws {
        let app = CanvasHarness(size: screen.size)
        let region = CGRect(x: 200, y: 300, width: 550, height: 300)
        app.selectRegion(region)
        let initial = try XCTUnwrap(app.toolbarFrame)
        XCTAssertTrue(screen.contains(initial))
        XCTAssertEqual(initial.maxX, region.maxX + border)
        XCTAssertEqual(initial.maxY, region.minY - border - ToolbarPlacement.gap)
        let padding = CGPoint(x: initial.minX + 2, y: initial.midY)
        try app.dragToolbar(from: padding, to: CGPoint(x: padding.x + 65, y: padding.y - 20))
        let moved = initial.offsetBy(dx: 65, dy: -20)
        XCTAssertEqual(app.toolbarFrame, moved)
        app.use(.pen)
        let both = try XCTUnwrap(app.toolbarFrame)
        XCTAssertEqual(both.maxY, moved.maxY)
        XCTAssertGreaterThan(both.height, moved.height)
        let options = app.optionsFrame
        XCTAssertTrue(app.hitsToolbarButton(at: CGPoint(x: options.minX + 14, y: options.midY)))
        XCTAssertTrue(app.hitsToolbarButton(at: CGPoint(x: moved.minX + 14, y: moved.midY)))
        let background = CGPoint(x: options.maxX - 2, y: options.midY)
        try app.dragToolbar(from: background, to: CGPoint(x: background.x - 40, y: background.y + 10))
        XCTAssertEqual(app.optionsFrame, options.offsetBy(dx: -40, dy: 10))
        XCTAssertEqual(app.toolbarFrame, both.offsetBy(dx: -40, dy: 10))
        app.use(.rect)
        app.use(nil)
        XCTAssertEqual(app.toolbarFrame, moved.offsetBy(dx: -40, dy: 10))
        XCTAssertEqual(app.captureRegion, region)
        app.selectRegion(CGRect(x: 100, y: 80, width: 600, height: 120))
        XCTAssertEqual(app.toolbarFrame?.maxX, 700 + border)
    }

    func testOptionsFlipAboveWithoutMovingTheMainRowNearScreenBottom() throws {
        for height in [400, 700] {
            let app = CanvasHarness(size: screen.size)
            app.selectRegion(CGRect(x: 100, y: 82, width: 800, height: height))
            let main = try XCTUnwrap(app.toolbarFrame)
            XCTAssertLessThan(main.maxY, 82)
            app.use(.pen)
            XCTAssertEqual(app.toolbarFrame?.minY, main.minY)
            XCTAssertGreaterThan(app.optionsFrame.minY, main.maxY)
            app.use(.rect)
            XCTAssertEqual(app.toolbarFrame?.minY, main.minY)
            app.use(nil)
            XCTAssertEqual(app.toolbarFrame, main)
        }
    }

    func testOptionsFlipBelowWithoutMovingTheMainRowNearScreenTop() throws {
        for height in [300, 720] {
            let app = CanvasHarness(size: screen.size)
            let region = CGRect(x: 100, y: 10, width: 800, height: height)
            app.selectRegion(region)
            let main = try XCTUnwrap(app.toolbarFrame)
            XCTAssertTrue(screen.contains(main))
            XCTAssertEqual(main.maxX, region.maxX + border)
            XCTAssertEqual(main.minY, region.maxY + border + ToolbarPlacement.gap)
            app.use(.pen)
            if height == 720 {
                XCTAssertEqual(app.toolbarFrame?.maxY, main.maxY)
                XCTAssertLessThan(app.optionsFrame.maxY, main.minY)
            } else {
                XCTAssertEqual(app.toolbarFrame?.minY, main.minY)
                XCTAssertGreaterThan(app.optionsFrame.minY, main.maxY)
            }
        }
    }

    func testStaysOnScreenWhenNeitherSideFits() {
        let toolbar = CGSize(width: 400, height: ToolbarRow.height)
        let region = CGRect(x: -50, y: 0, width: 300, height: screen.height)
        let placement = ToolbarPlacement(toolbarSize: toolbar, region: region, bounds: screen)
        let frame = CGRect(origin: placement.origin, size: toolbar)
        XCTAssertTrue(screen.contains(frame))
        XCTAssertEqual(frame.minX, screen.minX)
        XCTAssertEqual(frame.minY, screen.minY + border + ToolbarPlacement.gap)
        XCTAssertFalse(placement.optionsBelow)
    }
}
