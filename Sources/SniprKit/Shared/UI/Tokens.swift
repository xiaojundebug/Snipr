import AppKit

/// Sizes shared by every Snipr control.
enum Metrics {
    /// The one spacing rhythm: between neighbouring buttons, on each side of a separator, and between
    /// buttons and their container's edge.
    static let gap: CGFloat = 4
    static let buttonSize: CGFloat = 34
    static let buttonCornerRadius: CGFloat = 6
}

extension NSColor {
    /// Toolbars and panels: pure white in light mode, dark gray in dark mode. System background colors can
    /// resolve to a slightly gray tone depending on context, so the values are fixed.
    static let surface = NSColor(name: "snipr.surface") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0x1E / 255, green: 0x1E / 255, blue: 0x1E / 255, alpha: 1)
            : .white
    }

    /// Laid over the screen outside the capture region.
    static let captureDimming = NSColor.black.withAlphaComponent(0.5)

    /// Selection frames, handles and selected controls.
    static let selectionAccent = NSColor.systemBlue
}
