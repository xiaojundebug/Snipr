import AppKit
import SniprCore
import XCTest
@testable import SniprKit

@MainActor
final class CanvasDragTests: XCTestCase {
    func testAnnotationsCanBeDrawnPastTheImageEdge() {
        let canvas = CanvasHarness(.editor, size: CGSize(width: 200, height: 150))
        canvas.use(.arrow)
        let end = CGPoint(x: 260, y: 180)
        canvas.drag(from: CGPoint(x: 100, y: 75), to: end)
        guard case let .arrow(arrow)? = canvas.annotations.first?.kind else { return XCTFail("no arrow drawn") }
        XCTAssertEqual(arrow.to, end)
    }
}

@MainActor
final class ToolbarVisibilityTests: XCTestCase {
    func testToolbarStaysVisibleWhileDrawing() {
        let harness = CanvasHarness()
        let canvas = harness.surface
        // Select a region: the toolbar appears after mouse up.
        canvas.mouseDown(with: mouseEvent(.leftMouseDown, CGPoint(x: 100, y: 200)))
        canvas.mouseDragged(with: mouseEvent(.leftMouseDragged, CGPoint(x: 600, y: 500)))
        XCTAssertFalse(harness.isToolbarShown)  // hidden while the selection changes
        canvas.mouseUp(with: mouseEvent(.leftMouseUp, CGPoint(x: 600, y: 500)))
        XCTAssertTrue(harness.isToolbarShown)

        // Drawing an annotation keeps it visible throughout.
        harness.use(.rect)
        let target = harness.pointerTarget(at: CGPoint(x: 200, y: 300))
        target.mouseDown(with: mouseEvent(.leftMouseDown, CGPoint(x: 200, y: 300)))
        XCTAssertTrue(harness.isToolbarShown)
        target.mouseDragged(with: mouseEvent(.leftMouseDragged, CGPoint(x: 300, y: 400)))
        XCTAssertTrue(harness.isToolbarShown)
        target.mouseUp(with: mouseEvent(.leftMouseUp, CGPoint(x: 300, y: 400)))
        XCTAssertTrue(harness.isToolbarShown)
        XCTAssertEqual(harness.annotations.count, 1)
    }
}

@MainActor
final class MultiScreenMagnifierTests: XCTestCase {
    private let host = CanvasHarness.Host()

    // A windowless canvas follows synthetic events rather than the real pointer.
    private func screen() -> OverlayView {
        _ = NSApplication.shared
        let size = CGSize(width: 400, height: 300)
        let ctx = CGContext(
            data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return OverlayView(
            screen: NSScreen.main!, owner: host.overlay, source: SourceImage(image: ctx.makeImage()!, pointSize: size))
    }

    private func enterExit(_ type: NSEvent.EventType, at point: CGPoint = .zero) -> NSEvent {
        NSEvent.enterExitEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
    }

    func testOnlyTheScreenUnderTheCursorShowsTheMagnifier() {
        let screenA = screen(), screenB = screen()
        // Cursor on screen A.
        screenA.mouseEntered(with: enterExit(.mouseEntered))
        screenA.mouseMoved(with: mouseEvent(.mouseMoved, CGPoint(x: 200, y: 150)))
        XCTAssertTrue(screenA.isShowingMagnifier)
        XCTAssertFalse(screenB.isShowingMagnifier)

        // Cursor moves to screen B: A must drop its magnifier even though it remembers the old point.
        screenA.mouseExited(with: enterExit(.mouseExited))
        screenB.mouseEntered(with: enterExit(.mouseEntered))
        screenB.mouseMoved(with: mouseEvent(.mouseMoved, CGPoint(x: 50, y: 50)))
        XCTAssertFalse(screenA.isShowingMagnifier)
        XCTAssertTrue(screenB.isShowingMagnifier)
    }

    func testTheScreenTheMouseCrossesToTellsTheHostAndALateEnterOnTheOtherShowsNothing() {
        let screenA = screen(), screenB = screen()
        screenA.mouseEntered(with: enterExit(.mouseEntered))
        screenA.mouseMoved(with: mouseEvent(.mouseMoved, CGPoint(x: 200, y: 150)))

        // B reports the crossing even when A never received a mouse-exited event.
        screenB.mouseMoved(with: mouseEvent(.mouseMoved, CGPoint(x: 50, y: 50)))
        XCTAssertTrue(host.overlay.hoveredView === screenB)
        XCTAssertFalse(screenA.isShowingMagnifier)
        XCTAssertTrue(screenB.isShowingMagnifier)

        // A late "entered" on A, with the cursor already past it, doesn't bring A's magnifier back.
        screenA.mouseEntered(with: enterExit(.mouseEntered, at: CGPoint(x: -40, y: 150)))
        XCTAssertFalse(screenA.isShowingMagnifier)
        XCTAssertTrue(host.overlay.hoveredView === screenB)
    }
}

@MainActor
final class SelectionHandoffTests: XCTestCase {
    private let region = CGRect(x: 100, y: 100, width: 400, height: 300)

    func testSmallSelectionsExportAtLeastOnePointPerAxis() throws {
        for width in [2, 3, 201] {
            let c = CanvasHarness()
            let start = CGPoint(x: 40.125, y: 50.125)
            c.drag(from: start, to: CGPoint(x: 40.25 + CGFloat(width - 1) / 2, y: start.y))
            XCTAssertTrue(c.isToolbarShown)
            let image = try XCTUnwrap(c.canvas?.finishedCapture()?.image.cgImage)
            XCTAssertEqual(image.width, width)
            XCTAssertEqual(image.height, 2)
        }
    }

    func testResizingToTwoPixelsKeepsTheTinyCropInBothModes() throws {
        for mode in [CanvasHarness.Mode.capture, .editor] {
            let app = CanvasHarness(mode)
            if mode == .capture { app.selectRegion(app.surface.bounds) }
            app.drag(from: CGPoint(x: 799, y: 599), to: CGPoint(x: 0.25, y: 0.25))
            let image = try XCTUnwrap(app.canvas?.finishedCapture()?.image.cgImage)
            XCTAssertEqual(image.width, 2)
            XCTAssertEqual(image.height, 2)
            XCTAssertEqual(app.host.cancelCount, 0)
        }
    }

    func testLiveSelectionCanHostVectorMarksWithoutASnapshot() throws {
        let app = CanvasHarness(.live)
        app.selectRegion(region)
        let canvas = try XCTUnwrap(app.canvas)
        XCTAssertFalse(app.isToolbarShown)
        app.press(KeyCode.m)
        XCTAssertNil(app.toolbar.tool)
        app.press(KeyCode.a)
        app.drag(from: CGPoint(x: 140, y: 140), to: CGPoint(x: 300, y: 250))
        XCTAssertEqual(app.annotations.map(\.tool), [.arrow])
        XCTAssertEqual(app.captureRegion, region)
        XCTAssertNil(canvas.finishedCapture())
        app.undo()
        XCTAssertTrue(app.annotations.isEmpty)
    }

    func testResizingChangesTheExportAndRestoresKeyboardFocus() throws {
        let app = CanvasHarness()
        app.selectRegion(region)
        let canvas = try XCTUnwrap(app.canvas)
        let handle = CGPoint(x: region.maxX + 1, y: region.midY)
        app.drag(from: handle, to: CGPoint(x: 550, y: region.midY))
        XCTAssertEqual(canvas.finishedCapture()?.image.cgImage.width, 901)
        XCTAssertTrue(canvas.window?.firstResponder === canvas)
        let newHandle = CGPoint(x: 551.5, y: region.midY)
        app.press(KeyCode.r)
        app.drag(from: newHandle, to: CGPoint(x: 600, y: 300))
        XCTAssertEqual(app.annotations.map(\.tool), [.rect])
        XCTAssertEqual(app.captureRegion?.width, 450.5)
        app.press(KeyCode.v)
        app.drag(from: newHandle, to: CGPoint(x: 499.75, y: region.midY))
        XCTAssertEqual(app.captureRegion, region)
    }

    func testHostCanTakeOverRightAfterSelecting() {
        let canvas = CanvasHarness()
        canvas.host.takesOverSelection = true
        canvas.selectRegion(region)
        XCTAssertEqual(canvas.host.selectionCount, 1)
        XCTAssertFalse(canvas.isToolbarShown)
    }
}

@MainActor
final class ToolPreferencesTests: XCTestCase {
    private let palette = ToolPreferences.palette

    func testEachToolKeepsItsOwnSettingsAcrossLaunches() {
        let store = MemoryStore()
        let preferences = ToolPreferences(store: store)
        let thin = Annotation.Stroke(color: palette[3], width: ToolPreferences.strokeWidths[0])
        let text = Annotation.TextStyle(color: palette[1], fontSize: 19)  // any size, not just a preset
        var pen = preferences.pen
        pen.isHighlighter = true
        pen.current.width = ToolPreferences.highlighterWidths[0]
        let mosaic = MosaicStyle(
            effect: .blur, mode: .rect, brushWidth: 36, blockSize: ToolPreferences.mosaicBlockSizes[2],
            blurRadius: ToolPreferences.mosaicBlurRadii[0])
        let arrow = ArrowStyle(stroke: thin, startHead: .triangle)
        preferences.setStyle(.arrow(arrow), for: .arrow)
        preferences.setStyle(.text(text), for: .text)
        preferences.setStyle(.pen(pen), for: .pen)
        preferences.setStyle(.mosaic(mosaic), for: .mosaic)

        let reloaded = ToolPreferences(store: store)
        XCTAssertEqual(reloaded.arrow, arrow)
        XCTAssertEqual(
            reloaded.stroke(for: .rect), Annotation.Stroke(color: palette[0], width: ToolPreferences.strokeWidths[1]))
        XCTAssertEqual(reloaded.text, text)
        XCTAssertEqual(reloaded.pen, pen)
        XCTAssertEqual(reloaded.mosaic, mosaic)
    }
}

@MainActor
final class ToolStyleTests: XCTestCase {
    private let palette = ToolPreferences.palette
    private let mosaicStyle = MosaicStyle(effect: .pixelate, mode: .brush, brushWidth: 22, blockSize: 6, blurRadius: 12)

    func testAnAnnotationsLookBecomesItsToolsSettings() {
        let stroke = Annotation.Stroke(color: palette[3], width: 6)
        let arrow = Annotation(.arrow(Annotation.Arrow(from: .zero, to: CGPoint(x: 9, y: 9), stroke: stroke)))
        let previous = ArrowStyle(stroke: Annotation.Stroke(color: palette[0], width: 2), startHead: .triangle)
        XCTAssertEqual(arrow.toolStyle(basedOn: .arrow(previous)), .arrow(ArrowStyle(stroke: stroke)))

        // A mosaic area has no brush width: that stays as it was, and so does the other effect's strength.
        let area = Annotation(.mosaic(Annotation.Mosaic(.rect(.zero), effect: .blur(radius: 20))))
        XCTAssertEqual(
            area.toolStyle(basedOn: .mosaic(mosaicStyle)),
            .mosaic(MosaicStyle(effect: .blur, mode: .rect, brushWidth: 22, blockSize: 6, blurRadius: 20)))
    }

    func testRestylingChangesOnlyWhatTheAnnotationHas() {
        let frame = CGRect(x: 0, y: 0, width: 5, height: 5)
        let rect = Annotation(
            .rect(Annotation.Rect(box: OrientedBox(frame), stroke: Annotation.Stroke(color: palette[0], width: 2))))
        let stroke = Annotation.Stroke(color: palette[2], width: 6)
        XCTAssertEqual(
            rect.restyled(.stroke(stroke)).kind, .rect(Annotation.Rect(box: OrientedBox(frame), stroke: stroke)))
        XCTAssertEqual(rect.restyled(.text(Annotation.TextStyle(color: palette[1], fontSize: 30))), rect)

        let area = Annotation(.mosaic(Annotation.Mosaic(.rect(frame), effect: .pixelate(block: 2))))
        let restyled = area.restyled(
            .mosaic(MosaicStyle(effect: .blur, mode: .brush, brushWidth: 36, blockSize: 10, blurRadius: 6)))
        // The effect changes; the mode never turns an area into a brush stroke.
        XCTAssertEqual(restyled.kind, .mosaic(Annotation.Mosaic(.rect(frame), effect: .blur(radius: 6))))
    }
}
