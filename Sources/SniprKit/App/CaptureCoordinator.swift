import AppKit
import SniprCore

/// One active capture at a time. Image editors outlive their captures.
final class CaptureCoordinator {
    let toolPreferences: ToolPreferences
    let preferences: Preferences
    let history: CaptureHistory
    private let pins: PinManager
    private let hotKeys: HotKeyCenter
    private let showSettings: () -> Void
    private let copyImage: @MainActor (CapturedImage) -> Bool

    private enum Interaction {
        case area(AreaCaptureSession)
        case selecting(ScreenOverlay)
        case scrolling(ScrollingCaptureSession)
    }

    private var active: Interaction?
    private var editors: [ImageEditor] = []
    private let textCapture: TextCapture

    init(
        preferences: Preferences, toolPreferences: ToolPreferences, history: CaptureHistory, pins: PinManager,
        hotKeys: HotKeyCenter, showSettings: @escaping () -> Void,
        copyImage: @escaping @MainActor (CapturedImage) -> Bool = Pasteboard.copy
    ) {
        self.preferences = preferences
        self.history = history
        self.toolPreferences = toolPreferences
        self.pins = pins
        self.hotKeys = hotKeys
        self.showSettings = showSettings
        self.copyImage = copyImage
        textCapture = TextCapture(preferences: preferences)
        pins.edit = { [unowned self] capture, id, frame in
            openEditor(with: capture, from: .pin(frame: frame), historyID: id)
        }
    }

    // MARK: Starting

    var canBeginCapture: Bool { active == nil }

    /// Freezes the screens to select a region after `delay` seconds; ignored while a capture is already on
    /// screen. Without the Screen Recording permission, Settings opens instead to explain.
    func beginAreaCapture(_ mode: AreaCaptureSession.Mode, after delay: TimeInterval = 0) {
        guard canBeginCapture else { return }
        guard ScreenRecordingPermission.isGranted else { return showSettings() }
        let session = AreaCaptureSession(mode: mode, delay: delay, coordinator: self)
        active = .area(session)
        session.begin()
    }

    /// Direct scrolling capture uses the live desktop. Starting from the toolbar reuses the selected region.
    func beginScrollingSelection() {
        guard canBeginCapture else { return }
        guard ScreenRecordingPermission.isGranted else { return showSettings() }
        let overlay = ScreenOverlay()
        active = .selecting(overlay)
        overlay.onCancel = { [weak self] in self?.active = nil }
        overlay.onSelection = { [weak self] view in
            guard let region = view.screenRegion else { return }
            self?.beginScrollingCapture(in: region)
        }
        overlay.showLive(hotKeys: hotKeys)
    }

    func beginScrollingCapture(
        in region: ScreenRegion, replacing session: AreaCaptureSession? = nil,
        start: (ScrollingCaptureSession) -> Void = { $0.begin() }
    ) {
        let live: ScreenOverlay?
        switch (active, session) {
        case (.selecting(let overlay), nil): live = overlay
        case (.area(let current), let session?) where current === session: live = nil
        case (nil, nil): live = nil
        default: return
        }
        guard region.frame.height >= 80 else {
            live?.cancel()
            session?.cancel()
            CATransaction.flush()
            // Leave mouse tracking and dismiss the capture windows before entering a modal run loop.
            RunLoop.main.perform(inModes: [.default]) {
                MainActor.assumeIsolated {
                    NSAlert.present(message: String(localized: "The selected area is too small"))
                }
            }
            return
        }

        func startCapture() {
            let capture = ScrollingCaptureSession(region: region, hotKeys: hotKeys, coordinator: self)
            active = .scrolling(capture)
            start(capture)
        }
        if let live {
            live.close(handoff: startCapture)
        } else {
            startCapture()
            session?.cancel()
        }
    }

    /// Opens an editable snapshot. Output can replace only the original history revision.
    func openEditor(with capture: FinishedCapture, from origin: ImageEditor.Origin, historyID: UUID? = nil) {
        let editor = ImageEditor(capture, from: origin, historyID: historyID, coordinator: self)
        editors.append(editor)
        editor.show()
    }

    // MARK: Ending

    /// Only scrolling captures reach this handoff for Copy or Save. Their preview is already
    /// closed, so keep the stitched image in an editor if output doesn't succeed.
    func deliver(_ capture: FinishedCapture, as action: OutputAction, pinFrame: CGRect? = nil, historyID: UUID? = nil) {
        CATransaction.flush()
        DispatchQueue.main.async { [self] in
            switch action {
            case .copy, .save:
                if !copyOrSave(capture, as: action, replacing: historyID) {
                    openEditor(with: capture, from: .scrollingCapture, historyID: historyID)
                }
            case .pin:
                let id = history.record(capture, replacing: historyID)
                pin(capture, captureID: id, frame: pinFrame)
            case .edit: openEditor(with: capture, from: .scrollingCapture, historyID: historyID)
            case .recognizeText: textCapture.recognizeText(in: capture.image)
            }
        }
    }

    /// Keep the source window and the original history revision until the output succeeds.
    func copyOrSave(
        _ capture: FinishedCapture, as action: OutputAction, replacing id: UUID? = nil,
        saveImage: @MainActor (CapturedImage, Preferences) -> Bool = ImageSaver.save
    ) -> Bool {
        switch action {
        case .copy: guard copyImage(capture.image) else { return false }
        case .save: guard saveImage(capture.image, preferences) else { return false }
        default: preconditionFailure("Expected Copy or Save")
        }
        history.record(capture, replacing: id)
        return true
    }

    func pin(_ capture: FinishedCapture, captureID: UUID?, frame: CGRect? = nil) {
        pins.pin(capture, captureID: captureID, frame: frame ?? Self.fittedOnMainScreen(capture.image.pointSize))
    }

    func areaCaptureDidEnd(_ session: AreaCaptureSession) {
        if case let .area(current) = active, current === session { active = nil }
    }

    func scrollingCaptureDidEnd(_ capture: ScrollingCaptureSession) {
        if case let .scrolling(current) = active, current === capture { active = nil }
    }

    func editorDidClose(_ editor: ImageEditor) {
        editors.removeAll { $0 === editor }
    }

    private static func fittedOnMainScreen(_ size: CGSize) -> CGRect {
        let visible = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let k = min(1, visible.width * 0.9 / size.width, visible.height * 0.9 / size.height)
        let fitted = CGSize(width: size.width * k, height: size.height * k)
        return CGRect(
            x: visible.midX - fitted.width / 2, y: visible.midY - fitted.height / 2,
            width: fitted.width, height: fitted.height)
    }
}
