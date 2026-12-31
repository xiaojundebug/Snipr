import CoreGraphics

/// Paths shared by drawing and hit testing, so what you see is exactly what you can pick.
public enum AnnotationPaths {
    /// A curve through the midpoints of consecutive samples, smoothing out mouse jitter.
    public static func smoothCurve(through points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 1 else {
            path.addLine(to: first)  // a dot: lets a round cap draw a single click
            return path
        }
        for (previous, current) in zip(points, points.dropFirst()) {
            path.addQuadCurve(
                to: CGPoint(x: (previous.x + current.x) / 2, y: (previous.y + current.y) / 2),
                control: previous)
        }
        path.addLine(to: points[points.count - 1])
        return path
    }

    /// What a highlighter's chisel nib covers moving through `points`: `width` thick across a horizontal
    /// stroke, thinner up and down, its ends cut on the nib's slant.
    public static func chiselStroke(through points: [CGPoint], width: CGFloat) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        // The nib, slanted 30° from upright: half its length, as an offset from its middle.
        let nib = CGPoint(x: width / 2 * tan(.pi / 6), y: width / 2)
        let steps = points.contains { $0 != first } ? points : [first, CGPoint(x: first.x + 1, y: first.y)]
        for (a, b) in zip(steps, steps.dropFirst()) {
            let cross = (b.x - a.x) * nib.y - (b.y - a.y) * nib.x
            guard cross != 0 else { continue }  // along the nib: nothing new
            // Each step's sweep, all wound the same way so where they overlap they fill once.
            let quad = [
                CGPoint(x: a.x + nib.x, y: a.y + nib.y), CGPoint(x: b.x + nib.x, y: b.y + nib.y),
                CGPoint(x: b.x - nib.x, y: b.y - nib.y), CGPoint(x: a.x - nib.x, y: a.y - nib.y),
            ]
            path.addLines(between: cross > 0 ? quad : quad.reversed())
            path.closeSubpath()
        }
        return path
    }

    public static func line(from a: CGPoint, to b: CGPoint) -> CGPath {
        let path = CGMutablePath()
        path.move(to: a)
        path.addLine(to: b)
        return path
    }

    /// Both styles share the triangular tip. Two heads leave at least 40% of the length for the shaft.
    public static func arrow(from a: CGPoint, to b: CGPoint, width: CGFloat, doubleHeaded: Bool = false) -> CGPath {
        let path = CGMutablePath()
        let length = a.distance(to: b)
        guard length > 1, width > 0 else { return path }
        let head = min(width * 6 * 1.08, length * (doubleHeaded ? 0.3 : 0.5))
        let barb = head / 2.16
        let neck = doubleHeaded ? barb * 0.3 : barb * 1.25 / 3
        let tail = doubleHeaded ? neck : min(0.3, neck)
        let start = doubleHeaded ? head : 0
        let base = length - head
        let transform = CGAffineTransform(translationX: a.x, y: a.y).rotated(by: atan2(b.y - a.y, b.x - a.x))
        path.addLines(
            between: [
                CGPoint(x: start, y: -tail), CGPoint(x: base, y: -neck), CGPoint(x: base, y: -barb),
                CGPoint(x: length, y: 0),
                CGPoint(x: base, y: barb), CGPoint(x: base, y: neck), CGPoint(x: start, y: tail),
            ], transform: transform)
        if doubleHeaded {
            path.addLine(to: CGPoint(x: head, y: barb), transform: transform)
            path.addLine(to: .zero, transform: transform)
            path.addLine(to: CGPoint(x: head, y: -barb), transform: transform)
        } else {
            path.addArc(
                center: .zero, radius: tail, startAngle: .pi / 2, endAngle: 3 * .pi / 2, clockwise: false,
                transform: transform)
        }
        path.closeSubpath()
        return path
    }
}
