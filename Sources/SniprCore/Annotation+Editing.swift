import CoreGraphics

/// A draggable point on a selected annotation that reshapes it.
public enum AnnotationHandle: Hashable, Sendable {
    /// A corner or edge of the annotation's `resizeBox`.
    case frame(ResizeHandle)
    /// Turns a rectangle or an ellipse about its centre.
    case rotate
    /// The end points of a line or arrow.
    case start, end
}

extension Annotation {
    /// Resizing uses the shape's own frame or the extent of a freehand stroke.
    /// Lines and arrows use their endpoints. Text and numberings can only move.
    public var resizeBox: OrientedBox? {
        switch kind {
        case let .spotlight(spot): spot.box
        case let .rect(rect): rect.box
        case let .ellipse(ellipse): ellipse.box
        case let .pen(pen): OrientedBox(CGRect(boundingBoxOf: pen.points))
        case let .mosaic(mosaic):
            switch mosaic.area {
            case let .brush(points, _): OrientedBox(CGRect(boundingBoxOf: points))
            case let .rect(frame): OrientedBox(frame)
            }
        case .line, .arrow, .text, .numbering: nil
        }
    }

    public var canRotate: Bool {
        switch kind {
        case .rect, .ellipse: true
        default: false
        }
    }

    /// Lay out the frame once in the annotation's own axes, then turn the dots with the shape.
    public func handlePositions(
        in layout: HandleLayout, showRotation: Bool
    ) -> [(handle: AnnotationHandle, point: CGPoint)] {
        if let box = resizeBox {
            // A stroke can only scale along axes where its samples have extent.
            if box.size.width == 0 || box.size.height == 0, isBrushStroke {
                if box.size == .zero { return [] }
                let frame = layout.expandedFrame(box.boundingBox)
                return [-1, 1].map { direction in
                    let handle =
                        box.size.width == 0
                        ? ResizeHandle(dx: 0, dy: direction) : ResizeHandle(dx: direction, dy: 0)
                    return (.frame(handle), handle.point(in: frame))
                }
            }
            let local = CGRect(
                x: -box.size.width / 2, y: -box.size.height / 2, width: box.size.width, height: box.size.height)
            var positions = layout.positions(in: local).map { (AnnotationHandle.frame($0.handle), box.world($0.point)) }
            if showRotation, canRotate { positions.append((.rotate, Self.turnHandle(box, in: layout))) }
            return positions
        }
        switch kind {
        case let .line(line): return [(.start, line.from), (.end, line.to)]
        case let .arrow(arrow): return [(.start, arrow.from), (.end, arrow.to)]
        default: return []
        }
    }

    private var isBrushStroke: Bool {
        switch kind {
        case .pen: true
        case let .mosaic(mosaic):
            if case .brush = mosaic.area { true } else { false }
        default: false
        }
    }

    private static func turnHandle(_ box: OrientedBox, in layout: HandleLayout) -> CGPoint {
        box.world(CGPoint(x: 0, y: box.size.height / 2 + layout.turnGap))
    }

    /// The box's angle after its turn handle is dragged by `d`. ⇧ steps through 15°.
    private static func turned(_ box: OrientedBox, by d: CGPoint, constrained: Bool, layout: HandleLayout) -> CGFloat {
        let p = turnHandle(box, in: layout).offsetBy(dx: d.x, dy: d.y)
        var angle = atan2(p.y - box.center.y, p.x - box.center.x) - .pi / 2
        if constrained {
            let step = CGFloat.pi / 12
            angle = (angle / step).rounded() * step
        }
        return angle
    }

    /// Snap geometric edges and anchors to the image grid without shifting or rounding freehand samples.
    public func pixelAligned(scale: CGFloat) -> Annotation {
        var copy = self
        switch kind {
        case var .spotlight(spot):
            spot.box = spot.box.pixelAligned(scale: scale)
            copy.kind = .spotlight(spot)
        case var .rect(rect):
            rect.box = rect.box.pixelAligned(scale: scale)
            copy.kind = .rect(rect)
        case var .ellipse(ellipse):
            ellipse.box = ellipse.box.pixelAligned(scale: scale)
            copy.kind = .ellipse(ellipse)
        case var .line(line):
            line.from = line.from.pixelAligned(scale: scale)
            line.to = line.to.pixelAligned(scale: scale)
            copy.kind = .line(line)
        case var .arrow(arrow):
            arrow.from = arrow.from.pixelAligned(scale: scale)
            arrow.to = arrow.to.pixelAligned(scale: scale)
            copy.kind = .arrow(arrow)
        case var .text(text):
            text.origin = text.origin.pixelAligned(scale: scale)
            copy.kind = .text(text)
        case var .numbering(numbering):
            numbering.center = numbering.center.pixelAligned(scale: scale)
            copy.kind = .numbering(numbering)
        case var .mosaic(mosaic):
            guard case let .rect(frame) = mosaic.area else { return self }
            mosaic.area = .rect(frame.pixelAligned(scale: scale))
            copy.kind = .mosaic(mosaic)
        case .pen: return self
        }
        return copy
    }

    /// A copy moved by `d`.
    public func translated(by d: CGPoint) -> Annotation {
        func move(_ p: CGPoint) -> CGPoint { p.offsetBy(dx: d.x, dy: d.y) }
        func move(_ r: CGRect) -> CGRect { r.offsetBy(dx: d.x, dy: d.y) }
        var copy = self
        switch kind {
        case var .spotlight(spot):
            spot.box.center = move(spot.box.center)
            copy.kind = .spotlight(spot)
        case var .rect(rect):
            rect.box.center = move(rect.box.center)
            copy.kind = .rect(rect)
        case var .ellipse(ellipse):
            ellipse.box.center = move(ellipse.box.center)
            copy.kind = .ellipse(ellipse)
        case var .line(line):
            (line.from, line.to) = (move(line.from), move(line.to))
            copy.kind = .line(line)
        case var .arrow(arrow):
            (arrow.from, arrow.to) = (move(arrow.from), move(arrow.to))
            copy.kind = .arrow(arrow)
        case var .pen(pen):
            pen.points = pen.points.map(move)
            copy.kind = .pen(pen)
        case var .text(text):
            text.origin = move(text.origin)
            copy.kind = .text(text)
        case var .numbering(numbering):
            numbering.center = move(numbering.center)
            copy.kind = .numbering(numbering)
        case var .mosaic(mosaic):
            switch mosaic.area {
            case let .brush(points, width): mosaic.area = .brush(points.map(move), width: width)
            case let .rect(frame): mosaic.area = .rect(move(frame))
            }
            copy.kind = .mosaic(mosaic)
        }
        return copy
    }

    /// A copy with `handle` dragged by `d`. With `constrained` (⇧), line ends snap to 45°, the turn handle
    /// steps through 15°, and a corner of a rectangle, an ellipse or a pen stroke keeps its proportions.
    /// Freehand strokes are scaled to the new frame; their width stays.
    public func dragging(
        _ handle: AnnotationHandle, by d: CGPoint, constrained: Bool = false, layout: HandleLayout = .init()
    ) -> Annotation {
        func moved(_ p: CGPoint, around fixed: CGPoint) -> CGPoint {
            let q = p.offsetBy(dx: d.x, dy: d.y)
            return constrained ? q.snappedTo45Degrees(around: fixed) : q
        }
        var copy = self
        switch (kind, handle) {
        case (var .spotlight(spot), let .frame(h)):
            spot.box = spot.box.resizing(h, by: d, keepingAspect: constrained)
            copy.kind = .spotlight(spot)
        case (var .rect(rect), let .frame(h)):
            rect.box = rect.box.resizing(h, by: d, keepingAspect: constrained)
            copy.kind = .rect(rect)
        case (var .ellipse(ellipse), let .frame(h)):
            ellipse.box = ellipse.box.resizing(h, by: d, keepingAspect: constrained)
            copy.kind = .ellipse(ellipse)
        case (var .rect(rect), .rotate):
            rect.box.rotation = Self.turned(rect.box, by: d, constrained: constrained, layout: layout)
            copy.kind = .rect(rect)
        case (var .ellipse(ellipse), .rotate):
            ellipse.box.rotation = Self.turned(ellipse.box, by: d, constrained: constrained, layout: layout)
            copy.kind = .ellipse(ellipse)
        case (var .pen(pen), let .frame(h)):
            pen.points = Self.scale(pen.points, by: h, d, keepingAspect: constrained)
            copy.kind = .pen(pen)
        case (var .mosaic(mosaic), let .frame(h)):
            switch mosaic.area {
            case let .brush(points, width): mosaic.area = .brush(Self.scale(points, by: h, d), width: width)
            case let .rect(frame): mosaic.area = .rect(h.resize(frame, by: d))
            }
            copy.kind = .mosaic(mosaic)
        case (var .line(line), .start):
            line.from = moved(line.from, around: line.to)
            copy.kind = .line(line)
        case (var .line(line), .end):
            line.to = moved(line.to, around: line.from)
            copy.kind = .line(line)
        case (var .arrow(arrow), .start):
            arrow.from = moved(arrow.from, around: arrow.to)
            copy.kind = .arrow(arrow)
        case (var .arrow(arrow), .end):
            arrow.to = moved(arrow.to, around: arrow.from)
            copy.kind = .arrow(arrow)
        default:
            break
        }
        return copy
    }

    /// A numbering with a different note; other annotations are returned unchanged.
    public func withNote(_ note: String) -> Annotation {
        guard case var .numbering(numbering) = kind else { return self }
        numbering.note = note
        var copy = self
        copy.kind = .numbering(numbering)
        return copy
    }

    /// Maps points from their extent to that extent resized by handle `h`.
    private static func scale(
        _ points: [CGPoint], by h: ResizeHandle, _ d: CGPoint, keepingAspect: Bool = false
    ) -> [CGPoint] {
        let old = CGRect(boundingBoxOf: points)
        let new = h.resize(old, by: d, keepingAspect: keepingAspect)
        let sx = old.width > 0 ? new.width / old.width : 1
        let sy = old.height > 0 ? new.height / old.height : 1
        return points.map { CGPoint(x: new.minX + ($0.x - old.minX) * sx, y: new.minY + ($0.y - old.minY) * sy) }
    }
}
