import AppKit
import SniprCore
import Synchronization
import XCTest
@testable import SniprKit

@MainActor
final class ScrollStitchingTests: XCTestCase {
    private typealias Frame = RegionFrameStream.Frame

    private func frame(width: Int = 40, height: Int = 30) -> Frame {
        let image = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            .makeImage()!
        return Frame(image: image)
    }

    func testShorterViewportsRequestFasterCapture() {
        XCTAssertEqual(RegionFrameStream.frameRate(forHeight: 400), 60)
        XCTAssertEqual(RegionFrameStream.frameRate(forHeight: 400.5), 30)
        XCTAssertEqual(RegionFrameStream.frameRate(forHeight: 800), 30)
        XCTAssertEqual(RegionFrameStream.frameRate(forHeight: 800.5), 20)
    }

    func testPreviewGrowsUpFromSelectionBorderThenMovesDownAtScreenLimit() throws {
        _ = NSApplication.shared
        let screen = try XCTUnwrap(NSScreen.main)
        let region = CGRect(
            x: screen.visibleFrame.minX + 30, y: screen.visibleFrame.midY.rounded(), width: 200, height: 80)
        let panel = ScrollPreviewPanel(region: ScreenRegion(screen: screen, frame: region))
        defer { panel.close() }
        let initial = panel.frame
        XCTAssertEqual(initial.minX, (region.maxX + RegionChrome.Border.selection.width + 12).rounded())
        panel.update(parts: [], pixelWidth: 200, pixelHeight: 120, scale: 1, status: "", warning: false)
        XCTAssertEqual(panel.frame.minX, initial.minX)
        let borderBottom = region.minY - RegionChrome.Border.selection.width
        XCTAssertEqual(panel.frame.minY, borderBottom)
        XCTAssertGreaterThan(panel.frame.height, initial.height)

        let tall = Int(screen.visibleFrame.height * 1.3)
        panel.update(parts: [], pixelWidth: 200, pixelHeight: tall, scale: 1, status: "", warning: false)
        let pinned = panel.frame
        XCTAssertLessThan(pinned.minY, borderBottom)
        XCTAssertEqual(pinned.maxY, screen.visibleFrame.maxY - 8, accuracy: 0.001)
        panel.update(parts: [], pixelWidth: 200, pixelHeight: tall + 20, scale: 1, status: "", warning: false)
        XCTAssertEqual(panel.frame.maxY, pinned.maxY)
        XCTAssertEqual(panel.frame.minY, pinned.minY)
    }

    func testScrollingBlocksNewCapturesUntilCancelled() throws {
        _ = NSApplication.shared
        let preferences = Preferences(store: MemoryStore())
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let coordinator = CaptureCoordinator(
            preferences: preferences, toolPreferences: ToolPreferences(store: MemoryStore()),
            history: CaptureHistory(directory: directory, preferences: preferences),
            pins: PinManager(preferences: preferences), hotKeys: HotKeyCenter(), showSettings: { XCTFail() })
        let screen = try XCTUnwrap(NSScreen.main)
        let region = ScreenRegion(screen: screen, localFrame: CGRect(x: 20, y: 20, width: 200, height: 80))
        var active: ScrollingCaptureSession?
        XCTAssertTrue(coordinator.canBeginCapture)
        coordinator.beginScrollingCapture(in: region) { active = $0 }
        let first = try XCTUnwrap(active)
        XCTAssertFalse(coordinator.canBeginCapture)
        coordinator.beginAreaCapture(.image, after: 60)
        coordinator.beginScrollingCapture(in: region) { _ in XCTFail("Replaced active capture") }
        first.cancel()
        XCTAssertTrue(coordinator.canBeginCapture)
    }

    func testFramesAreStitchedInOrderAndUnchangedOnesShowNothingNew() async {
        let (frames, continuation) = AsyncThrowingStream.makeStream(of: Frame.self)
        continuation.yield(frame())
        continuation.yield(frame())  // the same content again
        continuation.finish()
        let updates = Mutex<[ScrollingCaptureSession.Preview]>([])
        let result = await ScrollingCaptureSession.stitch(
            frames, scale: 2, onPreview: { preview in updates.withLock { $0.append(preview) } },
            onFailure: { XCTFail("\($0)") })
        let previews = updates.withLock { $0 }
        XCTAssertEqual(previews.count, 1)
        XCTAssertEqual(previews.first?.pixelHeight, 30)
        XCTAssertEqual(previews.first?.isWarning, false)
        XCTAssertEqual(previews.first?.isFull, false)
        let image = await result?.makeImage()
        XCTAssertEqual(image?.width, 40)
        XCTAssertEqual(image?.height, 30)
    }

    /// Only the middle frame overlaps both ends, so skipping it would break the stitch.
    private func scrollingFrames() -> AsyncThrowingStream<Frame, Error> {
        let page = CGContext(
            data: nil, width: 200, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        page.setFillColor(gray: 0, alpha: 1)
        page.fill(CGRect(x: 0, y: 0, width: 200, height: 120))
        page.setFillColor(gray: 1, alpha: 1)
        for y in 0..<120 { page.fill(CGRect(x: 0, y: y, width: 24 + y, height: 1)) }
        let image = page.makeImage()!
        let (frames, continuation) = AsyncThrowingStream.makeStream(of: Frame.self)
        for y in [0, 30, 60] {
            continuation.yield(Frame(image: image.cropping(to: CGRect(x: 0, y: y, width: 200, height: 60))!))
        }
        continuation.finish()
        return frames
    }

    func testFinishingIncludesAllQueuedFrames() async {
        let heights = Mutex<[Int]>([])
        let result = await ScrollingCaptureSession.stitch(
            scrollingFrames(), scale: 1, onPreview: { preview in heights.withLock { $0.append(preview.pixelHeight) } },
            onFailure: { XCTFail("Unexpected failure: \($0)") })
        XCTAssertEqual(heights.withLock { $0 }, [60, 90, 120])
        let image = await result?.makeImage()
        XCTAssertEqual(image?.height, 120)
    }

    func testBusyPanelSkipsIntermediatePreviewsButExportsEveryFrame() async {
        let feed = ScrollingCaptureSession.PreviewFeed()
        let result = await ScrollingCaptureSession.stitch(
            scrollingFrames(), scale: 1, onPreview: { feed.continuation.yield($0) },
            onFailure: { XCTFail("Unexpected failure: \($0)") })
        feed.continuation.finish()
        var heights: [Int] = []
        await feed.display { heights.append($0.pixelHeight) }
        XCTAssertEqual(heights, [120])
        let image = await result?.makeImage()
        XCTAssertEqual(image?.height, 120)
    }

    func testPreviewRefreshShowsLastUpdateEvenWhenScrollingStops() async {
        let feed = ScrollingCaptureSession.PreviewFeed()
        func send(height: Int) {
            feed.continuation.yield(
                .init(parts: [], pixelWidth: 200, pixelHeight: height, status: "", isWarning: false, isFull: false))
        }
        send(height: 60)
        var heights: [Int] = []
        let start = ContinuousClock.now
        await feed.display { preview in
            heights.append(preview.pixelHeight)
            if heights.count == 1 {
                send(height: 90)
                send(height: 120)
                feed.continuation.finish()
            } else {
                XCTAssertGreaterThanOrEqual(start.duration(to: .now), .seconds(1.0 / 30))
            }
        }
        XCTAssertEqual(heights, [60, 120])
    }

    func testFullPreviewIgnoresQueuedFramesAndLateFailureButStillExports() async throws {
        struct LateFailure: Error {}
        let (frames, continuation) = AsyncThrowingStream.makeStream(of: Frame.self)
        let limit = ScrollStitcher.maxHeight
        continuation.yield(frame(height: limit + 1))
        continuation.yield(frame(height: limit + 1))
        continuation.finish(throwing: LateFailure())
        let updates = Mutex<[ScrollingCaptureSession.Preview]>([])
        let result = await ScrollingCaptureSession.stitch(
            frames, scale: 2, onPreview: { preview in updates.withLock { $0.append(preview) } },
            onFailure: { XCTFail("Failure after reaching the limit: \($0)") })
        let previews = updates.withLock { $0 }
        XCTAssertEqual(previews.count, 1)
        let last = try XCTUnwrap(previews.last)
        XCTAssertTrue(last.isFull)
        XCTAssertTrue(last.isWarning)
        XCTAssertEqual(last.pixelHeight, limit)
        XCTAssertEqual(last.parts.reduce(0) { $0 + $1.height }, limit)
        let image = await result?.makeImage()
        XCTAssertEqual(image?.height, limit)
    }

    func testCancellingAtTheLimitDiscardsTheFullPreview() async {
        let (frames, continuation) = AsyncThrowingStream.makeStream(of: Frame.self)
        continuation.yield(frame(height: ScrollStitcher.maxHeight))
        continuation.finish()
        let stitching = Task {
            await ScrollingCaptureSession.stitch(
                frames, scale: 1,
                onPreview: { preview in
                    XCTAssertTrue(preview.isFull)
                    withUnsafeCurrentTask { $0?.cancel() }
                }, onFailure: { XCTFail("Unexpected failure: \($0)") })
        }
        let result = await stitching.value
        XCTAssertNil(result)
    }

    func testCancellingAfterTheFirstPreviewDiscardsTheRestAndReturnsNoImage() async {
        let frames = scrollingFrames()
        let previews = Mutex(0)
        let stitching = Task {
            await ScrollingCaptureSession.stitch(
                frames, scale: 2,
                onPreview: { _ in
                    previews.withLock { $0 += 1 }
                    withUnsafeCurrentTask { $0?.cancel() }
                }, onFailure: { XCTFail("Unexpected failure: \($0)") })
        }
        let result = await stitching.value
        XCTAssertEqual(previews.withLock { $0 }, 1)
        XCTAssertNil(result)
    }

    func testAFailingStreamIsReportedAndKeepsWhatWasStitched() async {
        struct Lost: Error {}
        let (frames, continuation) = AsyncThrowingStream.makeStream(of: Frame.self)
        continuation.yield(frame())
        continuation.finish(throwing: Lost())
        var failures = 0
        let result = await ScrollingCaptureSession.stitch(
            frames, scale: 2, onPreview: { _ in },
            onFailure: { _ in failures += 1 })
        XCTAssertEqual(failures, 1)
        XCTAssertNotNil(result)
    }
}
