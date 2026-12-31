import CoreGraphics
import SniprCore
import XCTest

final class AnnotationDocumentTests: XCTestCase {
    private func line(_ y: CGFloat = 0) -> Annotation {
        Annotation.line(from: CGPoint(x: 0, y: y), to: CGPoint(x: 10, y: y))
    }

    private func numbering(_ x: CGFloat, note: String = "") -> Annotation {
        Annotation.numbering(at: CGPoint(x: x, y: 10), note: note)
    }

    func testUndoAndRedoWalkThroughEveryStep() {
        var doc = AnnotationDocument()
        XCTAssertFalse(doc.canUndo)
        doc.add(line())
        doc.add(line(5))
        XCTAssertTrue(doc.undo())
        XCTAssertEqual(doc.items.count, 1)
        XCTAssertTrue(doc.undo())
        XCTAssertTrue(doc.isEmpty)
        XCTAssertFalse(doc.undo())
        XCTAssertTrue(doc.redo())
        XCTAssertTrue(doc.redo())
        XCTAssertEqual(doc.items.count, 2)
        XCTAssertFalse(doc.redo())
    }

    func testANewChangeClearsRedo() {
        var doc = AnnotationDocument()
        doc.add(line())
        doc.undo()
        XCTAssertTrue(doc.canRedo)
        doc.add(line(5))
        XCTAssertFalse(doc.canRedo)
    }

    func testUpdatingIsOneUndoStepAndIgnoresNoChange() {
        var doc = AnnotationDocument()
        let original = line()
        doc.add(original)
        doc.update(original)
        doc.update(original.translated(by: CGPoint(x: 0, y: 30)))
        XCTAssertEqual(doc[original.id], original.translated(by: CGPoint(x: 0, y: 30)))
        doc.undo()
        XCTAssertEqual(doc.items, [original])
    }

    func testAnnotationsAreFoundByIdWhateverHappensAroundThem() {
        var doc = AnnotationDocument()
        let first = line(), second = line(5)
        doc.add(first)
        doc.add(second)
        doc.remove(first.id)
        XCTAssertEqual(doc[second.id], second)
        XCTAssertNil(doc[first.id])
        doc.undo()
        XCTAssertEqual(doc[first.id], first)
    }

    func testAmendingANewNumberingKeepsItOneUndoStep() {
        var doc = AnnotationDocument()
        let new = numbering(10)
        doc.add(new)
        doc.amend(new.withNote("Login"))
        XCTAssertEqual(doc.items, [new.withNote("Login")])
        doc.undo()
        XCTAssertTrue(doc.isEmpty)
    }

    func testAmendingAnythingButTheLastAdditionIsAStepOfItsOwn() {
        var doc = AnnotationDocument()
        let first = numbering(10), second = numbering(50)
        doc.add(first)
        doc.add(second)
        doc.amend(first.withNote("Login"))  // not added by the last step
        doc.undo()
        XCTAssertEqual(doc.items, [first, second])
    }

    func testNumberingsAreNumberedInOrderAndRenumberedAfterADelete() {
        var doc = AnnotationDocument()
        let a = numbering(10), b = numbering(50), c = numbering(90)
        [a, line(), b, c].forEach { doc.add($0) }
        XCTAssertEqual(AnnotationLayers(doc.items).numbers, [a.id: 1, b.id: 2, c.id: 3])
        let preview = AnnotationLayers(doc.items, raising: a.id)
        XCTAssertEqual(preview.marks.last?.id, a.id)
        XCTAssertEqual(preview.numbers, [a.id: 1, b.id: 2, c.id: 3])
        doc.remove(b.id)
        XCTAssertEqual(AnnotationLayers(doc.items).numbers, [a.id: 1, c.id: 2])
        doc.undo()
        XCTAssertEqual(AnnotationLayers(doc.items).numbers[c.id], 3)
    }

    func testEveryKindOfAnnotationSurvivesSavingAndLoading() throws {
        let p = CGPoint(x: 10, y: 20), q = CGPoint(x: 40, y: 60), r = CGRect(x: 5, y: 5, width: 30, height: 20)
        let items: [Annotation] = [
            .rect(r), .ellipse(r), .line(from: p, to: q), .arrow(from: p, to: q), .pen([p, q]),
            Annotation(.pen(Annotation.Pen(points: [p, q], stroke: Annotation.stroke(16), isHighlighter: true))),
            .text("Hi", at: p), .numbering(at: q, note: "Note"),
            .mosaic(.brush([p, q], width: 12)), .mosaic(.rect(r), effect: .blur(radius: 5)),
        ]
        let loaded = AnnotationDocument(try JSONDecoder().decode([Annotation].self, from: JSONEncoder().encode(items)))
        XCTAssertEqual(loaded.items, items)
        XCTAssertFalse(loaded.canUndo)
    }
}
