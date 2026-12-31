import AppKit

/// A self-sizing toolbar row with `Metrics.gap` between items and at both ends.
class ToolbarRow: NSView {
    enum Item {
        case control(NSView)
        case separator
    }

    static let height = Metrics.buttonSize + Metrics.gap * 2

    var items: [Item] = [] {
        didSet { arrange() }
    }

    init(_ items: [Item] = []) {
        super.init(frame: .zero)
        self.items = items
        arrange()
    }

    required init?(coder: NSCoder) { fatalError() }

    /// A separator's frame at `x`: 1 wide, vertically centered and shorter than the buttons.
    static func separatorFrame(x: CGFloat) -> NSRect {
        NSRect(x: x, y: (height - Metrics.buttonSize) / 2 + 8, width: 1, height: Metrics.buttonSize - 16)
    }

    /// The width of a row of `buttons` buttons and `separators` separators.
    static func width(buttons: Int, separators: Int) -> CGFloat {
        Metrics.gap * 2 + CGFloat(buttons) * Metrics.buttonSize + CGFloat(buttons - 1) * Metrics.gap
            + CGFloat(separators) * (1 + Metrics.gap)
    }

    private func arrange() {
        subviews.forEach { $0.removeFromSuperview() }
        let size = Metrics.buttonSize, gap = Metrics.gap
        let y = (Self.height - size) / 2
        var x = gap
        for item in items {
            switch item {
            case let .control(view):
                view.frame = NSRect(x: x, y: y, width: size, height: size)
                addSubview(view)
                x += size + gap
            case .separator:
                addSubview(SeparatorView(frame: Self.separatorFrame(x: x)))
                x += 1 + gap
            }
        }
        setFrameSize(NSSize(width: x, height: Self.height))
    }
}
