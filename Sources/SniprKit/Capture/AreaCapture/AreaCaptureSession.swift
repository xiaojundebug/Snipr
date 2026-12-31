import AppKit

/// Freezes the screens for area selection, then opens the canvas or extracts text.
final class AreaCaptureSession: CanvasHost {
    private unowned let coordinator: CaptureCoordinator
    private let mode: Mode
    private let delay: TimeInterval
    private var countdown: CountdownPanel?
    private let overlay = ScreenOverlay()

    enum Mode {
        /// Select and annotate before output or continued editing in a window.
        case image
        /// Select a region, then extract its text.
        case text
    }

    /// `delay` waits before freezing the screens, so the user can open a menu or let something appear.
    init(mode: Mode, delay: TimeInterval = 0, coordinator: CaptureCoordinator) {
        self.mode = mode
        self.delay = delay
        self.coordinator = coordinator
    }

    var toolPreferences: ToolPreferences { coordinator.toolPreferences }

    /// Counts down, then freezes every screen and shows the overlays.
    func begin() {
        guard delay > 0 else { return freezeScreens() }
        let countdown = CountdownPanel(seconds: Int(delay.rounded()))
        countdown.onFinish = { [weak self] in self?.freezeScreens() }
        countdown.onCancel = { [weak self] in self?.close() }
        self.countdown = countdown
        countdown.show()
    }

    private func freezeScreens() {
        countdown?.close()
        countdown = nil
        let windows = WindowDetector.visibleWindows()
        Task { @MainActor in
            do {
                let stream = WindowSnapshot.capture(mode == .image ? windows : [])
                var backups: [WindowSnapshot] = []
                let collector = Task {
                    for await snapshot in stream { backups.append(snapshot) }
                }
                defer { collector.cancel() }
                let screens = try await ScreenCapturer.captureAll()
                // Never hold up the frozen desktop for a slow or closed window.
                let timeout = Task {
                    try await Task.sleep(for: .milliseconds(50))
                    collector.cancel()
                }
                await collector.value
                timeout.cancel()
                present(screens, windowRects: windows.map(\.bounds), backups: backups)
            } catch {
                close()
                Log.capture.error("failed to capture screen (\(error.diagnosticCode, privacy: .public))")
                NSAlert.present(message: String(localized: "Couldn’t capture the screen"))
            }
        }
    }

    private func present(_ snapshots: [ScreenSnapshot], windowRects: [CGRect], backups: [WindowSnapshot]) {
        guard !snapshots.isEmpty else {
            close()
            Log.capture.error("failed to capture any displays")
            return
        }
        overlay.closesAfterCopyingColor = coordinator.preferences.closesAfterCopyingColor
        overlay.onCancel = { [weak self] in self?.close() }
        overlay.onSelection = { [weak self] view in self?.selected(view) }
        overlay.showFrozen(snapshots, windowRects: windowRects, backups: backups)
    }

    private func selected(_ view: OverlayView) {
        switch mode {
        case .image:
            view.annotate(host: self)
        case .text:
            guard let source = view.source, let region = view.region,
                let capture = FinishedCapture(canvas: source, region: region, annotations: [])
            else { return close() }
            close()
            coordinator.deliver(capture, as: .recognizeText)
        }
    }

    func finish(_ action: OutputAction, from view: CanvasView) {
        guard let capture = view.finishedCapture() else { return }
        if action == .copy || action == .save {
            ToolOptionsRow.closeColorPanel()
            overlay.hide()
            CATransaction.flush()
            if coordinator.copyOrSave(capture, as: action) { return close() }
            overlay.restore(focusing: view)
            return
        }
        let frame = overlay.activeView?.screenRegion?.frame
        close()
        if action == .edit {
            coordinator.openEditor(with: capture, from: .areaCapture)
        } else {
            coordinator.deliver(capture, as: action, pinFrame: frame)
        }
    }

    func cancel() { close() }

    func startScrollingCapture(from view: CanvasView) {
        guard let region = overlay.activeView?.screenRegion else { return }
        coordinator.beginScrollingCapture(in: region, replacing: self)
    }

    private func close() {
        countdown?.close()
        countdown = nil
        ToolOptionsRow.closeColorPanel()
        overlay.close()
        coordinator.areaCaptureDidEnd(self)
    }
}
