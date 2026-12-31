import AppKit

extension NSAlert {
    static func present(message: String, suggestion: String? = nil, style: NSAlert.Style = .warning) {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = message
        if let suggestion { alert.informativeText = suggestion }
        NSApp.activate(ignoringOtherApps: true)
        // A capture overlay can still be visible when copying a color fails.
        if NSApp.windows.contains(where: { $0.isVisible && $0.level == .screenSaver }) {
            alert.window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        }
        alert.runModal()
    }
}
