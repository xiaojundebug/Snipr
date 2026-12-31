import CoreGraphics
import SniprCore

/// The annotation side of the canvas: the document, the selection, and drawing, moving or reshaping
/// annotations with the pointer. It knows nothing about views — the canvas decides what a press means,
/// calls in, and redraws.
final class AnnotationEditor {
    let layout: AnnotationLayout
    private let preferences: ToolPreferences
    /// Pixels per point of the image being annotated, used for geometric anchors and drag offsets.
    private let scale: CGFloat

    private(set) var document: AnnotationDocument
    /// In edit mode: shows its frame and handles, can be moved, reshaped, restyled or deleted.
    private(set) var selectedID: Annotation.ID?
    private var gesture: Gesture?
    /// The shape a held pen stroke has snapped to, and the stroke it came from (drawn faintly beneath).
    private(set) var snapped: (shape: Annotation, stroke: Annotation)?

    private enum Gesture {
        /// A new annotation being dragged out. Freehand tools collect the dragged `points`.
        case drawing(tool: Tool, start: CGPoint, points: [CGPoint], draft: Annotation?)
        /// An existing annotation being moved (no handle) or reshaped by one of its handles.
        case editing(handle: AnnotationHandle?, start: CGPoint, original: Annotation, draft: Annotation)
    }

    init(
        layout: AnnotationLayout, preferences: ToolPreferences, scale: CGFloat,
        document: AnnotationDocument = AnnotationDocument()
    ) {
        self.layout = layout
        self.document = document
        self.preferences = preferences
        self.scale = scale
    }

    var selected: Annotation? { selectedID.flatMap { document[$0] } }

    func select(_ id: Annotation.ID?) {
        selectedID = id
    }

    // MARK: Picking

    /// The topmost annotation a press at `p` picks up. Mosaics are never picked up: once drawn they stay
    /// where they are, and a press on one draws over it instead.
    func pickableAnnotation(
        at p: CGPoint, drawingTool: Tool?, hiding: Annotation.ID?, withoutNote: Annotation.ID?
    ) -> Annotation? {
        layout.topmost(in: document.items, at: p) { item in
            guard item.id != hiding, item.id != selectedID, item.layer != .mosaic else { return nil }
            if item.layer == .spotlight, let drawingTool, drawingTool != .spotlight { return nil }
            return item.id == withoutNote ? item.withNote("") : item
        }
    }

    /// Option reveals the rotation handle, but releasing it never interrupts a turn in progress.
    func showsRotationHandle(optionDown: Bool) -> Bool {
        let gesture = currentGesture
        return gesture == .reshaping(.rotate) || (optionDown && gesture != .drawing)
    }

    // MARK: Pointer gestures

    enum GestureKind: Equatable {
        case drawing, moving
        case reshaping(AnnotationHandle)
    }

    var currentGesture: GestureKind? {
        switch gesture {
        case nil: nil
        case .drawing: .drawing
        case let .editing(handle, _, _, _): handle.map(GestureKind.reshaping) ?? .moving
        }
    }

    /// Where a gesture that ⇧ snaps to angles points, in its steps: a line or an arrow being drawn or
    /// having an end dragged, in 45° steps; a shape being turned, in 15° steps. Nil for other gestures.
    var angleStep: Int? {
        let draft: Annotation?, size: CGFloat
        switch gesture {
        case let .drawing(tool, _, _, d) where tool == .line || tool == .arrow: (draft, size) = (d, .pi / 4)
        case let .editing(.start?, _, _, d), let .editing(.end?, _, _, d): (draft, size) = (d, .pi / 4)
        case let .editing(.rotate?, _, _, d): (draft, size) = (d, .pi / 12)
        default: return nil
        }
        let angle: CGFloat
        switch draft?.kind {
        case let .line(line)?: angle = atan2(line.to.y - line.from.y, line.to.x - line.from.x)
        case let .arrow(arrow)?: angle = atan2(arrow.to.y - arrow.from.y, arrow.to.x - arrow.from.x)
        case let .rect(rect)?: angle = rect.box.rotation
        case let .ellipse(ellipse)?: angle = ellipse.box.rotation
        default: return nil
        }
        let steps = Int((2 * .pi / size).rounded())
        return (Int((angle / size).rounded()) % steps + steps) % steps
    }

    /// Starts dragging out a new annotation with a shape tool (not text or numbering, which are placed).
    func beginDrawing(_ tool: Tool, at p: CGPoint, constrained: Bool) {
        snapped = nil
        // A highlighter can switch between a straight line and the original freehand samples mid-drag.
        let start = p.pixelAligned(scale: scale)
        let points = isFreehand(tool) ? [p] : []
        gesture = .drawing(
            tool: tool, start: start, points: points,
            draft: makeAnnotation(tool, from: start, to: start, points: points, constrained: constrained))
    }

    /// Starts moving `annotation`, or reshaping it by `handle`; it becomes the selection.
    func beginEditing(_ annotation: Annotation, by handle: AnnotationHandle? = nil, at p: CGPoint) {
        selectedID = annotation.id
        gesture = .editing(handle: handle, start: p, original: annotation, draft: annotation)
    }

    /// Follows the pointer. `constrained` (⇧) makes squares, circles, and 45° lines and highlighter strokes.
    func drag(to p: CGPoint, constrained: Bool, handles: HandleLayout) {
        switch gesture {
        case nil:
            break
        case .drawing(let tool, let start, var points, _):
            if isFreehand(tool), points.last != p { points.append(p) }
            let end = p.pixelAligned(scale: scale)
            gesture = .drawing(
                tool: tool, start: start, points: points,
                draft: makeAnnotation(tool, from: start, to: end, points: points, constrained: constrained))
        case let .editing(handle, start, original, _):
            let d = CGPoint(x: p.x - start.x, y: p.y - start.y).pixelAligned(scale: scale)
            let draft: Annotation
            if d == .zero {
                draft = original
            } else if let handle {
                // Resizing or constraining an angle can put geometry between pixels even for a whole-pixel drag.
                draft = original.dragging(handle, by: d, constrained: constrained, layout: handles)
                    .pixelAligned(scale: scale)
            } else {
                draft = original.translated(by: d)
            }
            gesture = .editing(handle: handle, start: start, original: original, draft: draft)
        }
    }

    /// Process the release just like a drag, then commit the preview as one undoable step.
    func endGesture(at p: CGPoint, constrained: Bool, handles: HandleLayout) {
        drag(to: p, constrained: constrained, handles: handles)
        switch gesture {
        case let .drawing(_, _, _, draft?) where Self.isDeliberate(draft):
            document.add(snapped?.shape ?? draft)
        case let .editing(_, _, _, draft): document.update(draft)
        default: break
        }
        snapped = nil
        gesture = nil
    }

    /// The annotation a recognised shape draws, with the stroke of the pen that drew it.
    private static func annotation(for shape: ShapeRecognizer.Shape, stroke: Annotation.Stroke) -> Annotation {
        switch shape {
        case let .line(from, to): Annotation(.line(Annotation.Line(from: from, to: to, stroke: stroke)))
        case let .ellipse(box): Annotation(.ellipse(Annotation.Ellipse(box: box, stroke: stroke)))
        case let .rect(box): Annotation(.rect(Annotation.Rect(box: box, stroke: stroke)))
        }
    }

    // MARK: What's on screen

    /// The document with the annotation being drawn or edited in its place, and the snapped shape while a
    /// stroke is held.
    var displayedAnnotations: [Annotation] {
        switch gesture {
        case let .drawing(_, _, _, draft?):
            if let snapped { return document.items + [snapped.shape] }
            return document.items + [draft]
        case let .editing(_, _, _, draft):
            return document.items.map { $0.id == draft.id ? draft : $0 }
        default:
            return document.items
        }
    }

    var activeAnnotation: Annotation? {
        switch gesture {
        case let .drawing(_, _, _, draft): snapped?.shape ?? draft
        case let .editing(_, _, _, draft): draft
        case nil: selected
        }
    }

    /// The freehand stroke a snap replaced, drawn faintly beneath the shape until the stroke ends.
    var snappedGhost: Annotation? { snapped?.stroke }

    /// Replaces the pen stroke being drawn with the shape it looks like, keeping the stroke as a ghost.
    func snapHeldStroke() {
        guard case let .drawing(tool, _, _, draft?) = gesture, tool == .pen,
            case let .pen(pen) = draft.kind, !pen.isHighlighter,
            let shape = ShapeRecognizer.recognize(pen.points)
        else { return }
        snapped = (Self.annotation(for: shape, stroke: pen.stroke).pixelAligned(scale: scale), draft)
    }

    /// Back to the freehand stroke, as when the pointer moves again.
    func clearSnappedStroke() {
        snapped = nil
    }

    /// The annotation that shows its frame and handles: the one being edited, the one being drawn (except
    /// freehand strokes, whose frame would jump around while drawing), or the selection.
    var annotationWithHandles: Annotation? {
        if case let .drawing(_, _, _, draft?) = gesture, draft.isFreehand { return nil }
        return activeAnnotation
    }

    // MARK: Changes

    func deleteSelection() {
        guard let selectedID else { return }
        document.remove(selectedID)
        self.selectedID = nil
    }

    func undo() {
        document.undo()
        dropStaleSelection()
    }

    func redo() {
        document.redo()
        dropStaleSelection()
    }

    /// Gives the selection the toolbar's new settings, as one undoable step.
    func restyleSelection(_ style: ToolStyle) {
        guard let selected else { return }
        document.update(selected.restyled(style))
    }

    /// Text typed in place: added as new, or replacing the text annotation `id` (removed if emptied).
    func commitText(_ text: Annotation.Text, replacing id: Annotation.ID?) {
        switch (id, text.string.isEmpty) {
        case (nil, true): break
        case (nil, false): document.add(Annotation(.text(text)))
        case let (id?, true): document.remove(id)
        case let (id?, false): document.update(Annotation(id: id, .text(text)))
        }
    }

    /// Places a numbering with the current settings; its note is typed next, see `updateNumbering`.
    func placeNumbering(at p: CGPoint) -> Annotation {
        let numbering = Annotation(
            .numbering(Annotation.Numbering(center: p.pixelAligned(scale: scale), style: preferences.numbering)))
        document.add(numbering)
        return numbering
    }

    /// Saves a change to a numbering. For one just placed (`isNew`) it's folded into the placement, so
    /// placing it and typing its note stay a single undoable step.
    func updateNumbering(_ numbering: Annotation, isNew: Bool) {
        if isNew { document.amend(numbering) } else { document.update(numbering) }
    }

    private func dropStaleSelection() {
        if let selectedID, document[selectedID] == nil { self.selectedID = nil }  // its creation was undone
    }

    // MARK: Making annotations

    private func makeAnnotation(
        _ tool: Tool, from start: CGPoint, to end: CGPoint, points: [CGPoint],
        constrained: Bool
    ) -> Annotation? {
        var frame: CGRect {
            constrained ? CGRect(squareFrom: start, toward: end) : CGRect(corner: start, opposite: end)
        }
        var lineEnd: CGPoint {
            constrained ? end.snappedTo45Degrees(around: start).pixelAligned(scale: scale) : end
        }
        var stroke: Annotation.Stroke { preferences.stroke(for: tool) }
        let kind: Annotation.Kind
        switch tool {
        case .spotlight:
            kind = .spotlight(Annotation.Spotlight(box: OrientedBox(frame), shape: preferences.spotlight))
        case .rect: kind = .rect(Annotation.Rect(box: OrientedBox(frame), stroke: stroke))
        case .ellipse: kind = .ellipse(Annotation.Ellipse(box: OrientedBox(frame), stroke: stroke))
        case .line: kind = .line(Annotation.Line(from: start, to: lineEnd, stroke: stroke))
        case .arrow:
            let style = preferences.arrow
            kind = .arrow(Annotation.Arrow(from: start, to: lineEnd, stroke: style.stroke, startHead: style.startHead))
        case .pen:
            let style = preferences.pen
            kind = .pen(
                Annotation.Pen(
                    points: constrained && style.isHighlighter ? [start, lineEnd] : points, stroke: style.current,
                    isHighlighter: style.isHighlighter))
        case .mosaic:
            let style = preferences.mosaic
            let area: Annotation.Mosaic.Area =
                style.mode == .brush
                ? .brush(points, width: style.brushWidth)
                : .rect(CGRect(corner: start, opposite: end))
            kind = .mosaic(Annotation.Mosaic(area, effect: style.newEffect))
        case .text, .numbering: return nil
        }
        return Annotation(kind)
    }

    private func isFreehand(_ tool: Tool) -> Bool {
        tool == .pen || (tool == .mosaic && preferences.mosaic.mode == .brush)
    }

    /// Whether a drawn annotation is more than an accidental click.
    private static func isDeliberate(_ annotation: Annotation) -> Bool {
        func isArea(_ r: CGRect) -> Bool { r.width > 2 && r.height > 2 }
        func isArea(_ box: OrientedBox) -> Bool { isArea(box.boundingBox) }
        switch annotation.kind {
        case let .spotlight(spot): return isArea(spot.box)
        case let .rect(rect): return isArea(rect.box)
        case let .ellipse(ellipse): return isArea(ellipse.box)
        case let .line(line): return line.from.distance(to: line.to) > 3
        case let .arrow(arrow): return arrow.from.distance(to: arrow.to) > 3
        case let .text(text): return !text.string.isEmpty
        case let .mosaic(mosaic):
            if case let .rect(frame) = mosaic.area { return isArea(frame) }
            return true
        case .pen, .numbering: return true
        }
    }
}

extension Annotation {
    /// Drawn freehand: its frame changes with every point while it's drawn, so it isn't shown then.
    fileprivate var isFreehand: Bool {
        switch kind {
        case .pen: true
        case let .mosaic(mosaic): if case .brush = mosaic.area { true } else { false }
        default: false
        }
    }
}
