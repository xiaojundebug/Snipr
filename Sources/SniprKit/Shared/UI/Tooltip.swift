import AppKit

/// The hint under a hovered button, the same in every Snipr window. AppKit's own tooltips sit below a
/// capture's overlay, so Snipr shows its own: one panel above every window, the capture's too.
enum Tooltip {
    /// How long the pointer rests on a button before its hint shows.
    static let delay: Duration = .milliseconds(600)
    /// A hint that hid this recently makes the next one show at once, as when sliding along a toolbar.
    static let warmPeriod: Duration = .milliseconds(500)

    /// The text on screen, if a hint is showing.
    static var text: String? { panel.isVisible ? label.stringValue : nil }
    /// Where the hint is, in screen coordinates.
    static var frame: CGRect { panel.frame }

    private static let panel = makePanel()
    private static let label = NSTextField(labelWithString: "")
    private static weak var owner: NSView?
    private static var pending: Task<Void, Never>?
    private static var hiddenAt: ContinuousClock.Instant?
    /// Hides the hint when the user clicks, types or scrolls anywhere in the app.
    private static var eventMonitor: Any?

    /// The pointer entered `view`: shows `text` under it after `delay`, or at once while warm.
    static func hover(_ view: NSView, text: String) {
        hide()
        owner = view
        startMonitoring()
        if let hiddenAt, hiddenAt.duration(to: .now) < warmPeriod {
            show(text, under: view)
        } else {
            pending = Task {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, owner === view else { return }
                show(text, under: view)
            }
        }
    }

    /// The pointer left `view`, or it went away: hides its hint.
    static func end(_ view: NSView) {
        if owner === view { hide() }
    }

    private static func hide() {
        pending?.cancel()
        pending = nil
        owner = nil
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        eventMonitor = nil
        if panel.isVisible {
            panel.orderOut(nil)
            hiddenAt = .now
        }
    }

    private static func startMonitoring() {
        eventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel]
        ) { event in
            MainActor.assumeIsolated { hide() }
            return event
        }
    }

    /// Centered under `view`, or over it when there's no room below, and kept on its screen.
    private static func show(_ text: String, under view: NSView) {
        guard let window = view.window, window.isVisible,
            let screen = window.screen?.frame
        else { return }
        let anchor = window.convertToScreen(view.convert(view.bounds, to: nil))
        panel.appearance = view.effectiveAppearance
        label.stringValue = text
        // The label adds about 2 points on each side of its own.
        let padding = CGSize(width: 4, height: 3), gap: CGFloat = 4, margin: CGFloat = 4
        let textSize = label.fittingSize
        let size = CGSize(
            width: ceil(textSize.width) + padding.width * 2, height: ceil(textSize.height) + padding.height * 2)
        let x = min(max(anchor.midX - size.width / 2, screen.minX + margin), screen.maxX - margin - size.width)
        let below = anchor.minY - gap - size.height
        let y = below >= screen.minY + margin ? below : anchor.maxY + gap
        panel.setFrame(CGRect(origin: CGPoint(x: x, y: y), size: size), display: false)
        label.frame = CGRect(origin: CGPoint(x: padding.width, y: padding.height), size: textSize)
        panel.orderFrontRegardless()
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)  // above a capture
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none

        let background = NSVisualEffectView()
        background.material = .toolTip
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 5
        background.layer?.masksToBounds = true
        label.font = .toolTipsFont(ofSize: 0)
        label.textColor = .labelColor
        background.addSubview(label)
        panel.contentView = background
        return panel
    }
}
