import AppKit
import SwiftUI

/// Click to record a new global shortcut; Esc cancels and ⌫ clears. Every shortcut is optional.
struct ShortcutRecorder: NSViewRepresentable {
    var shortcut: KeyCombo?
    var onChange: (KeyCombo?) -> ShortcutRegistry.UpdateResult
    var onRecording: (Bool) -> Void
    var onError: (String?) -> Void

    func makeNSView(context: Context) -> ShortcutRecorderView {
        let view = ShortcutRecorderView()
        updateNSView(view, context: context)
        return view
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ShortcutRecorderView, context: Context) -> CGSize? {
        CGSize(width: 150, height: 24)
    }

    func updateNSView(_ view: ShortcutRecorderView, context: Context) {
        view.shortcut = shortcut
        view.onChange = onChange
        view.onRecording = onRecording
        view.onError = onError
    }
}

/// The shortcut as key caps. Click it to record: modifiers show as they're pressed and the key
/// completes the shortcut. The ⓧ clears it; how to cancel or clear is said beside the row.
final class ShortcutRecorderView: NSView {
    var shortcut: KeyCombo? { didSet { updateClearButton() } }
    var onChange: ((KeyCombo?) -> ShortcutRegistry.UpdateResult)?
    var onRecording: ((Bool) -> Void)?
    var onError: ((String?) -> Void)?
    private var rejected: KeyCombo? { didSet { needsDisplay = true } }
    var displayedShortcut: KeyCombo? { isRecording ? rejected : shortcut }
    private var isRecording = false {
        didSet {
            updateClearButton()
            needsDisplay = true
        }
    }
    /// The modifiers held while recording, as their symbols.
    private var heldModifiers = "" { didSet { needsDisplay = true } }
    let clearButton = NSButton()

    override var acceptsFirstResponder: Bool { true }

    private static let sidePadding: CGFloat = 6
    /// Room for the ⓧ at the right edge.
    private static let clearSpace: CGFloat = 22
    private static let capHeight: CGFloat = 18
    private static let capPadding: CGFloat = 5
    private static let capGap: CGFloat = 4
    private static let capFont = NSFont.systemFont(ofSize: 12, weight: .medium)
    private static let textFont = NSFont.systemFont(ofSize: 13)

    private static func capWidth(_ label: String) -> CGFloat {
        max(16, (label as NSString).size(withAttributes: [.font: capFont]).width.rounded(.up) + capPadding * 2)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        clearButton.image = NSImage(
            systemSymbolName: "xmark.circle.fill", accessibilityDescription: String(localized: "Clear")
        )?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 13, weight: .regular))
        clearButton.isBordered = false
        clearButton.contentTintColor = .tertiaryLabelColor
        clearButton.target = self
        clearButton.action = #selector(clearShortcut)
        clearButton.isHidden = true
        addSubview(clearButton)
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func clearShortcut() { _ = onChange?(nil) }

    private func updateClearButton() {
        clearButton.isHidden = shortcut == nil || isRecording
        needsDisplay = true
        needsLayout = true
    }

    override func layout() {
        super.layout()
        clearButton.frame = NSRect(x: bounds.maxX - 22, y: bounds.midY - 8, width: 16, height: 16)
    }

    // Recording starts only on a click: taking focus for another reason (the window opening, Tab)
    // mustn't leave the box waiting for a key.
    override func mouseDown(with event: NSEvent) {
        if isRecording {
            window?.makeFirstResponder(nil)
        } else if let window, window.makeFirstResponder(self), window.firstResponder === self {
            isRecording = true
            onRecording?(true)
        }
    }

    override func becomeFirstResponder() -> Bool { true }

    override func resignFirstResponder() -> Bool {
        guard isRecording else { return true }
        rejected = nil
        heldModifiers = ""
        isRecording = false
        onRecording?(false)
        return true
    }

    /// Shows the modifiers as they go down, so the user sees the shortcut taking shape.
    override func flagsChanged(with event: NSEvent) {
        guard isRecording else { return super.flagsChanged(with: event) }
        let modifiers = KeyCombo.modifierSymbols(for: event.modifierFlags)
        // Releasing the rejected combination leaves it visible until the next attempt.
        if rejected != nil, modifiers.contains(where: { !heldModifiers.contains($0) }) {
            rejected = nil
            onError?(nil)
        }
        heldModifiers = modifiers
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Combinations with ⌘ arrive here first; treat them as recorded input while recording.
        guard isRecording else { return super.performKeyEquivalent(with: event) }
        keyDown(with: event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard isRecording else { return super.keyDown(with: event) }
        guard !event.isARepeat else { return }
        let candidate = KeyCombo(event: event)
        if event.keyCode == KeyCode.escape && candidate.modifiers == 0 {
            window?.makeFirstResponder(nil)
            return
        }
        if [KeyCode.delete, KeyCode.forwardDelete].contains(event.keyCode), candidate.modifiers == 0 {
            clearShortcut()
            window?.makeFirstResponder(nil)
            return
        }
        heldModifiers = candidate.modifierSymbols
        guard candidate.isValidGlobalShortcut else {
            rejected = candidate
            onError?(String(localized: "Use ⌘, ⌥ or ⌃"))
            return
        }
        guard let result = onChange?(candidate) else { return }
        switch result {
        case .ok:
            window?.makeFirstResponder(nil)
        case .usedBy(let action):
            rejected = candidate
            onError?(String(localized: "Used by \(action.title)"))
        case .inUse:
            rejected = candidate
            onError?(String(localized: "Shortcut unavailable"))
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = ContinuousCorners.bezierPath(rect, radius: 5)
        let accent = rejected == nil ? NSColor.controlAccentColor : NSColor.systemRed
        (isRecording ? accent.withAlphaComponent(0.12) : NSColor.controlBackgroundColor).setFill()
        path.fill()
        (isRecording ? accent : NSColor.separatorColor).setStroke()
        path.lineWidth = 1
        path.stroke()

        // The caps' room, less the ⓧ when it's there.
        let area = NSRect(
            x: bounds.minX + Self.sidePadding, y: bounds.minY,
            width: bounds.width - Self.sidePadding * 2 - (clearButton.isHidden ? 0 : Self.clearSpace),
            height: bounds.height)
        if let shortcut = displayedShortcut {
            drawCaps(shortcut.modifierSymbols.map(String.init) + [KeyCombo.keyName(shortcut.keyCode)], in: area)
        } else if isRecording {
            if heldModifiers.isEmpty {
                center(String(localized: "Press a shortcut…"), color: .secondaryLabelColor, in: area)
            } else {
                drawCaps(heldModifiers.map(String.init), in: area)
            }
        } else {
            center(String(localized: "None"), color: .tertiaryLabelColor, in: area)
        }
    }

    private func center(_ text: String, color: NSColor, in area: NSRect) {
        let str = NSAttributedString(string: text, attributes: [.font: Self.textFont, .foregroundColor: color])
        let size = str.size()
        str.draw(at: NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2))
    }

    /// Draws `labels` as rounded caps, side by side and centered in `area`.
    private func drawCaps(_ labels: [String], in area: NSRect) {
        let widths = labels.map(Self.capWidth)
        let total = widths.reduce(0, +) + Self.capGap * CGFloat(max(0, labels.count - 1))
        var x = area.midX - total / 2
        for (label, width) in zip(labels, widths) {
            let capRect = NSRect(x: x, y: area.midY - Self.capHeight / 2, width: width, height: Self.capHeight)
            let cap = ContinuousCorners.bezierPath(capRect, radius: 4)
            NSColor.labelColor.withAlphaComponent(0.09).setFill()
            cap.fill()
            let str = NSAttributedString(
                string: label, attributes: [.font: Self.capFont, .foregroundColor: NSColor.labelColor])
            let size = str.size()
            str.draw(at: NSPoint(x: capRect.midX - size.width / 2, y: capRect.midY - size.height / 2))
            x += width + Self.capGap
        }
    }
}
