import AppKit
import SniprCore
import XCTest
@testable import SniprKit

@MainActor
final class PinWindowTests: XCTestCase {
    private func makePin(_ frame: NSRect) -> PinWindow {
        _ = NSApplication.shared
        let ctx = CGContext(
            data: nil, width: Int(frame.width), height: Int(frame.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let image = CapturedImage(cgImage: ctx.makeImage()!, scale: 1)
        return PinWindow(
            capture: FinishedCapture(image), frame: frame, manager: makeManager())
    }

    private func makeManager() -> PinManager {
        PinManager(preferences: Preferences(store: MemoryStore()))
    }

    private var screen: NSRect { NSScreen.screens[0].frame }
    private var desktop: NSRect { NSScreen.screens.reduce(.null) { $0.union($1.frame) } }

    func testPinCloseButtonLeavesItsTransparentCornersForDragging() throws {
        let pin = makePin(NSRect(x: 100, y: 100, width: 200, height: 100))
        let view = try XCTUnwrap(pin.contentView)
        let event = try XCTUnwrap(
            NSEvent.enterExitEvent(
                with: .mouseEntered, location: CGPoint(x: 180, y: 80), modifierFlags: [], timestamp: 0,
                windowNumber: pin.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        view.mouseEntered(with: event)
        let button = try XCTUnwrap(view.hitTest(event.locationInWindow)?.superview as? RoundButton)
        XCTAssertTrue(view.hitTest(button.frame.origin.offsetBy(dx: 2, dy: 2)) === view)
        view.mouseExited(with: event)
        XCTAssertTrue(button.isHidden)
    }

    func testOffscreenPinReturnsToThePrimaryDisplayWithoutChangingZoom() {
        let visible = NSScreen.screens[0].visibleFrame
        let image = makePin(NSRect(x: 0, y: 0, width: 200, height: 100)).image
        let offscreen = NSRect(x: desktop.maxX + 100, y: 40, width: 400, height: 200)
        let pin = PinWindow(capture: FinishedCapture(image), frame: offscreen, manager: makeManager())
        XCTAssertEqual(pin.imageFrame.midX, visible.midX, accuracy: 0.5)
        XCTAssertEqual(pin.imageFrame.midY, visible.midY, accuracy: 0.5)
        XCTAssertEqual(pin.zoom, 2)
    }

    func testZoomingWithKeysKeepsThePinsMiddle() {
        let pin = makePin(NSRect(x: screen.midX - 100, y: screen.midY - 50, width: 200, height: 100))
        let center = NSPoint(x: pin.frame.midX, y: pin.frame.midY)
        for zoom: CGFloat in [3, 1] {
            pin.setZoom(zoom)
            XCTAssertEqual(pin.frame.midX, center.x, accuracy: 1)
            XCTAssertEqual(pin.frame.midY, center.y, accuracy: 1)
        }
    }

    func testZoomedPastTheScreenItShrinksTowardWhatIsVisible() {
        let pin = makePin(NSRect(x: screen.maxX - 300, y: screen.maxY - 150, width: 200, height: 100))
        pin.setZoom(4, anchor: NSPoint(x: pin.frame.minX, y: pin.frame.minY))  // grows up and right, past the screen
        pin.setZoom(1)
        XCTAssertTrue(screen.intersects(pin.frame))
    }

    func testALongCaptureStartsAtTheZoomThatFitsAndActualSizeIsItsRealSize() {
        let image = makePin(NSRect(x: 0, y: 0, width: 400, height: 4000)).image
        let pin = PinWindow(
            capture: FinishedCapture(image), frame: NSRect(x: 0, y: 0, width: 100, height: 1000),
            manager: makeManager())
        XCTAssertEqual(pin.zoom, 0.25)
        pin.setZoom(1)
        XCTAssertEqual(pin.imageFrame.size, NSSize(width: 400, height: 4000))
    }

    func testLargePinZoomsAroundThePointerWithinTheDesktopSizeLimit() {
        let pin = makePin(screen)
        let anchor = NSPoint(x: screen.midX, y: screen.midY)
        pin.setZoom(8, anchor: anchor)
        XCTAssertEqual(pin.zoom, 4)
        XCTAssertEqual(pin.imageFrame.width, screen.width * 4, accuracy: 1)
        XCTAssertTrue(pin.frame.contains(screen))
        let limit = desktop.insetBy(dx: -64, dy: -64)
        XCTAssertLessThanOrEqual(pin.frame.width, limit.width)
        XCTAssertLessThanOrEqual(pin.frame.height, limit.height)
        pin.setZoom(1, anchor: anchor)
        XCTAssertEqual(pin.frame, screen)
    }

    func testZoomingOutStopsAtTheMinimumOrTheOriginalSizeIfSmaller() {
        let large = makePin(NSRect(x: 0, y: 0, width: 400, height: 200))
        large.setZoom(0.01)
        XCTAssertEqual(large.frame.size, NSSize(width: PinWindow.minimumSide, height: PinWindow.minimumSide / 2))

        let small = makePin(NSRect(x: 0, y: 0, width: 60, height: 40))
        small.setZoom(0.5)
        XCTAssertEqual(small.zoom, 1)
        XCTAssertEqual(small.frame.size, NSSize(width: 60, height: 40))
    }

    func testThePinCanBePlacedPastTheTopOfTheScreen() {
        let pin = makePin(NSRect(x: 0, y: 0, width: 200, height: screen.height * 2))
        let above = NSRect(x: screen.minX + 50, y: screen.minY + 200, width: 200, height: screen.height * 2)
        XCTAssertEqual(pin.constrainFrameRect(above, to: NSScreen.screens[0]), above)  // what dragging applies
    }
}
