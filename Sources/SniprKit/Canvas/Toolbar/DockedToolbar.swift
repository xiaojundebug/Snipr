import AppKit

/// The toolbar as one flat line across the editor window: tools | options …… accessory | actions.
final class DockedToolbar: NSView {
    private let controls: ToolbarControls
    private let toolRow: ToolbarRow
    private let actionRow: ToolbarRow
    private let separator = SeparatorView()
    /// Placed just left of the actions (the zoom controls).
    private let accessory: NSView

    init(controls: ToolbarControls, accessory: NSView) {
        self.controls = controls
        self.accessory = accessory
        toolRow = ToolbarRow(controls.toolItems)
        actionRow = ToolbarRow(controls.actionItems)
        super.init(frame: .zero)
        for view in [toolRow, separator, controls.optionsRow, accessory, actionRow] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Minimum width that keeps the widest options row clear of the accessory.
    var minimumWidth: CGFloat {
        toolRow.frame.width + 1 + ToolOptionsRow.widestWidth + accessory.frame.width + actionRow.frame.width
    }

    func layout(width: CGFloat) {
        setFrameSize(NSSize(width: width, height: ToolbarRow.height))
        let showsOptions = controls.tool != nil
        controls.optionsRow.isHidden = !showsOptions
        separator.isHidden = !showsOptions
        separator.frame = ToolbarRow.separatorFrame(x: toolRow.frame.maxX)
        controls.optionsRow.setFrameOrigin(NSPoint(x: separator.frame.maxX, y: 0))
        actionRow.setFrameOrigin(NSPoint(x: width - actionRow.frame.width, y: 0))
        accessory.setFrameOrigin(
            NSPoint(
                x: actionRow.frame.minX - accessory.frame.width,
                y: ((ToolbarRow.height - accessory.frame.height) / 2).rounded()))
    }
}
