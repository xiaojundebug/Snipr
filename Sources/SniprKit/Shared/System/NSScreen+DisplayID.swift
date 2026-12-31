import AppKit

extension NSScreen {
    /// The Quartz display this screen shows, as ScreenCaptureKit identifies displays.
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
