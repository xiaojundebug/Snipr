import CoreGraphics
import simd

/// Recognises a freehand stroke as a straight line, an ellipse, or a rectangle.
public enum ShapeRecognizer {
    public enum Shape: Equatable, Sendable {
        case line(from: CGPoint, to: CGPoint)
        /// The box the ellipse is inscribed in.
        case ellipse(OrientedBox)
        case rect(OrientedBox)
    }

    /// A shape with how far, on average, the stroke sits from it, in points.
    private struct Candidate {
        let shape: Shape
        let error: CGFloat
    }

    // MARK: Tuning

    /// How many evenly spaced points a stroke is measured by.
    private static let sampleCount = 64
    /// The smallest a shape may be, in points: a line's length, an ellipse's or a rectangle's narrow side.
    private static let smallest: CGFloat = 8
    /// The least any shape lets the stroke stray, in points, so a small shape doesn't ask for a steadier
    /// hand than anyone has.
    private static let steadiness: CGFloat = 1.5
    /// How far a line's stroke may stray from it, as a share of its length.
    private static let lineTolerance: CGFloat = 0.04
    /// How close to horizontal, vertical or 45° a line, or to upright a rectangle or an ellipse, has to be
    /// to be squared up to it.
    private static let squaringAngle: CGFloat = 2 * .pi / 180
    /// How near its width an ellipse's height has to be for it to be drawn upright whatever its angle,
    /// which hardly shows on a near circle.
    private static let roundness: CGFloat = 0.95
    /// How far, on average, the stroke may sit from an ellipse or a rectangle, as a share of its diagonal.
    private static let fitTolerance: CGFloat = 0.045
    /// How near its start a stroke has to come back to be closed, as a share of its length.
    private static let closingReach: CGFloat = 0.05
    /// How far round its centre a closed stroke has to go.
    private static let closingSweep: CGFloat = 11 * .pi / 6
    /// How much of each of a rectangle's edges its stroke has to run along.
    private static let edgeCoverage: CGFloat = 0.5

    /// The shape `points` most likely draws, or nil when none fits closely: an unrecognised stroke is
    /// left exactly as it was drawn.
    public static func recognize(_ points: [CGPoint]) -> Shape? {
        let samples = smooth(resample(points))
        guard samples.count >= 2 else { return nil }
        guard let loop = closedLoop(samples) else { return line(from: samples) }

        // Each shape's error is the stroke's average distance from it, so the closer one wins. Only shapes
        // the stroke stays near are considered at all.
        let box = CGRect(boundingBoxOf: loop)
        let tolerance = max(steadiness, hypot(box.width, box.height) * fitTolerance)
        return
            [ellipse(from: loop), rectangle(from: loop, tolerance: tolerance)]
            .compactMap { $0 }
            .filter { $0.error <= tolerance }
            .min { $0.error < $1.error }?.shape
    }

    /// The stroke up to where it comes back to its start, or nil when it doesn't close: its second half
    /// has to come near the start, and the stroke has to go round, not merely there and back. What's drawn
    /// past that point is left out so it doesn't count twice, as long as it stays on the loop: a tail that
    /// leaves it, as in a Q, means the stroke is something else.
    private static func closedLoop(_ points: [CGPoint]) -> [CGPoint]? {
        guard let start = points.first, points.count >= 4 else { return nil }
        let reach = max(smallest, length(points) * closingReach)
        let distances = points.map { $0.distance(to: start) }
        guard let end = distances.indices.dropFirst(points.count / 2).min(by: { distances[$0] < distances[$1] }),
            distances[end] < reach
        else { return nil }
        let loop = Array(points[...end])
        let staysOnLoop = points[end...].allSatisfy { p in loop.contains { $0.distance(to: p) < reach } }
        return staysOnLoop && abs(sweep(of: loop)) > closingSweep ? loop : nil
    }

    /// How far the points turn about their centre, in radians; negative when clockwise.
    private static func sweep(of points: [CGPoint]) -> CGFloat {
        let center = centroid(points)
        let angles = points.map { atan2($0.y - center.y, $0.x - center.x) }
        return zip(angles, angles.dropFirst()).reduce(0) { $0 + ($1.1 - $1.0).remainder(dividingBy: 2 * .pi) }
    }

    // MARK: Candidates

    /// The line from where the stroke starts to where it ends, if the stroke stays close to it. A line
    /// nearly horizontal, vertical or at 45° turns about its start to lie exactly so.
    private static func line(from points: [CGPoint]) -> Shape? {
        guard let start = points.first, let end = points.last else { return nil }
        let span = start.distance(to: end)
        guard span > smallest else { return nil }
        let deviation = points.map { distance(from: $0, to: start, end) }.max() ?? 0
        guard deviation <= max(steadiness, span * lineTolerance) else { return nil }
        let angle = atan2(end.y - start.y, end.x - start.x)
        let isNearlySquare = abs(angle.remainder(dividingBy: .pi / 4)) <= squaringAngle
        return .line(from: start, to: isNearlySquare ? end.snappedTo45Degrees(around: start) : end)
    }

    /// The ellipse the stroke lies closest to, by the direct least-squares fit of Fitzgibbon et al. in
    /// Halíř and Flusser's stable form: its centre, axes and angle all come from the conic that fits best.
    private static func ellipse(from points: [CGPoint]) -> Candidate? {
        guard points.count >= 6 else { return nil }
        // Centred and scaled to unit spread, so the sums below stay well conditioned.
        let center = centroid(points)
        let spread = (points.reduce(0) { $0 + pow($1.distance(to: center), 2) } / CGFloat(points.count)).squareRoot()
        guard spread > 0 else { return nil }
        let unit = points.map { SIMD2(Double(($0.x - center.x) / spread), Double(($0.y - center.y) / spread)) }

        // The conic a·x² + b·xy + c·y² + d·x + e·y + f = 0, its quadratic part apart from the rest.
        var quadratic = simd_double3x3(), mixed = simd_double3x3(), linear = simd_double3x3()
        for p in unit {
            let q = SIMD3(p.x * p.x, p.x * p.y, p.y * p.y), l = SIMD3(p.x, p.y, 1)
            quadratic += outer(q, q)
            mixed += outer(q, l)
            linear += outer(l, l)
        }
        guard abs(linear.determinant) > 1e-12 else { return nil }
        let toLinear = -(linear.inverse * mixed.transpose)
        let reduced = (quadratic + mixed * toLinear).transpose  // columns are now rows
        // Premultiplied by the inverse of the constraint 4ac − b² = 1.
        let system = simd_double3x3(rows: [reduced[2] / 2, -reduced[1], reduced[0] / 2])
        guard let abc = eigenvectors(of: system).first(where: { 4 * $0.x * $0.z - $0.y * $0.y > 0 }) else {
            return nil
        }
        let conic = Conic(quadratic: abc, linear: toLinear * abc)
        guard let fitted = conic.ellipse else { return nil }

        let box = OrientedBox(
            center: CGPoint(x: center.x + fitted.center.x * spread, y: center.y + fitted.center.y * spread),
            size: CGSize(width: fitted.size.width * spread, height: fitted.size.height * spread),
            rotation: fitted.rotation)
        guard min(box.size.width, box.size.height) > smallest else { return nil }
        let error = unit.map(conic.distance).reduce(0, +) / Double(unit.count) * Double(spread)
        let isRound = min(box.size.width, box.size.height) >= max(box.size.width, box.size.height) * roundness
        return Candidate(shape: .ellipse(squared(box, isRound: isRound)), error: CGFloat(error))
    }

    /// a·x² + b·xy + c·y² + d·x + e·y + f = 0.
    private struct Conic {
        /// a, b, c.
        let quadratic: SIMD3<Double>
        /// d, e, f.
        let linear: SIMD3<Double>

        func value(at p: SIMD2<Double>) -> Double {
            simd_dot(quadratic, SIMD3(p.x * p.x, p.x * p.y, p.y * p.y)) + simd_dot(linear, SIMD3(p.x, p.y, 1))
        }

        /// Sampson's first-order estimate of the distance from `p` to the curve.
        func distance(to p: SIMD2<Double>) -> Double {
            let (a, b, c) = (quadratic.x, quadratic.y, quadratic.z)
            let gradient = SIMD2(2 * a * p.x + b * p.y + linear.x, b * p.x + 2 * c * p.y + linear.y)
            // The gradient vanishes only at the centre, as far from the curve as a point inside can be.
            return abs(value(at: p)) / max(simd_length(gradient), .leastNormalMagnitude)
        }

        /// The conic as an ellipse, or nil when it isn't one.
        var ellipse: OrientedBox? {
            let (a, b, c, d, e) = (quadratic.x, quadratic.y, quadratic.z, linear.x, linear.y)
            let discriminant = b * b - 4 * a * c
            guard discriminant < 0 else { return nil }
            let center = SIMD2((2 * c * d - b * e) / discriminant, (2 * a * e - b * d) / discriminant)
            let level = value(at: center)
            // The quadratic part's eigenvalues: the smaller one, of the major axis, lies a quarter turn
            // from the larger.
            let major = (0.5 * atan2(b, a - c) + .pi / 2).remainder(dividingBy: .pi)
            let mean = (a + c) / 2, half = ((a - c) * (a - c) + b * b).squareRoot() / 2
            let majorSquared = -level / (mean - half), minorSquared = -level / (mean + half)
            guard majorSquared > 0, minorSquared > 0, majorSquared.isFinite, center.x.isFinite, center.y.isFinite
            else { return nil }
            return OrientedBox(
                center: CGPoint(x: center.x, y: center.y),
                size: CGSize(width: 2 * majorSquared.squareRoot(), height: 2 * minorSquared.squareRoot()),
                rotation: major)
        }
    }

    /// The rectangle the stroke runs along, if it follows most of all four edges. Each edge sits where
    /// the stroke along it mostly lies, so a flick or an overshoot doesn't push it out. `tolerance` is how
    /// far from an edge the stroke still counts as running along it.
    private static func rectangle(from loop: [CGPoint], tolerance: CGFloat) -> Candidate? {
        let frame = OrientedBox(center: centroid(loop), size: .zero, rotation: edgeDirection(of: loop))
        let local = loop.map(frame.local)

        // From the outermost points in, twice: each edge moves to the median of the points nearest it.
        var rect = CGRect(boundingBoxOf: local)
        for _ in 0..<2 {
            var across: [[CGFloat]] = [[], [], [], []]
            for p in local {
                let edge = Edge.nearest(to: p, in: rect).edge
                across[edge.rawValue].append(edge.across(p))
            }
            guard across.allSatisfy({ !$0.isEmpty }) else { return nil }
            let m = across.map(median)
            rect = CGRect(corner: CGPoint(x: m[0], y: m[2]), opposite: CGPoint(x: m[1], y: m[3]))
        }
        guard min(rect.width, rect.height) > smallest else { return nil }

        // Every edge must be drawn along for most of its length: a triangle only touches one side of its
        // box at a corner, and a notch leaves a gap. Steps that stay near one edge count towards it.
        let nearest = local.map { Edge.nearest(to: $0, in: rect) }
        var drawn: [CGFloat] = [0, 0, 0, 0]
        for i in local.indices {
            let j = (i + 1) % local.count  // round to the start: the loop is closed
            let (edge, distance) = nearest[i]
            guard nearest[j].edge == edge, distance <= tolerance, nearest[j].distance <= tolerance else { continue }
            drawn[edge.rawValue] += abs(edge.along(local[j]) - edge.along(local[i]))
        }
        guard Edge.allCases.allSatisfy({ drawn[$0.rawValue] >= $0.length(of: rect) * edgeCoverage }) else {
            return nil
        }
        let total = nearest.reduce(0) { $0 + $1.distance }

        let box = OrientedBox(
            center: frame.world(CGPoint(x: rect.midX, y: rect.midY)), size: rect.size, rotation: frame.rotation)
        return Candidate(shape: .rect(squared(box)), error: total / CGFloat(local.count))
    }

    /// A rectangle's sides, in its own frame.
    private enum Edge: Int, CaseIterable {
        case left, right, bottom, top

        /// The edge of `rect` nearest `p`, and how far `p` is from its line.
        static func nearest(to p: CGPoint, in rect: CGRect) -> (edge: Edge, distance: CGFloat) {
            allCases.map { ($0, abs($0.across(p) - $0.position(in: rect))) }.min { $0.1 < $1.1 }!
        }

        /// The coordinate that measures distance across this edge.
        func across(_ p: CGPoint) -> CGFloat { self == .left || self == .right ? p.x : p.y }
        /// The coordinate that runs along this edge.
        func along(_ p: CGPoint) -> CGFloat { self == .left || self == .right ? p.y : p.x }

        func position(in rect: CGRect) -> CGFloat {
            switch self {
            case .left: rect.minX
            case .right: rect.maxX
            case .bottom: rect.minY
            case .top: rect.maxY
            }
        }

        func length(of rect: CGRect) -> CGFloat { self == .left || self == .right ? rect.height : rect.width }
    }

    // MARK: Geometry

    /// The direction a rectangle drawn by `points` runs, from the stroke's own segments: each one's angle
    /// taken four times over, so edges a quarter turn apart agree, and weighted by length.
    private static func edgeDirection(of points: [CGPoint]) -> CGFloat {
        var x: CGFloat = 0, y: CGFloat = 0
        for (a, b) in zip(points, points.dropFirst()) {
            let length = a.distance(to: b), angle = atan2(b.y - a.y, b.x - a.x)
            x += length * cos(4 * angle)
            y += length * sin(4 * angle)
        }
        return atan2(y, x) / 4
    }

    /// A light 1–2–1 average, taking the hand's shake out of the samples.
    private static func smooth(_ points: [CGPoint]) -> [CGPoint] {
        guard points.count > 2 else { return points }
        var result = points
        for i in 1..<(points.count - 1) {
            result[i] = CGPoint(
                x: (points[i - 1].x + 2 * points[i].x + points[i + 1].x) / 4,
                y: (points[i - 1].y + 2 * points[i].y + points[i + 1].y) / 4)
        }
        return result
    }

    /// `points` spread evenly along the stroke, so pointer speed doesn't weigh it.
    private static func resample(_ points: [CGPoint], count: Int = sampleCount) -> [CGPoint] {
        guard points.count > 1 else { return points }
        var cumulative: [CGFloat] = [0]
        for (a, b) in zip(points, points.dropFirst()) {
            cumulative.append(cumulative[cumulative.count - 1] + a.distance(to: b))
        }
        guard let total = cumulative.last, total > 0 else { return [points[0]] }
        var result: [CGPoint] = []
        var segment = 0
        for i in 0..<count {
            let target = total * CGFloat(i) / CGFloat(count - 1)
            while segment < cumulative.count - 2, cumulative[segment + 1] < target { segment += 1 }
            let span = cumulative[segment + 1] - cumulative[segment]
            let t = span > 0 ? (target - cumulative[segment]) / span : 0
            let a = points[segment], b = points[segment + 1]
            result.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
        }
        return result
    }

    /// `box` turned upright when it's within `squaringAngle` of it, or whatever its angle when `isRound`;
    /// a quarter turn swaps its sides.
    private static func squared(_ box: OrientedBox, isRound: Bool = false) -> OrientedBox {
        let quarter = CGFloat.pi / 2
        let turns = (box.rotation / quarter).rounded()
        guard isRound || abs(box.rotation - turns * quarter) <= squaringAngle else { return box }
        let isTurned = !isRound && Int(turns) % 2 != 0
        let size = isTurned ? CGSize(width: box.size.height, height: box.size.width) : box.size
        return OrientedBox(center: box.center, size: size, rotation: 0)
    }

    private static func centroid(_ points: [CGPoint]) -> CGPoint {
        let count = CGFloat(points.count)
        return CGPoint(
            x: points.reduce(0) { $0 + $1.x } / count,
            y: points.reduce(0) { $0 + $1.y } / count)
    }

    private static func length(_ points: [CGPoint]) -> CGFloat {
        zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
    }

    private static func median(_ values: [CGFloat]) -> CGFloat {
        values.sorted()[values.count / 2]
    }

    private static func distance(from p: CGPoint, to a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let squared = dx * dx + dy * dy
        guard squared > 0 else { return p.distance(to: a) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / squared))
        return p.distance(to: CGPoint(x: a.x + dx * t, y: a.y + dy * t))
    }

    // MARK: Linear algebra

    /// u·vᵀ.
    private static func outer(_ u: SIMD3<Double>, _ v: SIMD3<Double>) -> simd_double3x3 {
        simd_double3x3(columns: (u * v.x, u * v.y, u * v.z))
    }

    /// An eigenvector for each real eigenvalue of `m`.
    private static func eigenvectors(of m: simd_double3x3) -> [SIMD3<Double>] {
        let r = m.transpose  // r[i] is row i
        let trace = r[0].x + r[1].y + r[2].z
        let minors =
            r[0].x * r[1].y - r[0].y * r[1].x + r[0].x * r[2].z - r[0].z * r[2].x
            + r[1].y * r[2].z - r[1].z * r[2].y
        return realRoots(ofCubic: -trace, minors, -m.determinant).compactMap { eigenvalue in
            // Rows of m − λI span a plane; the eigenvector is normal to it.
            let rows = (m - eigenvalue * matrix_identity_double3x3).transpose
            let normal = [simd_cross(rows[0], rows[1]), simd_cross(rows[0], rows[2]), simd_cross(rows[1], rows[2])]
                .max { simd_length_squared($0) < simd_length_squared($1) }!
            return simd_length_squared(normal) > 0 ? simd_normalize(normal) : nil
        }
    }

    /// The real roots of x³ + a·x² + b·x + c.
    private static func realRoots(ofCubic a: Double, _ b: Double, _ c: Double) -> [Double] {
        let q = (a * a - 3 * b) / 9, r = (2 * a * a * a - 9 * a * b + 27 * c) / 54
        if r * r < q * q * q {
            let theta = acos(max(-1, min(1, r / (q * q * q).squareRoot()))), scale = -2 * q.squareRoot()
            return [0, 2 * Double.pi, -2 * Double.pi].map { scale * cos((theta + $0) / 3) - a / 3 }
        }
        let big = -copysign(cbrt(abs(r) + (r * r - q * q * q).squareRoot()), r)
        return [big + (big == 0 ? 0 : q / big) - a / 3]
    }
}
