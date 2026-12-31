import CoreGraphics
import SniprCore

/// Every character 10 pt wide, lines 20 pt tall: makes text layout predictable without a font system.
struct FixedWidthText: TextMeasuring {
    func size(of text: String, fontSize: CGFloat) -> CGSize {
        CGSize(width: CGFloat(text.count) * 10, height: 20)
    }
}

extension AnnotationLayout {
    static var fixedWidth: AnnotationLayout { AnnotationLayout(textMeasuring: FixedWidthText()) }
}

/// Short ways to make annotations in red, so tests read like what they check.
extension Annotation {
    static let red = RGBAColor(red: 1, green: 0, blue: 0)

    static func stroke(_ width: CGFloat = 4) -> Stroke { Stroke(color: red, width: width) }

    static func rect(_ frame: CGRect, width: CGFloat = 4) -> Annotation {
        Annotation(.rect(Rect(box: OrientedBox(frame), stroke: stroke(width))))
    }

    static func ellipse(_ frame: CGRect) -> Annotation {
        Annotation(.ellipse(Ellipse(box: OrientedBox(frame), stroke: stroke())))
    }

    static func line(from a: CGPoint, to b: CGPoint) -> Annotation {
        Annotation(.line(Line(from: a, to: b, stroke: stroke())))
    }

    static func arrow(from a: CGPoint, to b: CGPoint) -> Annotation {
        Annotation(.arrow(Arrow(from: a, to: b, stroke: stroke())))
    }

    static func pen(_ points: [CGPoint]) -> Annotation { Annotation(.pen(Pen(points: points, stroke: stroke()))) }

    static func text(_ string: String, at origin: CGPoint) -> Annotation {
        Annotation(.text(Text(string, origin: origin, style: TextStyle(color: red, fontSize: 20))))
    }

    static func numbering(at center: CGPoint, note: String = "", diameter: CGFloat = 26) -> Annotation {
        Annotation(
            .numbering(Numbering(center: center, note: note, style: NumberingStyle(color: red, diameter: diameter))))
    }

    static func mosaic(_ area: Mosaic.Area, effect: Mosaic.Effect = .pixelate(block: 6)) -> Annotation {
        Annotation(.mosaic(Mosaic(area, effect: effect)))
    }
}
