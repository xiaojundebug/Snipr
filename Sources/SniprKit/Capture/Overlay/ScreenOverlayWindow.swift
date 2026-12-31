import AppKit

/// One interactive panel per display. A snapshot covers the desktop only for frozen selection.
final class ScreenOverlayWindow: NSPanel {
    let overlay: OverlayView

    init(view: OverlayView) {
        overlay = view
        let frame = view.display.frame
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        setFrame(frame, display: false)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = view.source != nil
        hasShadow = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        animationBehavior = .none

        guard let source = view.source else {
            // A fully clear panel lets clicks through the undimmed hole on macOS.
            backgroundColor = NSColor.black.withAlphaComponent(0.01)
            contentView = view
            return
        }
        let container = NSView(frame: CGRect(origin: .zero, size: frame.size))
        container.wantsLayer = true
        container.layer?.contents = source.image
        container.layer?.contentsGravity = .resize
        container.layer?.magnificationFilter = .nearest
        container.addSubview(view)
        contentView = container
    }

    // A click on a blocked display must not take the field editor or shortcuts away from the active one.
    override var canBecomeKey: Bool { overlay.acceptsCaptureInput }
    override var canBecomeMain: Bool { overlay.source != nil && canBecomeKey }

    /// Another app took the keyboard (a full-screen app does when the pointer reveals its menu bar): take it
    /// back. Snipr's own windows, such as another screen's overlay or the color panel, may have it.
    override func resignKey() {
        super.resignKey()
        guard overlay.source != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, isVisible, NSApp.keyWindow == nil else { return }
            makeKey()
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        TextEditingShortcuts.handle(event, in: self) || super.performKeyEquivalent(with: event)
    }
}
