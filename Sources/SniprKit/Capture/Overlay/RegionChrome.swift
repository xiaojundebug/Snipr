import AppKit
import SniprCore

/// Borders, resize handles and pixel dimensions for screen and image selections.
enum RegionChrome {
    struct Border {
        let color: NSColor
        let width: CGFloat

        static let selection = Border(color: .selectionAccent, width: 2)

        func path(for rect: CGRect, bounds: CGRect?, zoom: CGFloat = 1) -> CGRect {
            // Interactive selections stay inside the source. The scrolling indicator has no clipping bounds.
            let half = width / (2 * zoom)
            var path = rect.insetBy(dx: -half, dy: -half)
            if let bounds {
                // A source thinner than the stroke has no room for an inset on that axis.
                let dx = bounds.width > 2 * half ? half : 0
                let dy = bounds.height > 2 * half ? half : 0
                path = path.intersection(bounds.insetBy(dx: dx, dy: dy))
            }
            return path
        }
    }

    /// Keep the outer stroke clear of ghost marks. At source edges, marks can cover the inset border.
    static func selectionMask(
        region: CGRect, bounds: CGRect, scale: CGFloat, outsideAlpha: CGFloat, zoom: CGFloat = 1
    ) -> CGImage? {
        guard
            let ctx = CGContext(
                data: nil, width: Int((bounds.width * scale).rounded()), height: Int((bounds.height * scale).rounded()),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        let width = Border.selection.width / zoom
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -bounds.minX, y: -bounds.minY)
        ctx.setFillColor(gray: outsideAlpha, alpha: 1)
        ctx.fill(bounds)
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(region.insetBy(dx: -width, dy: -width))
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(region)
        return ctx.makeImage()
    }

    @discardableResult
    static func drawBorder(_ rect: CGRect, style: Border, bounds: CGRect? = nil, in ctx: CGContext) -> CGRect {
        let path = style.path(for: rect, bounds: bounds)
        ctx.setStrokeColor(style.color.cgColor)
        ctx.setLineWidth(style.width)
        if let bounds, !bounds.contains(rect.insetBy(dx: -style.width, dy: -style.width)) {
            drawInsetGradient(in: rect, bounds: bounds, style: style, ctx: ctx)
            ctx.saveGState()
            ctx.addRect(bounds)
            ctx.addRect(rect)
            ctx.clip(using: .evenOdd)
            ctx.stroke(path)
            ctx.restoreGState()
        } else {
            ctx.stroke(path)
        }
        return path
    }

    private static func drawInsetGradient(in rect: CGRect, bounds: CGRect, style: Border, ctx: CGContext) {
        let colors = [1, 0.6, 0].map { style.color.withAlphaComponent($0).cgColor }
        guard let gradient = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil) else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.clip(to: rect)

        // Fade inward from a source edge only where the stroke overlaps the capture.
        let w = style.width
        func fade(from start: CGPoint, dx: CGFloat = 0, dy: CGFloat = 0) {
            let end = CGPoint(x: start.x + dx, y: start.y + dy)
            ctx.drawLinearGradient(gradient, start: start, end: end, options: [])
        }
        if rect.minX < bounds.minX + w { fade(from: bounds.origin, dx: w) }
        if rect.minY < bounds.minY + w { fade(from: bounds.origin, dy: w) }
        let opposite = CGPoint(x: bounds.maxX, y: bounds.maxY)
        if rect.maxX > bounds.maxX - w { fade(from: opposite, dx: -w) }
        if rect.maxY > bounds.maxY - w { fade(from: opposite, dy: -w) }
    }

    /// Draw in display points so the stroke, handles and label keep their size at every zoom.
    static func drawSelection(
        _ selector: RegionSelector, locked: Bool = false, zoom: CGFloat = 1, in ctx: CGContext
    ) {
        Dimming.draw(in: ctx, bounds: selector.bounds, excluding: selector.region)
        guard let region = selector.region else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.scaleBy(x: 1 / zoom, y: 1 / zoom)
        let transform = CGAffineTransform(scaleX: zoom, y: zoom)
        let bounds = selector.bounds.applying(transform)
        let rect = region.applying(transform)
        let border = drawBorder(rect, style: .selection, bounds: bounds, in: ctx)
        // On a tiny image the label can overlap a corner. Keep the grab points visible.
        let label = sizeLabel(for: rect, scale: selector.scale / zoom, bounds: bounds)
        Tag.draw(label.text, in: label.frame)
        if !locked, selector.activity.showsHandles {
            let handles = HandleLayout()
            Handles.draw(handles.positions(in: border), layout: handles, in: ctx)
        }
    }

    static func editButtonFrame(
        size: CGSize, near region: CGRect, scale: CGFloat, in bounds: CGRect, avoiding toolbar: CGRect
    ) -> CGRect? {
        let gap: CGFloat = 8
        let label = RegionChrome.sizeLabel(for: region, scale: scale, bounds: bounds).frame
        let x = region.maxX - size.width
        let y = region.maxY - size.height - gap
        // Keep the top-right handle clear when the button has to move inside the selection.
        let candidates = [
            CGPoint(x: x, y: region.maxY + gap),
            CGPoint(x: x - gap, y: y),
            CGPoint(x: region.maxX + gap, y: y),
            CGPoint(x: label.maxX + gap, y: label.maxY - size.height),
            CGPoint(x: region.minX - size.width - gap, y: y),
            CGPoint(x: x, y: min(region.minY, toolbar.minY) - size.height - gap),
            CGPoint(x: x, y: max(toolbar.maxY, label.maxY) + gap),
        ]
        for origin in candidates {
            let candidate = CGRect(origin: origin, size: size).clamped(to: bounds)
            guard !candidate.intersects(toolbar), !candidate.intersects(label.insetBy(dx: -gap, dy: -gap)) else {
                continue
            }
            if region.insetBy(dx: gap, dy: gap).contains(candidate)
                || !candidate.intersects(region.insetBy(dx: -gap, dy: -gap))
            {
                return candidate
            }
        }
        return nil
    }

    /// "1280 × 720" in pixels, above the region's top-left corner (inside it at the top of the source).
    static func sizeLabel(for region: CGRect, scale: CGFloat, bounds: CGRect) -> (text: String, frame: CGRect) {
        let text = "\(Int((region.width * scale).rounded())) × \(Int((region.height * scale).rounded()))"
        let gap: CGFloat = 8
        var box = CGRect(origin: CGPoint(x: region.minX, y: region.maxY + gap), size: Tag.size(of: text))
        if box.maxY > bounds.maxY {
            box.origin.y = region.maxY - box.height - gap
            box.origin.x += gap
        }
        return (text, box)
    }
}

/// The shade outside a selection, also used by the scrolling capture indicator.
enum Dimming {
    static func draw(in ctx: CGContext, bounds: CGRect, excluding hole: CGRect?) {
        ctx.setFillColor(NSColor.captureDimming.cgColor)
        ctx.addRect(bounds)
        if let hole { ctx.addRect(hole) }
        ctx.fillPath(using: .evenOdd)
    }
}
