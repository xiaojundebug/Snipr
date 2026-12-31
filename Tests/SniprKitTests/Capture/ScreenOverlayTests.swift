import AppKit
import XCTest
@testable import SniprKit

@MainActor
final class ScreenOverlayTests: XCTestCase {
    private var windows: [WindowDetector.WindowInfo] = []

    private func click(_ view: OverlayView, at point: CGPoint) {
        view.mouseDown(with: mouseEvent(.leftMouseDown, point))
        view.mouseUp(with: mouseEvent(.leftMouseUp, point))
    }

    private func drag(_ view: OverlayView, from start: CGPoint, to end: CGPoint) {
        view.mouseDown(with: mouseEvent(.leftMouseDown, start))
        view.mouseDragged(with: mouseEvent(.leftMouseDragged, end))
        view.mouseUp(with: mouseEvent(.leftMouseUp, end))
    }

    func testStationaryPointerTracksWindowChangesAndMovementUsesCache() async throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        let overlay = ScreenOverlay()
        defer { overlay.close() }
        let view = OverlayView(screen: screen, owner: overlay)
        var reads = 0
        let refreshed = expectation(description: "Window under the stationary pointer changed")
        overlay.trackLiveWindows(in: [view]) {
            reads += 1
            if reads == 2 { refreshed.fulfill() }
            return self.windows
        }
        let point = CGPoint(x: 40, y: 40)
        windows = [.init(layer: 0, alpha: 1, bounds: screen.frame)]
        for x in 1...40 { view.mouseMoved(with: mouseEvent(.mouseMoved, CGPoint(x: x, y: 40))) }
        XCTAssertNil(view.hoveredWindow)
        XCTAssertEqual(reads, 1)
        await fulfillment(of: [refreshed], timeout: 3)
        XCTAssertEqual(view.hoveredWindow, view.bounds)
        windows.removeAll()
        view.mouseMoved(with: mouseEvent(.mouseMoved, point))
        XCTAssertEqual(view.hoveredWindow, view.bounds)
        let beforeDrag = reads
        drag(view, from: point, to: CGPoint(x: 200, y: 180))
        XCTAssertEqual(reads, beforeDrag)
        XCTAssertNil(view.canvas)
    }

    func testDragSelectsAnAreaWithoutSnappingToTheWindowUnderneath() throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        var results: [ScreenRegion?] = []
        let controller = ScreenOverlay()
        controller.onSelection = { [weak controller] view in
            results.append(view.screenRegion)
            controller?.close()
        }
        controller.onCancel = { results.append(nil) }
        let view = OverlayView(screen: screen, owner: controller)
        controller.trackLiveWindows(in: [view]) {
            [.init(layer: 0, alpha: 1, bounds: screen.frame)]
        }
        drag(view, from: CGPoint(x: 30.1, y: 30.1), to: CGPoint(x: 299.9, y: 229.9))
        controller.cancel()
        XCTAssertEqual(results.count, 1)
        let result = try XCTUnwrap(results.first ?? nil)
        XCTAssertEqual(result.screen, screen)
        XCTAssertEqual(result.localFrame, CGRect(x: 30, y: 30, width: 270, height: 200))
        XCTAssertEqual(result.sourceRect, CGRect(x: 30, y: screen.frame.height - 230, width: 270, height: 200))
        XCTAssertEqual(
            result.frame,
            CGRect(x: screen.frame.minX + 30, y: screen.frame.minY + 30, width: 270, height: 200))
    }

    func testClickUsesCurrentWindowsAndIgnoresSniprAndTheDesktop() throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        var results: [ScreenRegion?] = []
        let controller = ScreenOverlay()
        controller.onSelection = { [weak controller] view in
            results.append(view.screenRegion)
            controller?.close()
        }
        controller.onCancel = { results.append(nil) }
        windows = [
            WindowDetector.WindowInfo(
                layer: 0, alpha: 1, bounds: screen.frame, ownerPID: ProcessInfo.processInfo.processIdentifier),
            .init(layer: 0, alpha: 1, bounds: screen.frame),
        ]
        let view = OverlayView(screen: screen, owner: controller)
        controller.trackLiveWindows(in: [view]) { self.windows }
        let point = CGPoint(x: 70, y: 60)
        view.mouseMoved(with: mouseEvent(.mouseMoved, point))
        XCTAssertEqual(view.hoveredWindow, view.bounds)
        windows.removeLast()
        click(view, at: point)
        XCTAssertNil(view.hoveredWindow)
        XCTAssertNil(view.region)
        XCTAssertTrue(results.isEmpty)
        let frame = CGRect(x: screen.frame.minX + 20, y: screen.frame.minY + 30, width: 300, height: 200)
        windows.append(.init(layer: 0, alpha: 1, bounds: frame))
        click(view, at: point)
        XCTAssertEqual(results.count, 1)
        let result = try XCTUnwrap(results.first ?? nil)
        XCTAssertEqual(result.frame, frame)
    }

    func testCancellationFinishesOnceWithoutARegion() {
        var results: [ScreenRegion?] = []
        let controller = ScreenOverlay()
        controller.onCancel = { results.append(nil) }
        controller.cancel()
        controller.cancel()
        XCTAssertEqual(results.count, 1)
        XCTAssertTrue(results.allSatisfy { $0 == nil })
    }
}
