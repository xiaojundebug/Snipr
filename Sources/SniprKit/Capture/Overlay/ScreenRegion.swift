import AppKit
import SniprCore

/// A selection on one display. `frame` is in global AppKit points.
struct ScreenRegion {
    let screen: NSScreen
    let frame: CGRect

    var scale: CGFloat { screen.backingScaleFactor }

    /// Display-local points, measured from the bottom left.
    var localFrame: CGRect {
        frame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
    }

    /// ScreenCaptureKit measures the source rectangle from the display's top left.
    var sourceRect: CGRect { localFrame.flippedVertically(within: screen.frame.height) }
}

extension ScreenRegion {
    init(screen: NSScreen, localFrame: CGRect) {
        self.init(screen: screen, frame: localFrame.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY))
    }
}
