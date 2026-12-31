import AppKit

/// The background and shadow of a single floating toolbar row.
final class ToolbarSurface: SurfaceView {
    private static let blurRadius: CGFloat = 6
    static let shadowInset = blurRadius * 2
    private let gradient = CAGradientLayer()

    init(row: ToolbarRow) {
        // Keep the outer corners concentric with the buttons.
        let radius = Metrics.buttonCornerRadius + Metrics.gap
        super.init(frame: row.bounds, cornerRadius: radius)
        gradient.frame = bounds
        gradient.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        gradient.setContinuousCorners(radius: radius)
        layer?.addSublayer(gradient)

        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.16)
        shadow.shadowBlurRadius = Self.blurRadius
        shadow.shadowOffset = CGSize(width: 0, height: -1.5)
        self.shadow = shadow
        addSubview(row)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func updateLayer() {
        super.updateLayer()
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let tint: NSColor = dark ? .white : .black
        // AppKit's unflipped layer starts at the bottom. Shade the base or light the top edge.
        let shade = tint.withAlphaComponent(0.025).cgColor
        let clear = tint.withAlphaComponent(0).cgColor
        gradient.colors = dark ? [clear, shade] : [shade, clear]
        layer?.borderColor = tint.withAlphaComponent(dark ? 0.08 : 0.06).cgColor
    }
}
