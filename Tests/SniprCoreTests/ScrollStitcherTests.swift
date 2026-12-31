import CoreGraphics
import SniprCore
import XCTest

final class ScrollStitcherTests: XCTestCase {
    private let width = 240, viewport = 300
    /// The bars' heights; a test can set others before making frames.
    private var header = 40, footer = 30
    private var content: Int { viewport - header - footer }

    /// Tall non-repeating "page": every row has its own color and a few blocks.
    private func makePage(height: Int) -> CGContext {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        var seed: UInt64 = 42
        func rnd() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 40) / CGFloat(1 << 24)
        }
        for row in 0..<height {
            let y = CGFloat(height - 1 - row)  // CG is y-up; row 0 = top
            ctx.setFillColor(CGColor(srgbRed: rnd(), green: rnd(), blue: rnd(), alpha: 1))
            ctx.fill(CGRect(x: 0, y: y, width: CGFloat(width), height: 1))
            ctx.setFillColor(CGColor(gray: rnd(), alpha: 1))
            ctx.fill(CGRect(x: rnd() * CGFloat(width - 60), y: y, width: 40 + rnd() * 20, height: 1))
        }
        return ctx
    }

    /// A frame scrolled by `offset`: fixed header, page[offset ..< offset+content], fixed footer.
    private func frame(_ page: CGImage, offset: Int) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(
            data: nil, width: width, height: viewport, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 0.1, green: 0.3, blue: 0.9, alpha: 1))
        ctx.fill(CGRect(x: 0, y: viewport - header, width: width, height: header))
        ctx.setFillColor(CGColor(srgbRed: 0.9, green: 0.2, blue: 0.1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: footer))
        let slice = page.cropping(to: CGRect(x: 0, y: offset, width: width, height: content))!
        ctx.draw(slice, in: CGRect(x: 0, y: footer, width: width, height: content))
        return ctx.makeImage()!
    }

    private func pixels(_ image: CGImage) -> [UInt8] {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
        data.withUnsafeMutableBytes { buf in
            let ctx = CGContext(
                data: buf.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return data
    }

    /// Expected result when page rows `top ..< bottom` were captured: header + rows + footer.
    private func expected(_ page: CGImage, from top: Int, to bottom: Int) -> CGImage {
        stacked(
            [
                frame(page, offset: 0).cropping(to: CGRect(x: 0, y: 0, width: width, height: header))!,
                page.cropping(to: CGRect(x: 0, y: top, width: width, height: bottom - top))!,
                frame(page, offset: 0).cropping(to: CGRect(x: 0, y: viewport - footer, width: width, height: footer))!,
            ])
    }

    /// `parts` drawn top to bottom into one image.
    private func stacked(_ parts: [CGImage]) -> CGImage {
        let height = parts.reduce(0) { $0 + $1.height }
        let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        var y = height
        for part in parts {
            y -= part.height
            ctx.draw(part, in: CGRect(x: 0, y: y, width: width, height: part.height))
        }
        return ctx.makeImage()!
    }

    private func run(_ page: CGImage, _ offsets: [Int]) -> (ScrollStitcher, [ScrollStitcher.Result]) {
        var stitcher = ScrollStitcher(first: frame(page, offset: offsets[0]))
        let results = offsets.dropFirst().map { stitcher.add(frame(page, offset: $0)) }
        return (stitcher, results)
    }

    func testStitchesScrollingDownWithStickyHeaderAndFooter() {
        let page = makePage(height: 1200).makeImage()!
        let (stitcher, results) = run(page, [0, 60, 145, 145, 230, 380, 500])  // includes an unchanged frame
        XCTAssertEqual(
            results,
            [
                .extended(rows: 60), .extended(rows: 85), .unchanged,
                .extended(rows: 85), .extended(rows: 150), .extended(rows: 120),
            ])
        let result = stitcher.makeImage()!
        XCTAssertEqual(result.height, header + 500 + content + footer)
        XCTAssertTrue(pixels(result) == pixels(expected(page, from: 0, to: 500 + content)))
    }

    func testScrollingBackAndForthNeverDuplicates() {
        let page = makePage(height: 1200).makeImage()!
        let (stitcher, results) = run(page, [0, 100, 200, 120, 40, 150, 260, 180, 300])
        XCTAssertEqual(
            results,
            [
                .extended(rows: 100), .extended(rows: 100), .moved, .moved, .moved,
                .extended(rows: 60), .moved, .extended(rows: 40),
            ])
        XCTAssertTrue(pixels(stitcher.makeImage()!) == pixels(expected(page, from: 0, to: 300 + content)))
    }

    func testScrollingUpFromTheMiddleExtendsTheTop() {
        let page = makePage(height: 1200).makeImage()!
        let (stitcher, results) = run(page, [600, 520, 430, 500, 380])
        XCTAssertEqual(results, [.extended(rows: 80), .extended(rows: 90), .moved, .extended(rows: 50)])
        XCTAssertTrue(pixels(stitcher.makeImage()!) == pixels(expected(page, from: 380, to: 600 + content)))
    }

    func testScrollingTooFastAsksToScrollBackThenPicksUp() {
        let page = makePage(height: 1600).makeImage()!
        let (stitcher, results) = run(page, [0, 100, 700, 750, 180])  // 700: jumped past the viewport
        XCTAssertEqual(
            results, [.extended(rows: 100), .lost(scrollBack: .up), .lost(scrollBack: .up), .extended(rows: 80)])
        XCTAssertTrue(pixels(stitcher.makeImage()!) == pixels(expected(page, from: 0, to: 180 + content)))
    }

    func testScrollingBackFurtherThanTheLastFramePicksUpAnywhereCaptured() {
        let page = makePage(height: 1600).makeImage()!
        // Lost at 900, then back past where it was lost (300) to 40, and on down again.
        let (stitcher, results) = run(page, [0, 100, 200, 300, 900, 40, 150, 330])
        XCTAssertEqual(results[3], .lost(scrollBack: .up))
        XCTAssertEqual(results[4], .moved)
        XCTAssertEqual(results.last, .extended(rows: 30))
        XCTAssertTrue(pixels(stitcher.makeImage()!) == pixels(expected(page, from: 0, to: 330 + content)))
    }

    func testScrollingUpTooFastAsksToScrollBackDown() {
        let page = makePage(height: 1600).makeImage()!
        let (_, results) = run(page, [900, 820, 200])
        XCTAssertEqual(results, [.extended(rows: 80), .lost(scrollBack: .down)])
    }

    /// White page of text paragraphs with blank gaps: low contrast, so a loose match could pass for
    /// a real one and duplicate content.
    private func makeTextPage(height: Int) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let words = [
            "the", "quick", "brown", "fox", "jumps", "over", "lazy", "dog", "pixel", "scroll", "capture", "stitch",
        ]
        var y = height - 30, line = 0
        while y > 20 {
            let text = (0..<5).map { words[($0 * 7 + line * 5) % words.count] }.joined(separator: " ") + " \(line)"
            NSAttributedString(
                string: text, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.black]
            )
            .draw(at: CGPoint(x: 8, y: y))
            line += 1
            y -= line % 6 == 0 ? 46 : 20  // paragraph gap every 6 lines
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()!
    }

    func testTextPageBackAndForthNeverDuplicates() {
        let page = makeTextPage(height: 1400)
        let offsets = [0, 70, 163, 240, 171, 95, 30, 118, 211, 300, 377, 290, 420, 515, 600]
        let (stitcher, _) = run(page, offsets)
        XCTAssertTrue(pixels(stitcher.makeImage()!) == pixels(expected(page, from: 0, to: offsets.max()! + content)))
    }

    /// Like `frame`, but the header and footer are translucent: they show the content scrolling behind them,
    /// washed out, with fixed icons on top — so no two frames have the same bars.
    private func glassFrame(_ page: CGImage, offset: Int) -> CGImage {
        let ctx = CGContext(
            data: nil, width: width, height: viewport, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // The page runs behind the bars too: page row `offset - header` is at the top of the frame.
        let top = offset - header
        let visible = max(0, top)..<min(page.height, top + viewport)
        let slice = page.cropping(
            to: CGRect(x: 0, y: visible.lowerBound, width: width, height: visible.count))!
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: viewport))
        ctx.draw(
            slice,
            in: CGRect(
                x: 0, y: viewport - (visible.lowerBound - top) - visible.count, width: width, height: visible.count))
        for bar in [
            CGRect(x: 0, y: viewport - header, width: width, height: header),
            CGRect(x: 0, y: 0, width: width, height: footer),
        ] {
            ctx.setFillColor(CGColor(srgbRed: 0.95, green: 0.96, blue: 1, alpha: 0.75))
            ctx.fill(bar)
            ctx.setFillColor(CGColor(gray: 0.15, alpha: 1))
            ctx.fill(CGRect(x: 12, y: bar.midY - 6, width: 12, height: 12))
            ctx.fill(CGRect(x: bar.maxX - 24, y: bar.midY - 6, width: 12, height: 12))
        }
        return ctx.makeImage()!
    }

    func testTranslucentBarsAppearOnceFromTheirEndOfThePage() {
        let page = makePage(height: 1200).makeImage()!
        let offsets = [0, 60, 145, 230, 380, 500]
        var stitcher = ScrollStitcher(first: glassFrame(page, offset: 0))
        for offset in offsets.dropFirst() { _ = stitcher.add(glassFrame(page, offset: offset)) }
        let last = glassFrame(page, offset: offsets.last!)
        let expected = stacked([
            glassFrame(page, offset: 0).cropping(to: CGRect(x: 0, y: 0, width: width, height: header))!,
            page.cropping(to: CGRect(x: 0, y: 0, width: width, height: offsets.last! + content))!,
            last.cropping(to: CGRect(x: 0, y: viewport - footer, width: width, height: footer))!,
        ])
        XCTAssertEqual(stitcher.height, expected.height)
        XCTAssertTrue(pixels(stitcher.makeImage()!) == pixels(expected))
    }

    func testTranslucentBarsScrollingBackAndForthNeverDuplicates() {
        let page = makePage(height: 1200).makeImage()!
        let offsets = [0, 100, 200, 120, 40, 150, 260, 180, 300]
        var stitcher = ScrollStitcher(first: glassFrame(page, offset: 0))
        for offset in offsets.dropFirst() { _ = stitcher.add(glassFrame(page, offset: offset)) }
        let expected = stacked([
            glassFrame(page, offset: 0).cropping(to: CGRect(x: 0, y: 0, width: width, height: header))!,
            page.cropping(to: CGRect(x: 0, y: 0, width: width, height: 300 + content))!,
            glassFrame(page, offset: 300).cropping(
                to: CGRect(x: 0, y: viewport - footer, width: width, height: footer))!,
        ])
        XCTAssertTrue(pixels(stitcher.makeImage()!) == pixels(expected))
    }

    func testABarOfAnyHeightAppearsOnce() {
        header = 180  // most of the frame
        footer = 20
        let page = makePage(height: 1200).makeImage()!
        let (stitcher, _) = run(page, [0, 40, 90, 60, 130])
        XCTAssertTrue(pixels(stitcher.makeImage()!) == pixels(expected(page, from: 0, to: 130 + content)))
    }

    func testATallTranslucentBarAppearsOnce() {
        header = 160
        footer = 20
        let page = makePage(height: 1200).makeImage()!
        let offsets = [0, 50, 100, 70, 150]
        var stitcher = ScrollStitcher(first: glassFrame(page, offset: 0))
        for offset in offsets.dropFirst() { _ = stitcher.add(glassFrame(page, offset: offset)) }
        let expected = stacked([
            glassFrame(page, offset: 0).cropping(to: CGRect(x: 0, y: 0, width: width, height: header))!,
            page.cropping(to: CGRect(x: 0, y: 0, width: width, height: 150 + content))!,
            glassFrame(page, offset: 150).cropping(
                to: CGRect(x: 0, y: viewport - footer, width: width, height: footer))!,
        ])
        XCTAssertTrue(pixels(stitcher.makeImage()!) == pixels(expected))
    }

    func testSomethingChangingInPlaceIsNotAScroll() {
        let page = makePage(height: 1200).makeImage()!
        var stitcher = ScrollStitcher(first: frame(page, offset: 0))
        _ = stitcher.add(frame(page, offset: 60))
        // The same view with a block in the content redrawn, like an animation.
        let ctx = CGContext(
            data: nil, width: width, height: viewport, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(frame(page, offset: 60), in: CGRect(x: 0, y: 0, width: width, height: viewport))
        ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.8, blue: 0.4, alpha: 1))
        ctx.fill(CGRect(x: 20, y: 120, width: 120, height: 50))
        XCTAssertEqual(stitcher.add(ctx.makeImage()!), .unchanged)
    }

    /// The page from row `offset` filling the frame, under bars `top` and `bottom` rows tall that slide in over
    /// it (a header coming back, a banner), each with an icon.
    private func overlayFrame(_ page: CGImage, offset: Int, top: Int = 0, bottom: Int = 0) -> CGImage {
        let ctx = CGContext(
            data: nil, width: width, height: viewport, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(
            page.cropping(to: CGRect(x: 0, y: offset, width: width, height: viewport))!,
            in: CGRect(x: 0, y: 0, width: width, height: viewport))
        for bar in [
            CGRect(x: 0, y: viewport - top, width: width, height: top),
            CGRect(x: 0, y: 0, width: width, height: bottom),
        ] where bar.height > 0 {
            ctx.setFillColor(CGColor(srgbRed: 0.98, green: 0.98, blue: 0.98, alpha: 1))
            ctx.fill(bar)
            ctx.setFillColor(CGColor(gray: 0.2, alpha: 1))
            ctx.fill(CGRect(x: 12, y: bar.minY + 4, width: 14, height: min(14, bar.height - 8)))
        }
        return ctx.makeImage()!
    }

    func testAHeaderComingBackWhileScrollingUpIsNotCapturedAsContent() {
        let page = makePage(height: 1200).makeImage()!
        let frames = [(600, 0), (560, 0), (520, 20), (480, 40), (440, 50), (400, 50), (360, 50)]
        var stitcher = ScrollStitcher(first: overlayFrame(page, offset: frames[0].0, top: frames[0].1))
        for (offset, top) in frames.dropFirst() { _ = stitcher.add(overlayFrame(page, offset: offset, top: top)) }
        let last = overlayFrame(page, offset: 360, top: 50)
        let expected = stacked([
            last.cropping(to: CGRect(x: 0, y: 0, width: width, height: 50))!,
            page.cropping(to: CGRect(x: 0, y: 410, width: width, height: 900 - 410))!,
        ])
        XCTAssertTrue(pixels(stitcher.makeImage()!) == pixels(expected))
    }

    func testABannerComingUpWhileScrollingDownIsNotCapturedAsContent() {
        let page = makePage(height: 1200).makeImage()!
        let frames = [(0, 0), (40, 0), (80, 20), (120, 40), (160, 40), (200, 40)]
        var stitcher = ScrollStitcher(first: overlayFrame(page, offset: 0))
        for (offset, bottom) in frames.dropFirst() {
            _ = stitcher.add(overlayFrame(page, offset: offset, bottom: bottom))
        }
        let last = overlayFrame(page, offset: 200, bottom: 40)
        let expected = stacked([
            page.cropping(to: CGRect(x: 0, y: 0, width: width, height: 200 + viewport - 40))!,
            last.cropping(to: CGRect(x: 0, y: viewport - 40, width: width, height: 40))!,
        ])
        XCTAssertTrue(pixels(stitcher.makeImage()!) == pixels(expected))
    }

    /// The page from row `offset` filling the frame, drawn on by `extra` (in a y-up frame of the viewport).
    private func drawnFrame(_ page: CGImage, offset: Int, _ extra: (CGContext) -> Void) -> CGImage {
        let ctx = CGContext(
            data: nil, width: width, height: viewport, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(
            page.cropping(to: CGRect(x: 0, y: offset, width: width, height: viewport))!,
            in: CGRect(x: 0, y: 0, width: width, height: viewport))
        extra(ctx)
        return ctx.makeImage()!
    }

    /// `frames` stitched, the first one starting.
    private func stitch(_ frames: [CGImage]) -> ScrollStitcher {
        var stitcher = ScrollStitcher(first: frames[0])
        for frame in frames.dropFirst() { _ = stitcher.add(frame) }
        return stitcher
    }

    func testSidePanelsThatStayPutDontHoldUpTheMiddle() {
        let page = makePage(height: 1200).makeImage()!
        var seed: UInt64 = 5
        func rnd() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat(seed >> 40) / CGFloat(1 << 24)
        }
        let links = (0..<20).map { _ in (rnd() * 28, rnd() * 18) }
        let frames = stride(from: 0, through: 400, by: 40).map { offset in
            drawnFrame(page, offset: offset) { ctx in  // white panels at both sides with a list of links
                ctx.setFillColor(CGColor(gray: 1, alpha: 1))
                ctx.fill(CGRect(x: 0, y: 0, width: 58, height: viewport))
                ctx.fill(CGRect(x: 182, y: 0, width: 58, height: viewport))
                ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.4, blue: 0.8, alpha: 1))
                for (n, link) in links.enumerated() {
                    ctx.fill(CGRect(x: 6, y: CGFloat(10 + n * 14), width: 20 + link.0, height: 4))
                    ctx.fill(CGRect(x: 186, y: CGFloat(13 + n * 14), width: 10 + link.1, height: 4))
                }
            }
        }
        let result = stitch(frames).makeImage()!
        XCTAssertEqual(result.height, 400 + viewport)
        let middle = CGRect(x: 60, y: 0, width: 120, height: result.height)
        XCTAssertTrue(pixels(result.cropping(to: middle)!) == pixels(page.cropping(to: middle)!))
    }

    func testAPlainFrostedBarIsNotTakenForContentWhenScrollingLessThanItsHeight() {
        let page = makePage(height: 1200).makeImage()!
        let frames = stride(from: 0, through: 120, by: 20).map { offset in
            drawnFrame(page, offset: offset) { ctx in  // the bottom 40 rows, nothing on it
                ctx.setFillColor(CGColor(srgbRed: 0.95, green: 0.96, blue: 1, alpha: 0.75))
                ctx.fill(CGRect(x: 0, y: 0, width: width, height: 40))
            }
        }
        let expected = stacked([
            page.cropping(to: CGRect(x: 0, y: 0, width: width, height: 120 + viewport - 40))!,
            frames.last!.cropping(to: CGRect(x: 0, y: viewport - 40, width: width, height: 40))!,
        ])
        XCTAssertTrue(pixels(stitch(frames).makeImage()!) == pixels(expected))
    }

    func testContentThatKeepsChangingIsCapturedOnceAndHoldsNothingUp() {
        let page = makePage(height: 1200).makeImage()!
        let frames = stride(from: 0, through: 360, by: 40).map { offset in
            drawnFrame(page, offset: offset) { ctx in  // page rows 400 ..< 440, a new color in every frame
                let shade = CGFloat(offset % 200) / 200
                ctx.setFillColor(CGColor(srgbRed: shade, green: 1 - shade, blue: 0.5, alpha: 1))
                ctx.fill(CGRect(x: 0, y: viewport - (440 - offset), width: width, height: 40))
            }
        }
        let result = stitch(frames).makeImage()!
        XCTAssertEqual(result.height, 360 + viewport)
        func rows(_ image: CGImage, _ range: Range<Int>) -> [UInt8] {
            pixels(image.cropping(to: CGRect(x: 0, y: range.lowerBound, width: width, height: range.count))!)
        }
        XCTAssertTrue(rows(result, 0..<400) == rows(page, 0..<400))
        XCTAssertTrue(rows(result, 440..<660) == rows(page, 440..<660))
    }

    /// A page with blank rows `blank`: rows nothing can confirm moved, like the inside of a table cell.
    private func pageWithBlankRows(_ blank: Range<Int>) -> CGImage {
        let ctx = makePage(height: 1200)
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 1200 - blank.upperBound, width: width, height: blank.count))
        return ctx.makeImage()!
    }

    func testBlankRowsCarriedPastTheMiddleInOneStepAreStillCaptured() {
        // Taller than the steps, so a frame never shows anything else in their place: they can't be confirmed.
        let page = pageWithBlankRows(235..<360)
        // At 60 the blank rows have just come in at the bottom; the step to 180 takes them past the middle.
        let (stitcher, _) = run(page, [0, 60, 180, 220, 260])
        XCTAssertTrue(pixels(stitcher.makeImage()!) == pixels(expected(page, from: 0, to: 260 + content)))
    }

    func testRowsThatWentByUntakenAskToScrollBackThenAreCaptured() {
        let page = pageWithBlankRows(235..<250)
        // The blank rows come in at 60; the step to 240 carries them under the header before they could be
        // taken, so the next frame asks to scroll back; back at 200 they're in view again.
        let (stitcher, results) = run(page, [0, 60, 240, 280, 200, 240, 320])
        XCTAssertEqual(results[2], .lost(scrollBack: .up))
        XCTAssertTrue(pixels(stitcher.makeImage()!) == pixels(expected(page, from: 0, to: 320 + content)))
    }

    func testAFewWordsOnAnEmptyPageAreEnoughToFollow() {
        // White page with one small mark, a different gray in every row like the slices of a word: too little
        // to count against the whole frame.
        let ctx = CGContext(
            data: nil, width: width, height: 1200, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: 1200))
        var seed: UInt64 = 9
        for row in 0..<30 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            ctx.setFillColor(CGColor(gray: 0.25 + CGFloat(seed >> 40) / CGFloat(1 << 24) * 0.6, alpha: 1))
            ctx.fill(CGRect(x: 20, y: 1200 - 621 - row, width: 6, height: 1))
        }
        let page = ctx.makeImage()!
        let (stitcher, results) = run(page, Array(stride(from: 600, through: 450, by: -6)))
        XCTAssertFalse(results.contains(.unchanged))
        XCTAssertTrue(pixels(stitcher.makeImage()!) == pixels(expected(page, from: 450, to: 600 + content)))
    }

    func testOversizedFirstFrameIsAlreadyFull() throws {
        let frame = makePage(height: ScrollStitcher.maxHeight + 1).makeImage()!
        let stitcher = ScrollStitcher(first: frame)
        XCTAssertTrue(stitcher.isFull)
        XCTAssertEqual(stitcher.height, ScrollStitcher.maxHeight)
        XCTAssertEqual(try XCTUnwrap(stitcher.makeImage()).height, ScrollStitcher.maxHeight)
    }

    func testStopsAtMaximumHeightInEitherDirectionKeepingBothBars() throws {
        let limit = ScrollStitcher.maxHeight
        let page = makePage(height: limit + viewport).makeImage()!
        for down in [true, false] {
            let start = down ? 0 : limit
            let offsets = stride(from: start, through: down ? limit : 0, by: down ? 143 : -143)
            var (stitcher, _) = run(page, Array(offsets))
            XCTAssertTrue(stitcher.isFull)
            XCTAssertEqual(stitcher.add(frame(page, offset: start)), .full)
            XCTAssertEqual(stitcher.height, limit)
            XCTAssertEqual(stitcher.parts.reduce(0) { $0 + $1.height }, limit)
            let result = try XCTUnwrap(stitcher.makeImage())
            XCTAssertEqual(result.height, limit)
            let first = down ? 0 : start + viewport - limit
            XCTAssertTrue(pixels(result) == pixels(expected(page, from: first, to: first + limit - header - footer)))
        }
    }
}
