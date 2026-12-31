import CoreGraphics
import SniprCore
import XCTest

final class AnnotationLayoutTests: XCTestCase {
    private let layout = AnnotationLayout.fixedWidth
    private func picks(_ annotation: Annotation, _ p: CGPoint) -> Bool {
        layout.contains(annotation, p)
    }

    func testSpotlightHitStopsAtTheOpening() {
        let box = OrientedBox(CGRect(x: 10, y: 10, width: 80, height: 40))
        for shape in [Annotation.Spotlight.Shape.rect, .ellipse] {
            let mark = Annotation(.spotlight(.init(box: box, shape: shape)))
            XCTAssertTrue(picks(mark, CGPoint(x: 11, y: 30)))
            XCTAssertFalse(picks(mark, CGPoint(x: 9, y: 30)))
            XCTAssertEqual(picks(mark, CGPoint(x: 12, y: 12)), shape == .rect)
        }
    }

    func testRectangleIsPickedOnlyOnItsStroke() {
        let rect = Annotation.rect(CGRect(x: 0, y: 0, width: 100, height: 100))
        XCTAssertTrue(picks(rect, CGPoint(x: 0, y: 50)))  // on the left edge
        XCTAssertTrue(picks(rect, CGPoint(x: 5, y: 50)))  // within width / 2 + tolerance
        XCTAssertFalse(picks(rect, CGPoint(x: 50, y: 50)))  // interior
        XCTAssertFalse(picks(rect, CGPoint(x: -10, y: 50)))
    }

    func testEllipseInteriorIsNotAHit() {
        let ellipse = Annotation.ellipse(CGRect(x: 0, y: 0, width: 100, height: 60))
        XCTAssertTrue(picks(ellipse, CGPoint(x: 50, y: 60)))
        XCTAssertFalse(picks(ellipse, CGPoint(x: 50, y: 30)))
    }

    func testAHighlighterStrokeHasChiselEnds() {
        let chisel = AnnotationPaths.chiselStroke(through: [.zero, CGPoint(x: 100, y: 0)], width: 20)
        XCTAssertEqual(chisel.boundingBoxOfPath.height, 20, accuracy: 0.001)  // as thick as its width
        // The ends are cut on a slant: the start reaches further left at the bottom than at the top,
        // the end further right at the top.
        XCTAssertTrue(chisel.contains(CGPoint(x: -4, y: -8)))
        XCTAssertFalse(chisel.contains(CGPoint(x: -4, y: 8)))
        XCTAssertTrue(chisel.contains(CGPoint(x: 104, y: 8)))
        XCTAssertFalse(chisel.contains(CGPoint(x: 104, y: -8)))
        // Wherever steps overlap, it's still one shape: no holes where a stroke doubles back.
        let back = AnnotationPaths.chiselStroke(
            through: [.zero, CGPoint(x: 100, y: 0), CGPoint(x: 0, y: 0)], width: 20)
        XCTAssertTrue(back.contains(CGPoint(x: 50, y: 0)))
    }

    func testDoubleArrowHasMatchingHeadsAndAUniformShaftAtShortAndLongLengths() {
        for length: CGFloat in [40, 240] {
            let arrow = Annotation.Arrow(
                from: .zero, to: CGPoint(x: length, y: 0), stroke: Annotation.stroke(4), startHead: .triangle)
            let path = arrow.path
            let head = min(length * 0.3, 4 * 6 * 1.08)
            let halfWidth = head / 2.16
            for x in [head * 0.9, length - head * 0.9] {
                let wing = CGPoint(x: x, y: halfWidth * 0.8)
                XCTAssertTrue(path.contains(wing))
                XCTAssertTrue(picks(Annotation(.arrow(arrow)), wing))
            }
            for x in [head + 1, length / 2, length - head - 1] {
                XCTAssertTrue(path.contains(CGPoint(x: x, y: halfWidth * 0.29)))
                XCTAssertFalse(path.contains(CGPoint(x: x, y: halfWidth * 0.31)))
            }
        }
    }

    func testArrowIsPickedOnShaftAndHead() {
        let arrow = Annotation.arrow(from: .zero, to: CGPoint(x: 100, y: 0))
        XCTAssertTrue(picks(arrow, CGPoint(x: 40, y: 3)))
        XCTAssertTrue(picks(arrow, CGPoint(x: 88, y: 7)))  // inside the head
        XCTAssertFalse(picks(arrow, CGPoint(x: 40, y: 20)))
    }

    func testTextIsPickedAnywhereInItsBox() {
        let text = Annotation.text("Hello", at: CGPoint(x: 10, y: 10))
        XCTAssertEqual(layout.bounds(of: text), CGRect(x: 10, y: 10, width: 50, height: 20))
        XCTAssertTrue(layout.contains(text, CGPoint(x: 40, y: 20)))
        XCTAssertFalse(layout.contains(text, CGPoint(x: 40, y: 80)))
    }

    func testNumberingIsPickedOnItsCircleAndNote() {
        let numbering = Annotation.numbering(at: CGPoint(x: 100, y: 100), note: "Login", diameter: 26)
        XCTAssertTrue(layout.contains(numbering, CGPoint(x: 100, y: 110)))  // circle
        XCTAssertTrue(layout.contains(numbering, CGPoint(x: 150, y: 100)))  // note
        XCTAssertFalse(layout.contains(numbering, CGPoint(x: 100, y: 150)))
    }

    func testNumberingNoteSitsRightOfTheCircleOnWholePoints() {
        for diameter: CGFloat in [24, 32, 40] {
            let origin = layout.numberingNoteOrigin(center: CGPoint(x: 100, y: 100), diameter: diameter)
            XCTAssertEqual(origin.x, 100 + (diameter / 2).rounded(.down) + AnnotationLayout.numberingNoteGap)
            XCTAssertEqual(origin.y, 90)  // centered on a 20 pt line
        }
        XCTAssertNil(layout.numberingNoteFrame(center: .zero, note: "", diameter: 24))
    }

    func testTopmostAnnotationWins() {
        let line = Annotation.line(from: CGPoint(x: 0, y: 50), to: CGPoint(x: 100, y: 50))
        let rect = Annotation.rect(CGRect(x: 40, y: 40, width: 20, height: 20))
        XCTAssertEqual(layout.topmost(in: [line, rect], at: CGPoint(x: 40, y: 50))?.id, rect.id)
        XCTAssertEqual(layout.topmost(in: [line, rect], at: CGPoint(x: 10, y: 50))?.id, line.id)
        XCTAssertNil(layout.topmost(in: [line, rect], at: CGPoint(x: 50, y: 90)))
    }

    func testHitTestingFollowsLayerOrderEvenWhenLowerLayersWereDrawnLast() {
        let line = Annotation.line(from: CGPoint(x: 0, y: 50), to: CGPoint(x: 100, y: 50))
        let mosaic = Annotation.mosaic(.rect(CGRect(x: 0, y: 0, width: 100, height: 100)))
        let spot = Annotation(
            .spotlight(.init(box: OrientedBox(CGRect(x: 20, y: 20, width: 60, height: 60)), shape: .rect)))
        let items = [line, spot, mosaic]
        let layers = AnnotationLayers(items)
        XCTAssertEqual(layers.mosaics, [mosaic])
        XCTAssertEqual(layers.spotlights, [spot])
        XCTAssertEqual(layers.marks, [line])
        XCTAssertEqual(layout.topmost(in: items, at: CGPoint(x: 50, y: 50)), line)
        XCTAssertEqual(layout.topmost(in: items, at: CGPoint(x: 50, y: 70)), spot)
        XCTAssertEqual(layout.topmost(in: items, at: CGPoint(x: 50, y: 90)), mosaic)
    }
}
