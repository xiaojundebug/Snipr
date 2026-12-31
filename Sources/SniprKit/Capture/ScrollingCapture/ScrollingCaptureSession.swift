import AppKit
import Carbon.HIToolbox
import SniprCore

/// Streams a region, previews the stitched image and delivers the result.
/// One background task owns the stitcher and processes frames in order.
final class ScrollingCaptureSession {
    private unowned let coordinator: CaptureCoordinator
    private let hotKeys: HotKeyCenter
    private let region: ScreenRegion
    private var frameStream: RegionFrameStream?
    private let dimWindows: [RegionIndicatorWindow]
    private let panel: ScrollPreviewPanel
    /// The completed task retains the final preview, not the stitcher.
    private var stitching: Task<Preview?, Never>?
    private var previewing: Task<Void, Never>?
    private var starting: Task<Void, Never>?
    private var isFinished = false
    /// Esc cancels. While scrolling, another app is frontmost and gets the keyboard, so Esc is
    /// registered as a global hotkey (no extra permission needed) for the duration of the capture.
    private var escapeHotKey: HotKeyCenter.Registration?

    init(region: ScreenRegion, hotKeys: HotKeyCenter, coordinator: CaptureCoordinator) {
        self.coordinator = coordinator
        self.hotKeys = hotKeys
        self.region = region
        dimWindows = NSScreen.screens.map { RegionIndicatorWindow(screen: $0, region: region, border: .selection) }
        panel = ScrollPreviewPanel(region: region)
        panel.onCancel = { [weak self] in self?.cancel() }
        panel.onOutput = { [weak self] action in self?.finish(action) }
    }

    func begin() {
        dimWindows.forEach { $0.orderFrontRegardless() }
        panel.orderFrontRegardless()
        escapeHotKey = hotKeys.register(KeyCombo(keyCode: UInt32(kVK_Escape), modifiers: 0)) { [weak self] in
            self?.cancel()
        }
        if escapeHotKey == nil { Log.capture.error("failed to register scrolling capture escape shortcut") }
        let frameStream = RegionFrameStream()
        self.frameStream = frameStream
        let previews = PreviewFeed()
        previewing = Task { [weak self] in
            await previews.display { self?.show($0) }
        }
        let onFailure: @MainActor (Error) -> Void = { [weak self] in self?.fail($0) }
        stitching = Task.detached(priority: .userInitiated) { [frames = frameStream.frames, scale = region.scale] in
            defer { previews.continuation.finish() }
            return await Self.stitch(
                frames, scale: scale, onPreview: { previews.continuation.yield($0) }, onFailure: onFailure)
        }
        starting = Task { [weak self, frameStream, region] in
            do {
                try await frameStream.start(in: region)
            } catch {
                guard !Task.isCancelled else { return }
                self?.fail(error)
            }
        }
    }

    /// What the panel shows after a frame: the stitched image so far and a status line.
    nonisolated struct Preview: Sendable {
        let parts: [CGImage]
        let pixelWidth, pixelHeight: Int
        let status: String
        let isWarning, isFull: Bool

        @concurrent func makeImage() async -> CGImage? {
            let start = ContinuousClock.now
            guard let image = ScrollStitcher.compose(parts, width: pixelWidth) else { return nil }
            Log.capture.debug(
                "composed scrolling capture: \(image.width)×\(image.height) in \(start.elapsedMilliseconds) ms")
            return image
        }
    }

    /// Only the panel skips intermediate updates. Sleep before reading again so the newest preview
    /// wins even when scrolling stops during the refresh interval.
    nonisolated struct PreviewFeed: Sendable {
        private let stream: AsyncStream<Preview>
        let continuation: AsyncStream<Preview>.Continuation

        init() {
            (stream, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        }

        @MainActor func display(_ show: (Preview) -> Void) async {
            for await preview in stream {
                guard !Task.isCancelled else { return }
                let nextRefresh = ContinuousClock.now + .seconds(1.0 / 30)
                show(preview)
                if preview.isFull { return }
                try? await Task.sleep(until: nextRefresh, clock: .continuous)
            }
        }
    }

    /// Drain queued frames on finish, but stop at the first full preview even if more frames are buffered.
    nonisolated static func stitch(
        _ frames: AsyncThrowingStream<RegionFrameStream.Frame, Error>, scale: CGFloat,
        onPreview: @Sendable (Preview) -> Void,
        onFailure: @MainActor @escaping (Error) -> Void
    ) async -> Preview? {
        var stitcher: ScrollStitcher?
        var latest: Preview?
        var count = 0, peakWait = 0
        defer { Log.capture.debug("scrolling capture: \(count) frames, peak queue wait: \(peakWait) ms") }
        do {
            for try await queued in frames {
                guard !Task.isCancelled else { return nil }
                count += 1
                peakWait = max(peakWait, queued.queuedAt.elapsedMilliseconds)
                let frame = queued.image
                let result: ScrollStitcher.Result?
                if stitcher == nil {
                    stitcher = ScrollStitcher(first: frame)
                    result = stitcher?.isFull == true ? .full : nil
                } else {
                    result = stitcher!.add(frame)
                    if result == .unchanged { continue }
                }
                guard let stitcher else { continue }
                let (status, isWarning) = statusText(result, height: stitcher.height, scale: scale)
                let preview = Preview(
                    parts: stitcher.parts, pixelWidth: stitcher.width, pixelHeight: stitcher.height,
                    status: status, isWarning: isWarning, isFull: stitcher.isFull)
                latest = preview
                onPreview(preview)
                if preview.isFull { break }
            }
        } catch {
            guard !Task.isCancelled else { return nil }
            await onFailure(error)
        }
        guard !Task.isCancelled else { return nil }
        return latest
    }

    private nonisolated static func statusText(
        _ result: ScrollStitcher.Result?, height: Int,
        scale: CGFloat
    ) -> (String, isWarning: Bool) {
        switch result {
        case .lost(scrollBack: .up): (String(localized: "Scroll back up slightly"), true)
        case .lost(scrollBack: .down): (String(localized: "Scroll back down slightly"), true)
        case .lost(scrollBack: nil): (String(localized: "Scroll back slowly"), true)
        case .full: (String(localized: "Maximum length reached"), true)
        default: (String(localized: "\(Int(CGFloat(height) / scale)) pt · Scroll ↑↓"), false)
        }
    }

    private func show(_ preview: Preview) {
        guard !isFinished else { return }
        if preview.isFull { stopStreaming() }
        panel.update(
            parts: preview.parts, pixelWidth: preview.pixelWidth, pixelHeight: preview.pixelHeight,
            scale: region.scale, status: preview.status, warning: preview.isWarning)
    }

    /// Close the preview immediately, then finish stitching queued frames before composing the image.
    private func finish(_ action: OutputAction) {
        guard !isFinished else { return }
        let stitching = self.stitching, scale = region.scale
        close()
        Task { [coordinator] in
            guard let preview = await stitching?.value, let image = await preview.makeImage() else {
                Log.capture.error("failed to compose scrolling capture")
                return NSAlert.present(message: String(localized: "Couldn’t capture scrolling content"))
            }
            coordinator.deliver(FinishedCapture(CapturedImage(cgImage: image, scale: scale)), as: action)
        }
    }

    private func fail(_ error: Error) {
        guard !isFinished else { return }
        close()
        Log.capture.error("failed to capture scrolling content (\(error.diagnosticCode, privacy: .public))")
        NSAlert.present(
            message: String(localized: "Couldn’t capture scrolling content"),
            suggestion: (error as? RegionFrameStream.DisplayNotFound)?.errorDescription)
    }

    /// Unlike finishing, abandoning the capture discards queued frames and skips composition.
    func cancel() {
        guard !isFinished else { return }
        stitching?.cancel()
        close()
    }

    /// At the height limit the panel and Esc remain active, but the stream and its buffer can go.
    private func stopStreaming() {
        starting?.cancel()
        starting = nil
        frameStream?.stop()
        frameStream = nil
    }

    private func close() {
        isFinished = true
        previewing?.cancel()
        stopStreaming()
        if let escapeHotKey { hotKeys.unregister(escapeHotKey) }
        escapeHotKey = nil
        dimWindows.forEach { $0.orderOut(nil) }
        panel.orderOut(nil)
        coordinator.scrollingCaptureDidEnd(self)
    }
}
