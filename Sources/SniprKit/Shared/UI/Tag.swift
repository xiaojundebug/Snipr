import AppKit

/// A small dark label of white text laid over a capture: a region's pixel size, a pin's zoom level.
enum Tag {
    private static let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
        .foregroundColor: NSColor.white,
    ]

    static func size(of text: String) -> CGSize {
        let size = NSAttributedString(string: text, attributes: attributes).size()
        return CGSize(width: size.width + 10, height: size.height + 4)
    }

    /// Draws `text` in `box`, sized by `size(of:)`, into the current graphics context.
    static func draw(_ text: String, in box: CGRect) {
        NSColor.black.withAlphaComponent(0.8).setFill()
        ContinuousCorners.bezierPath(box, radius: 4).fill()
        NSAttributedString(string: text, attributes: attributes).draw(at: CGPoint(x: box.minX + 5, y: box.minY + 2))
    }
}

/// A tag as a view, sized to its text. Clicks pass through it.
final class TagView: NSView {
    var text = "" {
        didSet {
            setFrameSize(Tag.size(of: text))
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        Tag.draw(text, in: bounds)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
