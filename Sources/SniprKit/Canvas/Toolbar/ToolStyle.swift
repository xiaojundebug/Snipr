import CoreGraphics
import SniprCore

/// A tool's current settings: the look it gives the annotations it makes. The option row shows and edits
/// them, and selecting an annotation makes its look the settings of its tool.
enum ToolStyle: Equatable {
    /// Rectangle, ellipse and line.
    case stroke(Annotation.Stroke)
    case arrow(ArrowStyle)
    case pen(PenStyle)
    case text(Annotation.TextStyle)
    case numbering(Annotation.NumberingStyle)
    case mosaic(MosaicStyle)
    case spotlight(Annotation.Spotlight.Shape)
}

struct ArrowStyle: Equatable, Codable {
    var stroke: Annotation.Stroke
    var startHead: Annotation.Arrow.Head?
}

/// The pen tool's settings; the pen and the highlighter each keep their own color and width.
struct PenStyle: Hashable, Codable {
    var isHighlighter: Bool
    var pen: Annotation.Stroke
    var highlighter: Annotation.Stroke

    /// The stroke of the one in use.
    var current: Annotation.Stroke {
        get { isHighlighter ? highlighter : pen }
        set { if isHighlighter { highlighter = newValue } else { pen = newValue } }
    }
}

/// The mosaic tool's settings; each effect keeps its own strength.
struct MosaicStyle: Hashable, Codable {
    var effect: MosaicEffect
    var mode: MosaicMode
    /// For the brush.
    var brushWidth: CGFloat
    /// For pixelating, in points.
    var blockSize: CGFloat
    /// For blurring, in points.
    var blurRadius: CGFloat

    /// The effect new mosaics get.
    var newEffect: Annotation.Mosaic.Effect {
        switch effect {
        case .pixelate: .pixelate(block: blockSize)
        case .blur: .blur(radius: blurRadius)
        }
    }
}

/// What the mosaic tool does to what it hides.
enum MosaicEffect: String, Codable {
    case pixelate, blur
}

/// Where the mosaic tool covers what it hides.
enum MosaicMode: String, Codable {
    /// Painted along the drag, like a thick brush.
    case brush
    /// A dragged-out rectangle.
    case rect
}

extension Annotation {
    /// The annotation's look as the settings of its tool. What it doesn't have (the other pen's stroke, a
    /// mosaic area's brush width) comes from `current`.
    func toolStyle(basedOn current: ToolStyle) -> ToolStyle {
        switch kind {
        case let .spotlight(spot): return .spotlight(spot.shape)
        case let .rect(rect): return .stroke(rect.stroke)
        case let .ellipse(ellipse): return .stroke(ellipse.stroke)
        case let .line(line): return .stroke(line.stroke)
        case let .arrow(arrow): return .arrow(ArrowStyle(stroke: arrow.stroke, startHead: arrow.startHead))
        case let .pen(pen):
            guard case var .pen(style) = current else { return current }
            style.isHighlighter = pen.isHighlighter
            style.current = pen.stroke
            return .pen(style)
        case let .text(text): return .text(text.style)
        case let .numbering(numbering): return .numbering(numbering.style)
        case let .mosaic(mosaic):
            guard case var .mosaic(style) = current else { return current }
            switch mosaic.effect {
            case let .pixelate(block): (style.effect, style.blockSize) = (.pixelate, block)
            case let .blur(radius): (style.effect, style.blurRadius) = (.blur, radius)
            }
            switch mosaic.area {
            case let .brush(_, width): (style.mode, style.brushWidth) = (.brush, width)
            case .rect: style.mode = .rect
            }
            return .mosaic(style)
        }
    }

    /// The annotation with `style`'s look; a style for another kind of annotation leaves it unchanged. The
    /// mosaic mode only applies to new mosaics, so it never turns a brush stroke into a rectangle.
    func restyled(_ style: ToolStyle) -> Annotation {
        var copy = self
        switch (kind, style) {
        case (var .spotlight(spot), let .spotlight(shape)):
            spot.shape = shape
            copy.kind = .spotlight(spot)
        case (var .rect(rect), let .stroke(stroke)):
            rect.stroke = stroke
            copy.kind = .rect(rect)
        case (var .ellipse(ellipse), let .stroke(stroke)):
            ellipse.stroke = stroke
            copy.kind = .ellipse(ellipse)
        case (var .line(line), let .stroke(stroke)):
            line.stroke = stroke
            copy.kind = .line(line)
        case (var .arrow(arrow), let .arrow(style)):
            arrow.startHead = style.startHead
            arrow.stroke = style.stroke
            copy.kind = .arrow(arrow)
        case (var .pen(pen), let .pen(penStyle)):
            pen.isHighlighter = penStyle.isHighlighter
            pen.stroke = penStyle.current
            copy.kind = .pen(pen)
        case (var .text(text), let .text(textStyle)):
            text.style = textStyle
            copy.kind = .text(text)
        case (var .numbering(numbering), let .numbering(numberingStyle)):
            numbering.style = numberingStyle
            copy.kind = .numbering(numbering)
        case (var .mosaic(mosaic), let .mosaic(mosaicStyle)):
            mosaic.effect = mosaicStyle.newEffect
            if case let .brush(points, _) = mosaic.area { mosaic.area = .brush(points, width: mosaicStyle.brushWidth) }
            copy.kind = .mosaic(mosaic)
        default:
            break
        }
        return copy
    }
}
