import AppKit
import SwiftUI

/// Apple-style continuous ("squircle") corners: curvature eases into the straight edges instead of
/// jumping at the tangent point like a plain circular arc (CSS `border-radius`).
/// Use these instead of `NSBezierPath(roundedRect:)` / `CGPath(roundedRect:)`.
enum ContinuousCorners {
    static func path(_ rect: CGRect, radius: CGFloat) -> CGPath {
        RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect).cgPath
    }

    static func bezierPath(_ rect: CGRect, radius: CGFloat) -> NSBezierPath {
        NSBezierPath(cgPath: path(rect, radius: radius))
    }
}

extension CALayer {
    func setContinuousCorners(radius: CGFloat) {
        cornerRadius = radius
        cornerCurve = .continuous
    }
}
