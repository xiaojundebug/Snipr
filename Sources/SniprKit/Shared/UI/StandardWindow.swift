import AppKit
import SwiftUI

/// A window that handles the keys a menu bar's items would, since Snipr has none: text editing (see
/// `TextEditingShortcuts`) and ⌘W to close. Views get the keys first, so a field or a shortcut recorder
/// can still take them.
class StandardWindow: NSWindow {
    var onClose: (() -> Void)?

    override func close() {
        super.close()
        // A replacement window can open before AppKit releases this one.
        if !frameAutosaveName.isEmpty { setFrameAutosaveName("") }
        onClose?()
    }

    convenience init<Content: View>(
        rootView: Content, title: String, defaultSize: NSSize? = nil, style: StyleMask = [],
        autosaveName: NSWindow.FrameAutosaveName? = nil
    ) {
        let hosting = NSHostingController(rootView: rootView)
        // Size the content before AppKit places the window.
        hosting.view.setFrameSize(defaultSize ?? hosting.view.fittingSize)
        self.init(contentViewController: hosting)
        styleMask = style.union([.titled, .closable])
        configure(title: title, autosaveName: autosaveName)
    }

    convenience init(
        title: String, contentSize: NSSize, style: StyleMask = [], autosaveName: NSWindow.FrameAutosaveName? = nil
    ) {
        self.init(
            contentRect: CGRect(origin: .zero, size: contentSize), styleMask: style.union([.titled, .closable]),
            backing: .buffered, defer: false)
        configure(title: title, autosaveName: autosaveName)
    }

    private func configure(title: String, autosaveName: NSWindow.FrameAutosaveName?) {
        // Keep a name for Mission Control and VoiceOver without drawing it in the title bar.
        self.title = title
        titleVisibility = .hidden
        isReleasedWhenClosed = false
        if let autosaveName { setFrameAutosaveName(autosaveName) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if TextEditingShortcuts.handle(event, in: self) || super.performKeyEquivalent(with: event) { return true }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags == .command, event.charactersIgnoringModifiers?.lowercased() == "w", styleMask.contains(.closable)
        else { return false }
        performClose(nil)
        return true
    }
}

/// Standard text-editing shortcuts (⌘A ⌘C ⌘X ⌘V ⌘Z ⇧⌘Z) for windows of an app without a menu bar.
/// Normally the Edit menu delivers these to the focused text field; Snipr has no menu, so windows
/// route them to the field editor themselves.
enum TextEditingShortcuts {
    /// Handles `event` if the window is editing text; returns false otherwise.
    static func handle(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard event.type == .keyDown, let editor = window.firstResponder as? NSTextView else { return false }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags == .command || flags == [.command, .shift],
            let key = event.charactersIgnoringModifiers?.lowercased()
        else { return false }
        switch (key, flags == .command) {
        case ("a", true): editor.selectAll(nil)
        case ("c", true): editor.copy(nil)
        case ("x", true): editor.cut(nil)
        case ("v", true): editor.paste(nil)
        case ("z", true): editor.undoManager?.undo()
        case ("z", false): editor.undoManager?.redo()
        default: return false
        }
        return true
    }
}
