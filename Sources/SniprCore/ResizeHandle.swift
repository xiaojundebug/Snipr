import CoreGraphics

/// Handle geometry in source points. One display point spans `unit` source points.
public struct HandleLayout: Sendable {
    public let unit: CGFloat
    public var radius: CGFloat { 4 * unit }
    public var strokeWidth: CGFloat { unit }
    var turnGap: CGFloat { 28 * unit }

    public init(zoom: CGFloat = 1) {
        unit = 1 / zoom
    }

    private var spacing: CGFloat { 2 * radius + 2 * unit }

    func expandedFrame(_ frame: CGRect) -> CGRect {
        let x = min(0, (frame.width - spacing) / 2)
        let y = min(0, (frame.height - spacing) / 2)
        return frame.insetBy(dx: x, dy: y)
    }

    /// Short edges omit midpoints. Separate the corners without changing the underlying frame.
    public func positions(in frame: CGRect) -> [(handle: ResizeHandle, point: CGPoint)] {
        let expanded = expandedFrame(frame)
        return ResizeHandle.all.compactMap { handle in
            if handle.dx == 0 && frame.width < 2 * spacing { return nil }
            if handle.dy == 0 && frame.height < 2 * spacing { return nil }
            return (handle, handle.point(in: expanded))
        }
    }

    /// Include the visible border. Overlapping line endpoints favor the nearer dot.
    public func nearest<Handle>(to point: CGPoint, among positions: [(handle: Handle, point: CGPoint)]) -> Handle? {
        let hitRadius = radius + strokeWidth / 2
        var nearest: Handle?
        var bestDistance = CGFloat.infinity
        for (handle, center) in positions {
            let distance = center.distance(to: point)
            if distance <= hitRadius, distance < bestDistance {
                nearest = handle
                bestDistance = distance
            }
        }
        return nearest
    }
}

/// One of a rectangle's eight resize handles: a corner or an edge midpoint. Used by the capture region and
/// by annotations that reshape through a frame.
public struct ResizeHandle: Hashable, Sendable {
    /// -1 moves the min edge, 1 the max edge, 0 neither.
    public let dx: Int, dy: Int

    public init(dx: Int, dy: Int) {
        self.dx = dx
        self.dy = dy
    }

    /// Corners and edge midpoints, bottom row first.
    public static let all: [ResizeHandle] = [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)]
        .map { ResizeHandle(dx: $0.0, dy: $0.1) }

    public func point(in r: CGRect) -> CGPoint {
        CGPoint(
            x: dx < 0 ? r.minX : dx > 0 ? r.maxX : r.midX,
            y: dy < 0 ? r.minY : dy > 0 ? r.maxY : r.midY)
    }

    /// Moves the edges this handle controls by `d`. Dragging past the opposite edge flips the rectangle.
    /// `keepingAspect` makes a corner scale both sides alike about the opposite corner, following the drag
    /// along the diagonal; edges ignore it.
    public func resize(_ r: CGRect, by d: CGPoint, keepingAspect: Bool = false) -> CGRect {
        if keepingAspect, dx != 0, dy != 0 {
            let fixed = ResizeHandle(dx: -dx, dy: -dy).point(in: r)
            let diagonal = CGPoint(x: point(in: r).x - fixed.x, y: point(in: r).y - fixed.y)
            let length2 = diagonal.x * diagonal.x + diagonal.y * diagonal.y
            if length2 > 0 {
                let scale = 1 + (d.x * diagonal.x + d.y * diagonal.y) / length2
                return CGRect(
                    corner: fixed,
                    opposite: CGPoint(x: fixed.x + diagonal.x * scale, y: fixed.y + diagonal.y * scale))
            }
        }
        var minX = r.minX, maxX = r.maxX, minY = r.minY, maxY = r.maxY
        if dx < 0 { minX += d.x } else if dx > 0 { maxX += d.x }
        if dy < 0 { minY += d.y } else if dy > 0 { maxY += d.y }
        return CGRect(corner: CGPoint(x: minX, y: minY), opposite: CGPoint(x: maxX, y: maxY))
    }
}
