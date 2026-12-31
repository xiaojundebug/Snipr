import AppKit

/// Noninteractive shade for a fixed capture. The underlying app receives clicks and scrolling.
/// Displays other than the selected one are fully dimmed.
final class RegionIndicatorWindow: NSWindow {
    init(screen: NSScreen, region: ScreenRegion, border: RegionChrome.Border) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = true  // scrolling goes to the app underneath
        hasShadow = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isReleasedWhenClosed = false
        animationBehavior = .none  // appear instantly: a fade-in would let the screen flash through
        contentView = DimView(hole: screen == region.screen ? region.localFrame : nil, border: border)
    }

    private final class DimView: NSView {
        let hole: CGRect?
        let border: RegionChrome.Border

        init(hole: CGRect?, border: RegionChrome.Border) {
            self.hole = hole
            self.border = border
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError() }

        override func draw(_ dirtyRect: NSRect) {
            guard let ctx = NSGraphicsContext.current?.cgContext else { return }
            Dimming.draw(in: ctx, bounds: bounds, excluding: hole)
            if let hole { RegionChrome.drawBorder(hole, style: border, in: ctx) }
        }
    }
}
