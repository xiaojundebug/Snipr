import AppKit

/// Zoom out · percentage · zoom in (· fit width), as toolbar buttons.
final class ZoomControl: NSView {
    var onZoomOut: (() -> Void)?
    var onZoomIn: (() -> Void)?
    var onPercentage: (() -> Void)?
    var onFitWidth: (() -> Void)?

    var percentageTooltip: String? {
        get { label.toolTip }
        set { label.toolTip = newValue }
    }

    private let label = IconButton(image: NSImage(), handler: {})
    private let naturalSize: NSSize

    init(offersFitWidth: Bool = true) {
        let size = Metrics.buttonSize, gap = Metrics.gap
        // Reserve room for six digits in the editor so the rest of the toolbar stays put.
        let labelWidth: CGFloat = offersFitWidth ? 64 : 40
        let buttons: CGFloat = offersFitWidth ? 3 : 2
        naturalSize = NSSize(width: size * buttons + labelWidth + gap * buttons, height: size)
        super.init(frame: NSRect(origin: .zero, size: naturalSize))

        func button(_ icon: IconName, _ tooltip: String, _ action: @escaping () -> Void) -> IconButton {
            let button = IconButton(image: Icon.image(icon, size: 20), handler: action)
            button.tint = nil
            button.toolTip = tooltip
            return button
        }
        let out = button(.zoomOut, String(localized: "Zoom Out (⌘-)")) { [weak self] in self?.onZoomOut?() }
        let into = button(.zoomIn, String(localized: "Zoom In (⌘+)")) { [weak self] in self?.onZoomIn?() }
        let fit = button(.fitWidth, String(localized: "Fit to Width")) { [weak self] in self?.onFitWidth?() }
        label.imagePosition = .noImage
        label.alignment = .center
        label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        label.toolTip = String(localized: "Actual Size (⌘0)")
        label.handler = { [weak self] in self?.onPercentage?() }

        for button in [out, label, into] { addSubview(button) }
        if offersFitWidth { addSubview(fit) }
        setPercent(100)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { naturalSize }

    func setPercent(_ percent: Int) {
        label.title = "\(percent)%"
        // Grow to the left only when the title outgrows the usual three-digit space.
        let width = max(40, ceil(label.attributedTitle.size().width) + Metrics.gap)
        var x = naturalSize.width
        for view in subviews.reversed() {
            let w = view === label ? width : Metrics.buttonSize
            x -= w
            view.frame = NSRect(x: x, y: 0, width: w, height: Metrics.buttonSize)
            x -= Metrics.gap
        }
    }
}
