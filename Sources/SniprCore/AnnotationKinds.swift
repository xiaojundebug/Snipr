import CoreGraphics

extension Annotation {
    /// The color and line width of an outline or a stroke.
    public struct Stroke: Hashable, Codable, Sendable {
        public var color: RGBAColor
        public var width: CGFloat

        /// Closed shapes use a zero-width outline to represent a solid fill, never a hairline.
        public static func fill(_ color: RGBAColor) -> Self { Self(color: color, width: 0) }
        public var isFill: Bool { width == 0 }

        public init(color: RGBAColor, width: CGFloat) {
            self.color = color
            self.width = width
        }
    }

    public struct Spotlight: Equatable, Codable, Sendable {
        public enum Shape: String, Codable, Sendable {
            case rect, ellipse
        }

        public var box: OrientedBox
        public var shape: Shape
        public var path: CGPath { shape == .ellipse ? box.ellipseOutline : box.outline }

        public init(box: OrientedBox, shape: Shape) {
            self.box = box
            self.shape = shape
        }
    }

    public struct Rect: Equatable, Codable, Sendable {
        public var box: OrientedBox
        public var stroke: Stroke

        /// A fill has no line join, so give it the same outer radius as a 4 pt round-joined stroke.
        public var path: CGPath {
            guard stroke.isFill else { return box.outline }
            return box.path { rect in
                let radius = min(2, rect.width / 2, rect.height / 2)
                return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            }
        }

        public init(box: OrientedBox, stroke: Stroke) {
            self.box = box
            self.stroke = stroke
        }
    }

    public struct Ellipse: Equatable, Codable, Sendable {
        /// The box the ellipse is inscribed in.
        public var box: OrientedBox
        public var stroke: Stroke

        public init(box: OrientedBox, stroke: Stroke) {
            self.box = box
            self.stroke = stroke
        }
    }

    public struct Line: Equatable, Codable, Sendable {
        public var from, to: CGPoint
        public var stroke: Stroke

        public init(from: CGPoint, to: CGPoint, stroke: Stroke) {
            self.from = from
            self.to = to
            self.stroke = stroke
        }
    }

    public struct Arrow: Equatable, Codable, Sendable {
        public enum Head: String, Codable, Sendable { case triangle }

        /// The end always has a head. Adding one at the start gives the shaft a uniform width.
        public var startHead: Head?
        public var path: CGPath {
            AnnotationPaths.arrow(from: from, to: to, width: stroke.width, doubleHeaded: startHead != nil)
        }

        public var from, to: CGPoint
        public var stroke: Stroke

        public init(from: CGPoint, to: CGPoint, stroke: Stroke, startHead: Head? = nil) {
            self.startHead = startHead
            self.from = from
            self.to = to
            self.stroke = stroke
        }
    }

    /// A freehand stroke through the points the pointer passed.
    public struct Pen: Equatable, Codable, Sendable {
        public var points: [CGPoint]
        public var stroke: Stroke
        /// A translucent stroke over what's underneath, like a highlighter pen's.
        public var isHighlighter: Bool

        public init(points: [CGPoint], stroke: Stroke, isHighlighter: Bool = false) {
            self.points = points
            self.stroke = stroke
            self.isHighlighter = isHighlighter
        }
    }

    /// Text whose layout box starts at `origin`, its bottom-left corner.
    public struct Text: Equatable, Codable, Sendable {
        public var string: String
        public var origin: CGPoint
        public var style: TextStyle

        public init(_ string: String, origin: CGPoint, style: TextStyle) {
            self.string = string
            self.origin = origin
            self.style = style
        }
    }

    public struct TextStyle: Hashable, Codable, Sendable {
        public var color: RGBAColor
        public var fontSize: CGFloat

        public init(color: RGBAColor, fontSize: CGFloat) {
            self.color = color
            self.fontSize = fontSize
        }
    }

    /// A numbered circle with an optional note to its right. The number isn't stored: it is the numbering's
    /// position among all numberings, so the numbers stay continuous when one is deleted.
    public struct Numbering: Equatable, Codable, Sendable {
        public var center: CGPoint
        public var note: String
        public var style: NumberingStyle

        public init(center: CGPoint, note: String = "", style: NumberingStyle) {
            self.center = center
            self.note = note
            self.style = style
        }
    }

    public struct NumberingStyle: Hashable, Codable, Sendable {
        public var color: RGBAColor
        /// The circle's; the note's font follows it.
        public var diameter: CGFloat

        public init(color: RGBAColor, diameter: CGFloat) {
            self.color = color
            self.diameter = diameter
        }
    }

    /// Hides what's underneath, behind large pixel blocks or a blur.
    public struct Mosaic: Equatable, Codable, Sendable {
        public var area: Area
        public var effect: Effect

        public enum Effect: Hashable, Codable, Sendable {
            /// Blocks `block` points wide.
            case pixelate(block: CGFloat)
            /// A Gaussian blur `radius` points wide.
            case blur(radius: CGFloat)
        }

        public enum Area: Equatable, Codable, Sendable {
            /// Along a brush stroke `width` wide.
            case brush([CGPoint], width: CGFloat)
            case rect(CGRect)
        }

        public init(_ area: Area, effect: Effect) {
            self.area = area
            self.effect = effect
        }
    }
}
