import CoreGraphics

extension CGRect {
    /// The rectangle spanned by two opposite corners, in either order.
    public init(corner a: CGPoint, opposite b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// The smallest rectangle containing every point; `.null` for none.
    public init(boundingBoxOf points: [CGPoint]) {
        guard let first = points.first else { self = .null; return }
        self = points.dropFirst().reduce(CGRect(origin: first, size: .zero)) {
            $0.union(CGRect(origin: $1, size: .zero))
        }
    }

    /// The square anchored at `a` that reaches toward `b` with its longer side (a ⇧-drag).
    public init(squareFrom a: CGPoint, toward b: CGPoint) {
        let side = max(abs(b.x - a.x), abs(b.y - a.y))
        self.init(
            corner: a,
            opposite: CGPoint(
                x: a.x + (b.x >= a.x ? side : -side),
                y: a.y + (b.y >= a.y ? side : -side)))
    }

    /// Top-left image pixel under a bottom-left view point. At the outer edges use the last valid pixel.
    public func pixelIndex(at point: CGPoint, scale: CGFloat) -> (x: Int, y: Int) {
        let x = floor((point.x - minX) * scale)
        let y = floor((maxY - point.y) * scale)
        return (
            max(0, Int(min(x, (width * scale).rounded() - 1))),
            max(0, Int(min(y, (height * scale).rounded() - 1)))
        )
    }

    /// The full cell of the sampled pixel, in view points.
    public func pixelRect(at point: CGPoint, scale: CGFloat) -> CGRect {
        let pixel = pixelIndex(at: point, scale: scale)
        return CGRect(
            x: minX + CGFloat(pixel.x) / scale, y: maxY - CGFloat(pixel.y + 1) / scale,
            width: 1 / scale, height: 1 / scale)
    }

    /// Snapped to the nearest pixel boundaries of a display with `scale` pixels per point.
    public func pixelAligned(scale: CGFloat) -> CGRect {
        let x = minX.pixelAligned(scale: scale)
        let y = minY.pixelAligned(scale: scale)
        return CGRect(
            x: x,
            y: y,
            width: maxX.pixelAligned(scale: scale) - x,
            height: maxY.pixelAligned(scale: scale) - y)
    }

    /// Moved as little as possible to lie inside `bounds` (which must be at least as large).
    public func clamped(to bounds: CGRect) -> CGRect {
        var r = self
        r.origin.x = min(max(bounds.minX, r.minX), bounds.maxX - r.width)
        r.origin.y = min(max(bounds.minY, r.minY), bounds.maxY - r.height)
        return r
    }

    /// Converts between top-left-origin global coordinates (Quartz window lists) and bottom-left-origin
    /// ones (AppKit). `height` is the primary display's height; the conversion is its own inverse.
    public func flippedVertically(within height: CGFloat) -> CGRect {
        CGRect(x: minX, y: height - maxY, width: width, height: self.height)
    }
}

extension CGFloat {
    /// Snapped to the pixel grid of a display with `scale` pixels per point.
    public func pixelAligned(scale: CGFloat) -> CGFloat {
        (self * scale).rounded() / scale
    }
}

extension CGPoint {
    public func offsetBy(dx: CGFloat, dy: CGFloat) -> CGPoint {
        CGPoint(x: x + dx, y: y + dy)
    }

    /// The nearest point inside `bounds`.
    public func clamped(to bounds: CGRect) -> CGPoint {
        CGPoint(x: min(max(bounds.minX, x), bounds.maxX), y: min(max(bounds.minY, y), bounds.maxY))
    }

    public func distance(to other: CGPoint) -> CGFloat {
        hypot(other.x - x, other.y - y)
    }

    /// This point rotated about `origin` to the nearest multiple of 45° (a ⇧-drag).
    public func snappedTo45Degrees(around origin: CGPoint) -> CGPoint {
        let length = distance(to: origin)
        guard length > 0 else { return self }
        let step = CGFloat.pi / 4
        let angle = (atan2(y - origin.y, x - origin.x) / step).rounded() * step
        return CGPoint(x: origin.x + cos(angle) * length, y: origin.y + sin(angle) * length)
    }

    /// Snapped to the pixel grid of a display with `scale` pixels per point.
    public func pixelAligned(scale: CGFloat) -> CGPoint {
        CGPoint(x: x.pixelAligned(scale: scale), y: y.pixelAligned(scale: scale))
    }
}

/// A rectangle that can be turned: its own width and height about its centre, at `rotation` radians.
public struct OrientedBox: Equatable, Codable, Sendable {
    public var center: CGPoint
    public var size: CGSize
    public var rotation: CGFloat

    public init(center: CGPoint, size: CGSize, rotation: CGFloat = 0) {
        self.center = center
        self.size = size
        self.rotation = rotation
    }

    /// The upright box a `CGRect` describes.
    public init(_ frame: CGRect) {
        self.init(center: CGPoint(x: frame.midX, y: frame.midY), size: frame.size)
    }

    /// The smallest upright rectangle holding the box.
    public var boundingBox: CGRect {
        guard rotation != 0 else {
            return CGRect(
                x: center.x - size.width / 2, y: center.y - size.height / 2,
                width: size.width, height: size.height)
        }
        return CGRect(boundingBoxOf: corners)
    }

    /// Snap upright edges to pixels. For a rotated box, move only the centre to preserve its shape.
    public func pixelAligned(scale: CGFloat) -> OrientedBox {
        guard rotation != 0 else { return OrientedBox(boundingBox.pixelAligned(scale: scale)) }
        return OrientedBox(center: center.pixelAligned(scale: scale), size: size, rotation: rotation)
    }

    /// The four corners, from the bottom left of the box's own frame, counter-clockwise.
    public var corners: [CGPoint] {
        [(-1, -1), (1, -1), (1, 1), (-1, 1)].map {
            world(CGPoint(x: $0.0 * size.width / 2, y: $0.1 * size.height / 2))
        }
    }

    /// A point of the box's own frame, which is centred on the box, in canvas coordinates.
    public func world(_ p: CGPoint) -> CGPoint {
        let c = cos(rotation), s = sin(rotation)
        return CGPoint(x: center.x + p.x * c - p.y * s, y: center.y + p.x * s + p.y * c)
    }

    /// A canvas point in the box's own frame.
    public func local(_ p: CGPoint) -> CGPoint {
        let c = cos(rotation), s = sin(rotation)
        let dx = p.x - center.x, dy = p.y - center.y
        return CGPoint(x: dx * c + dy * s, y: -dx * s + dy * c)
    }

    /// The box's outline.
    public var outline: CGPath { path { CGPath(rect: $0, transform: nil) } }

    /// The ellipse inscribed in the box.
    public var ellipseOutline: CGPath { path { CGPath(ellipseIn: $0, transform: nil) } }

    func path(_ build: (CGRect) -> CGPath) -> CGPath {
        var transform = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: rotation)
        return build(
            CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        ).copy(using: &transform)!
    }

    /// The box with `handle` dragged by `d`, measured along the box's own axes; see `ResizeHandle.resize`.
    public func resizing(_ handle: ResizeHandle, by d: CGPoint, keepingAspect: Bool = false) -> OrientedBox {
        let c = cos(rotation), s = sin(rotation)
        let along = CGPoint(x: d.x * c + d.y * s, y: -d.x * s + d.y * c)
        let own = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        let resized = handle.resize(own, by: along, keepingAspect: keepingAspect)
        return OrientedBox(
            center: world(CGPoint(x: resized.midX, y: resized.midY)), size: resized.size,
            rotation: rotation)
    }
}
