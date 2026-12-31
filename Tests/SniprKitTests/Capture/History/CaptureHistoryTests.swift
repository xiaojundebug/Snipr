import AppKit
import SniprCore
import XCTest
@testable import SniprKit

@MainActor
final class CaptureHistoryTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let preferences = Preferences(store: MemoryStore())

    override func tearDown() async throws {
        await CaptureHistory.flush()
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
    }

    private func makeHistory() -> CaptureHistory { CaptureHistory(directory: directory, preferences: preferences) }

    /// A finished capture from a canvas with a rectangle drawn in its region.
    private func annotatedCapture() -> FinishedCapture {
        let canvas = CanvasHarness()
        canvas.selectRegion(CGRect(x: 100, y: 100, width: 200, height: 150))
        canvas.use(.rect)
        canvas.drag(from: CGPoint(x: 120, y: 120), to: CGPoint(x: 200, y: 180))
        return canvas.canvas!.finishedCapture()!
    }

    func testCaptureKeepsTheRegionWithoutAnnotationsAndTheAnnotationsMovedToIt() throws {
        let capture = annotatedCapture()
        XCTAssertEqual(capture.source.pointSize, CGSize(width: 200, height: 150))
        XCTAssertEqual(capture.image.pointSize, capture.source.pointSize)
        guard case let .rect(rect) = try XCTUnwrap(capture.annotations.first).kind else { return XCTFail() }
        XCTAssertEqual(rect.box.boundingBox, CGRect(x: 20, y: 20, width: 80, height: 60))
    }

    func testAnEntryCanBeEditedAgainAfterRelaunch() async throws {
        let capture = annotatedCapture()
        makeHistory().record(capture)

        let reloaded = makeHistory()
        let entry = try XCTUnwrap(reloaded.listed.first)
        let loaded = try await reloaded.capture(entry.id)
        let again = try XCTUnwrap(loaded)
        XCTAssertEqual(again.annotations, capture.annotations)
        XCTAssertEqual(again.source.pointSize, capture.source.pointSize)
        let thumbnail = await reloaded.thumbnail(entry)
        XCTAssertNotNil(thumbnail)
    }

    func testPixelGridSurvivesResizingCroppingAndHistoryReload() async throws {
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil, width: 80, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        for y in 0..<64 {
            for x in 0..<80 {
                ctx.setFillColor(red: CGFloat(x * 3) / 255, green: CGFloat(y * 4) / 255, blue: 0, alpha: 1)
                ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
        let bounds = CGRect(x: 0, y: 0, width: 40, height: 32)
        let source = SourceImage(image: try XCTUnwrap(ctx.makeImage()), pointSize: bounds.size)
        let region = CGRect(x: 3.5, y: 4, width: 30, height: 25.5)
        for block in [CGFloat(5), 7] {
            let marks = [Annotation(.mosaic(.init(.rect(bounds), effect: .pixelate(block: block))))]
            func preview(_ rect: CGRect) throws -> CGImage {
                try XCTUnwrap(
                    ImageComposer.compose(source: source, region: rect, annotations: marks, layout: .standard))
            }
            let full = try preview(bounds)
            let cropped = try preview(region)
            let moved = try preview(region.offsetBy(dx: 1.5, dy: -2))
            let center = try XCTUnwrap(PixelColor(in: full, x: 30, y: 30))
            XCTAssertNotEqual(center, PixelColor(in: source.image, x: 30, y: 30))
            let aligned = try preview(CGRect(x: block, y: 32 - 4 * block, width: 3 * block, height: 3 * block))
            let local = 30 - Int(2 * block)
            XCTAssertEqual(center, PixelColor(in: aligned, x: local, y: local))
            XCTAssertEqual(center, PixelColor(in: cropped, x: 23, y: 25))
            XCTAssertEqual(center, PixelColor(in: moved, x: 20, y: 21))
            let capture = try XCTUnwrap(FinishedCapture(canvas: source, region: region, annotations: marks))
            let id = try XCTUnwrap(makeHistory().record(capture))
            let loaded = try await makeHistory().capture(id)
            let reopened = try XCTUnwrap(loaded)
            let edited = try XCTUnwrap(
                FinishedCapture(
                    source: reopened.source, annotations: reopened.annotations, gridOrigin: reopened.gridOrigin))
            for (x, y) in [(0, 0), (3, 5), (23, 25), (59, 50)] {
                let expected = try XCTUnwrap(PixelColor(in: cropped, x: x, y: y))
                for result in [capture, reopened, edited] {
                    XCTAssertEqual(PixelColor(in: result.image.cgImage, x: x, y: y), expected)
                }
            }
        }
    }

    func testMissingSourceThrowsWhileTheEntryIsStillListed() async throws {
        let history = makeHistory()
        let id = try XCTUnwrap(history.record(annotatedCapture()))
        await CaptureHistory.flush()
        try FileManager.default.removeItem(at: directory.appendingPathComponent(id.uuidString + "/source.png"))
        do {
            _ = try await history.capture(id)
            XCTFail("A broken snapshot is not a cancelled read")
        } catch let error as CocoaError {
            XCTAssertEqual(error.code, .fileReadCorruptFile)
        }
    }

    func testReadsWaitForTheQueuedWriteButDiscardADeletedRevision() async throws {
        let history = makeHistory(), original = annotatedCapture()
        let id = try XCTUnwrap(history.record(original))
        let entry = try XCTUnwrap(history.listed.first)
        let loaded = try await history.capture(id)
        XCTAssertEqual(loaded?.annotations, original.annotations)

        let opening = Task.immediate { try await history.capture(id) }
        let preview = Task.immediate { await history.thumbnail(entry) }
        history.delete(entry)
        let deleted = try await opening.value
        let thumbnail = await preview.value
        XCTAssertNil(deleted)
        XCTAssertNil(thumbnail)
    }

    func testEditingReplacesOnlyTheVersionThatWasOpened() throws {
        let history = makeHistory()
        let original = try XCTUnwrap(history.record(annotatedCapture()))
        history.record(annotatedCapture())
        let replacement = try XCTUnwrap(history.record(annotatedCapture(), replacing: original))
        XCTAssertEqual(history.listed.count, 2)
        XCTAssertEqual(history.listed.first?.id, replacement)
        let fromOldPin = try XCTUnwrap(history.record(annotatedCapture(), replacing: original))
        XCTAssertEqual(makeHistory().listed.prefix(2).map(\.id), [fromOldPin, replacement])
        history.clear()
        history.record(annotatedCapture(), replacing: replacement)
        XCTAssertEqual(makeHistory().listed.count, 1)
    }

    func testLoweringTheLimitKeepsTheNewestCapturesUntilDisabled() async {
        preferences.historyLimit = 2
        let history = makeHistory()
        let capture = annotatedCapture()
        for _ in 0..<3 { history.record(capture) }
        XCTAssertEqual(history.listed.count, 2)
        let newest = history.listed[0].id
        preferences.historyLimit = 1
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        XCTAssertEqual(history.listed.map(\.id), [newest])

        preferences.historyLimit = 0
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        await CaptureHistory.flush()
        XCTAssertTrue(history.listed.isEmpty)
        XCTAssertNil(history.record(capture))
        XCTAssertTrue(makeHistory().listed.isEmpty)
    }

    func testTypingALargerLimitNeverTrimsToAnIntermediateValue() async {
        let history = makeHistory()
        let capture = annotatedCapture()
        history.record(capture)
        history.record(capture)
        let original = preferences.historyLimit
        var edit = HistoryLimitEdit()
        for text in ["", "1", "10", "100"] {
            edit.draft = text
            XCTAssertEqual(edit.proposedLimit, Int(text), "the stepper follows the draft, not the old limit")
            await CaptureHistory.flush()
            XCTAssertEqual(preferences.historyLimit, original)
            XCTAssertEqual(history.listed.count, 2)
        }
        edit.submit(to: preferences, history: history)
        XCTAssertEqual(preferences.historyLimit, 100)
        XCTAssertNil(edit.draft)
        XCTAssertEqual(history.listed.count, 2)
    }

    func testDisablingHistoryWaitsForConfirmationOnlyIfThereAreCaptures() async {
        let history = makeHistory()
        preferences.historyLimit = 1
        history.record(annotatedCapture())
        var edit = HistoryLimitEdit(draft: "0")
        edit.submit(to: preferences, history: history)
        XCTAssertTrue(edit.confirmsDisable)
        XCTAssertEqual(history.listed.count, 1)
        XCTAssertNil(edit.draft)
        edit.confirmsDisable = false  // Cancel, followed by focus loss.
        edit.submit(to: preferences, history: history)
        await CaptureHistory.flush()
        XCTAssertEqual(preferences.historyLimit, 1)
        XCTAssertEqual(history.listed.count, 1)

        history.clear()
        edit.draft = "0"
        edit.submit(to: preferences, history: history)
        XCTAssertFalse(edit.confirmsDisable)
        XCTAssertEqual(preferences.historyLimit, 0)
    }

    func testInvalidHistoryLimitsRevertRatherThanDisableHistory() {
        let history = makeHistory()
        let original = preferences.historyLimit
        var edit = HistoryLimitEdit()
        for text in ["", "-1", "abc", "1.5"] {
            edit.draft = text
            edit.submit(to: preferences, history: history)
            XCTAssertNil(edit.draft)
            XCTAssertEqual(preferences.historyLimit, original)
        }
        edit.draft = " 123 "
        edit.submit(to: preferences, history: history)
        XCTAssertEqual(preferences.historyLimit, Preferences.historyLimits.upperBound)
    }

    func testHistoryOffDoesNotCreateAnyFilesEvenForAPin() async throws {
        preferences.historyLimit = 0
        let history = makeHistory()
        let capture = annotatedCapture()
        XCTAssertNil(history.record(capture))
        let manager = PinManager(preferences: preferences)
        let pin = PinWindow(
            capture: capture, frame: .init(origin: .zero, size: capture.image.pointSize), manager: manager)
        var opened: FinishedCapture?
        manager.edit = { capture, _, _ in opened = capture }
        pin.edit()
        XCTAssertEqual(opened?.annotations, capture.annotations)
        await CaptureHistory.flush()
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testPinEditsTheDisplayedSnapshotAfterReplacementAndClear() throws {
        let history = makeHistory(), manager = PinManager(preferences: preferences)
        let capture = annotatedCapture()
        let id = try XCTUnwrap(history.record(capture))
        let pin = PinWindow(
            capture: capture, captureID: id, frame: .init(origin: .zero, size: capture.image.pointSize),
            manager: manager)
        history.record(FinishedCapture(capture.source), replacing: id)
        var opened: FinishedCapture?
        manager.edit = { capture, _, _ in opened = capture }
        history.clear()
        pin.edit()
        XCTAssertEqual(opened?.annotations, capture.annotations)
        XCTAssertTrue(makeHistory().listed.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent(id.uuidString).path))
    }

    func testFailedCopyKeepsEditorAndOriginalRevisionUntilRetry() async throws {
        let history = makeHistory(), original = annotatedCapture()
        let id = try XCTUnwrap(history.record(original))
        weak var copyingWindow: NSWindow?
        var attempts = 0
        let coordinator = CaptureCoordinator(
            preferences: preferences, toolPreferences: ToolPreferences(store: MemoryStore()), history: history,
            pins: PinManager(preferences: preferences), hotKeys: HotKeyCenter(), showSettings: {},
            copyImage: { _ in
                XCTAssertEqual(copyingWindow?.isVisible, false)
                attempts += 1
                return attempts == 2
            })
        let editor = ImageEditor(original, from: .history, historyID: id, coordinator: coordinator)
        editor.show()
        let view = try XCTUnwrap(editor.canvas)
        let window = try XCTUnwrap(view.window)
        copyingWindow = window
        defer { if window.isVisible { editor.cancel() } }
        editor.finish(.copy, from: view)
        XCTAssertTrue(window.isVisible)
        XCTAssertEqual(view.document.items, original.annotations)
        XCTAssertEqual(history.listed.map(\.id), [id])
        editor.finish(.copy, from: view)
        XCTAssertFalse(window.isVisible)
        XCTAssertEqual(attempts, 2)
        XCTAssertEqual(history.listed.count, 1)
        let newID = try XCTUnwrap(history.listed.first?.id)
        XCTAssertNotEqual(newID, id)
        let saved = try await history.capture(newID)
        XCTAssertEqual(saved?.annotations, original.annotations)
    }

    func testFailedScrollingCopyOpensTheResultInAnEditorWithoutRecordingIt() async throws {
        let history = makeHistory(), capture = FinishedCapture(annotatedCapture().source)
        let coordinator = CaptureCoordinator(
            preferences: preferences, toolPreferences: ToolPreferences(store: MemoryStore()), history: history,
            pins: PinManager(preferences: preferences), hotKeys: HotKeyCenter(), showSettings: {},
            copyImage: { _ in false })
        let existing = Set(NSApp.windows)
        coordinator.deliver(capture, as: .copy)
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let window = try XCTUnwrap(
            NSApp.windows.first { !existing.contains($0) && $0.isVisible && $0.firstResponder is CanvasView })
        defer { withExtendedLifetime(coordinator) { window.close() } }
        let canvas = try XCTUnwrap(window.firstResponder as? CanvasView)
        XCTAssertEqual(canvas.finishedCapture()?.source.pointSize, capture.source.pointSize)
        XCTAssertTrue(history.listed.isEmpty)
    }

    func testCancelledOrFailedSaveLeavesOriginalHistoryUntilSuccessfulRetry() async throws {
        let history = makeHistory(), original = annotatedCapture()
        let id = try XCTUnwrap(history.record(original))
        let capture = FinishedCapture(original.source)
        let coordinator = CaptureCoordinator(
            preferences: preferences, toolPreferences: ToolPreferences(store: MemoryStore()), history: history,
            pins: PinManager(preferences: preferences), hotKeys: HotKeyCenter(), showSettings: {})
        let loaded = try await history.capture(id)
        XCTAssertNotNil(loaded)
        XCTAssertFalse(
            coordinator.copyOrSave(capture, as: .save, replacing: id) { image, _ in
                (try? ImageSaver.write(image, to: nil)) == true
            })
        XCTAssertEqual(history.listed.map(\.id), [id])
        let blocked = directory.appendingPathComponent("index.json/not-a-directory.png")
        XCTAssertFalse(
            coordinator.copyOrSave(capture, as: .save, replacing: id) { image, _ in
                do {
                    return try ImageSaver.write(image, to: blocked)
                } catch {
                    return false
                }
            })
        let unchanged = try await makeHistory().capture(id)
        XCTAssertEqual(unchanged?.annotations, original.annotations)
        preferences.saveDirectory = directory
        preferences.askWhereToSave = false
        XCTAssertTrue(coordinator.copyOrSave(capture, as: .save, replacing: id))
        let saved = try XCTUnwrap(
            FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil).first {
                $0.pathExtension == "png"
            })
        XCTAssertNotNil(NSImage(contentsOf: saved))
        let reloaded = makeHistory()
        XCTAssertEqual(reloaded.listed.count, 1)
        let savedEntry = try XCTUnwrap(reloaded.listed.first)
        let savedCapture = try await reloaded.capture(savedEntry.id)
        XCTAssertTrue(try XCTUnwrap(savedCapture).annotations.isEmpty)
    }

    func testLaunchAndClearRemoveOnlyUnindexedSnapshotFolders() async throws {
        let fm = FileManager.default, history = makeHistory()
        let id = try XCTUnwrap(history.record(annotatedCapture()))
        await CaptureHistory.flush()
        let current = directory.appendingPathComponent(id.uuidString)
        func duplicate(_ name: String = UUID().uuidString) throws -> URL {
            let target = directory.appendingPathComponent(name)
            try fm.copyItem(at: current, to: target)
            return target
        }
        let orphan = try duplicate(), incomplete = try duplicate()
        try fm.removeItem(at: incomplete.appendingPathComponent("source.png"))
        let other = try duplicate("not-a-snapshot"), mixed = try duplicate()
        try Data().write(to: mixed.appendingPathComponent("keep.txt"))
        let linkedFile = try duplicate()
        let source = linkedFile.appendingPathComponent("source.png")
        try fm.removeItem(at: source)
        try fm.createSymbolicLink(at: source, withDestinationURL: current.appendingPathComponent("source.png"))
        let link = directory.appendingPathComponent(UUID().uuidString)
        try fm.createSymbolicLink(at: link, withDestinationURL: other)
        let reloaded = makeHistory()
        await CaptureHistory.flush()
        XCTAssertFalse(fm.fileExists(atPath: orphan.path))
        XCTAssertFalse(fm.fileExists(atPath: incomplete.path))
        let loaded = try await reloaded.capture(id)
        XCTAssertNotNil(loaded)
        let late = try duplicate()
        reloaded.clear()
        await CaptureHistory.flush()
        XCTAssertFalse(fm.fileExists(atPath: late.path))
        XCTAssertFalse(fm.fileExists(atPath: current.path))
        for url in [other, mixed, link, linkedFile] { XCTAssertTrue(fm.fileExists(atPath: url.path)) }
    }

    func testCleanupProtectsOldSnapshotsAfterRebuildingMissingIndex() async throws {
        let history = makeHistory(), capture = annotatedCapture()
        let id = try XCTUnwrap(history.record(capture))
        await CaptureHistory.flush()
        let source = directory.appendingPathComponent(id.uuidString).appendingPathComponent("source.png")
        try FileManager.default.removeItem(at: directory.appendingPathComponent("index.json"))
        let missing = makeHistory()
        missing.clear()
        missing.record(capture)
        let recovered = makeHistory()
        XCTAssertEqual(recovered.listed.count, 1)
        recovered.clear()
        await CaptureHistory.flush()
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }

    func testCleanupPreservesSnapshotsWithDamagedIndexEvenAfterRecovery() async throws {
        let history = makeHistory(), capture = annotatedCapture()
        let id = try XCTUnwrap(history.record(capture))
        await CaptureHistory.flush()
        let source = directory.appendingPathComponent(id.uuidString).appendingPathComponent("source.png")
        let index = directory.appendingPathComponent("index.json")
        try Data("[broken".utf8).write(to: index)
        let damaged = makeHistory()
        damaged.record(capture)
        await CaptureHistory.flush()
        let recovered = makeHistory()
        recovered.clear()
        await CaptureHistory.flush()
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }

    func testDamagedIndexIsNotOverwrittenAtLaunch() async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("index.json"), bytes = Data("[broken".utf8)
        try bytes.write(to: url)
        let history = makeHistory()
        await CaptureHistory.flush()
        XCTAssertTrue(history.listed.isEmpty)
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        history.record(annotatedCapture())
        await CaptureHistory.flush()
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        XCTAssertTrue(files.contains { $0 != url && (try? Data(contentsOf: $0)) == bytes })
        XCTAssertEqual(makeHistory().listed.count, 1)
    }

    func testFailedReplacementDoesNotLoseThePreviousCaptureOrPoisonTheNextWrite() async throws {
        let history = makeHistory(), capture = annotatedCapture()
        let id = try XCTUnwrap(history.record(capture))
        await CaptureHistory.flush()
        let invalid = CapturedImage(cgImage: capture.image.cgImage, scale: .nan)
        history.record(FinishedCapture(invalid), replacing: id)
        history.record(capture)
        await CaptureHistory.flush()
        let reloaded = makeHistory()
        XCTAssertEqual(history.listed, reloaded.listed)
        XCTAssertEqual(reloaded.listed.count, 2)
        let restored = try await reloaded.capture(id)
        XCTAssertEqual(restored?.annotations, capture.annotations)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 3)
    }

    func testDeleteAndClearRemoveOnlyCommittedSnapshots() async throws {
        let history = makeHistory(), capture = annotatedCapture()
        history.record(capture)
        history.record(capture)
        history.delete(history.listed[1])
        XCTAssertEqual(makeHistory().listed.count, 1)
        history.clear()
        await CaptureHistory.flush()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["index.json"])
    }
}
