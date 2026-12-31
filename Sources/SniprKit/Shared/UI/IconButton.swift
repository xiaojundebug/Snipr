import AppKit

/// Closure-based borderless icon button with hover / pressed / selected feedback.
final class IconButton: NSButton {
    var handler: (() -> Void)?
    var isSelected = false { didSet { updateAppearance() } }
    /// Icon color when not selected / disabled (e.g. red for cancel); nil = label color.
    var tint: NSColor? { didSet { updateAppearance() } }
    private var isHovered = false { didSet { if isHovered != oldValue { updateAppearance() } } }
    private var isPressed = false { didSet { if isPressed != oldValue { updateAppearance() } } }

    convenience init(icon: IconName, tooltip: String, tint: NSColor? = nil, handler: @escaping () -> Void = {}) {
        self.init(image: Icon.image(icon, size: 20), handler: handler)
        toolTip = tooltip
        self.tint = tint
        updateAppearance()  // property observers don't run during initialization
    }

    convenience init(image: NSImage, handler: @escaping () -> Void) {
        self.init(frame: .zero)
        self.image = image
        self.handler = handler
        isBordered = false
        imagePosition = .imageOnly
        imageScaling = .scaleNone
        target = self
        action = #selector(fire)
        wantsLayer = true
        layer?.setContinuousCorners(radius: Metrics.buttonCornerRadius)
        // Follows the button's bounds by itself (.inVisibleRect), so it's added once.
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self, userInfo: nil))
        updateAppearance()
    }

    @objc private func fire() { handler?() }

    /// Clickable even when the window isn't active (e.g. the scrolling capture panel).
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var isEnabled: Bool { didSet { updateAppearance() } }

    /// Shown by `Tooltip` rather than AppKit, whose tooltips can't appear over a capture.
    override var toolTip: String? {
        get { tooltip }
        set {
            tooltip = newValue
            setAccessibilityHelp(newValue)
        }
    }
    private var tooltip: String?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        if let tooltip { Tooltip.hover(self, text: tooltip) }
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        Tooltip.end(self)
    }

    override func mouseDown(with event: NSEvent) {
        Tooltip.end(self)
        guard isEnabled else { return }
        isPressed = true
        super.mouseDown(with: event)  // runs the click-tracking loop until mouse up
        isPressed = false
    }

    override func viewDidHide() {
        super.viewDidHide()
        isHovered = false
        isPressed = false
        Tooltip.end(self)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        Tooltip.end(self)
    }

    /// Background opacities per state. Dark mode needs stronger values: a faint wash that works on a
    /// light toolbar disappears on a dark one, and hover (neutral) must stay distinct from selected (blue).
    private struct StateStyle {
        let hover, pressed, selected, selectedHover, selectedPressed: CGFloat
        static let light = StateStyle(
            hover: 0.06, pressed: 0.12, selected: 0.15, selectedHover: 0.22, selectedPressed: 0.30)
        static let dark = StateStyle(
            hover: 0.12, pressed: 0.20, selected: 0.30, selectedHover: 0.38, selectedPressed: 0.46)
    }

    private func updateAppearance() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let style = isDark ? StateStyle.dark : StateStyle.light
        contentTintColor = !isEnabled ? .tertiaryLabelColor : (isSelected ? .selectionAccent : (tint ?? .labelColor))
        // Resolve inside the view's appearance: `withAlphaComponent` freezes a dynamic color in the
        // *current* appearance, so doing it outside would turn dark-mode hover black instead of white.
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let background: NSColor?
            switch (isEnabled, isSelected, isPressed, isHovered) {
            case (false, _, _, _): background = nil
            case (_, true, true, _): background = NSColor.selectionAccent.withAlphaComponent(style.selectedPressed)
            case (_, true, _, true): background = NSColor.selectionAccent.withAlphaComponent(style.selectedHover)
            case (_, true, _, _): background = NSColor.selectionAccent.withAlphaComponent(style.selected)
            case (_, _, true, _): background = NSColor.labelColor.withAlphaComponent(style.pressed)
            case (_, _, _, true): background = NSColor.labelColor.withAlphaComponent(style.hover)
            default: background = nil
            }
            layer?.backgroundColor = background?.cgColor
        }
    }
}
