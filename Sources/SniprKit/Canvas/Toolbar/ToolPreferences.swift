import CoreGraphics
import Foundation
import SniprCore

/// Each tool's settings, persisted so they carry over to the next capture, and the presets the option row
/// offers.
final class ToolPreferences {
    /// Red, yellow, green, blue in soft macaron tones. Any other color is custom.
    static let palette: [RGBAColor] = [
        RGBAColor(hex: 0xFF5A68),
        RGBAColor(hex: 0xFFBE3B),
        RGBAColor(hex: 0x3CBF8A),
        RGBAColor(hex: 0x4A8DFF),
    ]

    /// Small, medium and large presets.
    static let strokeWidths: [CGFloat] = [1, 4, 8]
    /// An arrow's width is a weight its whole shape scales by; the large one reaches further.
    static let arrowWidths: [CGFloat] = [2, 4, 8]
    static let highlighterWidths: [CGFloat] = [10, 16, 24]
    static let fontSizes: [CGFloat] = [16, 22, 30]
    static let numberingDiameters: [CGFloat] = [24, 32, 40]
    static let mosaicBrushWidths: [CGFloat] = [12, 22, 36]
    /// Fine, medium and coarse pixel blocks, in points.
    static let mosaicBlockSizes: [CGFloat] = [3, 5, 10]
    /// Blur radii in points.
    static let mosaicBlurRadii: [CGFloat] = [3, 6, 10]

    /// The tools whose settings are a stroke.
    private static let strokeTools: [Tool] = [.rect, .ellipse, .line]

    private let store: KeyValueStore
    private var strokes: [Tool: Annotation.Stroke] = [:]
    private(set) var arrow: ArrowStyle
    private(set) var pen: PenStyle
    private(set) var text: Annotation.TextStyle
    private(set) var numbering: Annotation.NumberingStyle
    private(set) var mosaic: MosaicStyle
    private(set) var spotlight: Annotation.Spotlight.Shape

    init(store: KeyValueStore) {
        self.store = store
        func load<Value: Decodable>(_ tool: Tool, default value: Value) -> Value {
            guard let data = store.object(forKey: Self.key(tool)) as? Data else { return value }
            do {
                return try JSONDecoder().decode(Value.self, from: data)
            } catch {
                Log.settings.error(
                    "failed to decode \(tool.rawValue, privacy: .public) style (\(error.diagnosticCode, privacy: .public))"
                )
                return value
            }
        }
        let color = Self.palette[0]
        for tool in Self.strokeTools {
            strokes[tool] = load(tool, default: Annotation.Stroke(color: color, width: Self.strokeWidths[1]))
        }
        arrow = load(.arrow, default: ArrowStyle(stroke: Annotation.Stroke(color: color, width: Self.arrowWidths[1])))
        pen = load(
            .pen,
            default: PenStyle(
                isHighlighter: false, pen: Annotation.Stroke(color: color, width: Self.strokeWidths[1]),
                highlighter: Annotation.Stroke(color: Self.palette[1], width: Self.highlighterWidths[1])))
        text = load(.text, default: Annotation.TextStyle(color: color, fontSize: Self.fontSizes[1]))
        numbering = load(
            .numbering, default: Annotation.NumberingStyle(color: color, diameter: Self.numberingDiameters[1]))
        spotlight = load(.spotlight, default: .rect)
        mosaic = load(
            .mosaic,
            default: MosaicStyle(
                effect: .pixelate, mode: .brush, brushWidth: Self.mosaicBrushWidths[1],
                blockSize: Self.mosaicBlockSizes[1], blurRadius: Self.mosaicBlurRadii[1]))
    }

    /// The settings for rectangles, ellipses and lines.
    func stroke(for tool: Tool) -> Annotation.Stroke {
        strokes[tool] ?? Annotation.Stroke(color: Self.palette[0], width: Self.strokeWidths[1])
    }

    func style(for tool: Tool) -> ToolStyle {
        switch tool {
        case .rect, .ellipse, .line: .stroke(stroke(for: tool))
        case .arrow: .arrow(arrow)
        case .pen: .pen(pen)
        case .text: .text(text)
        case .numbering: .numbering(numbering)
        case .mosaic: .mosaic(mosaic)
        case .spotlight: .spotlight(spotlight)
        }
    }

    /// Makes `style` the tool's settings. A style that doesn't fit the tool is ignored.
    func setStyle(_ style: ToolStyle, for tool: Tool) {
        guard style != self.style(for: tool) else { return }
        switch (style, tool) {
        case let (.arrow(style), .arrow):
            arrow = style
            save(style, for: tool)
        case let (.stroke(stroke), tool) where Self.strokeTools.contains(tool):
            strokes[tool] = stroke
            save(stroke, for: tool)
        case let (.pen(style), .pen):
            pen = style
            save(style, for: tool)
        case let (.text(style), .text):
            text = style
            save(style, for: tool)
        case let (.numbering(style), .numbering):
            numbering = style
            save(style, for: tool)
        case let (.spotlight(shape), .spotlight):
            spotlight = shape
            save(shape, for: tool)
        case let (.mosaic(style), .mosaic):
            mosaic = style
            save(style, for: tool)
        default:
            assertionFailure("\(style) isn't a style for \(tool)")
        }
    }

    private func save(_ value: some Encodable, for tool: Tool) {
        do {
            store.set(try JSONEncoder().encode(value), forKey: Self.key(tool))
        } catch {
            Log.settings.error(
                "failed to encode \(tool.rawValue, privacy: .public) style (\(error.diagnosticCode, privacy: .public))")
        }
    }

    private static func key(_ tool: Tool) -> String { "tool.\(tool.rawValue).style" }
}
