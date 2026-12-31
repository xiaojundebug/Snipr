import AppKit
import SniprCore
import XCTest
@testable import SniprKit

/// End-to-end canvas behavior, described the way the README describes it to users.
@MainActor
final class CaptureRegionBehaviorTests: XCTestCase {
    func testCaptureEditButtonOpensTheAnnotatedCrop() throws {
        let app = CanvasHarness()
        let region = CGRect(x: 100, y: 150, width: 400, height: 200)
        app.selectRegion(region)
        app.use(.rect)
        app.drag(from: CGPoint(x: 150, y: 200), to: CGPoint(x: 250, y: 300))
        let button = try XCTUnwrap(app.surface.hitTest(CGPoint(x: 486, y: 372)) as? NSButton)
        let origin = button.convert(button.bounds, to: app.surface).origin
        XCTAssertFalse(app.surface.hitTest(origin.offsetBy(dx: 3, dy: 3)) === button)
        XCTAssertTrue(app.surface.hitTest(origin.offsetBy(dx: 5, dy: 5)) === button)
        button.performClick(nil)
        XCTAssertEqual(app.host.finished, [.edit])
        let capture = try XCTUnwrap(app.canvas?.finishedCapture())
        XCTAssertEqual(capture.source.pointSize, region.size)
        XCTAssertEqual(capture.annotations.first?.resizeBox?.boundingBox, CGRect(x: 50, y: 50, width: 100, height: 100))
        XCTAssertFalse(CanvasHarness(.editor).canvas!.subviews.contains { $0 is RoundButton })
    }

    func testCaptureEditButtonAvoidsTheLabelAndToolbarAtScreenEdges() throws {
        for region in [
            CGRect(x: 0, y: 0, width: 800, height: 600),
            CGRect(x: 0, y: 598, width: 2, height: 2),
            CGRect(x: 798, y: 0, width: 2, height: 2),
            CGRect(x: 798, y: 598, width: 2, height: 2),
            CGRect(x: 0, y: 0, width: 2, height: 2),
        ] {
            let app = CanvasHarness()
            app.selectRegion(region)
            let button = try XCTUnwrap(app.canvas?.subviews.compactMap { $0 as? RoundButton }.first)
            let label = RegionChrome.sizeLabel(for: region, scale: 2, bounds: app.surface.bounds)
            XCTAssertFalse(button.frame.intersects(label.frame))
            XCTAssertFalse(button.frame.intersects(try XCTUnwrap(app.toolbarFrame)))
            let center = CGPoint(x: button.frame.midX, y: button.frame.midY)
            XCTAssertTrue(app.surface.hitTest(center)?.superview === button, String(describing: region))
        }
    }

    func testEditorOpensAtTopAndCanFitANarrowImageBeyondFourTimes() throws {
        let app = CanvasHarness(.editor, size: CGSize(width: 80, height: 2000))
        let canvas = try XCTUnwrap(app.canvas)
        let scroll = app.embedInScrollView()
        scroll.frame.size = CGSize(width: 650, height: 400)
        scroll.scrollerStyle = .legacy
        scroll.showImageAtTop()
        XCTAssertEqual(scroll.contentView.bounds.midX, canvas.frame.midX, accuracy: 0.5)
        XCTAssertEqual(scroll.magnification, 1)
        XCTAssertEqual(canvas.visibleRect.maxY, canvas.bounds.maxY, accuracy: 0.5)
        XCTAssertEqual(canvas.bounds.maxY, 2012, accuracy: 0.5)
        scroll.fitWidth()
        scroll.layoutSubtreeIfNeeded()
        XCTAssertFalse(scroll.horizontalScroller?.isHidden == false)
        XCTAssertEqual(scroll.contentView.frame.height, scroll.frame.height, accuracy: 0.5)
        XCTAssertGreaterThan(scroll.magnification, 4)
        XCTAssertEqual(canvas.frame.width * scroll.magnification, scroll.contentView.frame.width, accuracy: 1)
        let fitted = scroll.magnification
        scroll.frame.size.width = 300
        scroll.layoutSubtreeIfNeeded()
        XCTAssertEqual(scroll.magnification, fitted, accuracy: 0.001)
        scroll.setZoom(1)
        XCTAssertEqual(scroll.maxMagnification, 4)
    }

    func testFitWidthHidesTheHorizontalTrackUntilTheImageActuallyOverflows() {
        let app = CanvasHarness(.editor, size: CGSize(width: 401, height: 1600))
        let scroll = app.embedInScrollView()
        scroll.scrollerStyle = .legacy
        for width in [480, 651, 799, 912, 1024] {
            scroll.frame.size = CGSize(width: width, height: 350)
            scroll.setZoom(3)
            scroll.layoutSubtreeIfNeeded()
            XCTAssertLessThan(scroll.contentView.frame.height, scroll.frame.height)
            scroll.fitWidth()
            scroll.layoutSubtreeIfNeeded()
            XCTAssertEqual(scroll.contentView.frame.height, scroll.frame.height, accuracy: 0.5, "Width \(width)")
        }
    }

    func testEditorOpensAWideLongImageAtTopAfterFittingWidth() throws {
        let app = CanvasHarness(.editor, size: CGSize(width: 800, height: 1500))
        let canvas = try XCTUnwrap(app.canvas)
        let scroll = app.embedInScrollView()
        scroll.frame.size = CGSize(width: 480, height: 320)
        scroll.scrollerStyle = .legacy
        scroll.showImageAtTop()
        XCTAssertEqual(scroll.contentView.frame.height, scroll.frame.height, accuracy: 0.5)
        XCTAssertLessThan(scroll.magnification, 1)
        XCTAssertEqual(canvas.visibleRect.maxY, canvas.bounds.maxY, accuracy: 1)
        XCTAssertEqual((canvas.visibleRect.maxY - 1500) * scroll.magnification, 12, accuracy: 1)
    }

    func testEditorHandlesStayReachableWhenZoomedOut() throws {
        let app = CanvasHarness(.editor)
        let canvas = try XCTUnwrap(app.canvas)
        let scroll = app.embedInScrollView()
        scroll.fitWidth()
        let fittedWidth = canvas.frame.width * scroll.magnification
        scroll.setZoom(0.5)
        scroll.fitWidth()
        XCTAssertEqual(canvas.frame.width * scroll.magnification, fittedWidth, accuracy: 1)
        scroll.setZoom(0.25)
        XCTAssertEqual(canvas.bounds.minX, -48, accuracy: 0.01)
        let start = canvas.convert(CGPoint(x: 780, y: 300), to: nil)
        let end = canvas.convert(CGPoint(x: 399, y: 300), to: nil)
        app.drag(from: start, to: end)
        XCTAssertEqual(canvas.region?.width, 399.5)
        scroll.setZoom(2)
        XCTAssertEqual(canvas.bounds.minX, -6, accuracy: 0.01)
        XCTAssertEqual(canvas.region?.width, 399.5)
    }

    func testTwoPixelWideImageCanStillBeCroppedWhenZoomedOut() throws {
        let app = CanvasHarness(.editor, size: CGSize(width: 1, height: 600))
        let canvas = try XCTUnwrap(app.canvas)
        let scroll = app.embedInScrollView()
        scroll.frame.size = CGSize(width: 400, height: 300)
        scroll.setZoom(0.1)
        let top = canvas.convert(CGPoint(x: 0.5, y: 590), to: nil)
        app.drag(from: top.offsetBy(dx: -8, dy: 0), to: canvas.convert(CGPoint(x: 0.5, y: 299.75), to: nil))
        XCTAssertEqual(canvas.region, CGRect(x: 0, y: 0, width: 1, height: 300))
        XCTAssertEqual(canvas.finishedCapture()?.image.cgImage.width, 2)
    }

    func testEditorCanExpandACropAndRecoverMarksWithoutUndoing() throws {
        let app = CanvasHarness(.editor, size: CGSize(width: 500, height: 500))
        let canvas = try XCTUnwrap(app.canvas)
        app.use(.line)
        app.drag(from: CGPoint(x: 300, y: 100), to: CGPoint(x: 350, y: 100))
        let mark = try XCTUnwrap(app.annotations.first)
        app.press(KeyCode.v)
        app.drag(from: CGPoint(x: 499, y: 499), to: CGPoint(x: 249.75, y: 249.75))
        let small = try XCTUnwrap(canvas.finishedCapture())
        XCTAssertEqual(small.image.cgImage.width, 500)
        XCTAssertEqual(small.image.cgImage.height, 500)
        app.drag(from: CGPoint(x: 251, y: 251), to: CGPoint(x: 399.75, y: 399.75))
        let large = try XCTUnwrap(canvas.finishedCapture())
        XCTAssertEqual(large.image.cgImage.width, 800)
        XCTAssertEqual(large.image.cgImage.height, 800)
        XCTAssertEqual(PixelColor(in: large.image.cgImage, x: 650, y: 600)?.red, 255)
        XCTAssertEqual(app.annotations, [mark])
        app.undo()
        XCTAssertTrue(app.annotations.isEmpty)
        XCTAssertEqual(canvas.region?.size, CGSize(width: 400, height: 400))
    }

    func testRedrawingThenMovingTheRegionPreservesMarksAndUndoInBothModes() throws {
        for mode in [CanvasHarness.Mode.capture, .editor] {
            let app = CanvasHarness(mode)
            if mode == .capture { app.selectRegion(app.surface.bounds) }
            app.drag(from: CGPoint(x: 799, y: 300), to: CGPoint(x: 399.75, y: 300))
            let start = CGPoint(x: 500.25, y: 100.25)
            let end = CGPoint(x: 699.75, y: 299.75)
            app.use(.arrow)
            app.drag(from: start, to: CGPoint(x: 200, y: 200))
            let mark = try XCTUnwrap(app.annotations.first)
            app.press(KeyCode.v)
            app.drag(from: start, to: end)
            XCTAssertEqual(app.captureRegion, CGRect(x: 500, y: 100, width: 200, height: 200))
            app.drag(from: CGPoint(x: 600, y: 200), to: CGPoint(x: 500, y: 220))
            let moved = CGRect(x: 400, y: 120, width: 200, height: 200)
            XCTAssertEqual(app.captureRegion, moved)
            XCTAssertEqual(app.annotations, [mark])
            XCTAssertEqual(app.canvas?.finishedCapture()?.annotations, [mark.translated(by: CGPoint(x: -400, y: -120))])
            app.undo()
            XCTAssertTrue(app.annotations.isEmpty)
            XCTAssertEqual(app.captureRegion, moved)
            app.redo()
            XCTAssertEqual(app.annotations, [mark])
        }
    }

    func testClickingTheShadeKeepsAnImageCropAndPicksAWindowOnScreen() {
        let window = CGRect(x: 450, y: 50, width: 200, height: 300)
        for mode in [CanvasHarness.Mode.capture, .editor] {
            let app = CanvasHarness(mode, windowRects: [window])
            if mode == .capture { app.selectRegion(app.surface.bounds) }
            app.drag(from: CGPoint(x: 799, y: 300), to: CGPoint(x: 399.75, y: 300))
            let previous = app.captureRegion
            app.click(CGPoint(x: 500, y: 100))
            XCTAssertEqual(app.captureRegion, mode == .capture ? window : previous)
        }
    }

    func testLineRemainsPickableAboveANewerSpotlight() {
        let app = CanvasHarness(.editor)
        app.use(.line)
        app.drag(from: CGPoint(x: 100, y: 200), to: CGPoint(x: 300, y: 200))
        app.use(.spotlight)
        app.drag(from: CGPoint(x: 80, y: 100), to: CGPoint(x: 320, y: 300))
        app.press(KeyCode.v)
        app.click(CGPoint(x: 140, y: 160))
        XCTAssertEqual(app.toolbar.tool, .spotlight)
        app.click(CGPoint(x: 200, y: 200))
        app.press(KeyCode.delete)
        XCTAssertEqual(app.annotations.map(\.tool), [.spotlight])
    }

    func testSelectedSpotlightYieldsToMarksButKeepsItsHandlesAndEmptySpace() throws {
        let app = CanvasHarness()
        app.selectRegion(app.surface.bounds)
        app.use(.line)
        app.drag(from: CGPoint(x: 100, y: 200), to: CGPoint(x: 350, y: 200))
        app.use(.spotlight)
        app.drag(from: CGPoint(x: 80, y: 100), to: CGPoint(x: 320, y: 300))
        app.press(KeyCode.v)
        app.click(CGPoint(x: 140, y: 160))
        let line = try XCTUnwrap(app.annotations.first)
        app.drag(from: CGPoint(x: 320, y: 200), to: CGPoint(x: 300, y: 200))
        XCTAssertEqual(app.annotations.last?.resizeBox?.boundingBox.width, 220)
        app.drag(from: CGPoint(x: 140, y: 160), to: CGPoint(x: 160, y: 160))
        let spot = try XCTUnwrap(app.annotations.last)
        XCTAssertEqual(spot.resizeBox?.boundingBox.minX, 100)
        app.drag(from: CGPoint(x: 200, y: 200), to: CGPoint(x: 200, y: 230))
        XCTAssertEqual(app.annotations, [line.translated(by: CGPoint(x: 0, y: 30)), spot])
    }

    func testSpotlightsAllowDrawingInsideAndMovingInSelectionMode() {
        let app = CanvasHarness()
        app.selectRegion(app.surface.bounds)
        app.press(KeyCode.s)
        XCTAssertEqual(app.toolbar.tool, .spotlight)
        app.drag(from: CGPoint(x: 100, y: 120), to: CGPoint(x: 300, y: 320))
        app.pickOption(1)
        app.drag(from: CGPoint(x: 500, y: 320), to: CGPoint(x: 240, y: 120))
        XCTAssertEqual(app.annotations.count, 2)
        guard case let .spotlight(second)? = app.annotations.last?.kind else { return XCTFail() }
        XCTAssertEqual(second.shape, .ellipse)
        app.use(.arrow)
        app.drag(from: CGPoint(x: 150, y: 160), to: CGPoint(x: 220, y: 230))
        XCTAssertEqual(app.annotations.last?.tool, .arrow)
        let before = app.annotations
        app.press(KeyCode.v)
        app.drag(from: CGPoint(x: 180, y: 280), to: CGPoint(x: 200, y: 280))
        XCTAssertEqual(app.annotations.first, before.first?.translated(by: CGPoint(x: 20, y: 0)))
        app.undo()
        XCTAssertEqual(app.annotations, before)
        app.redo()
        app.press(KeyCode.delete)
        XCTAssertEqual(app.annotations.map(\.tool), [.spotlight, .arrow])
    }

    func testClickSelectsTheWindowUnderTheCursorOtherwiseTheWholeScreen() {
        let window = CGRect(x: 100, y: 100, width: 300, height: 200)
        let canvas = CanvasHarness(windowRects: [window])
        canvas.move(to: CGPoint(x: 150, y: 150))
        canvas.click(CGPoint(x: 150, y: 150))
        XCTAssertEqual(canvas.captureRegion, window)

        let empty = CanvasHarness(windowRects: [window])
        empty.move(to: CGPoint(x: 600, y: 500))
        empty.click(CGPoint(x: 600, y: 500))
        XCTAssertEqual(empty.captureRegion, CGRect(x: 0, y: 0, width: 800, height: 600))
    }

    func testMovableRegionShowsOpenHandBeforeMouseDown() {
        let canvas = CanvasHarness()
        canvas.selectRegion(CGRect(x: 100, y: 100, width: 400, height: 300))
        let center = CGPoint(x: 300, y: 250)
        canvas.move(to: center)
        XCTAssertEqual(NSCursor.current, .openHand)
        canvas.drag(from: center, to: CGPoint(x: 350, y: 270))
        XCTAssertEqual(NSCursor.current, .openHand)
        canvas.move(to: CGPoint(x: 600, y: 500))
        XCTAssertEqual(NSCursor.current, .crosshair)
        canvas.use(.rect)
        canvas.move(to: center)
        XCTAssertEqual(NSCursor.current, .crosshair)
        canvas.use(nil)
        canvas.move(to: center)
        XCTAssertEqual(NSCursor.current, .openHand)
    }

    func testMovingRegionKeepsAnnotationsAnchoredToTheSnapshot() throws {
        let canvas = CanvasHarness()
        canvas.selectRegion(CGRect(x: 100, y: 100, width: 400, height: 300))
        XCTAssertTrue(canvas.isToolbarShown)
        XCTAssertEqual(canvas.host.selectionCount, 1)
        canvas.drag(from: CGPoint(x: 300, y: 250), to: CGPoint(x: 350, y: 270))
        XCTAssertEqual(canvas.host.selectionCount, 1, "Moving a region is not a new selection")
        XCTAssertEqual(canvas.captureRegion, CGRect(x: 150, y: 120, width: 400, height: 300))

        canvas.use(.rect)
        canvas.drag(from: CGPoint(x: 200, y: 200), to: CGPoint(x: 260, y: 260))
        let mark = try XCTUnwrap(canvas.annotations.first)
        canvas.press(KeyCode.v)
        canvas.drag(from: CGPoint(x: 450, y: 350), to: CGPoint(x: 500, y: 380))
        XCTAssertEqual(canvas.captureRegion, CGRect(x: 200, y: 150, width: 400, height: 300))
        XCTAssertEqual(canvas.annotations, [mark])
        XCTAssertEqual(canvas.canvas?.finishedCapture()?.annotations, [mark.translated(by: CGPoint(x: -200, y: -150))])
        canvas.undo()
        XCTAssertTrue(canvas.annotations.isEmpty)
        canvas.redo()
        XCTAssertEqual(canvas.annotations, [mark])
    }

    func testDrawingCanStartOutsideTheRegionWithoutPickingHiddenMarks() {
        let app = CanvasHarness()
        let region = CGRect(x: 100, y: 100, width: 400, height: 300)
        app.selectRegion(region)
        let start = CGPoint(x: 40, y: 200)
        app.use(.line)
        app.drag(from: start, to: CGPoint(x: 80, y: 200))
        let outside = app.annotations
        XCTAssertEqual(outside.map(\.tool), [.line])
        app.use(.arrow)
        app.drag(from: start, to: CGPoint(x: 200, y: 200))
        XCTAssertEqual(app.annotations.map(\.tool), [.line, .arrow])
        XCTAssertEqual(app.captureRegion, region)
        app.undo()
        XCTAssertEqual(app.annotations, outside)
    }

    func testTextAndNumberingRequirePlacementInsideTheRegion() {
        let app = CanvasHarness()
        app.selectRegion(CGRect(x: 100, y: 100, width: 400, height: 300))
        for tool in [Tool.text, .numbering] {
            app.use(tool)
            app.click(CGPoint(x: 40, y: 200))
            XCTAssertNil(app.textField)
            XCTAssertTrue(app.annotations.isEmpty)
        }
    }

    func testResizingPastAMarkPreservesItAndRedrawingCanRevealItAgain() throws {
        let app = CanvasHarness()
        let region = CGRect(x: 100, y: 100, width: 400, height: 300)
        app.selectRegion(region)
        app.use(.rect)
        app.drag(from: CGPoint(x: 350, y: 200), to: CGPoint(x: 499, y: 300))
        let mark = try XCTUnwrap(app.annotations.first)
        app.press(KeyCode.v)
        // The resize handle overlaps the rectangle's right edge.
        app.drag(from: CGPoint(x: 499, y: 250), to: CGPoint(x: 299.75, y: 250))
        XCTAssertEqual(app.canvas?.finishedCapture()?.image.cgImage.width, 400)
        app.selectRegion(CGRect(x: 600, y: 450, width: 100, height: 50))
        XCTAssertEqual(app.captureRegion, CGRect(x: 600, y: 450, width: 100, height: 50))
        app.selectRegion(region)
        XCTAssertEqual(app.captureRegion, region)
        XCTAssertEqual(app.annotations, [mark])
        app.drag(from: CGPoint(x: 350, y: 250), to: CGPoint(x: 320, y: 250))
        XCTAssertEqual(app.captureRegion, region)
        XCTAssertEqual(app.annotations, [mark.translated(by: CGPoint(x: -30, y: 0))])
    }

    func testDiscardedOverlayIgnoresLateInputAndRedraws() {
        let overlay = autoreleasepool { CanvasHarness().overlay! }
        XCTAssertFalse(overlay.acceptsCaptureInput)
        overlay.needsDisplay = true
        overlay.displayIfNeeded()
    }

    func testAnotherDisplayCanTakeOverAnUnmarkedRegionEvenWithAToolSelected() {
        let first = CanvasHarness(), second = CanvasHarness(host: first.host)
        first.click(CGPoint(x: 100, y: 100))
        first.use(.arrow)
        let region = CGRect(x: 50, y: 50, width: 200, height: 150)
        second.selectRegion(region)
        XCTAssertNil(first.captureRegion)
        XCTAssertEqual(second.captureRegion, region)
    }

    func testAnotherDisplayCannotDiscardAnnotationsAndUndoUnlocksIt() {
        let first = CanvasHarness(), second = CanvasHarness(host: first.host)
        let region = CGRect(x: 100, y: 100, width: 400, height: 300)
        first.selectRegion(region)
        first.use(.rect)
        first.drag(from: CGPoint(x: 140, y: 140), to: CGPoint(x: 220, y: 220))
        first.use(nil)
        let marks = first.annotations
        XCTAssertEqual(marks.count, 1)
        second.click(CGPoint(x: 120, y: 120))
        second.selectRegion(region)
        XCTAssertNil(second.captureRegion)
        XCTAssertEqual(first.captureRegion, region)
        XCTAssertEqual(first.annotations, marks)
        first.undo()
        XCTAssertTrue(first.annotations.isEmpty)
        second.selectRegion(region)
        XCTAssertEqual(second.captureRegion, region)
        XCTAssertNil(first.captureRegion)
    }

    func testAnotherDisplayCannotInterruptUncommittedText() {
        let first = CanvasHarness(), second = CanvasHarness(host: first.host)
        first.click(CGPoint(x: 100, y: 100))
        first.use(.text)
        first.click(CGPoint(x: 200, y: 200))
        first.type("draft")
        second.click(CGPoint(x: 100, y: 100))
        XCTAssertNil(second.captureRegion)
        XCTAssertTrue(first.annotations.isEmpty)
        first.type("finished")
        first.pressReturnInField()
        guard case let .text(text)? = first.annotations.first?.kind else { return XCTFail("No text committed") }
        XCTAssertEqual(text.string, "finished")
    }

    func testArrowKeysNudgeTheRegionByOnePixelOrTenWithShift() {
        for mode in [CanvasHarness.Mode.capture, .editor] {
            let app = CanvasHarness(mode)
            if mode == .capture { app.selectRegion(app.surface.bounds) }
            app.drag(from: CGPoint(x: 1, y: 599), to: CGPoint(x: 100.25, y: 399.75))
            app.press(KeyCode.leftArrow)
            XCTAssertEqual(app.captureRegion?.origin, CGPoint(x: 99.5, y: 0))
            app.press(KeyCode.upArrow, .shift)
            XCTAssertEqual(app.captureRegion?.origin, CGPoint(x: 99.5, y: 5))
        }
    }

    func testRedrawingKeepsCaptureOnTheActiveDisplayAndHidesTheToolbarUntilRelease() throws {
        let app = CanvasHarness(), other = CanvasHarness(host: app.host)
        app.selectRegion(CGRect(x: 100, y: 100, width: 400, height: 300))
        let start = CGPoint(x: 550.25, y: 100.25), end = CGPoint(x: 699.75, y: 299.75)
        let target = app.pointerTarget(at: start)
        target.mouseDown(with: mouseEvent(.leftMouseDown, start))
        XCTAssertNil(app.canvas?.finishedCapture())
        XCTAssertFalse(app.isToolbarShown)
        XCTAssertTrue(try XCTUnwrap(app.overlay).isShowingMagnifier)
        other.click(CGPoint(x: 50, y: 50))
        XCTAssertNil(other.captureRegion)
        target.mouseDragged(with: mouseEvent(.leftMouseDragged, end))
        target.mouseUp(with: mouseEvent(.leftMouseUp, end))
        XCTAssertEqual(app.overlay?.screenRegion?.localFrame, CGRect(x: 550, y: 100, width: 150, height: 200))
        XCTAssertTrue(app.isToolbarShown)
        XCTAssertFalse(try XCTUnwrap(app.overlay).isShowingMagnifier)
    }

    func testResultIsRenderedAtNativeResolution() {
        let canvas = CanvasHarness()
        canvas.selectRegion(CGRect(x: 100, y: 100, width: 100, height: 50))
        let image = canvas.canvas?.finishedCapture()?.image
        XCTAssertEqual(image?.cgImage.width, 200)
        XCTAssertEqual(image?.cgImage.height, 100)
        XCTAssertEqual(image?.pointSize, CGSize(width: 100, height: 50))
    }
}

@MainActor
final class ToolShortcutBehaviorTests: XCTestCase {
    func testEditingShowsTheIBeamOnlyInsideTheField() throws {
        for tool in [Tool.text, .numbering] {
            let canvas = CanvasHarness(.editor)
            canvas.use(tool)
            canvas.click(CGPoint(x: 200, y: 200))
            canvas.type("Hello\nWorld")
            let frame = try XCTUnwrap(canvas.textField?.frame)
            canvas.move(to: CGPoint(x: frame.midX, y: frame.minY + 5))
            XCTAssertEqual(NSCursor.current, .iBeam)
            canvas.move(to: CGPoint(x: frame.maxX + 20, y: frame.midY))
            XCTAssertEqual(NSCursor.current, .arrow)
        }
    }

    func testDraggingASolidShapeCommitsTypingInTheSameGesture() {
        for tool in [Tool.text, .numbering] {
            let canvas = CanvasHarness(.editor)
            canvas.use(.rect)
            canvas.pickOption(3)
            canvas.drag(from: CGPoint(x: 50, y: 50), to: CGPoint(x: 150, y: 150))
            canvas.use(tool)
            canvas.click(CGPoint(x: 300, y: 300))
            canvas.type("Hello")
            let center = CGPoint(x: 100, y: 100)
            canvas.move(to: center)
            XCTAssertEqual(NSCursor.current, .openHand)
            XCTAssertNotNil(canvas.textField)
            canvas.drag(from: center, to: CGPoint(x: 130, y: 100))
            XCTAssertNil(canvas.textField)
            XCTAssertEqual(canvas.annotations.map(\.tool), [.rect, tool])
            XCTAssertEqual(canvas.annotations.first?.resizeBox?.boundingBox.midX, 130)
        }
    }

    func testToolKeysRequireARegionAndStayActiveUntilV() {
        let canvas = CanvasHarness()
        canvas.press(KeyCode.r)
        XCTAssertNil(canvas.canvas)
        canvas.selectRegion(CGRect(x: 100, y: 100, width: 400, height: 300))
        let shortcuts: [(UInt16, Tool)] = [
            (KeyCode.r, .rect), (KeyCode.o, .ellipse), (KeyCode.l, .line), (KeyCode.a, .arrow),
            (KeyCode.p, .pen), (KeyCode.t, .text), (KeyCode.n, .numbering), (KeyCode.m, .mosaic),
        ]
        for (key, tool) in shortcuts {
            canvas.press(key)
            XCTAssertEqual(canvas.toolbar.tool, tool)
        }
        canvas.press(KeyCode.m)
        XCTAssertEqual(canvas.toolbar.tool, .mosaic)
        canvas.press(KeyCode.v)
        XCTAssertNil(canvas.toolbar.tool)
    }

    func testEditorShortcutsLeaveModifiedKeysAndTextInputAlone() {
        let canvas = CanvasHarness(.editor)
        canvas.press(KeyCode.t)
        canvas.press(KeyCode.r, .option)
        XCTAssertEqual(canvas.toolbar.tool, .text)
        canvas.click(CGPoint(x: 200, y: 200))
        canvas.type("test")
        canvas.press(KeyCode.a)
        XCTAssertNotNil(canvas.textField)
        canvas.pressReturnInField()
        canvas.press(KeyCode.a)
        canvas.drag(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 150))
        XCTAssertEqual(canvas.annotations.last?.tool, .arrow)
    }
}

@MainActor
final class OutputShortcutBehaviorTests: XCTestCase {
    func testKeyboardAndDoubleClickFinishTheCapture() {
        let canvas = CanvasHarness()
        canvas.selectRegion(CGRect(x: 100, y: 100, width: 400, height: 300))
        canvas.press(KeyCode.return)
        canvas.press(KeyCode.c, .command)
        canvas.press(KeyCode.s, .command)
        canvas.press(KeyCode.p, .command)
        canvas.click(CGPoint(x: 300, y: 250), count: 2)
        XCTAssertEqual(canvas.host.finished, [.copy, .copy, .save, .pin, .copy])
    }

    func testEscapeLeavesEditModeBeforeCancelling() {
        let canvas = CanvasHarness()
        canvas.selectRegion(CGRect(x: 100, y: 100, width: 400, height: 300))
        canvas.use(.rect)
        canvas.drag(from: CGPoint(x: 200, y: 200), to: CGPoint(x: 300, y: 300))
        canvas.click(CGPoint(x: 200, y: 250))  // on the stroke: selects the rectangle

        canvas.press(KeyCode.escape)
        XCTAssertEqual(canvas.host.cancelCount, 0)
        canvas.press(KeyCode.escape)
        XCTAssertEqual(canvas.host.cancelCount, 1)
    }

    func testEscapeNeverDiscardsTheImageInTheEditor() {
        let canvas = CanvasHarness(.editor)
        canvas.press(KeyCode.escape)
        XCTAssertEqual(canvas.host.cancelCount, 0)
    }
}

@MainActor
final class AnnotationEditingBehaviorTests: XCTestCase {
    private func canvasWithRect() -> CanvasHarness {
        let canvas = CanvasHarness(.editor)
        canvas.use(.rect)
        canvas.drag(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 200))
        return canvas
    }

    private func rectangle(_ canvas: CanvasHarness) -> Annotation.Rect? {
        guard case let .rect(rect)? = canvas.annotations.first?.kind else { return nil }
        return rect
    }

    private func stroke(color: Int, width: Int) -> Annotation.Stroke {
        Annotation.Stroke(color: ToolPreferences.palette[color], width: ToolPreferences.strokeWidths[width])
    }

    func testArrowHeadsCanBeSwitchedWithoutChangingTheStrokeOrEndpoints() throws {
        let app = CanvasHarness(.editor)
        app.press(KeyCode.a)
        app.pickOption(1)
        app.pickOption(4)
        app.pickColor(2)
        app.drag(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 320, y: 112), shift: true)
        guard case let .arrow(arrow)? = app.annotations.first?.kind else { return XCTFail() }
        XCTAssertEqual(arrow.startHead, .triangle)
        XCTAssertEqual(arrow.from.y, arrow.to.y)
        XCTAssertEqual(
            arrow.stroke, Annotation.Stroke(color: ToolPreferences.palette[2], width: ToolPreferences.arrowWidths[2]))
        let original = app.annotations
        XCTAssertEqual(try JSONDecoder().decode([Annotation].self, from: JSONEncoder().encode(original)), original)
        app.click(CGPoint(x: 210, y: 100))
        app.pickOption(0)
        var single = arrow
        single.startHead = nil
        XCTAssertEqual(app.annotations.first?.kind, .arrow(single))
        app.undo()
        XCTAssertEqual(app.annotations, original)
        app.redo()
        XCTAssertEqual(app.annotations.first?.kind, .arrow(single))
    }

    func testAClickWithADrawingToolAddsNothing() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.arrow)
        canvas.click(CGPoint(x: 100, y: 100))
        XCTAssertTrue(canvas.annotations.isEmpty)
    }

    func testShapeCreationSnapsItsEdgesToTheImagePixelGrid() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.rect)
        canvas.drag(from: CGPoint(x: 10.26, y: 20.24), to: CGPoint(x: 50.26, y: 60.24))
        XCTAssertEqual(rectangle(canvas)?.box.boundingBox, CGRect(x: 10.5, y: 20, width: 40, height: 40))
    }

    func testShiftConstrainsToASquare() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.rect)
        canvas.drag(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 150), shift: true)
        XCTAssertEqual(rectangle(canvas)?.box.boundingBox, CGRect(x: 100, y: 100, width: 100, height: 100))
    }

    func testDraggingAnAnnotationMovesItByWholePixelsInOneUndoStep() {
        let canvas = canvasWithRect()
        canvas.drag(from: CGPoint(x: 100, y: 150), to: CGPoint(x: 130.26, y: 160.24))
        XCTAssertEqual(rectangle(canvas)?.box.boundingBox, CGRect(x: 130.5, y: 110, width: 100, height: 100))
        canvas.undo()
        XCTAssertEqual(rectangle(canvas)?.box.boundingBox, CGRect(x: 100, y: 100, width: 100, height: 100))
    }

    func testDraggingACornerAnchorReshapes() {
        let canvas = canvasWithRect()
        canvas.click(CGPoint(x: 100, y: 150))
        canvas.drag(from: CGPoint(x: 200, y: 200), to: CGPoint(x: 250, y: 260))
        XCTAssertEqual(rectangle(canvas)?.box.boundingBox, CGRect(x: 100, y: 100, width: 150, height: 160))
    }

    func testRotationRequiresOptionOnlyAtTheStartOfTheDrag() throws {
        let canvas = canvasWithRect()
        canvas.use(nil)
        let edge = CGPoint(x: 100, y: 150)
        let turn = CGPoint(x: 150, y: 228)
        let right = CGPoint(x: 228, y: 150)
        canvas.click(edge)
        canvas.drag(from: turn, to: right)
        XCTAssertEqual(rectangle(canvas)?.box.rotation, 0)
        canvas.click(edge)
        canvas.drag(from: turn, to: right, optionAtStart: true)
        XCTAssertEqual(try XCTUnwrap(rectangle(canvas)).box.rotation, -.pi / 2, accuracy: 0.001)
    }

    func testZoomedOutRotationUsesTheDisplayedHandleForPickingAndTurning() throws {
        let app = canvasWithRect()
        app.click(CGPoint(x: 100, y: 150))
        let canvas = try XCTUnwrap(app.canvas)
        let scroll = app.embedInScrollView()
        scroll.setZoom(0.25)
        let center = canvas.convert(CGPoint(x: 150, y: 150), to: nil)
        // The top edge is 12.5 display points from the center and the turn handle another 28.
        app.drag(from: center.offsetBy(dx: 0, dy: 40.5), to: center.offsetBy(dx: 40.5, dy: 0), optionAtStart: true)
        XCTAssertEqual(try XCTUnwrap(rectangle(app)).box.rotation, -.pi / 2, accuracy: 0.001)
    }

    func testZoomedOutCornerDragStartsAtTheVisibleDotAndPreservesTheOppositeCorner() throws {
        let app = canvasWithRect()
        app.click(CGPoint(x: 100, y: 150))
        let canvas = try XCTUnwrap(app.canvas)
        let scroll = app.embedInScrollView()
        scroll.setZoom(0.1)
        let corner = canvas.convert(CGPoint(x: 200, y: 200), to: nil)
        app.drag(from: corner.offsetBy(dx: 4, dy: 0), to: corner.offsetBy(dx: 9, dy: 5))
        XCTAssertEqual(rectangle(app)?.box.boundingBox, CGRect(x: 100, y: 100, width: 150, height: 150))
        app.undo()
        XCTAssertEqual(rectangle(app)?.box.boundingBox, CGRect(x: 100, y: 100, width: 100, height: 100))
    }

    func testAMosaicIsNeverSelectedOnceDrawn() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.mosaic)
        canvas.pickOption(3)  // rectangle mode
        canvas.drag(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 200))

        canvas.use(.arrow)  // any tool: pressing the mosaic picks nothing up
        canvas.click(CGPoint(x: 150, y: 150))
        canvas.press(KeyCode.delete)

        XCTAssertEqual(canvas.annotations.count, 1)
        guard case let .mosaic(mosaic)? = canvas.annotations.first?.kind,
            case let .rect(frame) = mosaic.area
        else { return XCTFail("expected a rectangular mosaic") }
        XCTAssertEqual(frame, CGRect(x: 100, y: 100, width: 100, height: 100))
    }

    func testHoldingStillTurnsAPenStrokeIntoALine() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.pen)
        canvas.dragHolding(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 130))
        XCTAssertEqual(canvas.annotations.count, 1)
        guard case .line? = canvas.annotations.first?.kind else { return XCTFail("expected a line") }
    }

    func testSnapsAreFeltOnTheTrackpad() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.line)
        // Level, then snapped to 45°, then still 45°: felt once, as it snaps over.
        canvas.drag(
            through: [
                CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 102), CGPoint(x: 200, y: 190), CGPoint(x: 210, y: 200),
            ],
            shift: true)
        XCTAssertEqual(canvas.haptics.felt, [.alignment])
        // Without ⇧ nothing snaps, so nothing is felt.
        canvas.drag(through: [CGPoint(x: 100, y: 400), CGPoint(x: 200, y: 402), CGPoint(x: 200, y: 490)])
        XCTAssertEqual(canvas.haptics.felt, [.alignment])
        // A held stroke is felt as it turns into a shape.
        canvas.use(.pen)
        canvas.dragHolding(from: CGPoint(x: 400, y: 100), to: CGPoint(x: 600, y: 130))
        XCTAssertEqual(canvas.haptics.felt, [.alignment, .generic])
    }

    func testAPenStrokeKeepsItsFreehandSamplesWithoutAPause() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.pen)
        let points = [CGPoint(x: 100.25, y: 100), CGPoint(x: 160, y: 118.25), CGPoint(x: 300, y: 130.125)]
        canvas.drag(through: points)
        guard case let .pen(pen)? = canvas.annotations.first?.kind else { return XCTFail("expected a pen stroke") }
        XCTAssertEqual(pen.points, points)
    }

    func testHoldingStillLeavesAnUnrecognisedStrokeAsDrawn() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.pen)
        canvas.dragHolding(
            through: [
                CGPoint(x: 100, y: 100), CGPoint(x: 170, y: 170),
                CGPoint(x: 240, y: 110), CGPoint(x: 310, y: 180),
            ])
        guard case .pen? = canvas.annotations.first?.kind else {
            return XCTFail("expected a freehand stroke")
        }
    }

    func testDeleteRemovesTheSelectedAnnotationUndoably() {
        let canvas = canvasWithRect()
        canvas.press(KeyCode.delete)
        XCTAssertEqual(canvas.annotations.count, 1)  // nothing selected yet
        canvas.click(CGPoint(x: 100, y: 150))
        canvas.press(KeyCode.delete)
        XCTAssertTrue(canvas.annotations.isEmpty)
        canvas.undo()
        XCTAssertEqual(canvas.annotations.count, 1)
    }

    func testUndoingAMoveKeepsTheAnnotationSelected() {
        let canvas = canvasWithRect()
        canvas.drag(from: CGPoint(x: 100, y: 150), to: CGPoint(x: 130, y: 160))
        canvas.undo()
        canvas.press(KeyCode.delete)
        XCTAssertTrue(canvas.annotations.isEmpty)
    }

    func testUndoingTheSelectedAnnotationsCreationEndsEditMode() {
        let canvas = canvasWithRect()
        canvas.drag(from: CGPoint(x: 400, y: 400), to: CGPoint(x: 500, y: 500))
        canvas.click(CGPoint(x: 400, y: 450))
        canvas.undo()
        canvas.press(KeyCode.delete)
        XCTAssertEqual(canvas.annotations.count, 1)
    }

    func testTheSelectionSurvivesUndoingAnotherAnnotation() {
        let canvas = canvasWithRect()
        canvas.click(CGPoint(x: 100, y: 150))
        canvas.use(.arrow)
        canvas.drag(from: CGPoint(x: 400, y: 400), to: CGPoint(x: 500, y: 500))
        canvas.use(.rect)
        canvas.click(CGPoint(x: 100, y: 150))
        canvas.drag(from: CGPoint(x: 600, y: 100), to: CGPoint(x: 700, y: 200))  // a second rectangle
        canvas.click(CGPoint(x: 100, y: 150))
        canvas.undo()  // removes the second rectangle, not the selected one
        canvas.press(KeyCode.delete)
        XCTAssertEqual(canvas.annotations.map(\.tool), [.arrow])
    }

    func testSolidShapesCanBeMovedByTheirInteriorAndRestyled() throws {
        for tool in [Tool.rect, .ellipse] {
            let canvas = CanvasHarness(.editor, size: CGSize(width: 200, height: 200))
            canvas.use(tool)
            canvas.pickOption(3)
            canvas.pickColor(3)
            canvas.drag(from: CGPoint(x: 50, y: 50), to: CGPoint(x: 150, y: 150))
            let center = CGPoint(x: 100, y: 100)
            let shape = try XCTUnwrap(canvas.annotations.first)
            XCTAssertTrue(AnnotationLayout.standard.contains(shape, center))
            let image = try XCTUnwrap(canvas.canvas?.finishedCapture()?.image.cgImage)
            XCTAssertEqual(PixelColor(in: image, x: 200, y: 200)?.blue, 255)
            canvas.press(KeyCode.v)
            canvas.drag(from: center, to: CGPoint(x: 110, y: 100))
            XCTAssertEqual(canvas.annotations.first?.resizeBox?.boundingBox.midX, 110)
            canvas.pickOption(1)
            XCTAssertFalse(AnnotationLayout.standard.contains(canvas.annotations[0], center))
            canvas.undo()
            XCTAssertTrue(AnnotationLayout.standard.contains(canvas.annotations[0], center))
            canvas.redo()
            XCTAssertFalse(AnnotationLayout.standard.contains(canvas.annotations[0], center))
        }
    }

    func testSelectingAnAnnotationAdoptsItsToolAndStyle() {
        let canvas = canvasWithRect()  // drawn in the first color, medium width
        canvas.toolPreferences.setStyle(.stroke(stroke(color: 3, width: 0)), for: .rect)
        canvas.use(.arrow)
        canvas.click(CGPoint(x: 100, y: 150))
        XCTAssertEqual(canvas.toolbar.tool, .rect)
        XCTAssertEqual(canvas.toolPreferences.stroke(for: .rect), stroke(color: 0, width: 1))
    }

    /// A rectangle on the left, an ellipse on the right, then the pen picked.
    private func canvasWithShapesAndPen() -> CanvasHarness {
        let canvas = canvasWithRect()
        canvas.use(.ellipse)
        canvas.drag(from: CGPoint(x: 300, y: 100), to: CGPoint(x: 400, y: 200))
        canvas.use(.pen)
        return canvas
    }

    func testLeavingEditModeBringsBackTheToolPickedBefore() {
        let canvas = canvasWithShapesAndPen()
        canvas.click(CGPoint(x: 300, y: 150))  // the ellipse
        XCTAssertEqual(canvas.toolbar.tool, .ellipse)
        canvas.click(CGPoint(x: 100, y: 150))  // the rectangle
        XCTAssertEqual(canvas.toolbar.tool, .rect)
        canvas.click(CGPoint(x: 250, y: 350))  // empty space
        XCTAssertEqual(canvas.toolbar.tool, .pen)

        canvas.click(CGPoint(x: 300, y: 150))
        canvas.press(KeyCode.escape)
        XCTAssertEqual(canvas.toolbar.tool, .pen)
    }

    func testLeavingEditModeRestoresSelectionWhenNoToolWasPicked() {
        let canvas = canvasWithRect()
        canvas.use(nil)
        canvas.click(CGPoint(x: 100, y: 150))
        XCTAssertEqual(canvas.toolbar.tool, .rect)
        canvas.press(KeyCode.escape)
        XCTAssertNil(canvas.toolbar.tool)
    }

    func testDraggingFromEmptySpaceDrawsWithTheToolPickedBefore() {
        let canvas = canvasWithShapesAndPen()
        canvas.click(CGPoint(x: 300, y: 150))
        canvas.drag(through: [CGPoint(x: 150, y: 300), CGPoint(x: 200, y: 340), CGPoint(x: 260, y: 310)])
        XCTAssertEqual(canvas.annotations.map(\.tool), [.rect, .ellipse, .pen])
    }

    func testAToolPickedWhileEditingStays() {
        let canvas = canvasWithShapesAndPen()
        canvas.click(CGPoint(x: 300, y: 150))
        canvas.use(.arrow)
        canvas.click(CGPoint(x: 250, y: 350))
        XCTAssertEqual(canvas.toolbar.tool, .arrow)
    }

    func testToolbarChangesRestyleTheSelectedAnnotationInOneUndoStep() {
        let canvas = canvasWithRect()
        let original = rectangle(canvas)?.stroke
        canvas.click(CGPoint(x: 100, y: 150))
        canvas.canvas?.toolbar(didChange: .stroke(stroke(color: 3, width: 1)), for: .rect)
        XCTAssertEqual(rectangle(canvas)?.stroke, stroke(color: 3, width: 1))
        XCTAssertEqual(canvas.toolPreferences.stroke(for: .rect), stroke(color: 3, width: 1))
        canvas.undo()
        XCTAssertEqual(rectangle(canvas)?.stroke, original)
    }

    func testPickingAColorKeepsTheWidth() {
        let canvas = canvasWithRect()
        canvas.click(CGPoint(x: 100, y: 150))
        canvas.pickColor(3)
        XCTAssertEqual(rectangle(canvas)?.stroke, stroke(color: 3, width: 1))
        let purple = RGBAColor(red: 0.5, green: 0.2, blue: 0.8)
        canvas.pickCustomColor(purple)
        XCTAssertEqual(
            rectangle(canvas)?.stroke, Annotation.Stroke(color: purple, width: ToolPreferences.strokeWidths[1]))
    }

    func testPickingAMosaicModeKeepsTheBrushWidth() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.mosaic)
        canvas.pickOption(3)  // pixelate 0, blur 1, brush 2, rectangle 3, then the sizes and strengths
        XCTAssertEqual(canvas.toolPreferences.mosaic.mode, .rect)
        XCTAssertEqual(canvas.toolPreferences.mosaic.brushWidth, ToolPreferences.mosaicBrushWidths[1])
    }

    private func mosaicEffect(_ canvas: CanvasHarness) -> Annotation.Mosaic.Effect? {
        guard case let .mosaic(mosaic)? = canvas.annotations.last?.kind else { return nil }
        return mosaic.effect
    }

    func testPickingBlurMakesNewMosaicsBlurredAtTheirOwnStrength() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.mosaic)
        canvas.pickOption(1)
        canvas.pickOption(9)  // the strong blur, last
        canvas.drag(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 100))
        XCTAssertEqual(mosaicEffect(canvas), .blur(radius: ToolPreferences.mosaicBlurRadii[2]))

        // Back to pixelating: its block size is as it was.
        canvas.pickOption(0)
        canvas.drag(from: CGPoint(x: 100, y: 200), to: CGPoint(x: 300, y: 200))
        XCTAssertEqual(mosaicEffect(canvas), .pixelate(block: ToolPreferences.mosaicBlockSizes[1]))
    }

    private func penStroke(_ canvas: CanvasHarness) -> Annotation.Pen? {
        guard case let .pen(pen)? = canvas.annotations.last?.kind else { return nil }
        return pen
    }

    func testTheHighlighterKeepsItsOwnColorAndWidth() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.pen)
        canvas.pickOption(1)  // pen 0, highlighter 1, then the sizes 2–4 and the palette
        canvas.pickOption(4)
        canvas.drag(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 120))
        XCTAssertEqual(penStroke(canvas)?.isHighlighter, true)
        XCTAssertEqual(
            penStroke(canvas)?.stroke,
            Annotation.Stroke(color: ToolPreferences.palette[1], width: ToolPreferences.highlighterWidths[2]))

        // Back to the pen: its stroke is as it was.
        canvas.pickOption(0)
        canvas.drag(from: CGPoint(x: 100, y: 200), to: CGPoint(x: 300, y: 220))
        XCTAssertEqual(penStroke(canvas)?.isHighlighter, false)
        XCTAssertEqual(
            penStroke(canvas)?.stroke,
            Annotation.Stroke(color: ToolPreferences.palette[0], width: ToolPreferences.strokeWidths[1]))
    }

    func testShiftDrawsAStraightHighlighterStroke() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.pen)
        canvas.pickOption(1)
        canvas.drag(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 108), shift: true)
        XCTAssertEqual(penStroke(canvas)?.points.map(\.y), [100, 100])
    }

    func testPickingTheHighlighterRestylesTheSelectedStroke() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.pen)
        canvas.drag(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 100))
        canvas.use(nil)
        canvas.click(CGPoint(x: 200, y: 100))
        canvas.pickOption(1)
        XCTAssertEqual(penStroke(canvas)?.isHighlighter, true)
        canvas.undo()
        XCTAssertEqual(penStroke(canvas)?.isHighlighter, false)
    }

    func testRectangleMosaicsOfferNoBrushWidth() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.mosaic)
        canvas.pickOption(3)  // rectangle
        canvas.pickOption(6)  // now the strongest pixelation: effects 0–1, modes 2–3, strengths 4–6
        XCTAssertEqual(canvas.toolPreferences.mosaic.blockSize, ToolPreferences.mosaicBlockSizes[2])
        XCTAssertEqual(canvas.toolPreferences.mosaic.brushWidth, ToolPreferences.mosaicBrushWidths[1])
    }

    func testTheMosaicToolPaintsOverExistingMosaicInsteadOfMovingIt() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.mosaic)
        canvas.drag(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 100))
        canvas.drag(from: CGPoint(x: 150, y: 100), to: CGPoint(x: 250, y: 120))
        XCTAssertEqual(canvas.annotations.count, 2)
    }
}

@MainActor
final class TextBehaviorTests: XCTestCase {
    private func text(_ canvas: CanvasHarness) -> String? {
        guard case let .text(text)? = canvas.annotations.first?.kind else { return nil }
        return text.string
    }

    func testScrollingCaptureIsBlockedUntilTextInputIsCancelled() {
        let canvas = CanvasHarness()
        canvas.selectRegion(CGRect(x: 100, y: 100, width: 400, height: 300))
        canvas.use(.text)
        canvas.click(CGPoint(x: 300, y: 250))
        canvas.type("Hello")
        canvas.startScrolling()
        XCTAssertFalse(canvas.host.startedScrolling)
        XCTAssertNotNil(canvas.textField)

        canvas.pressEscapeInField()
        canvas.startScrolling()
        XCTAssertTrue(canvas.host.startedScrolling)
    }

    func testShiftReturnGrowsDownwardAndReEditingKeepsTheWholeBlock() throws {
        let canvas = CanvasHarness(.editor)
        canvas.use(.text)
        canvas.click(CGPoint(x: 200, y: 300))
        canvas.type("First")
        let field = try XCTUnwrap(canvas.textField)
        let first = field.frame
        canvas.pressShiftReturnInField()
        XCTAssertGreaterThan(field.frame.height, first.height)
        XCTAssertEqual(field.frame.maxY, first.maxY)
        field.insertText("Second line", replacementRange: field.selectedRange())
        XCTAssertGreaterThan(field.frame.width, first.width)
        canvas.pressReturnInField()
        XCTAssertEqual(text(canvas), "First\nSecond line")
        let original = try XCTUnwrap(canvas.annotations.first)
        let bounds = AnnotationLayout.standard.bounds(of: original)
        XCTAssertEqual(bounds.maxY, first.maxY)
        canvas.click(CGPoint(x: bounds.midX, y: bounds.minY + 8), count: 2)
        XCTAssertEqual(canvas.textField?.string, "First\nSecond line")
        canvas.pressReturnInField()
        XCTAssertEqual(canvas.annotations.first, original)
    }

    func testMultilineInputPreservesBlankLinesAndSkipsEmptyAnnotations() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.text)
        canvas.click(CGPoint(x: 100, y: 300))
        canvas.pressShiftReturnInField()
        canvas.pressReturnInField()
        XCTAssertTrue(canvas.annotations.isEmpty)
        canvas.click(CGPoint(x: 100, y: 300))
        canvas.pasteText("第一行\n\n第三行")
        canvas.pressReturnInField()
        XCTAssertEqual(text(canvas), "第一行\n\n第三行")
    }

    func testTypingAndReturnAddsText() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.text)
        canvas.click(CGPoint(x: 300, y: 300))
        canvas.type("Hello")
        canvas.pressReturnInField()
        XCTAssertNil(canvas.textField)
        XCTAssertEqual(text(canvas), "Hello")
    }

    func testReEditingTextWithoutChangesLeavesItExactlyInPlace() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.text)
        canvas.click(CGPoint(x: 300, y: 300))
        canvas.type("Hello")
        canvas.pressReturnInField()
        let before = canvas.annotations.first?.kind
        for _ in 0..<3 {
            canvas.click(CGPoint(x: 310, y: 300), count: 2)
            canvas.pressReturnInField()
        }
        XCTAssertEqual(canvas.annotations.first?.kind, before)
    }

    func testReEditingTextAdoptsItsStyle() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.text)
        canvas.click(CGPoint(x: 300, y: 300))
        canvas.type("Hello")
        canvas.pressReturnInField()
        let typedIn = canvas.toolPreferences.text
        canvas.toolPreferences.setStyle(
            .text(Annotation.TextStyle(color: ToolPreferences.palette[2], fontSize: ToolPreferences.fontSizes[0])),
            for: .text)
        canvas.click(CGPoint(x: 310, y: 300), count: 2)
        XCTAssertEqual(canvas.toolPreferences.text, typedIn)
    }

    func testPickingAColorKeepsTheFontSize() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.text)
        canvas.click(CGPoint(x: 100, y: 300))
        canvas.type("small")
        canvas.pickOption(0)
        canvas.pressReturnInField()
        canvas.click(CGPoint(x: 100, y: 100))
        canvas.type("large")
        canvas.pickOption(2)
        canvas.pressReturnInField()

        canvas.click(CGPoint(x: 110, y: 300), count: 2)  // back to "small"
        canvas.pickColor(2)
        canvas.pressReturnInField()
        let styles = canvas.annotations.compactMap {
            if case let .text(text) = $0.kind { text.style } else { nil }
        }
        XCTAssertEqual(
            styles,
            [
                Annotation.TextStyle(color: ToolPreferences.palette[2], fontSize: ToolPreferences.fontSizes[0]),
                Annotation.TextStyle(color: ToolPreferences.palette[0], fontSize: ToolPreferences.fontSizes[2]),
            ])
    }

    func testDoubleClickReEditsAndClearingTheTextDeletesIt() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.text)
        canvas.click(CGPoint(x: 300, y: 300))
        canvas.type("Hello")
        canvas.pressReturnInField()

        canvas.click(CGPoint(x: 310, y: 300), count: 2)
        XCTAssertEqual(canvas.textField?.string, "Hello")
        canvas.type("")
        canvas.pressReturnInField()
        XCTAssertTrue(canvas.annotations.isEmpty)
        canvas.undo()
        XCTAssertEqual(text(canvas), "Hello")
    }

    func testReEditingTextSwitchesToTheTextToolAndTheClickThatEndsItOnlyCommits() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.text)
        canvas.click(CGPoint(x: 300, y: 300))
        canvas.type("Hello")
        canvas.pressReturnInField()
        canvas.use(.rect)
        canvas.click(CGPoint(x: 310, y: 300), count: 2)
        XCTAssertEqual(canvas.toolbar.tool, .text)
        canvas.click(CGPoint(x: 100, y: 100))
        XCTAssertNil(canvas.textField)  // committed, no new field opened
        XCTAssertEqual(canvas.annotations.map(\.tool), [.text])
    }

    func testFinishingAReEditBringsBackTheToolPickedBefore() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.text)
        canvas.click(CGPoint(x: 300, y: 300))
        canvas.type("Hello")
        canvas.pressReturnInField()
        canvas.use(.rect)
        canvas.click(CGPoint(x: 310, y: 300), count: 2)
        canvas.drag(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 200))  // only commits the text
        XCTAssertEqual(canvas.toolbar.tool, .rect)
        XCTAssertEqual(canvas.annotations.map(\.tool), [.text])
    }

    func testEscapeInTheFieldKeepsTheOriginalText() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.text)
        canvas.click(CGPoint(x: 300, y: 300))
        canvas.type("Hello")
        canvas.pressReturnInField()

        canvas.click(CGPoint(x: 310, y: 300), count: 2)
        canvas.type("Changed")
        canvas.pressEscapeInField()
        XCTAssertNil(canvas.textField)
        XCTAssertEqual(text(canvas), "Hello")
    }
}

@MainActor
final class NumberingBehaviorTests: XCTestCase {
    private func notes(_ canvas: CanvasHarness) -> [String] {
        canvas.annotations.compactMap { if case let .numbering(numbering) = $0.kind { numbering.note } else { nil } }
    }

    func testPlacingANumberingOpensItsNoteAndBothAreOneUndoStep() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.numbering)
        canvas.click(CGPoint(x: 400, y: 300))
        XCTAssertNotNil(canvas.textField)
        canvas.type("Login")
        canvas.pressReturnInField()
        XCTAssertEqual(notes(canvas), ["Login"])
        canvas.undo()
        XCTAssertTrue(canvas.annotations.isEmpty)
    }

    func testDoubleClickEditsTheNote() {
        let canvas = CanvasHarness(.editor)
        canvas.use(.numbering)
        canvas.click(CGPoint(x: 400, y: 300))
        canvas.pressReturnInField()

        canvas.click(CGPoint(x: 400, y: 300), count: 2)
        canvas.type("Step one")
        canvas.pressReturnInField()
        XCTAssertEqual(notes(canvas), ["Step one"])
        canvas.undo()
        XCTAssertEqual(notes(canvas), [""])
    }
}
