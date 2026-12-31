import CoreGraphics
import SniprCore
import XCTest

final class AnnotationEditingTests: XCTestCase {
    private let r = CGRect(x: 0, y: 0, width: 10, height: 10)

    func testHandlesFollowTheDisplayedSizeAndKeepLineEndpoints() {
        func handles(_ item: Annotation, zoom: CGFloat = 1) -> [AnnotationHandle] {
            item.handlePositions(in: HandleLayout(zoom: zoom), showRotation: true).map(\.handle)
        }
        XCTAssertEqual(handles(.rect(r), zoom: 2).count, 9)
        XCTAssertEqual(handles(.ellipse(r)).count, 5)
        XCTAssertEqual(handles(.pen([.zero, CGPoint(x: 5, y: 20)])).count, 6)
        XCTAssertEqual(handles(.mosaic(.rect(r))).count, 4)
        XCTAssertTrue(handles(.text("a", at: .zero)).isEmpty)
        XCTAssertTrue(handles(.numbering(at: .zero)).isEmpty)
        let end = CGPoint(x: 4, y: 0)
        for mark in [Annotation.line(from: .zero, to: end), .arrow(from: .zero, to: end)] {
            let layout = HandleLayout(zoom: 0.5)
            let positions = mark.handlePositions(in: layout, showRotation: false)
            XCTAssertEqual(positions.map(\.point), [.zero, end])
            XCTAssertEqual(layout.nearest(to: CGPoint(x: 3, y: 0), among: positions), .end)
        }
    }

    func testStraightBrushStrokesOnlyResizeAlongTheirLength() {
        let layout = HandleLayout(zoom: 0.5)
        let pen = Annotation.pen([.zero, CGPoint(x: 4, y: 0)])
        let horizontal = pen.handlePositions(in: layout, showRotation: false)
        XCTAssertEqual(horizontal.map(\.handle), [-1, 1].map { .frame(ResizeHandle(dx: $0, dy: 0)) })
        XCTAssertEqual(horizontal.map(\.point), [CGPoint(x: -8, y: 0), CGPoint(x: 12, y: 0)])
        let brush = Annotation.mosaic(.brush([.zero, CGPoint(x: 0, y: 60)], width: 12))
        let vertical = brush.handlePositions(in: layout, showRotation: false)
        XCTAssertEqual(vertical.map(\.handle), [-1, 1].map { .frame(ResizeHandle(dx: 0, dy: $0)) })
        XCTAssertTrue(Annotation.pen([.zero]).handlePositions(in: layout, showRotation: false).isEmpty)
    }

    func testTinyRotatedFrameSeparatesCornersAlongItsOwnAxes() {
        let box = OrientedBox(center: CGPoint(x: 10, y: 10), size: r.size, rotation: .pi / 4)
        let mark = Annotation(.rect(.init(box: box, stroke: Annotation.stroke())))
        let layout = HandleLayout(zoom: 0.5)
        let positions = mark.handlePositions(in: layout, showRotation: false)
        XCTAssertEqual(positions.count, 4)
        for (handle, center) in positions {
            let local = box.local(center)
            XCTAssertEqual(abs(local.x), 10, accuracy: 0.001)
            XCTAssertEqual(abs(local.y), 10, accuracy: 0.001)
            XCTAssertEqual(layout.nearest(to: center, among: positions), handle)
        }
    }

    func testResizingFromACornerKeepsTheIdAndStroke() {
        let rect = Annotation.rect(r)
        let resized = rect.dragging(.frame(ResizeHandle(dx: 1, dy: 1)), by: CGPoint(x: 5, y: 2))
        XCTAssertEqual(
            resized,
            Annotation(
                id: rect.id,
                .rect(
                    Annotation.Rect(
                        box: OrientedBox(CGRect(x: 0, y: 0, width: 15, height: 12)),
                        stroke: Annotation.stroke()))))
    }

    func testConstrainedCornerKeepsTheProportions() {
        let wide = CGRect(x: 0, y: 0, width: 20, height: 10)
        let corner = AnnotationHandle.frame(ResizeHandle(dx: 1, dy: 1))
        let rect = Annotation.rect(wide).dragging(corner, by: CGPoint(x: 20, y: 0), constrained: true)
        XCTAssertEqual(rect.resizeBox, OrientedBox(CGRect(x: 0, y: 0, width: 36, height: 18)))
        // Turned a quarter, the box keeps its proportions along its own sides.
        var turned = OrientedBox(wide)
        turned.rotation = .pi / 2
        let resized = turned.resizing(ResizeHandle(dx: 1, dy: 1), by: CGPoint(x: 0, y: 20), keepingAspect: true)
        XCTAssertEqual(resized.size.width / resized.size.height, 2, accuracy: 1e-9)
        // A pen stroke scales alike, so it isn't squashed.
        let pen = Annotation.pen([.zero, CGPoint(x: 20, y: 10)]).dragging(
            corner, by: CGPoint(x: 20, y: 0), constrained: true)
        XCTAssertEqual(pen.resizeBox, OrientedBox(CGRect(x: 0, y: 0, width: 36, height: 18)))
        // An edge still moves alone.
        let taller = Annotation.rect(wide).dragging(
            .frame(ResizeHandle(dx: 0, dy: 1)), by: CGPoint(x: 0, y: 5), constrained: true)
        XCTAssertEqual(taller.resizeBox, OrientedBox(CGRect(x: 0, y: 0, width: 20, height: 15)))
    }

    func testPenStrokeScalesToItsResizedFrame() {
        let pen = Annotation.pen([CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 5), CGPoint(x: 20, y: 10)])
        let wider = pen.dragging(.frame(ResizeHandle(dx: 1, dy: 0)), by: CGPoint(x: 20, y: 0))
        XCTAssertEqual(
            wider.kind,
            .pen(
                Annotation.Pen(
                    points: [CGPoint(x: 0, y: 0), CGPoint(x: 20, y: 5), CGPoint(x: 40, y: 10)],
                    stroke: Annotation.stroke())))
    }

    func testConstrainedArrowEndSnaps() {
        let arrow = Annotation.arrow(from: .zero, to: CGPoint(x: 10, y: 0))
        guard case let .arrow(dragged) = arrow.dragging(.end, by: CGPoint(x: 0, y: 1), constrained: true).kind else {
            return XCTFail("not an arrow")
        }
        XCTAssertEqual(dragged.from, .zero)
        XCTAssertEqual(dragged.to.y, 0, accuracy: 1e-9)
    }

    func testTranslatingMovesEveryPoint() {
        let line = Annotation.line(from: .zero, to: CGPoint(x: 10, y: 0)).translated(by: CGPoint(x: 5, y: 7))
        XCTAssertEqual(
            line,
            Annotation(
                id: line.id,
                .line(
                    Annotation.Line(
                        from: CGPoint(x: 5, y: 7), to: CGPoint(x: 15, y: 7), stroke: Annotation.stroke()))))
        let numbering = Annotation.numbering(at: CGPoint(x: 100, y: 100), note: "a").translated(by: CGPoint(x: 5, y: 0))
        guard case let .numbering(moved) = numbering.kind else { return XCTFail("not a numbering") }
        XCTAssertEqual(moved.center, CGPoint(x: 105, y: 100))
        XCTAssertEqual(moved.note, "a")
    }

    func testMosaicsKeepTheirBlockSizeWhenMovedAndResized() {
        let area = Annotation.mosaic(.rect(r), effect: .pixelate(block: 16))
            .translated(by: CGPoint(x: 3, y: 3))
            .dragging(.frame(ResizeHandle(dx: 1, dy: 1)), by: CGPoint(x: 5, y: 5))
        XCTAssertEqual(
            area.kind,
            .mosaic(Annotation.Mosaic(.rect(CGRect(x: 3, y: 3, width: 15, height: 15)), effect: .pixelate(block: 16))))

        let brush = Annotation.mosaic(.brush([.zero, CGPoint(x: 10, y: 10)], width: 22), effect: .pixelate(block: 16))
            .dragging(.frame(ResizeHandle(dx: 1, dy: 1)), by: CGPoint(x: 10, y: 10))
        XCTAssertEqual(
            brush.kind,
            .mosaic(Annotation.Mosaic(.brush([.zero, CGPoint(x: 20, y: 20)], width: 22), effect: .pixelate(block: 16))))
    }

    func testNotesBelongToNumberingsOnly() {
        guard case let .numbering(numbering) = Annotation.numbering(at: .zero).withNote("Login").kind else {
            return XCTFail("not a numbering")
        }
        XCTAssertEqual(numbering.note, "Login")
        let text = Annotation.text("a", at: .zero)
        XCTAssertEqual(text.withNote("Login"), text)
    }
}
