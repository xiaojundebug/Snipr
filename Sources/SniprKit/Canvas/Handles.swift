import AppKit
import SniprCore

/// Draws the capture region's and a selected annotation's handles and their cursors.
enum Handles {
    /// White dots with an accent border.
    static func draw<Handle>(
        _ positions: [(handle: Handle, point: CGPoint)], layout: HandleLayout, in ctx: CGContext
    ) {
        let radius = layout.radius
        ctx.saveGState()
        ctx.setLineWidth(layout.strokeWidth)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.setStrokeColor(NSColor.selectionAccent.cgColor)
        for (_, c) in positions {
            let r = CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2)
            ctx.fillEllipse(in: r)
            ctx.strokeEllipse(in: r)
        }
        ctx.restoreGState()
    }

    // MARK: Cursors

    /// The cursor over a capture-region handle.
    static func cursor(for handle: ResizeHandle) -> NSCursor {
        cursor(.resize, angle: handle.angle)
    }

    /// The cursor over `handle` of `annotation`, turned with the annotation.
    static func cursor(for handle: AnnotationHandle, of annotation: Annotation) -> NSCursor {
        let rotation = annotation.resizeBox?.rotation ?? 0
        switch handle {
        case let .frame(h): return cursor(.resize, angle: h.angle + rotation)
        case .rotate: return cursor(.turn, angle: rotation)
        case .start, .end: return .crosshair
        }
    }

    /// A cursor's shape: one closed outline, so its fill is a single black piece.
    nonisolated private enum Glyph: Hashable {
        /// A double arrow along the x axis.
        case resize
        /// A double arrow on an arc bulging towards +y, like the turn handle above a box.
        case turn

        /// Shared by both glyphs: an arrowhead's half width and length, and half the shaft's thickness.
        private static let head: CGFloat = 3.6, length: CGFloat = 4.5, shaft: CGFloat = 0.9

        var outline: CGPath {
            let head = Self.head, length = Self.length, shaft = Self.shaft
            let path = CGMutablePath()
            switch self {
            case .resize:
                let neck: CGFloat = 4.4, tip = neck + length
                path.addLines(between: [
                    CGPoint(x: tip, y: 0), CGPoint(x: neck, y: head), CGPoint(x: neck, y: shaft),
                    CGPoint(x: -neck, y: shaft), CGPoint(x: -neck, y: head), CGPoint(x: -tip, y: 0),
                    CGPoint(x: -neck, y: -head), CGPoint(x: -neck, y: -shaft), CGPoint(x: neck, y: -shaft),
                    CGPoint(x: neck, y: -head),
                ])
            case .turn:
                let radius: CGFloat = 8.5, sweep: CGFloat = .pi * 2 / 9
                let right = CGFloat.pi / 2 - sweep, left = CGFloat.pi / 2 + sweep
                func at(_ angle: CGFloat, _ r: CGFloat) -> CGPoint { CGPoint(x: r * cos(angle), y: r * sin(angle)) }
                /// The arrowhead at `angle`, its base across the arc and its tip along it, heading away.
                func arrowhead(at angle: CGFloat, from inner: CGFloat, to outer: CGFloat, heading: CGFloat) {
                    let base = at(angle, radius)
                    let tangent = CGPoint(x: -sin(angle) * heading, y: cos(angle) * heading)
                    path.addLine(to: at(angle, radius + inner))
                    path.addLine(to: CGPoint(x: base.x + tangent.x * length, y: base.y + tangent.y * length))
                    path.addLine(to: at(angle, radius + outer))
                }
                path.move(to: at(right, radius + shaft))
                path.addArc(center: .zero, radius: radius + shaft, startAngle: right, endAngle: left, clockwise: false)
                arrowhead(at: left, from: head, to: -head, heading: 1)
                path.addArc(center: .zero, radius: radius - shaft, startAngle: left, endAngle: right, clockwise: true)
                arrowhead(at: right, from: -head, to: head, heading: -1)
            }
            path.closeSubpath()
            let box = path.boundingBoxOfPath
            var centered = CGAffineTransform(translationX: -box.midX, y: -box.midY)
            return path.copy(using: &centered)!
        }
    }

    /// Cursors drawn so far, by glyph and angle step.
    private static var cursors: [Glyph: [Int: NSCursor]] = [:]
    /// Angles round to this, so a turning annotation reuses a handful of images.
    private static let angleStep = CGFloat.pi / 90

    /// `glyph` turned by `angle`: black, outlined in white, over a soft shadow; the hot spot is its centre.
    private static func cursor(_ glyph: Glyph, angle: CGFloat) -> NSCursor {
        let steps = Int((2 * .pi / angleStep).rounded())
        let step = (Int((angle / angleStep).rounded()) % steps + steps) % steps
        if let cached = cursors[glyph]?[step] { return cached }

        let halo: CGFloat = 1.25, blur: CGFloat = 2.5
        let box = glyph.outline.boundingBoxOfPath
        let side = ((hypot(box.width, box.height) / 2 + halo + blur + 1) * 2).rounded(.up)
        let turn = CGFloat(step) * angleStep
        let image = NSImage(size: CGSize(width: side, height: side), flipped: false) { @Sendable _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.translateBy(x: side / 2, y: side / 2)
            ctx.rotate(by: turn)
            ctx.setShadow(
                offset: CGSize(width: 0, height: -1), blur: blur, color: CGColor(gray: 0, alpha: 0.45))
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)  // one shadow for outline and fill together
            let outline = glyph.outline
            ctx.addPath(outline)
            ctx.setLineWidth(halo * 2)
            ctx.setLineJoin(.round)
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 1))
            ctx.strokePath()
            ctx.addPath(outline)  // over the stroke's inner half
            ctx.setFillColor(CGColor(gray: 0, alpha: 1))
            ctx.fillPath()
            ctx.endTransparencyLayer()
            return true
        }
        let cursor = NSCursor(image: image, hotSpot: CGPoint(x: side / 2, y: side / 2))
        cursors[glyph, default: [:]][step] = cursor
        return cursor
    }

    static func drawSelection(
        of annotation: Annotation, handles: HandleLayout, showRotation: Bool, layout: AnnotationLayout,
        in ctx: CGContext
    ) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setLineWidth(1)
        switch annotation.kind {
        case let .text(text):
            ctx.setStrokeColor(text.style.color.cgColor)
            ctx.stroke(layout.bounds(of: annotation).insetBy(dx: -3, dy: -2))
        case let .numbering(numbering):
            ctx.setStrokeColor(numbering.style.color.cgColor)
            ctx.stroke(layout.bounds(of: annotation).insetBy(dx: -3, dy: -2))
        case let .rect(rect) where !rect.stroke.isFill:
            break  // The stroke already outlines the resize box.
        default:
            if let box = annotation.resizeBox {
                ctx.setLineWidth(handles.unit)
                ctx.setStrokeColor(NSColor.selectionAccent.cgColor)
                ctx.addPath(box.outline)
                ctx.strokePath()
            }
        }
        draw(annotation.handlePositions(in: handles, showRotation: showRotation), layout: handles, in: ctx)
    }
}

private extension ResizeHandle {
    /// The direction the handle pushes its edges, in the rectangle's own frame.
    var angle: CGFloat { atan2(CGFloat(dy), CGFloat(dx)) }
}
