import SniprCore

/// A drawing tool in the toolbar. Each makes one kind of annotation; the mosaic tool makes both kinds of
/// mosaic, by brush or by rectangle.
enum Tool: String, CaseIterable {
    case rect, ellipse, line, arrow, pen, text, numbering, mosaic, spotlight

    var keyCode: UInt16 {
        switch self {
        case .rect: KeyCode.r
        case .ellipse: KeyCode.o
        case .line: KeyCode.l
        case .arrow: KeyCode.a
        case .pen: KeyCode.p
        case .text: KeyCode.t
        case .numbering: KeyCode.n
        case .mosaic: KeyCode.m
        case .spotlight: KeyCode.s
        }
    }
}

extension Annotation {
    /// The tool that makes, and restyles, this kind of annotation.
    var tool: Tool {
        switch kind {
        case .rect: .rect
        case .ellipse: .ellipse
        case .line: .line
        case .arrow: .arrow
        case .pen: .pen
        case .text: .text
        case .numbering: .numbering
        case .mosaic: .mosaic
        case .spotlight: .spotlight
        }
    }
}
