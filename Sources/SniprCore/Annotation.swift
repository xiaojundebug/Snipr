import CoreGraphics
import Foundation

/// A mark drawn over a capture. Geometry is in canvas points with a bottom-left origin.
public struct Annotation: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var kind: Kind

    public init(id: UUID = UUID(), _ kind: Kind) {
        self.id = id
        self.kind = kind
    }

    /// What the annotation is, with everything it needs: its geometry and its own look. Each kind has
    /// only the properties that mean something for it.
    public enum Kind: Equatable, Codable, Sendable {
        case rect(Rect)
        case ellipse(Ellipse)
        case line(Line)
        case arrow(Arrow)
        case pen(Pen)
        case text(Text)
        case numbering(Numbering)
        case mosaic(Mosaic)
        case spotlight(Spotlight)
    }

    /// Back to front. Within a layer, the last mark drawn wins.
    public enum Layer: Comparable, Sendable {
        case mosaic, spotlight, mark
    }

    public var layer: Layer {
        switch kind {
        case .mosaic: .mosaic
        case .spotlight: .spotlight
        default: .mark
        }
    }
}

/// One pass over document order. Raising a mark in the preview never changes its number.
public struct AnnotationLayers {
    public private(set) var mosaics: [Annotation] = []
    public private(set) var spotlights: [Annotation] = []
    public private(set) var marks: [Annotation] = []
    public private(set) var numbers: [Annotation.ID: Int] = [:]

    public init(_ annotations: [Annotation], raising selected: Annotation.ID? = nil) {
        var raised: Annotation?
        for item in annotations {
            switch item.layer {
            case .mosaic: mosaics.append(item)
            case .spotlight: spotlights.append(item)
            case .mark:
                if case .numbering = item.kind { numbers[item.id] = numbers.count + 1 }
                if item.id == selected {
                    raised = item
                } else {
                    marks.append(item)
                }
            }
        }
        if let raised { marks.append(raised) }
    }
}
