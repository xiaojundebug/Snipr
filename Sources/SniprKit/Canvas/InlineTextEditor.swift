import AppKit
import SniprCore

/// The text field for typing a text annotation, or a numbering's note, in place on the canvas. The field
/// sits exactly where the text is drawn, so committing it doesn't move a pixel.
final class InlineTextEditor: NSObject, NSTextViewDelegate {
    /// What the typed text becomes.
    enum Target: Equatable {
        case newText
        case text(Annotation.ID)
        /// `isNew`: the numbering was just placed, so its note is part of placing it.
        case note(of: Annotation.ID, isNew: Bool)

        /// The text annotation being re-edited, hidden from the canvas meanwhile.
        var textID: Annotation.ID? {
            if case let .text(id) = self { id } else { nil }
        }

        /// The numbering whose note is being typed, drawn without its note meanwhile.
        var numberingID: Annotation.ID? {
            if case let .note(id, _) = self { id } else { nil }
        }
    }

    /// What was typed, ready for the document.
    enum Typed {
        /// A text annotation, new or replacing the one with `replacing`'s id.
        case text(Annotation.Text, replacing: Annotation.ID?)
        case note(String, of: Annotation.ID, isNew: Bool)
    }

    /// Return commits, Escape cancels; the canvas decides what that means for the document.
    var onReturn: (() -> Void)?
    var onEscape: (() -> Void)?
    var onResize: (() -> Void)?

    private let layout: AnnotationLayout
    private let scale: CGFloat
    private var field: NSTextView?
    private(set) var target: Target?
    private var color = RGBAColor.black
    private var fontSize: CGFloat = 0

    /// The field's text starts this far in from its frame.
    private static let textInset: CGFloat = 2
    private static let minimumWidth: CGFloat = 40

    init(layout: AnnotationLayout, scale: CGFloat) {
        self.layout = layout
        self.scale = scale
    }

    var isActive: Bool { field != nil }

    /// The look of the text annotation being typed; nil while typing a note.
    var textStyle: Annotation.TextStyle? {
        switch target {
        case .newText, .text: Annotation.TextStyle(color: color, fontSize: fontSize)
        case .note, nil: nil
        }
    }

    // MARK: Starting

    /// New text at a click, vertically centered on it.
    func beginNewText(at p: CGPoint, style: Annotation.TextStyle, in view: NSView) {
        let height = layout.lineHeight(fontSize: style.fontSize)
        let fieldOrigin = CGPoint(x: p.x, y: p.y - height / 2).pixelAligned(scale: scale)
        begin(
            .newText, text: "", color: style.color, fontSize: style.fontSize,
            origin: CGPoint(x: fieldOrigin.x + Self.textInset, y: fieldOrigin.y), in: view)
    }

    func beginEditing(text annotation: Annotation, in view: NSView) {
        guard case let .text(text) = annotation.kind else { return }
        begin(
            .text(annotation.id), text: text.string, color: text.style.color, fontSize: text.style.fontSize,
            origin: text.origin, in: view)
        field?.selectAll(nil)
    }

    func beginEditing(noteOf annotation: Annotation, isNew: Bool, in view: NSView) {
        guard case let .numbering(numbering) = annotation.kind else { return }
        begin(
            .note(of: annotation.id, isNew: isNew), text: numbering.note, color: numbering.style.color,
            fontSize: Self.noteFontSize(of: numbering), origin: noteOrigin(of: numbering), in: view)
        if !isNew { field?.selectAll(nil) }
    }

    private func begin(
        _ target: Target, text: String, color: RGBAColor, fontSize: CGFloat, origin: CGPoint, in view: NSView
    ) {
        let size = layout.textSize(text.isEmpty ? "Ag" : text, fontSize: fontSize)
        let field = AnnotationTextView(
            frame: CGRect(
                x: origin.x - Self.textInset, y: origin.y, width: Self.minimumWidth, height: size.height))
        field.isRichText = false
        field.allowsUndo = true
        field.drawsBackground = false
        // Selected newlines extend to the edge of the unwrapped text container.
        field.clipsToBounds = true
        field.isVerticallyResizable = false
        field.textContainerInset = CGSize(width: Self.textInset, height: 0)
        field.layoutManager?.delegate = AnnotationBaseline.shared
        field.onMarkedTextChange = { [weak self] in self?.fitToText() }
        field.textContainer?.lineFragmentPadding = 0
        field.textContainer?.widthTracksTextView = false
        field.textContainer?.heightTracksTextView = false
        field.textContainer?.containerSize = CGSize(
            width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        field.string = text
        field.delegate = self
        field.wantsLayer = true
        field.layer?.borderWidth = 1
        view.addSubview(field)
        self.field = field
        self.target = target
        apply(color: color, fontSize: fontSize)
        view.window?.makeFirstResponder(field)
    }

    // MARK: Restyling

    /// A new look for the text being typed.
    func restyleText(_ style: Annotation.TextStyle) {
        apply(color: style.color, fontSize: style.fontSize)
    }

    /// A numbering being annotated was restyled: its note follows the new circle size.
    func restyleNote(of annotation: Annotation) {
        guard let field, case let .numbering(numbering) = annotation.kind else { return }
        let origin = layout.numberingNoteOrigin(center: numbering.center, diameter: numbering.style.diameter)
        field.setFrameOrigin(CGPoint(x: origin.x - Self.textInset, y: origin.y))
        field.frame.size.height = layout.lineHeight(fontSize: Self.noteFontSize(of: numbering))
        apply(color: numbering.style.color, fontSize: Self.noteFontSize(of: numbering))
    }

    private func apply(color: RGBAColor, fontSize: CGFloat) {
        guard let field else { return }
        self.color = color
        self.fontSize = fontSize
        let paragraph = AnnotationFont.paragraph(size: fontSize)
        field.defaultParagraphStyle = paragraph
        field.typingAttributes[.paragraphStyle] = paragraph
        field.textStorage?.addAttribute(
            .paragraphStyle, value: paragraph, range: NSRange(location: 0, length: field.string.utf16.count))
        field.font = AnnotationFont.text(size: fontSize)
        field.textColor = NSColor(color)
        field.layer?.borderColor = color.cgColor
        field.insertionPointColor = NSColor(color)
        fitToText()
    }

    // MARK: Ending

    /// Removes the field and returns what was typed; nil if nothing was being edited.
    @discardableResult
    func end() -> Typed? {
        guard let field, let target else { return nil }
        let string = field.string.allSatisfy(\.isNewline) ? "" : field.string
        let text = Annotation.Text(
            string, origin: CGPoint(x: field.frame.minX + Self.textInset, y: field.frame.minY),
            style: Annotation.TextStyle(color: color, fontSize: fontSize))
        let typed: Typed =
            switch target {
            case .newText: .text(text, replacing: nil)
            case let .text(id): .text(text, replacing: id)
            case let .note(id, isNew): .note(string, of: id, isNew: isNew)
            }
        let window = field.window
        let canvas = field.superview
        self.field = nil
        self.target = nil
        field.delegate = nil
        field.removeFromSuperview()
        window?.makeFirstResponder(canvas)
        return typed
    }

    // MARK: NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        fitToText()
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertLineBreak(_:)),
            #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            onReturn?()
        case #selector(NSResponder.cancelOperation(_:)): onEscape?()
        default: return false
        }
        return true
    }

    // MARK: Layout

    /// Canvas coordinates grow upward. Keep the first line fixed as lines are added below it.
    private func fitToText() {
        guard let field else { return }
        let size = layout.textSize(field.string.isEmpty ? "Ag" : field.string, fontSize: fontSize)
        let frame = CGRect(
            x: field.frame.minX, y: field.frame.maxY - size.height,
            width: max(Self.minimumWidth, ceil(size.width) + 12), height: size.height)
        guard field.frame != frame else { return }
        field.frame = frame
        onResize?()
    }

    private func noteOrigin(of numbering: Annotation.Numbering) -> CGPoint {
        let center = numbering.center, diameter = numbering.style.diameter
        return layout.numberingNoteFrame(center: center, note: numbering.note, diameter: diameter)?.origin
            ?? layout.numberingNoteOrigin(center: center, diameter: diameter)
    }

    private static func noteFontSize(of numbering: Annotation.Numbering) -> CGFloat {
        AnnotationLayout.numberingNoteFontSize(diameter: numbering.style.diameter)
    }
}

private final class AnnotationTextView: NSTextView {
    var onMarkedTextChange: (() -> Void)?

    // The input method can update the composing string without sending textDidChange.
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        onMarkedTextChange?()
    }

    override func keyDown(with event: NSEvent) {
        if !hasMarkedText(), event.modifierFlags.contains(.shift),
            event.keyCode == KeyCode.return || event.keyCode == KeyCode.keypadEnter
        {
            insertText("\n", replacementRange: selectedRange())
        } else {
            super.keyDown(with: event)
        }
    }
}
