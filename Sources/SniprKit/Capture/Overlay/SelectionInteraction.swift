import AppKit
import SniprCore

extension RegionSelector.Activity {
    var showsHandles: Bool {
        switch self {
        case .idle, .resizing: true
        case .creating, .moving: false
        }
    }

    var showsMagnifier: Bool {
        switch self {
        case .creating, .resizing: true
        case .idle, .moving: false
        }
    }

    var cursor: NSCursor {
        switch self {
        case .idle: .arrow
        case .creating: .crosshair
        case .moving: .openHand
        case .resizing(let handle): Handles.cursor(for: handle)
        }
    }

    var dragCursor: NSCursor? {
        switch self {
        case .idle: nil
        case .moving: .closedHand
        default: cursor
        }
    }
}

extension RegionSelector {
    /// Arrow keys step by source pixels even when the image is magnified.
    func arrowDelta(for event: NSEvent) -> CGPoint? {
        let step = (event.modifierFlags.contains(.shift) ? 10 : 1) / scale
        return switch event.keyCode {
        case KeyCode.leftArrow: CGPoint(x: -step, y: 0)
        case KeyCode.rightArrow: CGPoint(x: step, y: 0)
        case KeyCode.downArrow: CGPoint(x: 0, y: -step)
        case KeyCode.upArrow: CGPoint(x: 0, y: step)
        default: nil
        }
    }
}

extension NSView {
    func moveSelectionCursor(from point: CGPoint, by delta: CGPoint, scale: CGFloat, in window: NSWindow) -> CGPoint {
        let pixel = bounds.pixelRect(at: point, scale: scale).offsetBy(dx: delta.x, dy: delta.y).clamped(to: bounds)
        let target = CGPoint(x: pixel.midX, y: pixel.midY)
        let global = window.convertPoint(toScreen: convert(target, to: nil))
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        CGWarpMouseCursorPosition(CGPoint(x: global.x, y: primaryHeight - global.y))
        return target
    }
}
