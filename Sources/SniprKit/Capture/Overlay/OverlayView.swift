import AppKit
import SniprCore

/// Picks the initial region on one display. Only image editing hands the selection to a canvas.
final class OverlayView: NSView {
    let display: NSScreen
    let source: SourceImage?
    private weak var owner: ScreenOverlay?
    var backups: [WindowSnapshot] = []
    private var picker: RegionSelector
    private(set) var canvas: CanvasView?
    private var mouse = CGPoint.zero
    private var isMouseInside = false
    private var colorFormat = PixelColor.Format.hex

    init(screen: NSScreen, owner: ScreenOverlay, source: SourceImage? = nil, windowRects: [CGRect] = []) {
        display = screen
        self.owner = owner
        self.source = source
        let bounds = CGRect(origin: .zero, size: source?.pointSize ?? screen.frame.size)
        picker = RegionSelector(
            bounds: bounds, windowFrames: Self.localFrames(windowRects, on: screen),
            scale: source?.scale ?? screen.backingScaleFactor, selectsDesktop: source != nil)
        super.init(frame: bounds)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
                owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var region: CGRect? { canvas?.region ?? picker.region }
    var screenRegion: ScreenRegion? { region.map { ScreenRegion(screen: display, localFrame: $0) } }
    var hoveredWindow: CGRect? { picker.hoveredWindow }

    var acceptsCaptureInput: Bool {
        guard let owner else { return false }
        guard let active = owner.activeView, active !== self else { return true }
        return active.canvas?.hasEdits != true && !active.isSelecting
    }

    func annotate(host: CanvasHost, haptics: NSHapticFeedbackPerformer = NSHapticFeedbackManager.defaultPerformer) {
        guard picker.region != nil, canvas == nil else { return }
        let canvas = CanvasView(.overlay(picker, snapshot: source), host: host, haptics: haptics)
        // The canvas owns the active region. Keep the picker ready for a return from another display.
        picker.reset()
        canvas.backups = backups
        self.canvas = canvas
        addSubview(canvas)
        canvas.colorFormat = colorFormat
        canvas.positionToolbar()
        canvas.trackPointer(at: mouse)
        needsDisplay = true
        window?.makeFirstResponder(canvas)
    }

    func resetSelection() {
        if let canvas { colorFormat = canvas.colorFormat }
        canvas?.removeFromSuperview()
        canvas = nil
        picker.reset()
        dropHover()
    }

    // MARK: Window detection

    private static func localFrames(_ frames: [CGRect], on screen: NSScreen) -> [CGRect] {
        let frame = screen.frame
        return frames.filter { $0.intersects(frame) }.map { $0.offsetBy(dx: -frame.minX, dy: -frame.minY) }
    }

    var isSelecting: Bool { canvas?.isAdjustingRegion ?? (picker.activity != .idle) }

    func updateWindows(_ frames: [CGRect]) {
        guard source == nil, canvas == nil, region == nil else { return }
        picker.updateWindows(Self.localFrames(frames, on: display))
        if isMouseInside, !isSelecting { highlight(at: mouse) }
    }

    private func highlight(at point: CGPoint) {
        let previous = hoveredWindow
        picker.hover(at: point)
        if previous != hoveredWindow || isShowingMagnifier { needsDisplay = true }
    }

    private func hover(at p: CGPoint) {
        guard let owner, bounds.contains(p), acceptsCaptureInput, !isSelecting else { return }
        isMouseInside = true
        mouse = p
        owner.hover(self)
        if let canvas {
            canvas.trackPointer(at: p)
        } else {
            highlight(at: p)
        }
    }

    func refreshHover() {
        if let window { hover(at: convert(window.mouseLocationOutsideOfEventStream, from: nil)) }
    }

    func dropHover() {
        isMouseInside = false
        picker.endHover()
        needsDisplay = true
    }

    // MARK: Input

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseExited(with event: NSEvent) { dropHover() }
    override func mouseMoved(with event: NSEvent) {
        hover(at: convert(event.locationInWindow, from: nil))
    }

    override func cursorUpdate(with event: NSEvent) {
        canvas?.updateCursor(at: convert(event.locationInWindow, from: nil))
    }

    override func rightMouseDown(with event: NSEvent) {
        if source == nil { owner?.cancel() }
    }

    override func mouseDown(with event: NSEvent) {
        guard let owner, canvas == nil, acceptsCaptureInput else { return }
        owner.activate(self)
        mouse = convert(event.locationInWindow, from: nil)
        isMouseInside = true
        picker.press(at: mouse, action: .creating)
        NSCursor.crosshair.set()
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard picker.activity == .creating else { return }
        let p = convert(event.locationInWindow, from: nil)
        isMouseInside = bounds.contains(p)
        mouse = p.clamped(to: bounds)
        picker.drag(to: p)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard picker.activity == .creating, let owner else { return }
        mouse = convert(event.locationInWindow, from: nil)
        isMouseInside = bounds.contains(mouse)
        if source == nil, picker.region == nil { owner.refreshLiveWindows?() }
        if picker.release(at: mouse) {
            owner.onSelection?(self)
        } else {
            picker.hover(at: mouse)
            NSCursor.arrow.set()
        }
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == KeyCode.escape {
            owner?.cancel()
            return
        }
        if event.keyCode == KeyCode.c, !event.modifierFlags.contains(.command), let source {
            if source.copyColor(at: mouse, format: colorFormat), region == nil, owner?.closesAfterCopyingColor == true {
                owner?.cancel()
            }
            return
        }
        guard canvas == nil, picker.activity == .idle, let window, let delta = picker.arrowDelta(for: event) else {
            return
        }
        hover(at: moveSelectionCursor(from: mouse, by: delta, scale: picker.scale, in: window))
    }

    override func flagsChanged(with event: NSEvent) {
        if canvas == nil, [KeyCode.leftShift, KeyCode.rightShift].contains(event.keyCode),
            event.modifierFlags.contains(.shift)
        {
            colorFormat.toggle()
            needsDisplay = true
        }
        super.flagsChanged(with: event)
    }

    // MARK: Drawing

    var isShowingMagnifier: Bool {
        if let canvas { return canvas.isShowingMagnifier }
        guard source != nil, let owner, isMouseInside, bounds.contains(mouse),
            window.map({ $0.frame.insetBy(dx: -1, dy: -1).contains(NSEvent.mouseLocation) }) ?? true
        else { return false }
        return picker.activity.showsMagnifier || (region == nil && owner.activeView?.region == nil)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard owner != nil, let ctx = NSGraphicsContext.current?.cgContext else { return }
        if source == nil { ctx.clear(dirtyRect) }
        guard canvas == nil else { return }
        if region == nil, acceptsCaptureInput, let highlight = hoveredWindow {
            Dimming.draw(in: ctx, bounds: bounds, excluding: highlight)
            RegionChrome.drawBorder(highlight, style: .selection, bounds: bounds, in: ctx)
        } else {
            Dimming.draw(in: ctx, bounds: picker.bounds, excluding: picker.region)
            RegionChrome.drawSelection(picker, in: ctx)
        }
        if isShowingMagnifier, let source {
            Magnifier.draw(in: ctx, mouse: mouse, bounds: bounds, source: source, colorFormat: colorFormat)
        }
    }
}
