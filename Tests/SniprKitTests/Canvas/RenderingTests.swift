import AppKit
import SniprCore
import XCTest
@testable import SniprKit

@MainActor
final class RenderingTests: XCTestCase {
    /// Render a 24-point square centered on a source point at the editor's current zoom.
    private func canvasPreview(_ canvas: CanvasView, at point: CGPoint) throws -> CGContext {
        let zoom = try XCTUnwrap(canvas.enclosingScrollView?.magnification)
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil, width: 24, height: 24, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.translateBy(x: 12 - zoom * point.x, y: 12 - zoom * point.y)
        ctx.scaleBy(x: zoom, y: zoom)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        canvas.draw(canvas.bounds)
        return ctx
    }

    func testAnnotationEndpointStaysTheSameSizeAcrossZoomLevels() throws {
        let app = CanvasHarness(.editor)
        let canvas = try XCTUnwrap(app.canvas)
        let end = CGPoint(x: 400, y: 300)
        app.use(.line)
        app.drag(from: CGPoint(x: 200, y: 300), to: end)
        app.click(CGPoint(x: 300, y: 300))
        let scroll = app.embedInScrollView()
        for zoom: CGFloat in [0.25, 1, 4] {
            scroll.setZoom(zoom)
            let ctx = try canvasPreview(canvas, at: end)
            let pixels = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
            // The dot is white 2.5 points above the endpoint, clear of it by 6.5 points.
            XCTAssertEqual(pixels[14 * ctx.bytesPerRow + 12 * 4 + 1], 255)
            XCTAssertLessThan(pixels[18 * ctx.bytesPerRow + 12 * 4 + 1], 255)
        }
    }

    func testSpotlightKeepsInsetBorderAndSizeLabelBright() throws {
        let app = CanvasHarness(.editor)
        let canvas = try XCTUnwrap(app.canvas)
        let region = try XCTUnwrap(canvas.region)
        app.use(.spotlight)
        app.drag(from: CGPoint(x: 300, y: 200), to: CGPoint(x: 500, y: 400))
        app.press(KeyCode.v)
        let scroll = app.embedInScrollView()
        scroll.setZoom(1)
        let label = RegionChrome.sizeLabel(for: region, scale: 2, bounds: canvas.bounds).frame
        // The blank source is transparent. Only the blue border and white label text contribute blue.
        for point in [CGPoint(x: 0, y: 150), CGPoint(x: label.midX, y: label.midY)] {
            let ctx = try canvasPreview(canvas, at: point)
            let pixels = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
            let blue = (0..<ctx.height).flatMap { y in
                (0..<ctx.width).map { x in pixels[y * ctx.bytesPerRow + x * 4 + 2] }
            }
            XCTAssertGreaterThan(try XCTUnwrap(blue.max()), 150, "At \(point)")
        }
    }

    func testSpotlightDoesNotDimCropHandles() throws {
        let app = CanvasHarness(.editor)
        let canvas = try XCTUnwrap(app.canvas)
        app.use(.spotlight)
        app.drag(from: CGPoint(x: 300, y: 200), to: CGPoint(x: 500, y: 400))
        app.press(KeyCode.v)
        XCTAssertEqual(app.annotations.map(\.tool), [.spotlight])
        let scroll = app.embedInScrollView()
        for zoom: CGFloat in [0.5, 1, 2] {
            scroll.setZoom(zoom)
            let ctx = try canvasPreview(canvas, at: CGPoint(x: 0, y: 300))
            let pixels = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
            // Inside the crop, the left handle stays white while the adjacent image is shaded.
            XCTAssertEqual(pixels[12 * ctx.bytesPerRow + 14 * 4], 255)
            XCTAssertGreaterThan(pixels[12 * ctx.bytesPerRow + 20 * 4 + 3], 0)
        }
    }

    func testTwoPixelImageKeepsFourFullSizeCornerHandles() throws {
        let app = CanvasHarness(.editor, size: CGSize(width: 1, height: 1))
        let canvas = try XCTUnwrap(app.canvas)
        let scroll = app.embedInScrollView()
        scroll.frame.size = CGSize(width: 400, height: 300)
        for zoom: CGFloat in [1, 0.5, 0.1] {
            scroll.setZoom(zoom)
            let ctx = try canvasPreview(canvas, at: CGPoint(x: 0.5, y: 0.5))
            let pixels = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
            // Sample the white interior on both sides of each corner dot.
            for y in [7, 17] {
                for x in [4, 9, 14, 19] {
                    XCTAssertEqual(pixels[y * ctx.bytesPerRow + x * 4], 255, "Zoom \(zoom), (\(x), \(y))")
                }
            }
        }
    }

    func testEditorBorderFadesInsideTheImageButStaysSolidAtAnInteriorCrop() throws {
        let app = CanvasHarness(.editor, size: CGSize(width: 200, height: 200))
        let canvas = try XCTUnwrap(app.canvas)
        let scroll = app.embedInScrollView()
        scroll.frame.size = CGSize(width: 300, height: 300)
        app.drag(
            from: canvas.convert(CGPoint(x: 199, y: 100), to: nil),
            to: canvas.convert(CGPoint(x: 149.75, y: 100), to: nil))
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        canvas.draw(canvas.bounds)
        let pixels = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
        func alpha(_ x: Int) -> UInt8 { pixels[60 * ctx.bytesPerRow + x * 4 + 3] }
        XCTAssertGreaterThan(alpha(0), alpha(1))
        XCTAssertGreaterThan(alpha(1), alpha(2))
        XCTAssertEqual(alpha(150), 255)
        XCTAssertEqual(alpha(151), 255)
    }

    func testSelectionRaisesTheLineOnlyInThePreview() throws {
        for mode in [CanvasHarness.Mode.capture, .editor] {
            let app = CanvasHarness(mode, size: CGSize(width: 400, height: 400))
            if mode == .capture { app.selectRegion(app.surface.bounds) }
            let canvas = try XCTUnwrap(app.canvas)
            app.use(.line)
            app.drag(from: CGPoint(x: 100, y: 200), to: CGPoint(x: 300, y: 200))
            app.pickColor(3)
            app.drag(from: CGPoint(x: 200, y: 100), to: CGPoint(x: 200, y: 300))

            func preview() throws -> CGImage {
                let ctx = try XCTUnwrap(
                    CGContext(
                        data: nil, width: 400, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                NSGraphicsContext.saveGraphicsState()
                defer { NSGraphicsContext.restoreGraphicsState() }
                NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
                canvas.draw(canvas.bounds)
                return try XCTUnwrap(ctx.makeImage())
            }

            app.click(CGPoint(x: 130, y: 200))
            XCTAssertEqual(PixelColor(in: try preview(), x: 200, y: 200)?.red, 255)
            let output = try XCTUnwrap(canvas.finishedCapture()?.image.cgImage)
            XCTAssertEqual(PixelColor(in: output, x: 400, y: 400)?.blue, 255)
            app.click(CGPoint(x: 200, y: 200))
            XCTAssertEqual(PixelColor(in: try preview(), x: 200, y: 200)?.red, 255)
            app.press(KeyCode.escape)
            XCTAssertEqual(PixelColor(in: try preview(), x: 200, y: 200)?.blue, 255)
        }
    }

    func testOverflowMaskFadesImmediatelyOutsideTheCropWithoutAGap() throws {
        let bounds = CGRect(x: 30, y: 10, width: 8, height: 4)
        let region = bounds.insetBy(dx: 2, dy: 0)
        let mask = try XCTUnwrap(
            RegionChrome.selectionMask(region: region, bounds: bounds, scale: 2, outsideAlpha: 0.28))
        let pixels = try XCTUnwrap(mask.dataProvider?.data) as Data
        for x in 0..<mask.width {
            XCTAssertEqual(Int(pixels[x]), (4..<12).contains(x) ? 255 : 71, accuracy: 1, "Pixel \(x)")
        }
    }

    func testResizingPreviewsAllOverflowOnlyUntilMouseUp() throws {
        let app = CanvasHarness(size: CGSize(width: 400, height: 400))
        app.selectRegion(CGRect(x: 30, y: 80, width: 320, height: 240))
        let canvas = try XCTUnwrap(app.canvas)
        app.use(.line)
        app.drag(from: CGPoint(x: 60, y: 200), to: CGPoint(x: 250, y: 200))
        app.drag(from: CGPoint(x: 300, y: 160), to: CGPoint(x: 300, y: 240))
        app.press(KeyCode.v)

        // The red stroke contributes its premultiplied red channel over the black shade.
        func previewRed() throws -> [UInt8] {
            let ctx = try XCTUnwrap(
                CGContext(
                    data: nil, width: 400, height: 400, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            canvas.draw(canvas.bounds)
            let pixels = try XCTUnwrap(ctx.data).assumingMemoryBound(to: UInt8.self)
            return [100, 230, 300].map { pixels[200 * ctx.bytesPerRow + $0 * 4] }
        }

        let start = CGPoint(x: 351, y: 200)
        let end = CGPoint(x: 180, y: 200)
        let target = app.pointerTarget(at: start)
        target.mouseDown(with: mouseEvent(.leftMouseDown, start))
        target.mouseDragged(with: mouseEvent(.leftMouseDragged, end))
        let red = try previewRed()
        XCTAssertEqual(red[0], 255)
        XCTAssertEqual(Int(red[1]), 71, accuracy: 2)
        XCTAssertEqual(Int(red[2]), 71, accuracy: 2)
        target.mouseUp(with: mouseEvent(.leftMouseUp, end))
        XCTAssertEqual(try previewRed(), [255, 0, 0])

        app.click(CGPoint(x: 100, y: 200))
        XCTAssertEqual(try previewRed(), [255, red[1], 0])
        app.press(KeyCode.escape)
        XCTAssertEqual(try previewRed(), [255, 0, 0])
    }

    func testSpotlightsLeaveOverlapsClearAndShadeOnlyTheCrop() throws {
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil, width: 120, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 120, height: 120))
        let source = SourceImage(image: try XCTUnwrap(ctx.makeImage()), pointSize: CGSize(width: 120, height: 120))
        let rect = Annotation(
            .spotlight(.init(box: OrientedBox(CGRect(x: 20, y: 40, width: 50, height: 40)), shape: .rect)))
        let oval = Annotation(
            .spotlight(.init(box: OrientedBox(CGRect(x: 50, y: 40, width: 40, height: 40)), shape: .ellipse)))
        let region = CGRect(x: 10, y: 10, width: 100, height: 100)
        let capture = try XCTUnwrap(FinishedCapture(canvas: source, region: region, annotations: [rect, oval]))
        let saved = try JSONEncoder().encode(capture.annotations)
        let reopened = try XCTUnwrap(
            FinishedCapture(
                source: capture.source,
                annotations: JSONDecoder().decode([Annotation].self, from: saved), gridOrigin: capture.gridOrigin))
        for image in [capture.image.cgImage, reopened.image.cgImage] {
            for x in [20, 50, 70] {
                XCTAssertEqual(PixelColor(in: image, x: x, y: 50)?.red, 255)
            }
            for (x, y) in [(5, 5), (78, 32)] {
                let pixel = try XCTUnwrap(PixelColor(in: image, x: x, y: y))
                XCTAssertEqual(Int(pixel.red), 89, accuracy: 1)  // 35% of white remains.
            }
        }
        let outside = try XCTUnwrap(
            FinishedCapture(
                canvas: source, region: CGRect(x: 88, y: 78, width: 20, height: 20), annotations: [rect, oval]))
        XCTAssertEqual(PixelColor(in: outside.image.cgImage, x: 5, y: 5)?.red, 255)
    }

    func testMosaicsAndSpotlightsDrawBelowEarlierMarks() throws {
        let ctx = CGContext(
            data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        let source = SourceImage(image: ctx.makeImage()!, pointSize: CGSize(width: 100, height: 100))
        let red = RGBAColor(red: 1, green: 0, blue: 0)
        let line = Annotation(
            .line(
                Annotation.Line(
                    from: CGPoint(x: 0, y: 50), to: CGPoint(x: 100, y: 50), stroke: .init(color: red, width: 6))))
        let mosaic = Annotation(
            .mosaic(Annotation.Mosaic(.rect(CGRect(x: 0, y: 0, width: 100, height: 100)), effect: .blur(radius: 6))))
        let spot = Annotation(
            .spotlight(.init(box: OrientedBox(CGRect(x: 10, y: 10, width: 20, height: 20)), shape: .rect)))
        let image = try XCTUnwrap(
            ImageComposer.compose(
                source: source, region: CGRect(x: 0, y: 0, width: 100, height: 100), annotations: [line, spot, mosaic],
                layout: .standard))
        let pixel = try XCTUnwrap(PixelColor(in: image, x: 50, y: 50))
        XCTAssertEqual([pixel.red, pixel.green, pixel.blue], [255, 0, 0])
        let shaded = try XCTUnwrap(PixelColor(in: image, x: 50, y: 20))
        XCTAssertEqual(Int(shaded.red), 89, accuracy: 1)
    }

    func testMosaicsUseOnlySelectedPixelsInPreviewExportAndReopenedCapture() throws {
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let region = CGRect(x: 13, y: 17, width: 60, height: 60)
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(region)
        let source = SourceImage(image: try XCTUnwrap(ctx.makeImage()), pointSize: CGSize(width: 100, height: 100))
        for effect in [Annotation.Mosaic.Effect.pixelate(block: 10), .blur(radius: 6)] {
            let mark = Annotation(.mosaic(.init(.rect(region), effect: effect)))
            let preview = try XCTUnwrap(
                ImageComposer.compose(source: source, region: region, annotations: [mark], layout: .standard))
            let capture = try XCTUnwrap(FinishedCapture(canvas: source, region: region, annotations: [mark]))
            let reopened = try XCTUnwrap(
                FinishedCapture(
                    source: capture.source, annotations: capture.annotations, gridOrigin: capture.gridOrigin))
            for image in [preview, capture.image.cgImage, reopened.image.cgImage] {
                XCTAssertEqual(PixelColor(in: image, x: 2, y: 20)?.red, 255)
                XCTAssertEqual(PixelColor(in: image, x: 20, y: 58)?.red, 255)
            }
        }
    }

    func testPixelGridSamplesOnlyInsideNarrowSelectionsAndHidesSinglePixels() throws {
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        for region in [
            CGRect(x: 3, y: 4, width: 4, height: 3),
            CGRect(x: 7, y: 3, width: 6, height: 34),
            CGRect(x: 9, y: 9, width: 12, height: 12),
        ] {
            ctx.setFillColor(gray: 0.5, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(region)
            let source = SourceImage(image: try XCTUnwrap(ctx.makeImage()), pointSize: CGSize(width: 40, height: 40))
            let mark = Annotation(.mosaic(.init(.rect(region), effect: .pixelate(block: 10))))
            let preview = try XCTUnwrap(
                ImageComposer.compose(source: source, region: region, annotations: [mark], layout: .standard))
            XCTAssertEqual(PixelColor(in: preview, x: 0, y: 1)?.red, 255)
            let corner: UInt8 = region.width == 12 ? 0 : 255
            XCTAssertEqual(PixelColor(in: preview, x: 0, y: 0)?.red, corner)
            XCTAssertEqual(PixelColor(in: preview, x: preview.width - 1, y: preview.height - 1)?.red, corner)
        }
    }

    func testUnavailableMosaicCoversOnlyItsMaskWithOpaqueBlack() throws {
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil, width: 20, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let bounds = CGRect(x: 0, y: 0, width: 20, height: 20)
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(bounds)
        let source = SourceImage(image: try XCTUnwrap(ctx.makeImage()), pointSize: bounds.size)
        let renderer = AnnotationRenderer(source: source, region: bounds, layout: .standard)
        renderer.drawMosaic(nil, area: .rect(bounds.insetBy(dx: 5, dy: 5)), in: ctx)
        let image = try XCTUnwrap(ctx.makeImage())
        XCTAssertEqual(PixelColor(in: image, x: 10, y: 10)?.red, 0)
        XCTAssertEqual(PixelColor(in: image, x: 1, y: 1)?.red, 255)
    }

    func testTextIsMeasuredInTheFontItIsDrawnWith() {
        let size = AppKitTextMeasuring().size(of: "Hello", fontSize: 22)
        let drawn = NSAttributedString(string: "Hello", attributes: [.font: AnnotationFont.text(size: 22)]).size()
        XCTAssertEqual(size, drawn)
    }
}
