import AppKit

/// The background of Snipr's floating controls: surface color with a hairline border, following
/// light / dark mode.
class SurfaceView: NSView {
    init(frame: NSRect = .zero, cornerRadius: CGFloat) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.setContinuousCorners(radius: cornerRadius)
        layer?.borderWidth = 0.5
    }

    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    // Layer colors are resolved CGColors, so they're set again whenever the appearance changes.
    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.surface.cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }
}

/// A hairline that fills its frame with the separator color. NSBox separators draw half a point off their
/// frame, which leaves uneven gaps on either side.
final class SeparatorView: NSView {
    override init(frame: NSRect = .zero) {
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.separatorColor.cgColor
        }
    }
}
