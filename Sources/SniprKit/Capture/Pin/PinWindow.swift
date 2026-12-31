import AppKit
import SniprCore

/// Borderless floating panel that keeps a captured image pinned above other windows.
final class PinWindow: NSPanel {
    let capture: FinishedCapture
    var image: CapturedImage { capture.image }
    /// Only identifies the history revision to replace, never the pixels to edit.
    let captureID: UUID?
    /// The image's size in points: the pin's size at 100%.
    let baseSize: NSSize
    /// A long capture starts scaled down to fit the screen.
    private(set) var zoom: CGFloat
    /// Zoomed out, the pin's longer side stays at least this long, unless the image itself is shorter.
    static let minimumSide: CGFloat = 100
    private unowned let manager: PinManager
    private let pinView: PinView

    /// The whole zoomed image in screen points, including the part outside the window.
    var imageFrame: NSRect { convertToScreen(pinView.imageRect) }

    init(capture: FinishedCapture, captureID: UUID? = nil, frame: NSRect, manager: PinManager) {
        self.capture = capture
        let image = capture.image
        self.captureID = captureID
        self.manager = manager
        baseSize = image.pointSize
        zoom = frame.width / image.pointSize.width
        let placement = Self.recoverIfOffscreen(frame.integral)
        let viewport = Self.viewport(for: placement)
        pinView = PinView(frame: NSRect(origin: .zero, size: viewport.size), image: image.cgImage)
        super.init(
            contentRect: viewport, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        contentView = pinView
        pinView.imageRect = convertFromScreen(placement)
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
    }

    override var canBecomeKey: Bool { true }

    /// Placed freely: dragged or zoomed past the screen's edges, even above the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// A display may have disappeared while the pin was open or being edited. Leave a partially
    /// visible pin alone, even if its center lies in a gap between displays.
    private static func recoverIfOffscreen(_ image: NSRect) -> NSRect {
        let screens = NSScreen.screens
        guard let visible = screens.first?.visibleFrame, !screens.contains(where: { $0.frame.intersects(image) })
        else { return image }
        return NSRect(
            x: (visible.midX - image.width / 2).rounded(), y: (visible.midY - image.height / 2).rounded(),
            width: image.width, height: image.height)
    }

    /// Core Animation can reject a backing store the size of a magnified capture. Cover the desktop
    /// instead, with room for the window border, shadow and controls to stay beyond the screen edges.
    private static func viewport(for image: NSRect) -> NSRect {
        let desktop = NSScreen.screens.reduce(CGRect.null) { $0.union($1.frame) }.insetBy(dx: -64, dy: -64)
        let size = NSSize(width: min(image.width, desktop.width), height: min(image.height, desktop.height))
        return NSRect(origin: desktop.origin, size: size).clamped(to: image)
    }

    @objc private func screensChanged() { placeImage(Self.recoverIfOffscreen(imageFrame)) }

    fileprivate func placeImage(_ rect: NSRect) {
        let viewport = Self.viewport(for: rect)
        if viewport != frame { setFrame(viewport, display: false) }
        pinView.imageRect = convertFromScreen(rect)
    }

    func copyImage() { Pasteboard.copy(image) }
    func saveImage() { ImageSaver.save(image, preferences: manager.preferences) }
    func unpin() { manager.close(self) }
    /// Unpins and opens the capture in the image editor.
    func edit() { manager.edit(self) }

    /// Zooms and shows the zoom level for a moment, also when it's already at its limit.
    func setZoom(_ newZoom: CGFloat, anchor: NSPoint? = nil) {
        defer { pinView.showZoomLevel() }
        let minZoom = min(1, Self.minimumSide / max(baseSize.width, baseSize.height))
        let clamped = min(max(newZoom, minZoom), 4)
        guard clamped != zoom else { return }
        let old = imageFrame
        let newSize = NSSize(width: baseSize.width * clamped, height: baseSize.height * clamped)
        // Keep the anchor (by default the middle of what's on screen) fixed while zooming.
        let a = anchor ?? visibleCenter
        let fx = (a.x - old.minX) / old.width, fy = (a.y - old.minY) / old.height
        let origin = NSPoint(x: a.x - newSize.width * fx, y: a.y - newSize.height * fy)
        zoom = clamped
        // Whole points, as the window server places it.
        let newFrame = NSRect(
            x: origin.x.rounded(), y: origin.y.rounded(),
            width: max(1, newSize.width.rounded()), height: max(1, newSize.height.rounded()))
        placeImage(newFrame)
    }

    /// Zoom around the center of the largest visible portion on any one display.
    private var visibleCenter: NSPoint {
        let parts = NSScreen.screens.map { $0.frame.intersection(frame) }.filter { !$0.isEmpty }
        let visible = parts.max { $0.width * $0.height < $1.width * $1.height } ?? frame
        return NSPoint(x: visible.midX, y: visible.midY)
    }
}

private final class PinView: NSView {
    private let image: CGImage
    var imageRect = NSRect.zero {
        didSet { if imageRect != oldValue { needsDisplay = true } }
    }

    init(frame: NSRect, image: CGImage) {
        self.image = image
        super.init(frame: frame)
        wantsLayer = true
        layer?.borderWidth = 1
        autoresizingMask = [.width, .height]
        addSubview(closeButton)
        addSubview(zoomTag)
        updateControls()
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self, userInfo: nil))
    }

    // MARK: Hover controls — Close at the top-right, the zoom level at the bottom-left.

    private lazy var closeButton = RoundButton(
        icon: .cancel, tint: .systemRed, tooltip: String(localized: "Close (⌘W)")
    ) { [weak self] in
        self?.closePin()
    }
    private let zoomTag = TagView()
    private var isHovered = false
    private var showsZoomLevel = false
    private var hideZoomLevel: DispatchWorkItem?

    /// Shows the zoom level, hiding it again a moment after the last zoom.
    func showZoomLevel() {
        showsZoomLevel = true
        updateControls()
        hideZoomLevel?.cancel()
        let hide = DispatchWorkItem { [weak self] in
            self?.showsZoomLevel = false
            self?.updateControls()
        }
        hideZoomLevel = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: hide)
    }

    /// Close shows while the pointer is over the pin, the zoom level after a zoom; each if the pin is big
    /// enough for it.
    private func updateControls() {
        let inset: CGFloat = 6
        closeButton.setFrameOrigin(
            NSPoint(
                x: bounds.maxX - closeButton.frame.width - inset,
                y: bounds.maxY - closeButton.frame.height - inset))
        zoomTag.text = "\(Int(((pin?.zoom ?? 1) * 100).rounded()))%"
        let tagInset: CGFloat = 4
        zoomTag.setFrameOrigin(NSPoint(x: tagInset, y: tagInset))
        closeButton.isHidden = !isHovered || bounds.width < 60 || bounds.height < 40
        // Inside the pin, and clear of the close button: beside it or below it.
        let clearOfClose =
            closeButton.isHidden || bounds.width >= zoomTag.frame.width + closeButton.frame.width + 3 * inset
            || bounds.height >= zoomTag.frame.height + closeButton.frame.height + 3 * inset
        let fits =
            bounds.width >= zoomTag.frame.width + 2 * tagInset && bounds.height >= zoomTag.frame.height + 2 * tagInset
        zoomTag.isHidden = !showsZoomLevel || !fits || !clearOfClose
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateControls()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateControls()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateControls()
    }

    required init?(coder: NSCoder) { fatalError() }

    private var pin: PinWindow? { window as? PinWindow }

    // MARK: Selection border — none normally, blue on the pin that has keyboard focus.

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let window else { return }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(updateBorder), name: name, object: window)
        }
        updateBorder()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBorder()
    }

    @objc private func updateBorder() {
        let selected = window?.isKeyWindow ?? false
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.borderColor = (selected ? NSColor.selectionAccent : NSColor.clear).cgColor
        }
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.interpolationQuality = (pin?.zoom ?? 1) >= 1 ? .none : .high
        ctx.draw(image, in: imageRect)
    }

    /// Where a drag started: the pointer and the pin, in screen points.
    private var dragStart: (mouse: NSPoint, origin: NSPoint)?

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            pin?.unpin()
            return
        }
        guard let pin else { return }
        pin.makeKey()
        dragStart = (NSEvent.mouseLocation, pin.imageFrame.origin)
    }

    /// Moved here rather than by the window server, which keeps windows below the menu bar.
    override func mouseDragged(with event: NSEvent) {
        guard let pin, let dragStart else { return }
        let p = NSEvent.mouseLocation
        let origin = NSPoint(
            x: (dragStart.origin.x + p.x - dragStart.mouse.x).rounded(),
            y: (dragStart.origin.y + p.y - dragStart.mouse.y).rounded())
        pin.placeImage(NSRect(origin: origin, size: pin.imageFrame.size))
    }

    override func mouseUp(with event: NSEvent) {
        dragStart = nil
    }

    override func scrollWheel(with event: NSEvent) {
        guard let pin else { return }
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 100 : event.scrollingDeltaY / 10
        pin.setZoom(pin.zoom * (1 + delta), anchor: NSEvent.mouseLocation)
    }

    // Snipr has no menu bar, so there's no "Close" menu item to catch ⌘W; handle it as a key equivalent.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "w", let pin {
            pin.unpin()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        guard let pin else { return }
        let cmd = event.modifierFlags.contains(.command)
        switch (event.keyCode, cmd) {
        case (KeyCode.escape, _): pin.unpin()
        case (KeyCode.e, true): pin.edit()
        case (KeyCode.c, true): copyImage()
        case (KeyCode.s, true): saveImage()
        case (KeyCode.equal, true), (KeyCode.keypadPlus, true): pin.setZoom(pin.zoom * 1.25)
        case (KeyCode.minus, true), (KeyCode.keypadMinus, true): pin.setZoom(pin.zoom / 1.25)
        case (KeyCode.zero, true), (KeyCode.keypadZero, true): pin.setZoom(1)
        default: super.keyDown(with: event)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: String(localized: "Edit"), action: #selector(editPin), keyEquivalent: "e").target = self
        menu.addItem(withTitle: String(localized: "Copy"), action: #selector(copyImage), keyEquivalent: "c").target =
            self
        menu.addItem(withTitle: String(localized: "Save"), action: #selector(saveImage), keyEquivalent: "s").target =
            self
        menu.addItem(withTitle: String(localized: "Actual Size"), action: #selector(resetZoom), keyEquivalent: "0")
            .target = self
        let opacity = NSMenuItem(title: String(localized: "Opacity"), action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for percent in [100, 80, 60, 40, 20] {
            let item = NSMenuItem(title: "\(percent)%", action: #selector(setOpacity(_:)), keyEquivalent: "")
            item.target = self
            item.tag = percent
            item.state = Int(((window?.alphaValue ?? 1) * 100).rounded()) == percent ? .on : .off
            sub.addItem(item)
        }
        opacity.submenu = sub
        menu.addItem(opacity)
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Close"), action: #selector(closePin), keyEquivalent: "w").target =
            self
        return menu
    }

    @objc private func editPin() { pin?.edit() }

    @objc private func copyImage() { pin?.copyImage() }

    @objc private func saveImage() { pin?.saveImage() }

    @objc private func resetZoom() { pin?.setZoom(1) }

    @objc private func setOpacity(_ sender: NSMenuItem) {
        window?.alphaValue = CGFloat(sender.tag) / 100
    }

    @objc private func closePin() { pin?.unpin() }
}

/// The pin's zoom level, a small dark label that clicks and drags pass through.
