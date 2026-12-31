import AppKit
import SniprCore

/// A zoomable editor for captures, history entries and pins. Existing annotations stay editable.
final class ImageEditor: NSObject, CanvasHost, NSWindowDelegate {
    private unowned let coordinator: CaptureCoordinator
    private var window: ImageEditorWindow!
    private let imageSize: CGSize
    private let origin: Origin
    /// The history revision to replace if it still exists.
    private let historyID: UUID?
    private var scrollView: ZoomingScrollView!
    private let bar = EditorToolbarArea()
    private let zoom = ZoomControl()
    private(set) var canvas: CanvasView!
    private var toolbar: DockedToolbar!

    var toolPreferences: ToolPreferences { coordinator.toolPreferences }

    private var pinFrame: CGRect? {
        guard case let .pin(frame) = origin else { return nil }
        let scale = CGAffineTransform(scaleX: frame.width / imageSize.width, y: frame.height / imageSize.height)
        return canvas.region?.applying(scale).offsetBy(dx: frame.minX, dy: frame.minY)
    }

    /// What the editor was opened on, which its window title names.
    enum Origin {
        case areaCapture, scrollingCapture, history
        /// Pin the edited image back at the original frame.
        case pin(frame: CGRect)

        var title: String {
            switch self {
            case .scrollingCapture: String(localized: "Scrolling Capture")
            case .areaCapture, .history: String(localized: "Capture")
            case .pin: String(localized: "Pinned Image")
            }
        }
    }

    init(_ capture: FinishedCapture, from origin: Origin, historyID: UUID?, coordinator: CaptureCoordinator) {
        self.coordinator = coordinator
        self.origin = origin
        self.historyID = historyID
        imageSize = capture.source.pointSize
        super.init()
        canvas = CanvasView(
            .image(SourceImage(image: capture.source.cgImage, pointSize: imageSize, gridOrigin: capture.gridOrigin)),
            host: self, annotations: capture.annotations)

        scrollView = ZoomingScrollView(document: canvas, margin: 12)
        scrollView.connect(zoom)

        toolbar = DockedToolbar(controls: canvas.toolbar, accessory: zoom)
        bar.addSubview(toolbar)

        let minimum = NSSize(width: toolbar.minimumWidth + 2 * EditorToolbarArea.inset, height: 320)
        let initial = NSSize(width: minimum.width, height: max(minimum.height, (minimum.width * 2 / 3).rounded()))
        window = ImageEditorWindow(title: origin.title, contentSize: initial, style: [.miniaturizable, .resizable])
        window.contentView?.addSubview(scrollView)
        window.contentView?.addSubview(bar)
        window.contentMinSize = minimum
        window.zoomingView = scrollView
        window.delegate = self
    }

    func show() {
        window.center()
        layout()
        scrollView.showImageAtTop()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
    }

    private func layout() {
        guard let root = window.contentView else { return }
        let bounds = root.bounds
        bar.frame = CGRect(
            x: 0, y: bounds.height - EditorToolbarArea.height, width: bounds.width, height: EditorToolbarArea.height)
        toolbar.layout(width: bounds.width - 2 * EditorToolbarArea.inset)
        toolbar.setFrameOrigin(
            CGPoint(x: EditorToolbarArea.inset, y: ((EditorToolbarArea.height - toolbar.frame.height) / 2).rounded()))
        scrollView.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - EditorToolbarArea.height)
    }

    // MARK: CanvasHost

    func toolbarDidChange(in view: CanvasView) { layout() }

    func finish(_ action: OutputAction, from view: CanvasView) {
        guard let capture = view.finishedCapture() else { return }
        if action == .copy || action == .save {
            if action == .copy {
                ToolOptionsRow.closeColorPanel()
                window.orderOut(nil)
                CATransaction.flush()
            }
            if coordinator.copyOrSave(capture, as: action, replacing: historyID) {
                window.close()
            } else if action == .copy {
                window.makeKeyAndOrderFront(nil)
                window.makeFirstResponder(canvas)
            }
            return
        }
        window.close()
        coordinator.deliver(capture, as: action, pinFrame: pinFrame, historyID: historyID)
    }

    func cancel() { window.close() }

    // MARK: NSWindowDelegate

    func windowDidResize(_ notification: Notification) { layout() }

    func windowWillClose(_ notification: Notification) {
        ToolOptionsRow.closeColorPanel()
        coordinator.editorDidClose(self)
    }
}

private final class ImageEditorWindow: StandardWindow {
    weak var zoomingView: ZoomingScrollView?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        zoomingView?.handleZoomKey(event) == true || super.performKeyEquivalent(with: event)
    }
}

/// Flat toolbar area at the top of the window, separated from the image by a hairline.
private final class EditorToolbarArea: NSView {
    static let height: CGFloat = 52
    static let inset: CGFloat = 8

    private let separator = SeparatorView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        addSubview(separator)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.surface.cgColor
        }
    }
    override func layout() {
        super.layout()
        separator.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1)
    }
}
