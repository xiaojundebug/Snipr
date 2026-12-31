import AppKit

/// A pin owns the editable snapshot it displays, independent of History's lifetime and limit.
final class PinManager {
    let preferences: Preferences
    var edit: (_ capture: FinishedCapture, _ captureID: UUID?, _ frame: NSRect) -> Void = { _, _, _ in }
    private var pins: [PinWindow] = []

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    var hasPins: Bool { !pins.isEmpty }

    func pin(_ capture: FinishedCapture, captureID: UUID?, frame: NSRect) {
        let window = PinWindow(capture: capture, captureID: captureID, frame: frame, manager: self)
        pins.append(window)
        window.orderFrontRegardless()
        window.makeKey()
    }

    func edit(_ window: PinWindow) {
        let frame = window.imageFrame
        close(window)
        edit(window.capture, window.captureID, frame)
    }

    func close(_ window: PinWindow) {
        window.orderOut(nil)
        pins.removeAll { $0 === window }
    }

    func closeAll() {
        for window in pins { close(window) }
    }
}
