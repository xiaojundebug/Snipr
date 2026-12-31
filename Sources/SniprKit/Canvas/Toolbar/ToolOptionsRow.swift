import AppKit
import SniprCore

/// The option row: the current tool's settings, each with its own control. Strokes, text and numberings
/// offer three sizes and the palette; the pen too, after pen or highlighter; the mosaic its effect, mode,
/// brush width (for the brush) and the effect's strength.
final class ToolOptionsRow: ToolbarRow {
    /// The settings after a choice in the row.
    var onChange: ((ToolStyle) -> Void)?

    /// The widest row any tool shows.
    static let widestWidth = max(
        width(buttons: 2 + 3 + ToolPreferences.palette.count + 1, separators: 2),
        width(buttons: 2 + 2 + 3 + 3, separators: 3))

    private var shown: (style: ToolStyle, tool: Tool)?
    /// The settings with a custom color, for the color panel; nil while no palette shows.
    private var customColor: ((RGBAColor) -> ToolStyle)?
    /// The row the color panel picks colors for.
    private static weak var colorPanelOwner: ToolOptionsRow?

    /// Shows `style`, the settings of `tool`.
    func show(_ style: ToolStyle, of tool: Tool) {
        guard shown?.tool != tool || shown?.style != style else { return }
        shown = (style, tool)
        rebuild()
    }

    func clear() {
        guard shown != nil else { return }
        shown = nil
        rebuild()
    }

    // The color chips are drawn images, made for the current appearance.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        rebuild()
    }

    private func rebuild() {
        customColor = nil
        guard let (style, tool) = shown else {
            items = []
            return
        }
        // Every choice starts from `style` as shown and changes one setting.
        switch style {
        case let .stroke(stroke):
            var choices = sizes(ToolPreferences.strokeWidths, current: stroke.width) {
                .stroke(changing(stroke, \.width, to: $0))
            }
            if tool == .rect || tool == .ellipse {
                choices.append(
                    button(
                        ToolbarImages.fill(), tooltip: String(localized: "Solid Fill"), selected: stroke.isFill,
                        .stroke(.fill(stroke.color))))
            }
            items =
                choices + [.separator]
                + palette(current: stroke.color) { .stroke(changing(stroke, \.color, to: $0)) }
        case let .arrow(arrow):
            items =
                [
                    button(
                        Icon.image(.arrow, size: 20), tooltip: String(localized: "Single-headed arrow"),
                        selected: arrow.startHead == nil, .arrow(changing(arrow, \.startHead, to: nil))),
                    button(
                        Icon.image(.doubleArrow, size: 20), tooltip: String(localized: "Double-headed arrow"),
                        selected: arrow.startHead != nil, .arrow(changing(arrow, \.startHead, to: .triangle))),
                    .separator,
                ]
                + sizes(ToolPreferences.arrowWidths, current: arrow.stroke.width) {
                    .arrow(changing(arrow, \.stroke.width, to: $0))
                } + [.separator]
                + palette(current: arrow.stroke.color) {
                    .arrow(changing(arrow, \.stroke.color, to: $0))
                }
        case let .pen(pen):
            let current = pen.current
            items =
                [
                    (false, IconName.pen, String(localized: "Pen")),
                    (true, .highlighter, String(localized: "Highlighter")),
                ].map {
                    isHighlighter, icon, tooltip in
                    button(
                        Icon.image(icon, size: 20), tooltip: tooltip, selected: pen.isHighlighter == isHighlighter,
                        .pen(changing(pen, \.isHighlighter, to: isHighlighter)))
                }
                + [.separator]
                + sizes(
                    pen.isHighlighter ? ToolPreferences.highlighterWidths : ToolPreferences.strokeWidths,
                    current: current.width
                ) { .pen(changing(pen, \.current, to: changing(current, \.width, to: $0))) }
                + [.separator]
                + palette(current: current.color) {
                    .pen(changing(pen, \.current, to: changing(current, \.color, to: $0)))
                }
        case let .text(text):
            items =
                sizes(ToolPreferences.fontSizes, current: text.fontSize) { .text(changing(text, \.fontSize, to: $0)) }
                + [.separator]
                + palette(current: text.color) { .text(changing(text, \.color, to: $0)) }
        case let .numbering(numbering):
            items =
                sizes(ToolPreferences.numberingDiameters, current: numbering.diameter) {
                    .numbering(changing(numbering, \.diameter, to: $0))
                }
                + [.separator]
                + palette(current: numbering.color) { .numbering(changing(numbering, \.color, to: $0)) }
        case let .spotlight(shape):
            items = [
                button(
                    Icon.image(.rect, size: 20), tooltip: String(localized: "Rectangle"), selected: shape == .rect,
                    .spotlight(.rect)),
                button(
                    Icon.image(.ellipse, size: 20), tooltip: String(localized: "Ellipse"), selected: shape == .ellipse,
                    .spotlight(.ellipse)),
            ]
        case let .mosaic(mosaic):
            var items: [Item] = [
                (MosaicEffect.pixelate, IconName.mosaic, String(localized: "Pixelate")),
                (.blur, .blur, String(localized: "Blur")),
            ].map {
                effect, icon, tooltip in
                button(
                    Icon.image(icon, size: 20), tooltip: tooltip, selected: mosaic.effect == effect,
                    .mosaic(changing(mosaic, \.effect, to: effect)))
            }
            items.append(.separator)
            for (mode, icon, tooltip) in [
                (MosaicMode.brush, IconName.brush, String(localized: "Brush")),
                (.rect, .mosaicRect, String(localized: "Rectangle")),
            ] {
                items.append(
                    button(
                        Icon.image(icon, size: 20), tooltip: tooltip, selected: mosaic.mode == mode,
                        .mosaic(changing(mosaic, \.mode, to: mode))))
            }
            items.append(.separator)
            if mosaic.mode == .brush {  // rectangles have no brush width
                items += sizes(ToolPreferences.mosaicBrushWidths, current: mosaic.brushWidth) {
                    .mosaic(changing(mosaic, \.brushWidth, to: $0))
                }
                items.append(.separator)
            }
            switch mosaic.effect {
            case .pixelate:
                let blocks = [
                    (6, String(localized: "Fine pixels")), (4, String(localized: "Medium pixels")),
                    (2, String(localized: "Coarse pixels")),
                ]
                for (blockSize, (cells, tooltip)) in zip(ToolPreferences.mosaicBlockSizes, blocks) {
                    items.append(
                        button(
                            ToolbarImages.checkerboard(cells: cells), tooltip: tooltip,
                            selected: mosaic.blockSize == blockSize,
                            .mosaic(changing(mosaic, \.blockSize, to: blockSize))))
                }
            case .blur:
                let blurs: [(CGFloat, String)] = [
                    (2, String(localized: "Light blur")), (5, String(localized: "Medium blur")),
                    (8, String(localized: "Strong blur")),
                ]
                for (radius, (fade, tooltip)) in zip(ToolPreferences.mosaicBlurRadii, blurs) {
                    items.append(
                        button(
                            ToolbarImages.softDot(fade: fade), tooltip: tooltip,
                            selected: mosaic.blurRadius == radius,
                            .mosaic(changing(mosaic, \.blurRadius, to: radius))))
                }
            }
            self.items = items
        }
    }

    /// Small, medium and large, shown as dots.
    private func sizes(_ presets: [CGFloat], current: CGFloat, _ style: (CGFloat) -> ToolStyle) -> [Item] {
        zip(presets, [CGFloat(5), 8, 12]).map { size, dot in
            button(ToolbarImages.dot(diameter: dot), selected: size == current, style(size))
        }
    }

    /// The palette, then a custom color from the color panel. A chip shows its own selection ring, so the
    /// button itself isn't highlighted.
    private func palette(current: RGBAColor, _ style: @escaping (RGBAColor) -> ToolStyle) -> [Item] {
        customColor = style
        let isCustom = !ToolPreferences.palette.contains(current)
        let custom = IconButton(
            image: ToolbarImages.customSwatch(isCustom ? NSColor(current) : nil, selected: isCustom)
        ) { [weak self] in self?.showColorPanel(current) }
        custom.toolTip = String(localized: "Custom Color")
        return ToolPreferences.palette.map { color in
            button(ToolbarImages.swatch(NSColor(color), selected: color == current), style(color))
        } + [.control(custom)]
    }

    /// Makes `color` the current tool's color, as picking it in the color panel does.
    func pickCustomColor(_ color: RGBAColor) {
        guard let customColor else { return }
        onChange?(customColor(color))
    }

    /// Closes the color panel, if a row opened it.
    static func closeColorPanel() {
        guard colorPanelOwner != nil else { return }
        colorPanelOwner = nil
        NSColorPanel.shared.orderOut(nil)
    }

    private func showColorPanel(_ color: RGBAColor) {
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        panel.isContinuous = false  // a pick is one change, one undo step, not one per mouse move
        panel.color = NSColor(color)
        panel.setTarget(self)
        panel.setAction(#selector(colorPanelChanged(_:)))
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)  // above a capture
        Self.colorPanelOwner = self
        panel.orderFront(nil)
    }

    @objc private func colorPanelChanged(_ panel: NSColorPanel) {
        guard let c = panel.color.usingColorSpace(.sRGB) else { return }
        pickCustomColor(RGBAColor(red: c.redComponent, green: c.greenComponent, blue: c.blueComponent))
    }

    private func button(_ image: NSImage, tooltip: String? = nil, selected: Bool = false, _ style: ToolStyle) -> Item {
        let button = IconButton(image: image) { [weak self] in self?.onChange?(style) }
        button.toolTip = tooltip
        button.isSelected = selected
        return .control(button)
    }
}

/// A copy of `value` with one property set to `new`.
private func changing<Value, Property>(
    _ value: Value, _ property: WritableKeyPath<Value, Property>, to new: Property
) -> Value {
    var copy = value
    copy[keyPath: property] = new
    return copy
}

/// The small images on option-row buttons.
private enum ToolbarImages {
    /// A dot showing a size preset.
    static func dot(diameter: CGFloat) -> NSImage {
        template(size: 18) { rect in
            NSBezierPath(
                ovalIn: NSRect(
                    x: rect.midX - diameter / 2, y: rect.midY - diameter / 2,
                    width: diameter, height: diameter)
            ).fill()
        }
    }

    static func fill() -> NSImage {
        template(size: 18) { rect in
            NSBezierPath(roundedRect: rect.insetBy(dx: 2, dy: 2), xRadius: 2, yRadius: 2).fill()
        }
    }

    /// A `cells` × `cells` checkerboard in a rounded square, previewing a mosaic block size.
    static func checkerboard(cells: Int) -> NSImage {
        template(size: 18) { rect in
            let box = rect.insetBy(dx: 2, dy: 2)
            NSGraphicsContext.current?.cgContext.addPath(ContinuousCorners.path(box, radius: 2))
            NSGraphicsContext.current?.cgContext.clip()
            let cell = box.width / CGFloat(cells)
            for row in 0..<cells {
                for column in 0..<cells where (row + column) % 2 == 0 {
                    NSRect(
                        x: box.minX + CGFloat(column) * cell, y: box.minY + CGFloat(row) * cell,
                        width: cell, height: cell
                    ).fill()
                }
            }
        }
    }

    /// A dot fading out over `fade` points at its edge, previewing a blur strength.
    static func softDot(fade: CGFloat) -> NSImage {
        template(size: 18) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY), radius: CGFloat = 5
            let outer = radius + fade / 2
            NSGradient(
                colorsAndLocations: (.black, 0), (.black, (radius - fade / 2) / outer),
                (NSColor.black.withAlphaComponent(0), 1)
            )?
            .draw(fromCenter: center, radius: 0, toCenter: center, radius: outer, options: [])
        }
    }

    /// A color chip, ringed when selected. The corners are concentric: the ring sits `gap` outside the chip,
    /// so its radius is the chip's plus the distance between them.
    static func swatch(_ color: NSColor, selected: Bool) -> NSImage {
        let ringWidth: CGFloat = 2, gap: CGFloat = 2, chipRadius: CGFloat = 3
        return NSImage(size: NSSize(width: 24, height: 24), flipped: false) { rect in
            let chip = ContinuousCorners.bezierPath(
                rect.insetBy(dx: ringWidth + gap, dy: ringWidth + gap), radius: chipRadius)
            color.setFill()
            chip.fill()
            // A hairline keeps white (light mode) and black (dark mode) chips visible.
            NSColor.labelColor.withAlphaComponent(0.25).setStroke()
            chip.lineWidth = 1
            chip.stroke()
            if selected {
                // The stroke is centered on the path, so the ring is inset by half its width.
                let ring = ContinuousCorners.bezierPath(
                    rect.insetBy(dx: ringWidth / 2, dy: ringWidth / 2),
                    radius: chipRadius + gap + ringWidth / 2)
                ring.lineWidth = ringWidth
                NSColor.selectionAccent.setStroke()
                ring.stroke()
            }
            return true
        }
    }

    /// The custom color's chip: a color wheel, with `color` in the middle when it's the current one.
    static func customSwatch(_ color: NSColor?, selected: Bool) -> NSImage {
        let ringWidth: CGFloat = 2, gap: CGFloat = 2, chipRadius: CGFloat = 3
        return NSImage(size: NSSize(width: 24, height: 24), flipped: false) { rect in
            let box = rect.insetBy(dx: ringWidth + gap, dy: ringWidth + gap)
            NSGraphicsContext.saveGraphicsState()
            ContinuousCorners.bezierPath(box, radius: chipRadius).addClip()
            let center = NSPoint(x: box.midX, y: box.midY)
            let wedges = 48
            for i in 0..<wedges {
                let wedge = NSBezierPath()
                wedge.move(to: center)
                wedge.appendArc(
                    withCenter: center, radius: box.width, startAngle: CGFloat(i) * 360 / CGFloat(wedges),
                    endAngle: CGFloat(i + 1) * 360 / CGFloat(wedges) + 1)
                wedge.close()
                NSColor(hue: CGFloat(i) / CGFloat(wedges), saturation: 0.85, brightness: 1, alpha: 1).setFill()
                wedge.fill()
            }
            NSGraphicsContext.restoreGraphicsState()
            if let color {
                let inner = ContinuousCorners.bezierPath(box.insetBy(dx: 3, dy: 3), radius: chipRadius - 1.5)
                color.setFill()
                inner.fill()
            }
            let chip = ContinuousCorners.bezierPath(box, radius: chipRadius)
            NSColor.labelColor.withAlphaComponent(0.25).setStroke()  // the same hairline as the other chips
            chip.lineWidth = 1
            chip.stroke()
            if selected {
                let ring = ContinuousCorners.bezierPath(
                    rect.insetBy(dx: ringWidth / 2, dy: ringWidth / 2), radius: chipRadius + gap + ringWidth / 2)
                ring.lineWidth = ringWidth
                NSColor.selectionAccent.setStroke()
                ring.stroke()
            }
            return true
        }
    }

    /// A black drawing used as a template, so buttons tint it.
    private static func template(size: CGFloat, draw: @escaping (NSRect) -> Void) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            NSColor.black.setFill()
            draw(rect)
            return true
        }
        image.isTemplate = true
        return image
    }
}
