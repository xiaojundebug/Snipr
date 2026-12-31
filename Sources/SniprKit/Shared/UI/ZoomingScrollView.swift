import AppKit

/// A scroll view that zooms its document: by pinching, by preset steps, to actual size, to fit, and with
/// ⌘+ / ⌘- / ⌘0. A document smaller than the view stays centered.
final class ZoomingScrollView: NSScrollView {
    private static let steps: [CGFloat] = [0.1, 0.25, 0.33, 0.5, 0.67, 0.75, 1, 1.25, 1.5, 2, 3, 4]

    /// Starts with the whole document in view, and has ⌘0 (or clicking the percentage) switch between
    /// that and actual size rather than only go to actual size.
    var prefersFit = false {
        didSet {
            needsFit = prefersFit
            updateControl()
        }
    }
    private var needsFit = false
    private weak var control: ZoomControl?

    private let documentMargin: CGFloat
    private let imageSize: CGSize

    init(document: NSView, margin: CGFloat = 0) {
        documentMargin = margin
        imageSize = document.frame.size
        super.init(frame: .zero)
        contentView = CenteringClipView()
        documentView = document
        if margin > 0 {
            contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self, selector: #selector(updateMargin), name: NSView.boundsDidChangeNotification, object: contentView)
            updateMargin()
        }
        hasVerticalScroller = true
        hasHorizontalScroller = true
        autohidesScrollers = true
        allowsMagnification = true
        minMagnification = Self.steps.first!
        maxMagnification = Self.steps.last!
        backgroundColor = .underPageBackgroundColor
        NotificationCenter.default.addObserver(
            self, selector: #selector(zoomChanged), name: NSScrollView.didEndLiveMagnifyNotification, object: self)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Keep a fixed gutter in screen points while the image origin stays at (0, 0).
    @objc private func updateMargin() {
        let margin = documentMargin / magnification
        guard let documentView, documentView.bounds.minX != -margin else { return }
        let padded = CGRect(origin: .zero, size: imageSize).insetBy(dx: -margin, dy: -margin)
        documentView.setBoundsOrigin(padded.origin)
        documentView.setFrameSize(padded.size)
        documentView.needsDisplay = true
    }

    /// Wires `control`'s buttons to this view and keeps its percentage current.
    func connect(_ control: ZoomControl) {
        self.control = control
        control.onZoomOut = { [weak self] in self?.step(-1) }
        control.onZoomIn = { [weak self] in self?.step(1) }
        control.onPercentage = { [weak self] in self?.actualSize() }
        control.onFitWidth = { [weak self] in self?.fitWidth() }
        updateControl()
    }

    func setZoom(_ value: CGFloat) {
        let center = CGPoint(x: contentView.bounds.midX, y: contentView.bounds.midY)
        setMagnification(min(max(value, minMagnification), maxMagnification), centeredAt: center)
        zoomChanged()
    }

    /// The whole document in view, at most at actual size.
    func zoomToFit() {
        setZoom(fittingZoom)
    }

    private var widthZoom: CGFloat {
        let width = frame.width - 2 * documentMargin
        let height = frame.height - 2 * documentMargin
        guard width > 0, height > 0, imageSize.width > 0, imageSize.height > 0 else { return 1 }
        var fit = width / imageSize.width
        if scrollerStyle == .legacy, let verticalScroller, imageSize.height * fit > height {
            // A slightly shorter fit can remove the need for a scrollbar altogether.
            let bar = NSScroller.scrollerWidth(for: verticalScroller.controlSize, scrollerStyle: .legacy)
            fit = max(height / imageSize.height, (width - bar) / imageSize.width)
        }
        // Rounding the clip and the padded document separately can leave a one-ulp
        // overflow, enough for AppKit to reserve an empty horizontal track.
        return fit.nextDown
    }

    func fitWidth() {
        layoutSubtreeIfNeeded()
        setZoom(widthZoom)
        alignImage(atTop: false)
    }

    func showImageAtTop() {
        layoutSubtreeIfNeeded()
        setZoom(min(1, widthZoom))
        alignImage(atTop: true)
    }

    private func alignImage(atTop: Bool) {
        layoutSubtreeIfNeeded()
        guard let documentView else { return }
        let clip = contentView
        var target = clip.bounds
        target.origin.x = 0
        if atTop { target.origin.y = documentView.frame.maxY - target.height }
        clip.scroll(to: clip.constrainBoundsRect(target).origin)
        reflectScrolledClipView(clip)
    }

    /// Handles zoom shortcuts. With `prefersFit`, ⌘0 toggles between fitting the image and actual size.
    func handleZoomKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.shift) == .command else {
            return false
        }
        switch event.charactersIgnoringModifiers {
        case "=", "+": step(1)
        case "-": step(-1)
        case "0": actualSize()
        default: return false
        }
        return true
    }

    override func layout() {
        super.layout()
        updateZoomLimit()
        guard needsFit, frame.width > 0 else { return }
        needsFit = false
        zoomToFit()
    }

    private var fittingZoom: CGFloat {
        guard let size = documentView?.frame.size, size.width > 0, size.height > 0 else { return 1 }
        return min(1, frame.width / size.width, frame.height / size.height)
    }

    /// Actual size, or with `prefersFit`, whichever of actual size and fitting it isn't showing.
    private func actualSize() {
        guard prefersFit else { return setZoom(1) }
        setZoom(abs(magnification - fittingZoom) < 0.001 ? 1 : fittingZoom)
    }

    /// Continue in proportional steps when fitting a narrow image exceeds the presets.
    private func step(_ direction: Int) {
        let current = magnification, last = Self.steps.last!
        if current > last || (direction > 0 && current >= last) {
            setZoom(direction > 0 ? current * 1.25 : max(last, current / 1.25))
            return
        }
        setZoom(
            direction > 0
                ? Self.steps.first { $0 > current + 0.001 } ?? maxMagnification
                : Self.steps.last { $0 < current - 0.001 } ?? minMagnification)
    }

    @objc private func zoomChanged() {
        updateZoomLimit()
        control?.setPercent(Int((magnification * 100).rounded()))
    }

    private func updateZoomLimit() {
        guard !prefersFit else { return }
        // A narrower window must not force the image to zoom out.
        let limit = max(Self.steps.last!, widthZoom, magnification)
        if maxMagnification != limit { maxMagnification = limit }
    }

    private func updateControl() {
        control?.percentageTooltip =
            prefersFit ? String(localized: "Zoom to Fit / Actual Size (⌘0)") : String(localized: "Actual Size (⌘0)")
        zoomChanged()
    }
}

/// Keeps the document centered when it's smaller than the visible area (e.g. zoomed out).
private final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let document = documentView else { return rect }
        let size = document.frame.size
        if rect.width > size.width { rect.origin.x = (size.width - rect.width) / 2 }
        if rect.height > size.height { rect.origin.y = (size.height - rect.height) / 2 }
        return rect
    }
}
