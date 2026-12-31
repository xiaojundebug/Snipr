import AppKit
import SniprCore
import XCTest
@testable import SniprKit

/// Drives an annotation canvas the way a user does — mouse, keyboard, typing — and exposes what the user
/// would observe.
@MainActor
final class CanvasHarness {
    final class Host: CanvasHost {
        let toolPreferences = ToolPreferences(store: MemoryStore())
        let overlay = ScreenOverlay()
        let haptics = Haptics()
        private(set) var finished: [OutputAction] = []
        private(set) var startedScrolling = false
        private(set) var cancelCount = 0
        private(set) var selectionCount = 0
        var takesOverSelection = false
        init() {
            overlay.onSelection = { [weak self] view in
                guard let self else { return }
                selectionCount += 1
                if !takesOverSelection { view.annotate(host: self, haptics: haptics) }
            }
            overlay.onCancel = { [weak self] in self?.cancel() }
        }

        func finish(_ action: OutputAction, from view: CanvasView) { finished.append(action) }
        func startScrollingCapture(from view: CanvasView) { startedScrolling = true }
        func cancel() { cancelCount += 1 }
    }

    enum Mode { case capture, live, editor }

    /// Records the taps the canvas asks the trackpad for.
    final class Haptics: NSObject, NSHapticFeedbackPerformer {
        private(set) var felt: [NSHapticFeedbackManager.FeedbackPattern] = []

        func perform(
            _ pattern: NSHapticFeedbackManager.FeedbackPattern,
            performanceTime: NSHapticFeedbackManager.PerformanceTime
        ) {
            felt.append(pattern)
        }
    }

    let host: Host
    var haptics: Haptics { host.haptics }
    let surface: NSView
    var overlay: OverlayView? { surface as? OverlayView }
    var canvas: CanvasView? { surface as? CanvasView ?? overlay?.canvas }
    var isToolbarShown: Bool { floatingToolbar?.isHidden == false && canvas?.isHidden == false }
    func pointerTarget(at p: CGPoint) -> NSView {
        // Drawing gestures bypass toolbar controls. Exercise the actual hit test on the drawing surface.
        let target = surface.hitTest(p)
        return target === surface ? surface : canvas ?? surface
    }
    private let window: NSWindow

    /// A canvas over a blank 2× image of `size` points.
    init(
        _ mode: Mode = .capture, size: CGSize = CGSize(width: 800, height: 600), windowRects: [CGRect] = [],
        host: Host = Host()
    ) {
        self.host = host
        _ = NSApplication.shared
        let scale: CGFloat = 2
        let ctx = CGContext(
            data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let source = SourceImage(image: ctx.makeImage()!, pointSize: size)
        switch mode {
        case .capture:
            let screen = NSScreen.main!
            let global = windowRects.map { $0.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY) }
            surface = OverlayView(screen: screen, owner: host.overlay, source: source, windowRects: global)
        case .live:
            surface = OverlayView(screen: NSScreen.main!, owner: host.overlay)
        case .editor:
            surface = CanvasView(.image(source), host: host, haptics: host.haptics)
        }
        // A window gives the canvas a responder chain, so text fields can take focus.
        window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless,
            backing: .buffered, defer: false)
        window.contentView = surface
        window.acceptsMouseMovedEvents = true
    }

    // MARK: Observations

    var annotations: [Annotation] { canvas?.document.items ?? [] }
    var captureRegion: CGRect? { overlay?.region ?? canvas?.region }
    var toolbar: ToolbarControls { canvas!.toolbar }
    var toolPreferences: ToolPreferences { host.toolPreferences }
    var textField: NSTextView? { canvas?.subviews.lazy.compactMap { $0 as? NSTextView }.first }

    // MARK: Mouse

    func embedInScrollView() -> ZoomingScrollView {
        window.contentView = nil
        let scroll = ZoomingScrollView(document: surface, margin: 12)
        window.contentView = scroll
        scroll.layoutSubtreeIfNeeded()
        return scroll
    }

    func move(to p: CGPoint) {
        // Exercise both tracking-area delivery and the window's first responder.
        let event = mouseEvent(.mouseMoved, p)
        surface.mouseMoved(with: event)
        window.sendEvent(event)
    }

    func click(_ p: CGPoint, count: Int = 1) {
        let target = pointerTarget(at: p)
        target.mouseDown(with: mouseEvent(.leftMouseDown, p, clickCount: count))
        target.mouseUp(with: mouseEvent(.leftMouseUp, p, clickCount: count))
    }

    func drag(from a: CGPoint, to b: CGPoint, shift: Bool = false, optionAtStart: Bool = false) {
        drag(through: [a, b], shift: shift, holding: false, optionAtStart: optionAtStart)
    }

    /// Drags through `points`, one event each, the way a hand-drawn stroke arrives.
    func drag(through points: [CGPoint], shift: Bool = false) {
        drag(through: points, shift: shift, holding: false)
    }

    /// Drags and holds still at the end, as a pause does, before releasing.
    func dragHolding(from a: CGPoint, to b: CGPoint) {
        drag(through: [a, b], shift: false, holding: true)
    }

    func dragHolding(through points: [CGPoint]) {
        drag(through: points, shift: false, holding: true)
    }

    private func drag(through points: [CGPoint], shift: Bool, holding: Bool, optionAtStart: Bool = false) {
        guard let first = points.first, let last = points.last, points.count >= 2 else { return }
        let flags: NSEvent.ModifierFlags = shift ? .shift : []
        let target = pointerTarget(at: first)
        target.mouseDown(with: mouseEvent(.leftMouseDown, first, flags: optionAtStart ? .option : []))
        for point in points.dropFirst() {
            target.mouseDragged(with: mouseEvent(.leftMouseDragged, point, flags: flags))
        }
        if holding { canvas?.recognizeHeldStroke() }
        target.mouseUp(with: mouseEvent(.leftMouseUp, last, flags: flags))
    }

    func selectRegion(_ r: CGRect) {
        // Aim inside the first and last pixels, not at the exclusive far edges.
        let inset = 0.5 / (overlay?.source?.scale ?? window.backingScaleFactor)
        drag(from: CGPoint(x: r.minX + inset, y: r.minY + inset), to: CGPoint(x: r.maxX - inset, y: r.maxY - inset))
    }

    private var floatingToolbar: FloatingToolbar? {
        canvas?.subviews.compactMap { $0 as? FloatingToolbar }.first
    }

    var toolbarFrame: CGRect? { floatingToolbar?.frame }

    var optionsFrame: CGRect {
        toolbar.optionsRow.convert(toolbar.optionsRow.bounds, to: canvas)
    }

    func hitsToolbarButton(at point: CGPoint) -> Bool { surface.hitTest(point) is IconButton }

    func dragToolbar(from start: CGPoint, to end: CGPoint) throws {
        let hit = try XCTUnwrap(surface.hitTest(start))
        hit.mouseDown(with: mouseEvent(.leftMouseDown, start))
        hit.mouseDragged(with: mouseEvent(.leftMouseDragged, end))
        hit.mouseUp(with: mouseEvent(.leftMouseUp, end))
    }

    // MARK: Tools and keyboard

    func use(_ tool: Tool?) {
        toolbar.setTool(tool)
        canvas?.toolbar(didSelect: tool)
    }

    private var optionButtons: [IconButton] {
        toolbar.optionsRow.items.compactMap { item in
            if case let .control(view) = item { view as? IconButton } else { nil }
        }
    }

    /// Clicks the `n`th button in the toolbar's option row (separators don't count).
    func pickOption(_ n: Int) {
        let buttons = optionButtons
        guard buttons.indices.contains(n) else { return XCTFail("no option \(n)") }
        buttons[n].handler?()
    }

    func pickColor(_ paletteIndex: Int) {
        // The palette and custom color always come last.
        pickOption(optionButtons.count - ToolPreferences.palette.count - 1 + paletteIndex)
    }

    /// Picks `color` as if in the color panel the custom color button opens.
    func pickCustomColor(_ color: RGBAColor) { toolbar.optionsRow.pickCustomColor(color) }

    func press(_ keyCode: UInt16, _ flags: NSEvent.ModifierFlags = []) {
        (canvas ?? surface).keyDown(
            with: NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: keyCode)!)
    }

    func startScrolling() { canvas?.toolbar(didTrigger: .scrollingCapture) }
    func undo() { press(KeyCode.z, .command) }
    func redo() { press(KeyCode.z, [.command, .shift]) }

    // MARK: Text input

    /// Replaces the open field's text, as typing would.
    func type(_ text: String) {
        guard let editor = textField else { return XCTFail("no text field is open") }
        editor.selectAll(nil)
        editor.insertText(text, replacementRange: editor.selectedRange())
    }

    func pasteText(_ text: String) {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString(text, forType: .string)
        XCTAssertTrue(textField?.readSelection(from: board, type: .string) == true)
    }

    func pressShiftReturnInField() {
        guard let editor = textField else { return XCTFail("no text field is open") }
        editor.keyDown(
            with: NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .shift, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                isARepeat: false, keyCode: KeyCode.return)!)
    }

    func pressReturnInField() { fieldCommand(#selector(NSResponder.insertNewline(_:))) }
    func pressEscapeInField() { fieldCommand(#selector(NSResponder.cancelOperation(_:))) }

    private func fieldCommand(_ selector: Selector) {
        guard let editor = textField else { return XCTFail("no text field is open") }
        editor.doCommand(by: selector)
    }
}
