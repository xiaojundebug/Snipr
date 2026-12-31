import AppKit

/// Floating action shared by screenshot selections and pinned images.
final class RoundButton: NSView {
    let button: IconButton

    init(icon: IconName, tint: NSColor = .black, tooltip: String, action: @escaping () -> Void) {
        button = IconButton(image: Icon.image(icon, size: 16), handler: action)
        super.init(frame: CGRect(x: 0, y: 0, width: 28, height: 28))
        // Keep the icon's hover and pressed fills dark against the fixed white background.
        appearance = NSAppearance(named: .aqua)
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.cgColor
        layer?.cornerCurve = .circular
        layer?.cornerRadius = bounds.width / 2
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.black.withAlphaComponent(0.15).cgColor
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = 0.2
        layer?.shadowRadius = 3
        layer?.shadowOffset = CGSize(width: 0, height: -1)

        button.frame = bounds
        button.layer?.cornerCurve = .circular
        button.layer?.cornerRadius = bounds.width / 2
        button.tint = tint
        button.toolTip = tooltip
        button.setAccessibilityLabel(tooltip)
        addSubview(button)
    }

    func update(icon: IconName, tooltip: String) {
        let image = Icon.image(icon, size: 16)
        guard button.image !== image else { return }
        button.image = image
        button.toolTip = tooltip
        button.setAccessibilityLabel(tooltip)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard hypot(point.x - frame.midX, point.y - frame.midY) <= frame.width / 2 else { return nil }
        return super.hitTest(point)
    }
}
