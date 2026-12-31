import CoreGraphics
import SniprCore
import XCTest

final class ShapeRecognizerTests: XCTestCase {
    // MARK: Strokes

    private let rectangle = [
        CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 100),
        CGPoint(x: 300, y: 220), CGPoint(x: 100, y: 220), CGPoint(x: 100, y: 100),
    ]

    /// Points along the path through `corners`, `steps` per side.
    private func stroke(through corners: [CGPoint], steps: Int = 16) -> [CGPoint] {
        var points: [CGPoint] = []
        for (a, b) in zip(corners, corners.dropFirst()) {
            for i in 0..<steps {
                let t = CGFloat(i) / CGFloat(steps)
                points.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        points.append(corners[corners.count - 1])
        return points
    }

    private func ellipse(center: CGPoint, radii: CGSize, steps: Int = 64) -> [CGPoint] {
        (0..<steps).map { i in
            let t = 2 * CGFloat.pi * CGFloat(i) / CGFloat(steps - 1)
            return CGPoint(x: center.x + radii.width * cos(t), y: center.y + radii.height * sin(t))
        }
    }

    private func jittered(_ points: [CGPoint], by amount: CGFloat) -> [CGPoint] {
        points.enumerated().map { index, p in
            let wobble = CGFloat(index % 3 - 1) * amount
            return CGPoint(x: p.x + wobble, y: p.y - wobble)
        }
    }

    private func rotated(_ points: [CGPoint], by degrees: CGFloat, around center: CGPoint) -> [CGPoint] {
        let angle = degrees * .pi / 180
        return points.map { p in
            let dx = p.x - center.x, dy = p.y - center.y
            return CGPoint(
                x: center.x + dx * cos(angle) - dy * sin(angle),
                y: center.y + dx * sin(angle) + dy * cos(angle))
        }
    }

    // MARK: Tests

    /// An angle folded to [0, π): a box's direction repeats that way.
    private func folded(_ angle: CGFloat) -> CGFloat {
        let step = CGFloat.pi
        return ((angle.truncatingRemainder(dividingBy: step)) + step).truncatingRemainder(dividingBy: step)
    }

    func testATiltedEllipseKeepsItsAngle() {
        let upright = ellipse(center: CGPoint(x: 200, y: 200), radii: CGSize(width: 100, height: 60))
        let tilted = rotated(upright, by: 20, around: CGPoint(x: 200, y: 200))
        guard case let .ellipse(box)? = ShapeRecognizer.recognize(jittered(tilted, by: 1.5)) else {
            return XCTFail("expected an ellipse")
        }
        XCTAssertEqual(folded(box.rotation), folded(20 * .pi / 180), accuracy: 0.12)
    }

    func testATiltedRectangleKeepsItsAngle() {
        let tilted = rotated(rectangle, by: 20, around: CGPoint(x: 200, y: 160))
        guard case let .rect(box)? = ShapeRecognizer.recognize(jittered(stroke(through: tilted), by: 1.5)) else {
            return XCTFail("expected a rectangle")
        }
        XCTAssertEqual(folded(box.rotation), folded(20 * .pi / 180), accuracy: 0.12)
    }

    func testASlightlyTiltedRectangleIsStillARectangle() {
        let tilted = rotated(rectangle, by: 5, around: CGPoint(x: 200, y: 160))
        guard case .rect? = ShapeRecognizer.recognize(jittered(stroke(through: tilted), by: 1.5)) else {
            return XCTFail("expected a rectangle")
        }
    }

    func testARoundedRectangleIsStillARectangle() {
        let r = CGRect(x: 100, y: 100, width: 200, height: 120)
        let radius: CGFloat = 20
        func arc(_ center: CGPoint, _ from: CGFloat, _ to: CGFloat) -> [CGPoint] {
            (0...8).map { i in
                let t = from + (to - from) * CGFloat(i) / 8
                return CGPoint(x: center.x + radius * cos(t), y: center.y + radius * sin(t))
            }
        }
        // Straight runs between the rounded corners, then a quarter arc at each.
        var points = stride(from: r.minX + radius, through: r.maxX - radius, by: 5).map {
            CGPoint(x: $0, y: r.minY)
        }
        points += arc(CGPoint(x: r.maxX - radius, y: r.minY + radius), -.pi / 2, 0)
        points += stride(from: r.minY + radius, through: r.maxY - radius, by: 5).map {
            CGPoint(x: r.maxX, y: $0)
        }
        points += arc(CGPoint(x: r.maxX - radius, y: r.maxY - radius), 0, .pi / 2)
        points += stride(from: r.maxX - radius, through: r.minX + radius, by: -5).map {
            CGPoint(x: $0, y: r.maxY)
        }
        points += arc(CGPoint(x: r.minX + radius, y: r.maxY - radius), .pi / 2, .pi)
        points += stride(from: r.maxY - radius, through: r.minY + radius, by: -5).map {
            CGPoint(x: r.minX, y: $0)
        }
        points += arc(CGPoint(x: r.minX + radius, y: r.minY + radius), .pi, 3 * .pi / 2)
        points.append(CGPoint(x: r.minX + radius, y: r.minY))
        guard case .rect? = ShapeRecognizer.recognize(points) else {
            return XCTFail("expected a rectangle")
        }
    }

    func testAStrokeThatIsNotAShapeIsLeftAlone() {
        // A W: it comes back near its start but never goes round, so it isn't closed — and it isn't any
        // of the three shapes either, so the stroke keeps its freehand form.
        let w = stroke(through: [
            CGPoint(x: 100, y: 300), CGPoint(x: 160, y: 150), CGPoint(x: 220, y: 300),
            CGPoint(x: 280, y: 150), CGPoint(x: 340, y: 300), CGPoint(x: 140, y: 300),
        ])
        XCTAssertNil(ShapeRecognizer.recognize(w))
    }

    func testAnOpenArcIsNotTakenForAnEllipse() {
        // 286° of a circle: it comes close to its start, but it doesn't go all the way round.
        let points = (0...120).map { i -> CGPoint in
            let t = 5.0 * CGFloat(i) / 120
            return CGPoint(x: 200 + 100 * cos(t), y: 200 + 100 * sin(t))
        }
        XCTAssertNil(ShapeRecognizer.recognize(points))
    }

    func testAStraightStrokeIsALine() {
        let points = stroke(through: [CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 130)])
        guard case let .line(from, to)? = ShapeRecognizer.recognize(jittered(points, by: 1)) else {
            return XCTFail("expected a line")
        }
        XCTAssertEqual(from.x, 100, accuracy: 2)
        XCTAssertEqual(to.x, 300, accuracy: 2)
    }

    func testALineRunsFromWhereTheStrokeStartsToWhereItEnds() {
        // Slightly bowed, so a best-fit line would sit off both ends.
        let points = (0...60).map { i -> CGPoint in
            let t = CGFloat(i) / 60
            return CGPoint(x: 100 + 200 * t, y: 100 + 30 * t + 4 * sin(.pi * t))
        }
        XCTAssertEqual(ShapeRecognizer.recognize(points), .line(from: points[0], to: points[60]))
    }

    func testANearlyLevelLineIsLevelledAboutItsStart() {
        let start = CGPoint(x: 100, y: 100), end = CGPoint(x: 300, y: 105)  // about 1.4° off level
        guard case let .line(from, to)? = ShapeRecognizer.recognize(stroke(through: [start, end])) else {
            return XCTFail("expected a line")
        }
        XCTAssertEqual(from, start)
        XCTAssertEqual(to.y, start.y, accuracy: 1e-9)
        XCTAssertEqual(to.x - start.x, start.distance(to: end), accuracy: 1e-9)
    }

    func testANearlyDiagonalLineIsTurnedTo45Degrees() {
        let start = CGPoint(x: 100, y: 100), end = CGPoint(x: 300, y: 295)
        guard case let .line(_, to)? = ShapeRecognizer.recognize(stroke(through: [start, end])) else {
            return XCTFail("expected a line")
        }
        XCTAssertEqual(to.x - start.x, to.y - start.y, accuracy: 1e-9)
    }

    func testAClosedLoopIsAnEllipse() {
        let points = ellipse(center: CGPoint(x: 200, y: 200), radii: CGSize(width: 100, height: 60))
        guard case let .ellipse(box)? = ShapeRecognizer.recognize(jittered(points, by: 1.5)) else {
            return XCTFail("expected an ellipse")
        }
        XCTAssertEqual(box.size.width, 200, accuracy: 12)
        XCTAssertEqual(box.size.height, 120, accuracy: 12)
    }

    func testAFlatEllipseIsAnEllipseNotARectangle() {
        let points = ellipse(center: CGPoint(x: 300, y: 300), radii: CGSize(width: 100, height: 20))
        guard case .ellipse? = ShapeRecognizer.recognize(jittered(points, by: 1.5)) else {
            return XCTFail("expected an ellipse")
        }
    }

    func testARoughlyDrawnCircleIsAnEllipse() {
        let circle = (0...120).map { i -> CGPoint in
            let t = 2 * CGFloat.pi * CGFloat(i) / 120
            let radius = 100 * (1 + 0.15 * sin(3 * t))
            return CGPoint(x: 300 + radius * cos(t), y: 300 + radius * sin(t))
        }
        guard case .ellipse? = ShapeRecognizer.recognize(jittered(circle, by: 2)) else {
            return XCTFail("expected an ellipse")
        }
    }

    func testARectangleWithABowedEdgeIsStillARectangle() {
        // The bottom edge bows inward; the other three are straight.
        var points = (0...40).map { i -> CGPoint in
            let t = CGFloat(i) / 40
            return CGPoint(x: 100 + 200 * t, y: 100 + 10 * sin(t * .pi))
        }
        points += stroke(through: [CGPoint(x: 300, y: 100), CGPoint(x: 300, y: 220), CGPoint(x: 100, y: 220)])
        points.append(CGPoint(x: 100, y: 100))
        guard case .rect? = ShapeRecognizer.recognize(jittered(points, by: 1.5)) else {
            return XCTFail("expected a rectangle")
        }
    }

    func testAFlatEllipseDrawnShakilyIsStillAnEllipse() {
        // The outline drifts a few points off the ideal ellipse.
        let points = (0...120).map { i -> CGPoint in
            let t = 2 * CGFloat.pi * CGFloat(i) / 120
            let x = 150 * cos(t), y = 37 * sin(t)
            let length = (x * x + y * y).squareRoot()
            let drift = 3 * sin(2 * t)
            return CGPoint(x: 400 + x + drift * x / length, y: 300 + y + drift * y / length)
        }
        guard case .ellipse? = ShapeRecognizer.recognize(jittered(points, by: 2)) else {
            return XCTFail("expected an ellipse")
        }
    }

    func testRectanglesAreNotTakenForEllipses() {
        let wide = [
            CGPoint(x: 100, y: 100), CGPoint(x: 600, y: 100),
            CGPoint(x: 600, y: 170), CGPoint(x: 100, y: 170), CGPoint(x: 100, y: 100),
        ]
        for (corners, size) in [(rectangle, CGSize(width: 200, height: 120)), (wide, CGSize(width: 500, height: 70))] {
            let points = jittered(stroke(through: corners), by: 1.5)
            guard case let .rect(box)? = ShapeRecognizer.recognize(points) else {
                XCTFail("expected a rectangle of size \(size)")
                continue
            }
            XCTAssertEqual(box.boundingBox.minX, 100, accuracy: 4, "\(size)")
            XCTAssertEqual(box.boundingBox.minY, 100, accuracy: 4, "\(size)")
            XCTAssertEqual(box.size.width, size.width, accuracy: 8, "\(size)")
            XCTAssertEqual(box.size.height, size.height, accuracy: 8, "\(size)")
        }
    }

    func testATriangleIsNotRecognised() {
        let corners = [CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 100), CGPoint(x: 200, y: 260)]
        let closed = corners + [corners[0]]
        XCTAssertNil(ShapeRecognizer.recognize(jittered(stroke(through: closed), by: 1.5)))
    }

    func testAnOpenSquiggleIsNotRecognised() {
        let points = stroke(through: [
            CGPoint(x: 100, y: 100), CGPoint(x: 170, y: 170),
            CGPoint(x: 240, y: 110), CGPoint(x: 310, y: 180),
        ])
        XCTAssertNil(ShapeRecognizer.recognize(jittered(points, by: 1)))
    }

    func testACWithAGapIsNotAnEllipse() {
        // 335° of a circle: it goes nearly all the way round, but its ends stay about 22 points apart.
        let gap = 25 * CGFloat.pi / 180
        let points = (0...200).map { i -> CGPoint in
            let t = gap / 2 + (2 * .pi - gap) * CGFloat(i) / 200
            return CGPoint(x: 200 + 50 * cos(t), y: 200 + 50 * sin(t))
        }
        XCTAssertNil(ShapeRecognizer.recognize(points))
    }

    func testACircleDrawnPastItsStartKeepsItsCentre() {
        // The stroke continues along the circle past its starting point.
        let points = (0...160).map { i -> CGPoint in
            let t = 2.6 * CGFloat.pi * CGFloat(i) / 160
            return CGPoint(x: 300 + 100 * cos(t), y: 300 + 100 * sin(t))
        }
        guard case let .ellipse(box)? = ShapeRecognizer.recognize(jittered(points, by: 1.5)) else {
            return XCTFail("expected an ellipse")
        }
        XCTAssertEqual(box.center.x, 300, accuracy: 2)
        XCTAssertEqual(box.center.y, 300, accuracy: 2)
        XCTAssertEqual(box.size.width, 200, accuracy: 6)
    }

    func testARectangleDrawnPastItsStartIsNotEnlarged() {
        // Round once, then on along the bottom and flicked down and away at the end.
        let turn = CGPoint(x: 180, y: 100)
        var points = stroke(through: rectangle + [turn])
        points += stroke(through: [turn, CGPoint(x: 195, y: 85)], steps: 4).dropFirst()
        guard case let .rect(box)? = ShapeRecognizer.recognize(jittered(points, by: 1.5)) else {
            return XCTFail("expected a rectangle")
        }
        XCTAssertEqual(box.boundingBox.minY, 100, accuracy: 3)
        XCTAssertEqual(box.size.width, 200, accuracy: 6)
        XCTAssertEqual(box.size.height, 120, accuracy: 6)
    }

    func testANearlyUprightRectangleIsSetUpright() {
        let tilted = rotated(rectangle, by: 1.5, around: CGPoint(x: 200, y: 160))
        guard case let .rect(box)? = ShapeRecognizer.recognize(jittered(stroke(through: tilted), by: 1.5)) else {
            return XCTFail("expected a rectangle")
        }
        XCTAssertEqual(box.rotation, 0)
        XCTAssertEqual(box.size.width, 200, accuracy: 8)
        XCTAssertEqual(box.size.height, 120, accuracy: 8)
    }

    func testANearlyUprightEllipseIsSetUpright() {
        let upright = ellipse(center: CGPoint(x: 200, y: 200), radii: CGSize(width: 100, height: 60))
        let tilted = rotated(upright, by: -1.5, around: CGPoint(x: 200, y: 200))
        guard case let .ellipse(box)? = ShapeRecognizer.recognize(jittered(tilted, by: 1.5)) else {
            return XCTFail("expected an ellipse")
        }
        XCTAssertEqual(box.rotation, 0)
        XCTAssertEqual(box.size.width, 200, accuracy: 6)
    }

    func testANearCircleIsUprightWhateverItsAngle() {
        let upright = ellipse(center: CGPoint(x: 200, y: 200), radii: CGSize(width: 100, height: 97))
        let tilted = rotated(upright, by: 30, around: CGPoint(x: 200, y: 200))
        guard case let .ellipse(box)? = ShapeRecognizer.recognize(jittered(tilted, by: 1)) else {
            return XCTFail("expected an ellipse")
        }
        XCTAssertEqual(box.rotation, 0)
    }

    func testATiltedFlatEllipseKeepsItsShape() {
        let upright = ellipse(center: CGPoint(x: 300, y: 250), radii: CGSize(width: 150, height: 30), steps: 120)
        let tilted = rotated(upright, by: 30, around: CGPoint(x: 300, y: 250))
        guard case let .ellipse(box)? = ShapeRecognizer.recognize(jittered(tilted, by: 1.5)) else {
            return XCTFail("expected an ellipse")
        }
        XCTAssertEqual(box.center.x, 300, accuracy: 2)
        XCTAssertEqual(box.center.y, 250, accuracy: 2)
        XCTAssertEqual(box.size.width, 300, accuracy: 6)
        XCTAssertEqual(box.size.height, 60, accuracy: 4)
        XCTAssertEqual(folded(box.rotation), folded(30 * .pi / 180), accuracy: 0.02)
    }

    func testAnEllipseLeftSlightlyOpenKeepsItsCentre() {
        // The ends stop about 26 points short of meeting, at one end of the long axis.
        let gap = 30 * CGFloat.pi / 180
        let points = (0...160).map { i -> CGPoint in
            let t = gap / 2 + (2 * .pi - gap) * CGFloat(i) / 160
            return CGPoint(x: 300 + 150 * cos(t), y: 250 + 50 * sin(t))
        }
        guard case let .ellipse(box)? = ShapeRecognizer.recognize(points) else {
            return XCTFail("expected an ellipse")
        }
        XCTAssertEqual(box.center.x, 300, accuracy: 1.5)
        XCTAssertEqual(box.center.y, 250, accuracy: 1.5)
        XCTAssertEqual(box.size.width, 300, accuracy: 4)
    }

    func testACircleWithATailIsNotACircle() {
        // A Q: round once, then on and out past the circle.
        var points = (0...120).map { i -> CGPoint in
            let t = 2 * CGFloat.pi * CGFloat(i) / 120
            return CGPoint(x: 300 + 100 * cos(t), y: 300 + 100 * sin(t))
        }
        points += stroke(through: [CGPoint(x: 400, y: 300), CGPoint(x: 480, y: 200)]).dropFirst()
        XCTAssertNil(ShapeRecognizer.recognize(points))
    }

    func testARectangleWithANotchedEdgeIsNotARectangle() {
        // A V-shaped notch interrupts the straight top edge.
        let points = stroke(through: [
            CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 100), CGPoint(x: 300, y: 220), CGPoint(x: 270, y: 220),
            CGPoint(x: 200, y: 180), CGPoint(x: 130, y: 220), CGPoint(x: 100, y: 220), CGPoint(x: 100, y: 100),
        ])
        XCTAssertNil(ShapeRecognizer.recognize(points))
    }

    func testTooFewPointsDrawNothing() {
        XCTAssertNil(ShapeRecognizer.recognize([CGPoint(x: 10, y: 10)]))
        XCTAssertNil(ShapeRecognizer.recognize([]))
    }
}
