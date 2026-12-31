import AppKit
import SniprCore

/// Zoomed pixel grid with coordinates and color under the cursor.
///
/// A panel set off by a single 1 pt neutral-gray line drawn just inside its edge. A mid gray
/// contrasts about equally with the (often bright) zoomed pixels and the dark info area, so the line
/// looks the same weight all around. Coordinates and color values use a monospaced font so digits
/// don't jitter as the cursor moves.
enum Magnifier {
    private static let cells = 15
    private static let cell: CGFloat = 8
    private static let infoHeight: CGFloat = 50
    private static let offset: CGFloat = 20  // from the cursor

    /// Draws the magnifier next to `mouse` (view points) inside a view of size `bounds`.
    static func draw(
        in ctx: CGContext, mouse: CGPoint, bounds: CGRect, source: SourceImage, colorFormat: PixelColor.Format
    ) {
        let boxSize = CGFloat(cells) * cell
        let total = CGSize(width: boxSize, height: boxSize + infoHeight)
        var origin = CGPoint(x: mouse.x + offset, y: mouse.y - offset - total.height)
        if origin.x + total.width > bounds.width { origin.x = mouse.x - offset - total.width }
        if origin.y < 0 { origin.y = mouse.y + offset }
        let panel = CGRect(origin: CGPoint(x: origin.x.rounded(), y: origin.y.rounded()), size: total)
        let box = CGRect(x: panel.minX, y: panel.maxY - boxSize, width: boxSize, height: boxSize)
        ctx.saveGState()
        ctx.clip(to: panel)

        // Background (shows where the zoom reaches past the screen edge, and under the info).
        ctx.setFillColor(NSColor(white: 0.1, alpha: 0.92).cgColor)
        ctx.fill(panel)

        // Zoomed pixels around the cursor.
        let c = source.pixelCoordinate(of: mouse)
        let half = cells / 2
        let src = CGRect(x: c.x - half, y: c.y - half, width: cells, height: cells)
        let imageRect = CGRect(x: 0, y: 0, width: source.image.width, height: source.image.height)
        let visible = src.intersection(imageRect)
        if !visible.isNull, let crop = source.image.cropping(to: visible) {
            let dx = visible.minX - src.minX, dy = visible.minY - src.minY
            let dest = CGRect(
                x: box.minX + dx * cell, y: box.maxY - (dy + visible.height) * cell,
                width: visible.width * cell, height: visible.height * cell)
            ctx.interpolationQuality = .none
            ctx.draw(crop, in: dest)
        }

        // Pixel grid, center cell, and the divider above the info.
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.12).cgColor)
        ctx.setLineWidth(0.5)
        for i in 1..<cells {
            let o = CGFloat(i) * cell
            ctx.strokeLineSegments(between: [
                CGPoint(x: box.minX + o, y: box.minY), CGPoint(x: box.minX + o, y: box.maxY),
                CGPoint(x: box.minX, y: box.minY + o), CGPoint(x: box.maxX, y: box.minY + o),
            ])
        }
        let center = CGRect(
            x: box.minX + CGFloat(half) * cell, y: box.minY + CGFloat(half) * cell, width: cell, height: cell)
        ctx.setStrokeColor(NSColor.selectionAccent.cgColor)
        ctx.setLineWidth(1.5)
        ctx.stroke(center.insetBy(dx: 0.75, dy: 0.75))
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.15).cgColor)
        ctx.setLineWidth(1)
        ctx.strokeLineSegments(between: [
            CGPoint(x: box.minX, y: box.minY - 0.5), CGPoint(x: box.maxX, y: box.minY - 0.5),
        ])

        drawInfo(in: panel, pixel: c, color: source.color(at: c), colorFormat: colorFormat)
        ctx.restoreGState()

        // Border: one 1 pt neutral line just inside the edge.
        ctx.setLineWidth(1)
        ctx.setStrokeColor(NSColor(white: 0.5, alpha: 0.6).cgColor)
        ctx.stroke(panel.insetBy(dx: 0.5, dy: 0.5))
    }

    private static func drawInfo(
        in panel: CGRect, pixel: (x: Int, y: Int), color: PixelColor?, colorFormat: PixelColor.Format
    ) {
        let mono: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .regular),
            .foregroundColor: NSColor.white,
        ]
        let hint: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10),
            .foregroundColor: NSColor.white.withAlphaComponent(0.55),
        ]
        let x = panel.minX + 8
        NSAttributedString(string: "(\(pixel.x), \(pixel.y))", attributes: mono)
            .draw(at: CGPoint(x: x, y: panel.minY + 33))

        if let color {
            let swatch = CGRect(x: x, y: panel.minY + 20, width: 11, height: 11)
            let path = NSBezierPath(rect: swatch.insetBy(dx: 0.5, dy: 0.5))
            NSColor(
                srgbRed: CGFloat(color.red) / 255, green: CGFloat(color.green) / 255, blue: CGFloat(color.blue) / 255,
                alpha: 1
            ).setFill()
            path.fill()
            NSColor.white.withAlphaComponent(0.5).setStroke()
            path.lineWidth = 1
            path.stroke()
        }
        let colorText = color.map { $0.formatted(colorFormat) } ?? "-"
        NSAttributedString(string: colorText, attributes: mono).draw(at: CGPoint(x: x + 17, y: panel.minY + 18))
        NSAttributedString(string: String(localized: "C: Copy  ⇧: HEX/RGB"), attributes: hint).draw(
            at: CGPoint(x: x, y: panel.minY + 4))
    }
}
