import AppKit
import SniprCore

/// Shows the stitched image, status and actions beside the region.
/// Once the panel reaches the screen height, the preview shrinks to keep the whole image visible.
final class ScrollPreviewPanel: NSPanel {
    var onCancel: (() -> Void)?
    var onOutput: ((OutputAction) -> Void)?

    private enum Layout {
        static let pad: CGFloat = 6
        static let status: CGFloat = 18
        static let rowInset = pad - Metrics.gap  // ToolbarRow already pads each edge.
        static let bar = ToolbarRow.height + 2 * rowInset
        static let width = ToolbarRow.width(buttons: 5, separators: 0) + 2 * rowInset
        static let gap: CGFloat = 12  // from the outer edge of the selection border
        static let margin: CGFloat = 8  // to the screen edges
    }

    private let screenArea: CGRect
    private let panelX: CGFloat
    private let bottom: CGFloat
    private let preview = StitchPreviewView()
    private let status = NSTextField(labelWithString: String(localized: "Scroll to capture"))
    private let actionRow = ToolbarRow()
    private var actionButtons: [IconButton] = []
    private var isWarning = false

    init(region selection: ScreenRegion) {
        screenArea = selection.screen.visibleFrame
        let border = RegionChrome.Border.selection.width
        let outer = selection.frame.insetBy(dx: -border, dy: -border)
        let right = outer.maxX + Layout.gap
        let left = outer.minX - Layout.gap - Layout.width
        let maxX = screenArea.maxX - Layout.margin - Layout.width
        if right <= maxX {
            panelX = right.rounded()
        } else if left >= screenArea.minX + Layout.margin {
            panelX = left.rounded()
        } else {
            panelX = maxX.rounded()
        }
        bottom = max(outer.minY, screenArea.minY + Layout.margin)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isMovableByWindowBackground = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)  // above the dimming
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        animationBehavior = .none  // appear instantly: a fade-in would let the screen flash through
        hidesOnDeactivate = false
        buildContent()
        layout(for: selection.frame.size, scale: selection.scale)
        setReady(false)
    }

    private func buildContent() {
        let surface = SurfaceView(cornerRadius: Metrics.buttonCornerRadius + Layout.pad)
        contentView = surface
        surface.addSubview(preview)

        status.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        status.textColor = .secondaryLabelColor
        status.alignment = .center
        status.lineBreakMode = .byTruncatingTail
        surface.addSubview(status)

        let cancel = IconButton(icon: .cancel, tooltip: String(localized: "Cancel"), tint: .systemRed) { [weak self] in
            self?.onCancel?()
        }
        let save = IconButton(icon: .save, tooltip: String(localized: "Save")) { [weak self] in self?.onOutput?(.save) }
        let edit = IconButton(icon: .edit, tooltip: String(localized: "Edit")) { [weak self] in self?.onOutput?(.edit) }
        let pin = IconButton(icon: .pin, tooltip: String(localized: "Pin to Screen")) { [weak self] in
            self?.onOutput?(.pin)
        }
        let done = IconButton(icon: .done, tooltip: String(localized: "Copy"), tint: .systemGreen) { [weak self] in
            self?.onOutput?(.copy)
        }
        actionButtons = [edit, pin, save, done]
        actionRow.items = [edit, pin, save, cancel, done].map { .control($0) }
        surface.addSubview(actionRow)
    }

    /// Fit the whole image at the preferred width, narrowing it only at the screen height limit.
    private func layout(for size: CGSize, scale: CGFloat) {
        let chrome = Layout.status + Layout.bar + Layout.pad
        let maxPreviewHeight = (screenArea.height - 2 * Layout.margin - chrome).rounded(.down)
        var previewWidth = Layout.width - 2 * Layout.pad
        var previewHeight = (previewWidth * size.height / max(size.width, 1)).pixelAligned(scale: scale)
        if previewHeight > maxPreviewHeight {
            previewHeight = maxPreviewHeight
            previewWidth = max(1, (previewHeight * size.width / max(size.height, 1)).pixelAligned(scale: scale))
        }
        let panelWidth = Layout.width  // fixed; only the preview inside shrinks
        let panelHeight = previewHeight.rounded(.up) + chrome

        // Stay aligned with the selection border until the panel reaches the top of the screen.
        let top = screenArea.maxY - Layout.margin
        let fits = bottom + panelHeight <= top
        let y = fits ? bottom.rounded() : top - panelHeight
        let newFrame = CGRect(x: panelX, y: y, width: panelWidth, height: panelHeight)
        if newFrame != frame { setFrame(newFrame, display: false) }

        // Keep the image anchored to the stationary edge as the window grows in whole points.
        let previewY = fits ? Layout.bar + Layout.status : panelHeight - Layout.pad - previewHeight
        preview.frame = CGRect(
            x: ((panelWidth - previewWidth) / 2).pixelAligned(scale: scale), y: previewY,
            width: previewWidth, height: previewHeight)
        status.frame = CGRect(
            x: Layout.pad, y: Layout.bar, width: panelWidth - 2 * Layout.pad, height: Layout.status - 2)
        actionRow.setFrameOrigin(CGPoint(x: Layout.rowInset, y: Layout.rowInset))
    }

    func update(parts: [CGImage], pixelWidth: Int, pixelHeight: Int, scale: CGFloat, status text: String, warning: Bool)
    {
        let pixelSize = CGSize(width: pixelWidth, height: pixelHeight)
        layout(for: pixelSize, scale: scale)
        preview.show(parts: parts, pixelSize: pixelSize)
        status.stringValue = text
        status.textColor = warning ? .systemOrange : .secondaryLabelColor
        if warning, !isWarning { shake() }  // once, as the warning appears
        isWarning = warning
        setReady(!parts.isEmpty)
    }

    /// A quick side-to-side shake to flag a warning; none with Reduce Motion.
    private func shake() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let origin = frame.origin
        let path = CGMutablePath()
        path.move(to: origin)
        for dx: CGFloat in [-8, 8, -6, 6, -3, 3, 0] { path.addLine(to: CGPoint(x: origin.x + dx, y: origin.y)) }
        let shake = CAKeyframeAnimation()
        shake.path = path
        shake.duration = 0.4
        animations = ["frameOrigin": shake]
        animator().setFrameOrigin(origin)
    }

    private func setReady(_ ready: Bool) {
        actionButtons.forEach { $0.isEnabled = ready }
    }
}

/// Map the full capture to the view once, keeping strip boundaries in integer source pixels.
private final class StitchPreviewView: NSView {
    private var parts: [CGImage] = []
    private var pixelSize = CGSize.zero

    func show(parts: [CGImage], pixelSize: CGSize) {
        self.parts = parts
        self.pixelSize = pixelSize
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.addPath(ContinuousCorners.path(bounds, radius: Metrics.buttonCornerRadius))
        ctx.clip()
        NSColor.quaternaryLabelColor.setFill()
        bounds.fill()
        guard pixelSize.width > 0, pixelSize.height > 0 else { return }
        ctx.scaleBy(x: bounds.width / pixelSize.width, y: bounds.height / pixelSize.height)
        ctx.setShouldAntialias(false)  // Avoid blending the background into seams.
        ctx.interpolationQuality = .high
        var y = Int(pixelSize.height)
        for part in parts {
            y -= part.height
            ctx.draw(part, in: CGRect(x: 0, y: y, width: part.width, height: part.height))
        }
    }
}
