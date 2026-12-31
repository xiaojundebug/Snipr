import AppKit
import SniprCore
import XCTest
@testable import SniprKit

@MainActor
final class WindowSnapshotTests: XCTestCase {
    private let frame = CGRect(x: 100, y: 100, width: 400, height: 300)

    func testOnlyPartiallyCoveredWindowsNeedBackups() {
        let halves = frame.divided(atDistance: 200, from: .minXEdge)
        XCTAssertFalse(WindowSnapshot.partiallyCovered(frame, by: []))
        XCTAssertFalse(WindowSnapshot.partiallyCovered(frame, by: [frame.offsetBy(dx: 400, dy: 0)]))
        XCTAssertTrue(WindowSnapshot.partiallyCovered(frame, by: [halves.slice]))
        XCTAssertFalse(WindowSnapshot.partiallyCovered(frame, by: [halves.slice, halves.remainder]))
    }

    private func screenshot() throws -> CanvasHarness {
        let app = CanvasHarness(windowRects: [frame])
        let bitmap = try XCTUnwrap(
            CGContext(
                data: nil, width: 800, height: 600, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        bitmap.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        bitmap.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
        app.overlay?.backups = [WindowSnapshot(frame: frame, image: try XCTUnwrap(bitmap.makeImage()))]
        return app
    }

    func testClickDefaultsToDesktopAndTogglesExportWithoutChangingAnnotations() throws {
        let app = try screenshot()
        app.click(CGPoint(x: 200, y: 200))
        let canvas = try XCTUnwrap(app.canvas)
        let buttons = canvas.subviews.compactMap { $0 as? RoundButton }.sorted { $0.frame.minX < $1.frame.minX }
        XCTAssertEqual(buttons.count, 2)
        let toggle = try XCTUnwrap(buttons.first)
        XCTAssertFalse(toggle.isHidden)
        XCTAssertTrue(toggle.button.image === Icon.image(.hideOverlap, size: 16))
        XCTAssertLessThan(toggle.frame.maxX, try XCTUnwrap(buttons.last).frame.minX)
        func red() throws -> UInt8? {
            let image = try XCTUnwrap(canvas.finishedCapture()?.source.cgImage)
            return PixelColor(in: image, x: 10, y: 10)?.red
        }
        let original = try red()
        XCTAssertNotEqual(original, 255)
        app.use(.line)
        app.drag(from: CGPoint(x: 150, y: 180), to: CGPoint(x: 320, y: 270))
        let annotations = app.annotations
        XCTAssertEqual(annotations.count, 1)
        toggle.button.handler?()
        XCTAssertTrue(toggle.button.image === Icon.image(.showOverlap, size: 16))
        XCTAssertFalse(toggle.button.isSelected)
        XCTAssertEqual(try red(), 255)
        XCTAssertEqual(app.annotations, annotations)
        toggle.button.handler?()
        XCTAssertTrue(toggle.button.image === Icon.image(.hideOverlap, size: 16))
        XCTAssertEqual(try red(), original)
        XCTAssertEqual(app.annotations, annotations)
        XCTAssertEqual(app.captureRegion, frame)
    }

    func testActualRegionChangesDiscardWindowSnapshotUntilReselected() throws {
        let center = CGPoint(x: 300, y: 250)
        let adjustments: [(CanvasHarness) -> Void] = [
            { $0.drag(through: [center, CGPoint(x: 300.5, y: 250), center]) },
            { $0.drag(from: CGPoint(x: 100, y: 250), to: CGPoint(x: 120, y: 250)) },
            { $0.press(KeyCode.rightArrow) },
        ]
        for adjust in adjustments {
            let app = try screenshot()
            app.click(center)
            let canvas = try XCTUnwrap(app.canvas)
            func buttons() -> [RoundButton] {
                canvas.subviews.compactMap { $0 as? RoundButton }.sorted { $0.frame.minX < $1.frame.minX }
            }
            func red() throws -> UInt8? {
                let image = try XCTUnwrap(canvas.finishedCapture()?.source.cgImage)
                return PixelColor(in: image, x: 10, y: 10)?.red
            }
            let original = try red()
            let toggle = try XCTUnwrap(buttons().first)
            toggle.button.handler?()
            app.click(center)
            app.click(CGPoint(x: 100, y: 250))
            XCTAssertEqual(buttons().count, 2)
            XCTAssertEqual(try red(), 255)

            adjust(app)
            XCTAssertEqual(buttons().count, 1)
            XCTAssertEqual(try red(), original)

            app.selectRegion(CGRect(x: 560, y: 100, width: 150, height: 200))
            app.click(center)
            XCTAssertEqual(app.captureRegion, frame)
            XCTAssertEqual(buttons().count, 2)
            XCTAssertTrue(buttons().first?.button.image === Icon.image(.hideOverlap, size: 16))
            XCTAssertEqual(try red(), original)
        }
    }

    func testMatchingDragDoesNotEnableWindowButton() throws {
        let app = try screenshot()
        app.drag(from: CGPoint(x: frame.minX, y: frame.minY + 0.5), to: CGPoint(x: frame.maxX - 0.5, y: frame.maxY))
        XCTAssertEqual(app.captureRegion, frame)
        XCTAssertEqual(app.canvas?.subviews.compactMap { $0 as? RoundButton }.count, 1)
    }
}
