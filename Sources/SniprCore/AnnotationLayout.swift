import CoreGraphics

/// Measures annotation text, including explicit line breaks. Text metrics belong to the platform's text system, which also
/// draws the text and lays out the editing field, so the app supplies them and everything agrees.
public protocol TextMeasuring {
    /// The unwrapped block size, including empty lines.
    func size(of text: String, fontSize: CGFloat) -> CGSize
}

/// Where annotations and their parts are, for hit testing, selection frames and in-place editing.
public struct AnnotationLayout {
    /// Extra distance around a stroke that still counts as a hit.
    public static let hitTolerance: CGFloat = 4

    private let text: TextMeasuring

    public init(textMeasuring: TextMeasuring) {
        text = textMeasuring
    }

    // MARK: Text

    public func lineHeight(fontSize: CGFloat) -> CGFloat {
        ceil(text.size(of: "Ag", fontSize: fontSize).height)
    }

    public func textSize(_ string: String, fontSize: CGFloat) -> CGSize {
        text.size(of: string, fontSize: fontSize)
    }

    // MARK: Numbering

    /// Space between a numbering's circle and its note.
    public static let numberingNoteGap: CGFloat = 6

    public static func numberingCircle(center: CGPoint, diameter: CGFloat) -> CGRect {
        CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
    }

    /// The note's font size, which follows the circle's size.
    public static func numberingNoteFontSize(diameter: CGFloat) -> CGFloat {
        max(12, (diameter * 0.62).rounded())
    }

    /// Center the first line on the circle and let subsequent lines extend downward.
    public func numberingNoteOrigin(center: CGPoint, diameter: CGFloat, height: CGFloat? = nil) -> CGPoint {
        let lineHeight = lineHeight(fontSize: Self.numberingNoteFontSize(diameter: diameter))
        return CGPoint(
            x: center.x + (diameter / 2).rounded(.down) + Self.numberingNoteGap,
            y: center.y + (lineHeight / 2).rounded(.up) - (height ?? lineHeight))
    }

    public func numberingNoteFrame(center: CGPoint, note: String, diameter: CGFloat) -> CGRect? {
        guard !note.isEmpty else { return nil }
        let size = text.size(of: note, fontSize: Self.numberingNoteFontSize(diameter: diameter))
        return CGRect(origin: numberingNoteOrigin(center: center, diameter: diameter, height: size.height), size: size)
    }

    // MARK: Bounds and hit testing

    /// The extent of what's drawn.
    public func bounds(of annotation: Annotation) -> CGRect {
        switch annotation.kind {
        case let .spotlight(spot): return spot.box.boundingBox
        case let .rect(rect):
            return rect.box.boundingBox.insetBy(dx: -rect.stroke.width / 2, dy: -rect.stroke.width / 2)
        case let .ellipse(ellipse):
            return ellipse.box.boundingBox.insetBy(dx: -ellipse.stroke.width / 2, dy: -ellipse.stroke.width / 2)
        case let .line(line):
            return Self.segmentBounds(line.from, line.to, width: line.stroke.width)
        case let .arrow(arrow):
            let outline = arrow.path
            return outline.isEmpty ? CGRect(origin: arrow.from, size: .zero) : outline.boundingBoxOfPath
        case let .pen(pen):
            if pen.isHighlighter {
                return AnnotationPaths.chiselStroke(through: pen.points, width: pen.stroke.width).boundingBoxOfPath
            }
            return Self.curveBounds(pen.points, width: pen.stroke.width)
        case let .text(text):
            return CGRect(origin: text.origin, size: textSize(text.string, fontSize: text.style.fontSize))
        case let .numbering(numbering):
            let diameter = numbering.style.diameter
            let circle = Self.numberingCircle(center: numbering.center, diameter: diameter)
            return numberingNoteFrame(center: numbering.center, note: numbering.note, diameter: diameter)
                .map(circle.union) ?? circle
        case let .mosaic(mosaic):
            switch mosaic.area {
            case let .brush(points, width): return Self.curveBounds(points, width: width)
            case let .rect(frame): return frame
            }
        }
    }

    /// Whether a click at `p` picks the annotation. Outlined shapes are picked by their stroke only;
    /// filled ones (text, numberings, mosaics) anywhere inside.
    public func contains(_ annotation: Annotation, _ p: CGPoint) -> Bool {
        let tolerance = Self.hitTolerance
        func stroke(_ path: CGPath, _ stroke: Annotation.Stroke) -> Bool {
            Self.path(path, strokedWithWidth: stroke.width + tolerance * 2, contains: p)
        }
        func shape(_ path: CGPath, _ style: Annotation.Stroke) -> Bool {
            style.isFill ? path.contains(p) : stroke(path, style)
        }
        switch annotation.kind {
        case let .spotlight(spot):
            return spot.path.contains(p)
        case let .rect(rect):
            return shape(rect.path, rect.stroke)
        case let .ellipse(ellipse):
            return shape(ellipse.box.ellipseOutline, ellipse.stroke)
        case let .line(line):
            return stroke(AnnotationPaths.line(from: line.from, to: line.to), line.stroke)
        case let .arrow(arrow):
            let outline = arrow.path
            return outline.contains(p) || Self.path(outline, strokedWithWidth: tolerance * 2, contains: p)
        case let .pen(pen):
            guard pen.isHighlighter else { return stroke(AnnotationPaths.smoothCurve(through: pen.points), pen.stroke) }
            let chisel = AnnotationPaths.chiselStroke(through: pen.points, width: pen.stroke.width)
            return chisel.contains(p) || Self.path(chisel, strokedWithWidth: tolerance * 2, contains: p)
        case .text:
            return bounds(of: annotation).insetBy(dx: -tolerance, dy: -tolerance).contains(p)
        case let .numbering(numbering):
            let diameter = numbering.style.diameter
            return p.distance(to: numbering.center) <= diameter / 2 + tolerance
                || numberingNoteFrame(center: numbering.center, note: numbering.note, diameter: diameter)?
                    .insetBy(dx: -tolerance, dy: -tolerance).contains(p) == true
        case let .mosaic(mosaic):
            switch mosaic.area {
            case let .brush(points, width):
                return Self.path(AnnotationPaths.smoothCurve(through: points), strokedWithWidth: width, contains: p)
            case let .rect(frame):
                return frame.contains(p)
            }
        }
    }

    /// Hit-test in reverse drawing order without building layer arrays. The editor can skip
    /// a mark or test its visible portion while the result keeps the original annotation.
    public func topmost(
        in annotations: [Annotation], at p: CGPoint, visiblePart: (Annotation) -> Annotation? = { $0 }
    ) -> Annotation? {
        var best: Annotation?
        for item in annotations.reversed() {
            let layer = item.layer
            if let best, best.layer >= layer { continue }
            guard let visible = visiblePart(item), contains(visible, p) else { continue }
            if layer == .mark { return item }
            best = item
        }
        return best
    }

    private static func path(_ path: CGPath, strokedWithWidth width: CGFloat, contains p: CGPoint) -> Bool {
        path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10).contains(p)
    }

    private static func segmentBounds(_ a: CGPoint, _ b: CGPoint, width: CGFloat) -> CGRect {
        CGRect(corner: a, opposite: b).insetBy(dx: -width * 2, dy: -width * 2)
    }

    private static func curveBounds(_ points: [CGPoint], width: CGFloat) -> CGRect {
        AnnotationPaths.smoothCurve(through: points).boundingBox.insetBy(dx: -width / 2, dy: -width / 2)
    }
}
