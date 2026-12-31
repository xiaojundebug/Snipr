import AppKit
import SniprCore

enum ToolbarAction {
    case undo, redo, cancel, scrollingCapture
    case output(OutputAction)
}

protocol ToolbarDelegate: AnyObject {
    func toolbar(didSelect tool: Tool?)
    func toolbar(didTrigger action: ToolbarAction)
    func toolbar(didChange style: ToolStyle, for tool: Tool)
    /// The option row changed size, so the toolbar needs laying out again.
    func toolbarDidResize()
}

/// The toolbar's buttons and state — the current tool, its options, undo / redo — shared by its two
/// presentations: `FloatingToolbar` beside a capture region and `DockedToolbar` in the image editor.
final class ToolbarControls {
    weak var delegate: ToolbarDelegate?
    /// The drawing tool, highlighted; nil while just selecting.
    private(set) var tool: Tool?
    /// The tools, then undo and redo.
    let toolItems: [ToolbarRow.Item]
    let actionItems: [ToolbarRow.Item]
    let optionsRow = ToolOptionsRow()

    private let preferences: ToolPreferences
    private let toolButtons: [Tool: IconButton]
    private let undoButton: IconButton
    private let redoButton: IconButton
    private let scrollButton: IconButton?

    /// Only the capture overlay offers Scrolling Capture and Extract Text.
    init(preferences: ToolPreferences, offersCaptureActions: Bool) {
        let toolButtons = Dictionary(
            uniqueKeysWithValues: Tool.allCases.map { ($0, IconButton(icon: $0.icon, tooltip: $0.tooltip)) })
        let undoButton = IconButton(icon: .undo, tooltip: String(localized: "Undo (⌘Z)"))
        let redoButton = IconButton(icon: .redo, tooltip: String(localized: "Redo (⇧⌘Z)"))
        let scrollButton =
            offersCaptureActions ? IconButton(icon: .scroll, tooltip: String(localized: "Scrolling Capture")) : nil
        let textButton = offersCaptureActions ? IconButton(icon: .ocr, tooltip: String(localized: "Extract Text")) : nil
        let cancelTooltip = offersCaptureActions ? String(localized: "Cancel (Esc)") : String(localized: "Close (⌘W)")
        let actions: [(IconButton, ToolbarAction)] = [
            scrollButton.map { ($0, .scrollingCapture) },
            textButton.map { ($0, .output(.recognizeText)) },
            (IconButton(icon: .pin, tooltip: String(localized: "Pin to Screen (⌘P)")), .output(.pin)),
            (IconButton(icon: .save, tooltip: String(localized: "Save (⌘S)")), .output(.save)),
            (IconButton(icon: .cancel, tooltip: cancelTooltip, tint: .systemRed), .cancel),
            (IconButton(icon: .done, tooltip: String(localized: "Copy (Enter)"), tint: .systemGreen), .output(.copy)),
        ].compactMap { $0 }

        self.preferences = preferences
        self.toolButtons = toolButtons
        self.undoButton = undoButton
        self.redoButton = redoButton
        self.scrollButton = scrollButton
        toolItems =
            Tool.allCases.map { .control(toolButtons[$0]!) } + [.separator, .control(undoButton), .control(redoButton)]
        actionItems = actions.map { .control($0.0) }

        for (tool, button) in toolButtons {
            button.handler = { [weak self] in
                guard let self else { return }
                self.select(self.tool == tool ? nil : tool)
            }
        }
        undoButton.handler = { [weak self] in self?.delegate?.toolbar(didTrigger: .undo) }
        redoButton.handler = { [weak self] in self?.delegate?.toolbar(didTrigger: .redo) }
        for (button, action) in actions {
            button.handler = { [weak self] in self?.delegate?.toolbar(didTrigger: action) }
        }
        optionsRow.onChange = { [weak self] style in
            guard let self, let tool = self.tool else { return }
            self.delegate?.toolbar(didChange: style, for: tool)
            self.refreshOptions()
        }
        setHistory(canUndo: false, canRedo: false)
    }

    func setTool(_ newTool: Tool?) {
        tool = newTool
        for (tool, button) in toolButtons { button.isSelected = tool == newTool }
        refreshOptions()
    }

    /// Shows the current tool's options as they are now in the preferences.
    func refreshOptions() {
        let size = optionsRow.frame.size
        if let tool {
            optionsRow.show(preferences.style(for: tool), of: tool)
        } else {
            optionsRow.clear()
        }
        if optionsRow.frame.size != size { delegate?.toolbarDidResize() }
    }

    func setHistory(canUndo: Bool, canRedo: Bool) {
        undoButton.isEnabled = canUndo
        redoButton.isEnabled = canRedo
    }

    func setScrollingCaptureEnabled(_ enabled: Bool) {
        scrollButton?.isEnabled = enabled
    }

    func select(_ tool: Tool?) {
        setTool(tool)
        delegate?.toolbar(didSelect: tool)
    }
}

/// How tools appear in the toolbar.
extension Tool {
    fileprivate var icon: IconName {
        switch self {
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

    fileprivate var tooltip: String {
        let key = KeyCombo.keyName(UInt32(keyCode))
        return String(localized: "\(title) (\(key))", comment: "Annotation tool name and its keyboard shortcut.")
    }

    private var title: String {
        switch self {
        case .rect: String(localized: "Rectangle")
        case .ellipse: String(localized: "Ellipse")
        case .line: String(localized: "Line")
        case .arrow: String(localized: "Arrow")
        case .pen: String(localized: "Pen")
        case .text: String(localized: "Text")
        case .numbering: String(localized: "Numbering")
        case .mosaic: String(localized: "Mosaic")
        case .spotlight: String(localized: "Spotlight")
        }
    }
}
