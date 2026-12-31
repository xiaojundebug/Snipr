import AppKit
import SniprCore

/// Draws annotations into a non-flipped context whose user space is canvas points.
struct AnnotationRenderer {
    /// Only mosaics need background pixels; vector marks also draw on a live overlay.
    let source: SourceImage?
    let region: CGRect
    let layout: AnnotationLayout

    enum Overflow {
        case none
        case annotation(Annotation.ID, mask: CGImage, bounds: CGRect)
        case all(mask: CGImage, bounds: CGRect)
    }

    /// Draws `annotations` as they're stacked (mosaics under the rest), giving each numbering its number. `hidden` is skipped (text being
    /// edited in place); the numbering `withoutNote` is drawn without its note (the note being edited).
    func draw(
        _ annotations: [Annotation], in ctx: CGContext,
        hiding hidden: Annotation.ID? = nil, withoutNote: Annotation.ID? = nil, selected: Annotation.ID? = nil,
        overflow: Overflow = .none
    ) {
        let layers = AnnotationLayers(annotations, raising: selected)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        switch overflow {
        case .none: ctx.clip(to: region)
        case let .all(mask, bounds): ctx.clip(to: bounds, mask: mask)
        case .annotation: break
        }

        func paint(_ annotation: Annotation) {
            guard annotation.id != hidden else { return }
            ctx.saveGState()
            if case let .annotation(id, mask, bounds) = overflow {
                if id == annotation.id {
                    ctx.clip(to: bounds, mask: mask)
                } else {
                    ctx.clip(to: region)
                }
            }
            draw(
                annotation, number: layers.numbers[annotation.id] ?? 1, showsNote: annotation.id != withoutNote, in: ctx
            )
            ctx.restoreGState()
        }

        for mosaic in layers.mosaics { paint(mosaic) }
        if !layers.spotlights.isEmpty {
            drawShade(layers.spotlights, in: ctx)
            switch overflow {
            case .none: break
            case .all:
                for spot in layers.spotlights { paint(spot) }
            case let .annotation(id, _, _):
                if let spot = layers.spotlights.first(where: { $0.id == id }) { paint(spot) }
            }
        }
        for mark in layers.marks { paint(mark) }
    }

    /// Darken the picture (including mosaics) once, behind all marks. Intersecting the
    /// complements keeps overlapping openings clear, unlike one even-odd path.
    private func drawShade(_ spotlights: [Annotation], in ctx: CGContext) {
        var hasOpening = false
        for item in spotlights {
            guard case let .spotlight(spot) = item.kind,
                !spot.box.boundingBox.intersection(region).isEmpty
            else { continue }
            let path = spot.path
            // The crop can touch a corner of the bounding box without reaching the ellipse.
            if spot.shape == .ellipse, !path.contains(spot.box.center.clamped(to: region)) { continue }
            if !hasOpening {
                hasOpening = true
                ctx.saveGState()
                ctx.clip(to: region)
            }
            ctx.addRect(region)
            ctx.addPath(path)
            ctx.clip(using: .evenOdd)
        }
        if hasOpening {
            ctx.setFillColor(gray: 0, alpha: 0.65)
            ctx.fill(region)
            ctx.restoreGState()
        }
    }

    private func draw(_ annotation: Annotation, number: Int, showsNote: Bool, in ctx: CGContext) {
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        func use(_ stroke: Annotation.Stroke) {
            ctx.setStrokeColor(stroke.color.cgColor)
            ctx.setFillColor(stroke.color.cgColor)
            ctx.setLineWidth(stroke.width)
        }

        func shape(_ path: CGPath, _ style: Annotation.Stroke) {
            use(style)
            ctx.addPath(path)
            ctx.drawPath(using: style.isFill ? .fill : .stroke)
        }

        switch annotation.kind {
        case let .spotlight(spot):
            // The overflow preview outlines just the part beyond the crop.
            let bounds = ctx.boundingBoxOfClipPath
            guard !region.contains(bounds) else { return }
            ctx.addRect(bounds)
            ctx.addRect(region)
            ctx.clip(using: .evenOdd)
            ctx.setStrokeColor(gray: 1, alpha: 1)
            ctx.setLineWidth(2)
            ctx.addPath(spot.path)
            ctx.strokePath()
        case let .rect(rect):
            shape(rect.path, rect.stroke)
        case let .ellipse(ellipse):
            shape(ellipse.box.ellipseOutline, ellipse.stroke)
        case let .line(line):
            use(line.stroke)
            ctx.strokeLineSegments(between: [line.from, line.to])
        case let .arrow(arrow):
            use(arrow.stroke)
            ctx.addPath(arrow.path)
            ctx.fillPath()
        case let .pen(pen) where pen.isHighlighter:
            ctx.setFillColor(pen.stroke.color.cgColor.copy(alpha: pen.stroke.color.alpha * 0.4)!)
            ctx.addPath(AnnotationPaths.chiselStroke(through: pen.points, width: pen.stroke.width))
            ctx.fillPath()
        case let .pen(pen):
            use(pen.stroke)
            ctx.addPath(AnnotationPaths.smoothCurve(through: pen.points))
            ctx.strokePath()
        case let .text(text):
            drawText(
                text.string, frame: layout.bounds(of: annotation), font: AnnotationFont.text(size: text.style.fontSize),
                color: text.style.color, in: ctx)
        case var .numbering(numbering):
            if !showsNote { numbering.note = "" }
            drawNumbering(numbering, number: number, in: ctx)
        case let .mosaic(mosaic):
            ctx.interpolationQuality = if case .pixelate = mosaic.effect { .none } else { .default }
            drawMosaic(source?.obscured(mosaic.effect, in: region), area: mosaic.area, in: ctx)
            // The crop has no filtered pixels outside it. Show the brush footprint there in white.
            let bounds = ctx.boundingBoxOfClipPath
            if !bounds.isEmpty, !region.contains(bounds) {
                ctx.setFillColor(gray: 1, alpha: 1)
                ctx.addRect(bounds)
                ctx.addRect(region)
                ctx.fillPath(using: .evenOdd)
            }
        }
    }

    /// Never reveal the original pixels if a filter or its input bitmap couldn't be created.
    func drawMosaic(_ filtered: SourceImage.Filtered?, area: Annotation.Mosaic.Area, in ctx: CGContext) {
        switch area {
        case let .brush(points, width):
            ctx.addPath(AnnotationPaths.smoothCurve(through: points))
            ctx.setLineWidth(width)
            ctx.replacePathWithStrokedPath()
            ctx.clip()
        case let .rect(frame):
            ctx.clip(to: frame)
        }
        if let filtered {
            ctx.saveGState()
            ctx.clip(to: region)
            ctx.draw(filtered.image, in: filtered.frame)
            ctx.restoreGState()
        } else {
            ctx.setFillColor(gray: 0, alpha: 1)
            ctx.fill(region)
        }
    }

    private func drawNumbering(_ numbering: Annotation.Numbering, number: Int, in ctx: CGContext) {
        let center = numbering.center, color = numbering.style.color, diameter = numbering.style.diameter
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: AnnotationLayout.numberingCircle(center: center, diameter: diameter))
        // Light circles (white, yellow) get dark digits.
        let digits = NSAttributedString(
            string: "\(number)",
            attributes: [
                .font: AnnotationFont.numberingDigits(number, diameter: diameter),
                .foregroundColor: color.luminance > 0.7 ? NSColor.black : .white,
            ])
        let digitsSize = digits.size()
        withAppKit(ctx) {
            digits.draw(at: CGPoint(x: center.x - digitsSize.width / 2, y: center.y - digitsSize.height / 2))
        }
        if let frame = layout.numberingNoteFrame(center: center, note: numbering.note, diameter: diameter) {
            drawText(
                numbering.note, frame: frame,
                font: AnnotationFont.text(size: AnnotationLayout.numberingNoteFontSize(diameter: diameter)),
                color: color, in: ctx)
        }
    }

    private func drawText(_ string: String, frame: CGRect, font: NSFont, color: RGBAColor, in ctx: CGContext) {
        // Use the editor's TextKit layout and top-left coordinate system, including fallback font baselines.
        let storage = NSTextStorage(
            string: string,
            attributes: [
                .font: font, .foregroundColor: NSColor(color),
                .paragraphStyle: AnnotationFont.paragraph(size: font.pointSize),
            ])
        let manager = NSLayoutManager()
        manager.delegate = AnnotationBaseline.shared
        let container = NSTextContainer(
            size: CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        storage.addLayoutManager(manager)
        defer { storage.removeLayoutManager(manager) }
        manager.addTextContainer(container)
        let glyphs = manager.glyphRange(for: container)
        ctx.saveGState()
        ctx.translateBy(x: frame.minX, y: frame.maxY)
        ctx.scaleBy(x: 1, y: -1)
        withAppKit(ctx, flipped: true) { manager.drawGlyphs(forGlyphRange: glyphs, at: .zero) }
        ctx.restoreGState()
    }

    /// Runs AppKit text drawing against `ctx`.
    private func withAppKit(_ ctx: CGContext, flipped: Bool = false, _ draw: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: flipped)
        draw()
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// Keep the baseline on the annotation font even when a line switches between CJK fallback and Pinyin.
final class AnnotationBaseline: NSObject, NSLayoutManagerDelegate {
    static let shared = AnnotationBaseline()

    func layoutManager(
        _ manager: NSLayoutManager, shouldSetLineFragmentRect rect: UnsafeMutablePointer<NSRect>,
        lineFragmentUsedRect used: UnsafeMutablePointer<NSRect>, baselineOffset offset: UnsafeMutablePointer<CGFloat>,
        in container: NSTextContainer, forGlyphRange range: NSRange
    ) -> Bool {
        guard let storage = manager.textStorage, storage.length > 0,
            let font = storage.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        else { return false }
        offset.pointee = manager.defaultBaselineOffset(for: AnnotationFont.text(size: font.pointSize))
        return true
    }
}

enum AnnotationFont {
    /// Text annotations and numbering notes.
    static func text(size: CGFloat) -> NSFont {
        .systemFont(ofSize: size, weight: .medium)
    }

    static func paragraph(size: CGFloat) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = AnnotationLayout.standard.lineHeight(fontSize: size)
        paragraph.alignment = .left
        return paragraph
    }

    /// The number inside a numbering's circle; two digits are set smaller to fit.
    static func numberingDigits(_ number: Int, diameter: CGFloat) -> NSFont {
        .systemFont(ofSize: diameter * (number >= 10 ? 0.46 : 0.56), weight: .bold)
    }
}

/// Measures with AppKit, which also draws annotation text and lays out its editing field, so committed
/// text lands exactly where it was typed. Like all of AppKit's text, only on the main thread.
struct AppKitTextMeasuring: @MainActor TextMeasuring {
    func size(of text: String, fontSize: CGFloat) -> CGSize {
        NSAttributedString(string: text, attributes: [.font: AnnotationFont.text(size: fontSize)]).size()
    }
}

extension AnnotationLayout {
    /// The app's layout. Passed explicitly to whatever draws or hit-tests, never assumed as a default.
    static let standard = AnnotationLayout(textMeasuring: AppKitTextMeasuring())
}

extension NSColor {
    convenience init(_ color: RGBAColor) {
        self.init(srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
    }
}
